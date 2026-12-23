import Lean.Replay
import LeanExport.Parse
import Walk

/-!
P5e replay. This program reads exports as data. It loads `Init` and `Std` of its
own toolchain and no `.olean` file of the model or of any proof.

  replay open OPEN.ndjson REQUIRED.ndjson EXECUTE.txt DECODE.txt DEPS.txt
  replay link LINK.ndjson OPEN.ndjson REQUIRED.ndjson EXECUTE.txt DECODE.txt DEPS.txt

EXECUTE.txt and DECODE.txt list the external axioms of the original `execute` and
`ext_decode` from the reviewed P5a evidence. REQUIRED.ndjson holds the P5e
restatements. The program runs every check, prints `OK` or `FAIL` for each and
ends with `ACCEPTED` or `REJECTED`.
-/

open Lean SpinalLean.P5e

namespace SpinalLean.P5e.Replay

def foundations : List Name := [``propext, ``Classical.choice, ``Quot.sound]

def openRoot (n : Name) : Name := `SpinalLean.Add.Open ++ n
def linkRoot (n : Name) : Name := `SpinalLean.Add.Specialize ++ n

def execute : Name := `LeanRV64D.Functions.execute
def decode : Name := `LeanRV64D.Functions.ext_decode
def composes : Name := `SpinalLean.P5j.Composes
def selected : Name := `SpinalLean.P5j.selected
def addResult : Name := `SpinalLean.P5b.addResult
def openWord : Name := `SpinalLean.P5j.open_word
def originalWord : Name := `SpinalLean.P5j.original_word
def flag : Name := `sys_enable_experimental_extensions

def required (n : String) : Name := `SpinalLean.P5e.Required ++ .mkSimple n

def openRoots : List Name := [openRoot decode, openRoot execute, selected, composes, openWord]
def linkRoots : List Name := [linkRoot decode, linkRoot execute, originalWord]

abbrev Decls := Std.HashMap Name ConstantInfo
abbrev M := StateRefT (Array String) IO

def fail (code detail : String) : M Unit := do
  IO.println s!"FAIL {code}: {detail}"
  modify (·.push code)

def ok (detail : String) : M Unit := IO.println s!"OK {detail}"

def check (cond : Bool) (code good bad : String) : M Unit :=
  if cond then ok good else fail code bad

/-- Remove what the kernel ignores and the exporter drops: metadata and the `nondep` flag. -/
partial def erase (e : Expr) : Expr :=
  e.replace fun
    | .mdata _ b => some (erase b)
    | .letE n t v b true => some (erase (.letE n t v b false))
    | _ => none

def same (a b : Expr) : Bool := a == b || erase a == erase b

def kind : ConstantInfo → String
  | .axiomInfo _ => "axiom" | .defnInfo _ => "def" | .thmInfo _ => "theorem" | .opaqueInfo _ => "opaque"
  | .quotInfo _ => "quot" | .inductInfo _ => "inductive" | .ctorInfo _ => "constructor" | .recInfo _ => "recursor"

def sameConstant (a b : ConstantInfo) : Bool :=
  kind a == kind b && a.levelParams == b.levelParams && same a.type b.type &&
    match a, b with
    | .defnInfo x, .defnInfo y => same x.value y.value
    | .thmInfo x, .thmInfo y => same x.value y.value
    | .opaqueInfo x, .opaqueInfo y => same x.value y.value
    | .inductInfo x, .inductInfo y => x.ctors == y.ctors && x.all == y.all && x.numParams == y.numParams
    | .ctorInfo x, .ctorInfo y => x.induct == y.induct && x.cidx == y.cidx
    | .recInfo x, .recInfo y => x.all == y.all && x.rules.length == y.rules.length &&
        (x.rules.zip y.rules).all fun (r, s) => r.ctor == s.ctor && same r.rhs s.rhs
    | _, _ => true

/-! ## Reading and screening -/

def readExport (what : String) (path : System.FilePath) : IO Decls := do
  let bytes ← IO.FS.readBinFile path
  let some text := String.fromUTF8? bytes | throw (IO.userError s!"{what}: not UTF-8")
  let header : Except String (String × String) := do
    let meta' ← (← Json.parse ((text.splitOn "\n").headD "")).getObjVal? "meta"
    let format ← (← (← meta'.getObjVal? "format").getObjVal? "version").getStr?
    let githash ← (← (← meta'.getObjVal? "lean").getObjVal? "githash").getStr?
    return (format, githash)
  match header with
  | .error e => throw (IO.userError s!"{what}: bad header: {e}")
  | .ok (format, githash) =>
    unless format == "3.1.0" do throw (IO.userError s!"{what}: export format {format}")
    unless githash == Lean.githash do throw (IO.userError s!"{what}: exported by Lean {githash}")
  let stream := IO.FS.Stream.ofBuffer (← IO.mkRef { data := bytes })
  let env ← LeanExport.parseStream stream
  for (n, ci) in env.constMap do
    if let .inductInfo i := ci then
      let typesOk := i.all.contains n && i.all.all fun t => env.constMap[t]? matches some (.inductInfo _)
      let ctorsOk := i.ctors.all fun k => env.constMap[k]? matches some (.ctorInfo _)
      unless typesOk && ctorsOk do throw (IO.userError s!"{what}: incomplete inductive {n}")
  IO.println s!"read {what}: {env.constMap.size} declarations"
  return env.constMap

/-- Expr caps binder indices at 2^20 and then loses track of them. -/
def hasHugeBVar (e : Expr) : Bool :=
  (e.find? fun | .bvar i => i ≥ 65536 | _ => false).isSome

/-- Keep the declarations that `env` lacks. A copy of an existing name must be
identical. `Kernel.Environment.replay` skips unsafe and partial declarations, so
refuse them here. -/
def screen (what : String) (env : Kernel.Environment) (ds : Decls) : M Decls := do
  let mut fresh : Decls := {}
  let mut copies := 0
  let mut bad := #[]
  for (n, ci) in ds do
    if let some old := env.find? n then
      if sameConstant old ci then copies := copies + 1
      else bad := bad.push s!"REDEFINED {n}"
    else if ci.isUnsafe || ci.isPartial then bad := bad.push s!"UNSAFE {n}"
    else if (ci.type :: (ci.value? (allowOpaque := true)).toList).any fun e => hasHugeBVar e || e.hasLooseBVars then
      bad := bad.push s!"MALFORMED {n}"
    else fresh := fresh.insert n ci
  for b in bad.qsort (· < ·) do fail "SCREEN" s!"{what}: {b}"
  ok s!"{what}: {copies} declarations identical to the trusted environment, {fresh.size} new"
  return fresh

def replay (what : String) (env : Kernel.Environment) (fresh : Decls) : M (Option Kernel.Environment) := do
  try
    let env ← env.replay fresh
    ok s!"{what}: the kernel accepts all {fresh.size} new declarations"
    return some env
  catch e =>
    fail "KERNEL" s!"{what}: {e}"
    return none

def baseEnvironment : IO Kernel.Environment := do
  initSearchPath (← findSysroot)
  return (← importModules #[{ module := `Init }, { module := `Std }] {}).toKernelEnv

def readNames (path : System.FilePath) : IO (Array Name) := do
  let lines := (← IO.FS.lines path).filter (!·.isEmpty)
  return lines.map fun l => l.toName

/-- The P5u parameter order. -/
def byName (ns : Array Name) : Array Name := ns.qsort fun a b => a.toString < b.toString

def recursorsOf (env : Kernel.Environment) (ds : Decls) : Std.HashMap Name (Array Name) :=
  recursorMap (env.constants.fold (fun acc _ ci => ci :: acc) (ds.toList.map (·.2)))

/-- Write the closure of each root. Return the closures. -/
def listDependencies (env : Kernel.Environment) (ds : Decls) (roots : List Name)
    (out : System.FilePath) : M (List (Name × NameSet)) := do
  let recs := recursorsOf env ds
  let mut text := ""
  let mut result := []
  for root in roots do
    let (seen, missing) := closure env.find? recs [root]
    for n in sorted missing do fail "MISSING" s!"{root} needs {n}, which is not in the environment"
    text := text ++ s!"== {root} {seen.size}\n" ++ String.join ((sorted seen).toList.map (s!"{·}\n"))
    result := result ++ [(root, seen)]
  IO.FS.writeFile out text
  return result

def requireKind (env : Kernel.Environment) (n : Name) (k : String) : M Unit :=
  match env.find? n with
  | some ci => check (kind ci == k) "KIND" s!"{n} is a {k}" s!"{n} is a {kind ci}, expected {k}"
  | none => fail "MISSING" s!"{n} is not in the export"

/-- The type after `n` leading binders, and those binders. -/
def telescope : Nat → Expr → Array (Name × Expr) → Option (Array (Name × Expr) × Expr)
  | 0, e, bs => some (bs, e)
  | n + 1, .forallE x d b _, bs => telescope n b (bs.push (x, d))
  | _, _, _ => none

/-- `∀ bs, body`, keeping the binders of `ty`. -/
def replaceBody : Nat → Expr → Expr → Expr
  | 0, _, body => body
  | n + 1, .forallE x d b i, body => .forallE x d (replaceBody n b body) i
  | _, e, _ => e

/-! ## The open export -/

def checkRequired (env : Kernel.Environment) : M Unit := do
  let get (n : Name) := env.find? n
  -- The selected computation and the decode result must be structurally equal.
  -- All four hint computations return the same value, so definitional equality would miss a swap.
  for (actual, restated) in [(selected, required "selected"), (addResult, required "addResult")] do
    match get actual, get restated with
    | some (.defnInfo a), some (.defnInfo r) =>
      check (a.levelParams.isEmpty && same a.type r.type && same a.value r.value) "STATEMENT"
        s!"{actual} is the required term" s!"{actual} differs from {restated}"
    | _, _ => fail "STATEMENT" s!"{actual} or {restated} is not a definition"
  match get composes, get (required "Composes") with
  | some (.defnInfo a), some (.defnInfo r) =>
    let value := r.value.replace fun
      | .const n [] => if n == required "addResult" then some (.const addResult []) else none
      | _ => none
    if !(a.levelParams.isEmpty && same a.type r.type) then
      fail "STATEMENT" s!"{composes} has another type than the required statement"
    else if same a.value value then ok s!"{composes} is structurally the required statement"
    else
      -- Generated `LawfulBEq Register` proofs differ in name only. Ask the kernel.
      match Kernel.isDefEq (Environment.ofKernelEnv env) {} a.value r.value with
      | .ok true => ok s!"{composes} is the required statement (kernel definitional equality)"
      | .ok false => fail "STATEMENT" s!"{composes} is not the required statement"
      | .error _ => fail "STATEMENT" s!"the kernel could not compare {composes}"
  | _, _ => fail "STATEMENT" s!"{composes} or the required statement is not a definition"

def checkOpenStatements (env : Kernel.Environment) (externals : Array Name) : M Unit := do
  let some (.defnInfo c) := env.find? (required "Composes") | fail "STATEMENT" "no required statement"
  let some (#[(_, decodeTy), (_, dispatchTy), _], _) := telescope 3 c.type #[]
    | fail "STATEMENT" "unexpected required statement"
  -- The open decoder takes exactly the experimental input and then the word.
  match env.find? (openRoot decode) with
  | some (.defnInfo d) =>
    match telescope 1 d.type #[] with
    | some (#[(x, _)], body) =>
      check (x == flag && d.levelParams.isEmpty && body == decodeTy) "STATEMENT"
        s!"{openRoot decode} has one parameter {flag} and the decoder type"
        s!"{openRoot decode} has an unexpected type"
    | _ => fail "STATEMENT" s!"{openRoot decode} has no parameter"
  | _ => fail "STATEMENT" s!"{openRoot decode} is not a definition"
  let order := byName externals
  match env.find? (openRoot execute) with
  | some (.defnInfo d) =>
    match telescope order.size d.type #[] with
    | some (bs, body) =>
      let names := bs.map (·.1)
      check (names == order) "PARAMETERS"
        s!"{openRoot execute} takes the {order.size} external operations in name order"
        s!"{openRoot execute} takes {names}"
      check (d.levelParams.isEmpty && body == dispatchTy) "STATEMENT"
        s!"{openRoot execute} returns the dispatcher type"
        s!"{openRoot execute} has an unexpected type"
      -- ∀ xs, Composes (open decode x_flag) (open execute xs) selected
      let n := order.size
      let some k := order.idxOf? flag | fail "PARAMETERS" s!"{flag} is not a parameter"
      let xs := (List.range n).toArray.map fun i => Expr.bvar (n - 1 - i)
      let body := mkApp3 (.const composes []) (mkApp (.const (openRoot decode) []) xs[k]!)
        (mkAppN (.const (openRoot execute) []) xs) (.const selected [])
      let expected := replaceBody n d.type body
      match env.find? openWord with
      | some (.thmInfo t) =>
        check (t.levelParams.isEmpty && same t.type expected) "STATEMENT"
          s!"{openWord} has exactly the required statement for all {n} inputs"
          s!"{openWord} does not have the required statement"
      | _ => fail "STATEMENT" s!"{openWord} is not a theorem"
    | none => fail "PARAMETERS" s!"{openRoot execute} has fewer than {order.size} parameters"
  | _ => fail "STATEMENT" s!"{openRoot execute} is not a definition"

def checkOpen (path required' : System.FilePath) (externals decodeExternals : Array Name)
    (deps : System.FilePath) : M Unit := do
  let base ← baseEnvironment
  let ds ← readExport "open export" path
  -- The links stay in a separate export.
  let links := ds.toList.filter fun (n, _) =>
    (`SpinalLean.Add.Specialize).isPrefixOf n || n == originalWord || n == execute || n == decode ||
      externals.contains n || decodeExternals.contains n
  for (n, _) in links do fail "LINK_IN_OPEN_EXPORT" s!"{n}"
  if links.isEmpty then ok "the open export contains no link, original root or external operation"
  let fresh ← screen "open export" base ds
  let some env ← replay "open export" base fresh | return
  for r in openRoots do
    requireKind env r (if r == openWord then "theorem" else "def")
  -- Dependencies of every root, checked in the replayed environment.
  let closures ← listDependencies env ds openRoots deps
  let mut all : NameSet := {}
  for (root, seen) in closures do
    all := seen.foldl (·.insert ·) all
    let axs := axiomsIn env.find? seen
    for a in axs do
      unless foundations.contains a do fail "EXTERNAL_AXIOM" s!"{root} depends on axiom {a}"
    if seen.contains root && axs.all foundations.contains then
      ok s!"{root}: {seen.size} dependencies, axioms {axs.toList}"
  let extra := fresh.toList.filter fun (n, _) => !all.contains n
  for (n, _) in extra do fail "EXTRA" s!"{n} is in the export but no root needs it"
  if extra.isEmpty then ok s!"every new declaration is a dependency of a root ({all.size} in all)"
  -- Exact statements, against the P5e restatements.
  let rs ← readExport "required statements" required'
  let rfresh ← screen "required statements" env rs
  for (n, _) in rfresh do
    unless (`SpinalLean.P5e.Required).isPrefixOf n do
      fail "REQUIRED" s!"{n} is not in the open export"
  let some envR ← replay "required statements" env rfresh | return
  checkRequired envR
  checkOpenStatements envR externals

/-! ## The links to the originals -/

def externalConst (env : Kernel.Environment) (n : Name) : M Expr := do
  match env.find? n with
  | some (.axiomInfo a) =>
    if a.levelParams.isEmpty then return .const n []
    if n == `plat_term_write && a.levelParams.length == 1 then return .const n [(Level.succ .zero)]
    fail "EXTERNAL" s!"{n} has universe parameters {a.levelParams}"
    return .const n []
  | _ =>
    fail "EXTERNAL" s!"{n} is not an axiom in the link export"
    return .const n []

def externalType (env : Kernel.Environment) (n : Name) : Option Expr :=
  match env.find? n with
  | some (.axiomInfo a) => some (a.type.instantiateLevelParams a.levelParams (a.levelParams.map fun _ => (Level.succ .zero)))
  | _ => none

def checkLink (path openPath required' : System.FilePath) (externals decodeExternals : Array Name)
    (deps : System.FilePath) : M Unit := do
  let base ← baseEnvironment
  let ds ← readExport "link export" path
  let os ← readExport "open export" openPath
  -- Every open term in the link must be the term of the open export.
  let mut shared := 0
  for (n, ci) in ds do
    if let some o := os[n]? then
      if sameConstant o ci then shared := shared + 1
      else fail "CHANGED_OPEN_TERM" s!"{n} differs from the open export"
  for n in openRoots.filter (· != openWord) do
    unless ds.contains n do fail "MISSING" s!"{n} is not in the link export"
  ok s!"{shared} declarations of the link export are also in the open export"
  let fresh ← screen "link export" base ds
  let some env ← replay "link export" base fresh | return
  for r in linkRoots do requireKind env r "theorem"
  for r in [execute, decode] do requireKind env r "def"
  -- Axioms: exactly the reviewed external operations, and nothing else.
  let expected := (externals ++ decodeExternals).foldl (·.insert ·) ({} : NameSet)
  let axs := fresh.toList.filter (·.2.isAxiom) |>.map (·.1)
  for a in axs do unless expected.contains a do fail "UNEXPECTED_AXIOM" s!"{a}"
  for a in expected do unless axs.contains a do fail "MISSING_AXIOM" s!"{a}"
  let closures ← listDependencies env ds (linkRoots ++ [execute, decode]) deps
  let want : List (Name × Array Name) :=
    [(linkRoot decode, decodeExternals), (linkRoot execute, externals), (originalWord, externals),
     (execute, externals), (decode, decodeExternals)]
  for (root, seen) in closures do
    let ext := (axiomsIn env.find? seen).filter (!foundations.contains ·)
    let w := byName ((want.lookup root).getD #[])
    check (ext == w) "DEPENDENCIES" s!"{root} keeps exactly the {w.size} reviewed external axioms"
      s!"{root} depends on {ext.toList}, expected {w.toList}"
    if root == execute || root == decode then
      let own := (sorted seen).filter fun n => (`SpinalLean).isPrefixOf n
      check own.isEmpty "ORIGINAL_USES_OPEN" s!"{root} uses no SpinalLean declaration"
        s!"{root} uses {own.toList.take 5}"
  -- Exact link statements.
  let some (.defnInfo exec) := env.find? execute | fail "STATEMENT" "no original execute"
  let some (.defnInfo dec) := env.find? decode | fail "STATEMENT" "no original ext_decode"
  for (root, original, ty, inputs) in [(execute, execute, exec.type, externals), (decode, decode, dec.type, decodeExternals)] do
    let order := byName inputs
    let args ← order.mapM (externalConst env)
    let expected := mkApp3 (.const ``Eq [(Level.succ .zero)]) ty (mkAppN (.const (openRoot root) []) args) (.const original [])
    match env.find? (linkRoot root) with
    | some (.thmInfo t) =>
      check (t.levelParams.isEmpty && same t.type expected) "STATEMENT"
        s!"{linkRoot root} equates the open term at the original operations with {original}"
        s!"{linkRoot root} does not have the required statement"
    | _ => fail "STATEMENT" s!"{linkRoot root} is not a theorem"
    -- Each parameter has the type of its original operation.
    match env.find? (openRoot root) with
    | some (.defnInfo d) =>
      match telescope order.size d.type #[] with
      | some (bs, _) =>
        let wrong := (bs.zip order).filter fun ((x, t), n) => x != n || externalType env n != some t
        check wrong.isEmpty "PARAMETERS" s!"each parameter of {openRoot root} has the type of its operation"
          s!"{openRoot root}: parameters differ at {wrong.toList.map (·.2)}"
      | none => fail "PARAMETERS" s!"{openRoot root} has too few parameters"
    | _ => fail "STATEMENT" s!"{openRoot root} is not a definition"
  let composed := mkApp3 (.const composes []) (.const decode []) (.const execute []) (.const selected [])
  match env.find? originalWord with
  | some (.thmInfo t) =>
    check (t.levelParams.isEmpty && same t.type composed) "STATEMENT"
      s!"{originalWord} is Composes ext_decode execute selected"
      s!"{originalWord} does not have the required statement"
  | _ => fail "STATEMENT" s!"{originalWord} is not a theorem"
  -- The link export must also carry the required meaning of Composes and selected.
  let rs ← readExport "required statements" required'
  let rfresh ← screen "required statements" env rs
  let some envR ← replay "required statements" env rfresh | return
  checkRequired envR

end SpinalLean.P5e.Replay

open SpinalLean.P5e.Replay in
def main (args : List String) : IO UInt32 := do
  let run (mode : String) (act : M Unit) : IO UInt32 := do
    let (_, failures) ← (act.run #[])
    if failures.isEmpty then
      IO.println s!"ACCEPTED {mode}"
      return 0
    IO.println s!"REJECTED {mode}: {(failures.toList.eraseDups)}"
    return 1
  match args with
  | ["open", path, req, exec, dec, deps] =>
    run "open" (checkOpen path req (← readNames exec) (← readNames dec) deps)
  | ["link", path, openPath, req, exec, dec, deps] =>
    run "link" (checkLink path openPath req (← readNames exec) (← readNames dec) deps)
  | _ =>
    IO.eprintln "usage: replay open OPEN REQUIRED EXECUTE DECODE DEPS | link LINK OPEN REQUIRED EXECUTE DECODE DEPS"
    return 2
