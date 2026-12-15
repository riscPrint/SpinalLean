import Lean.Replay
import LeanExport.Parse
import SpinalLeanChecker.Sha256
import SpinalLeanChecker.Contract
import SpinalLeanChecker.Rtl
import SpinalLeanChecker.RtlView

/-!
Offline certificate check. The package is data: an export file of proof terms and a manifest.
The checker builds every required statement itself and sends every new term to the Lean kernel.
-/

namespace SpinalLeanChecker
open Lean

/-! ## Protected rules. A change here needs review. -/

/-- The only axioms that a proof may use. -/
def approvedAxioms : List Name := [``propext, ``Classical.choice, ``Quot.sound]

/-- How the recipient's RTL becomes `rtlOut`. -/
inductive RtlFrontend where
  /-- The small parser in `Rtl.lean`. Only for fixtures. -/
  | builtin
  /-- The Yosys route in `SpinalLean/rtl`. `module` is the Lean module of the view. `portMap` is the
  approved physical port map, relative to that project. -/
  | yosys (module : Name) (portMap : String) (sha : String)

structure Profile where
  contractSha : String
  fixture : Bool
  /-- Namespace of the names that this checker reserves. -/
  ns : Name
  model : Name
  /-- Requirement id to the pinned generated semantics. -/
  semantics : List (String × Name)
  optionalResult : Bool := false
  frontend : RtlFrontend
  referenceSha : Option String := none
  modelSha : Option String := none
  /-- Reviewed RTL and Yosys JSON pairs for the frozen Rocket replay. -/
  targets : List (String × String) := []

def profiles : List Profile := [
  { contractSha := "c3a197c9ff92f401273e63d2f5f14cfe7926dd5a4cb4c661bfc15c9641e2b46e"
    fixture := false, ns := `SpinalLean, model := `SpinalLean.rocketOut
    referenceSha := some "e4b29b644c499c25dce722f26e6a5bc0b5d2f31a83d37916ccdf374cc47298a3"
    modelSha := some "b831fb56faf0766b104cc0c4c0869decca7cfd7ef7233d51737a22bbb245068a"
    targets := [("3e7ebffd687e767a9dca5b6debe801ba7effb47c6d5c9b1ab5ed86c0c1f4819b",
                 "f2d666066eea675c7c4d097341525798573722cea5187ea2ee6f68ebea47608d"),
                ("c904ca80c578e1f34d0bdf5dd94e652041d70bec99ed80cbdc4b943954f04f71",
                 "8c58ac7f23198306a24c5c15dd124ed24c1043302e95ee1e005d2b5850e95104")]
    optionalResult := true
    semantics := [("RV64.ADD", `SpinalLean.Riscv.sailAdd?), ("RV64.ADDW", `SpinalLean.Riscv.sailAddw?)]
    frontend := .yosys `RocketRtl "rocket-v1.binding.json"
      "667ae9876bc330cc5e99c09570274dc9ce7a080c8593929e3158fcc2796fc7ca" },
  { contractSha := "1991d07a5dd3e008d4f743d5487bec108b80c5e1a1289c667058d4c755584472"
    referenceSha := some "85cbd5eaa2bf42a043bd4685a5bda9ebd6d5aa95fa0119af12ed9e26f4a8a131"
    fixture := true, ns := `SpinalLean.Fixture, model := `SpinalLean.Fixture.aluOut
    semantics := [("FIXTURE.ADD", `SpinalLean.Fixture.specAdd),
                  ("FIXTURE.ADDW", `SpinalLean.Fixture.specAddw)]
    frontend := .builtin },
  { contractSha := "cf0586dc99f6805d099e4b12c8c175f600cc7e4653ad85e2540a3fae67199e5c"
    referenceSha := some "d3047a0daa6594e78e7633f152fd22d35985b64606d923b41050e5ea44480e8b"
    fixture := true, ns := `SpinalLean.YosysFixture, model := `SpinalLean.YosysFixture.aluOut
    semantics := [("FIXTURE.ADD", `SpinalLean.YosysFixture.specAdd),
                  ("FIXTURE.ADDW", `SpinalLean.YosysFixture.specAddw)]
    frontend := .yosys `MiniRtl "tests/fixtures/mini_alu.binding.json"
      "16f28af5bb104a0261bd84d3f6b19849cfdb8a06545c6a80ba74f9a84ab1d984" }]

def Profile.rtl (p : Profile) : Name := p.ns ++ `rtlOut

/-! ## Results -/

inductive Status where
  | proved | unknown | unsupported | timeout | invalidModel
  deriving BEq

def Status.text : Status → String
  | .proved => "PROVED" | .unknown => "UNKNOWN" | .unsupported => "UNSUPPORTED"
  | .timeout => "TIMEOUT" | .invalidModel => "INVALID_MODEL"

/-- Why a claim is open or a package is rejected. `code` is stable. `detail` is for people. -/
structure Reason where
  code : String
  detail : String
  status : Status := .unknown

structure Obligation where
  requirement : String
  evidence : String
  claim : Name := .anonymous
  type : Expr := default
  status : Status := .unknown
  reason? : Option Reason := none

structure Report where
  contract? : Option (Contract × String) := none
  fixture : Bool := false
  obligations : Array Obligation := #[]
  rejections : Array Reason := #[]
  identities : List (String × String) := []
  observed : Json := .null
  parameters : Json := .null
  /-- What the Yosys route read. Null if it did not finish. -/
  rtlView : Json := .null

def Report.accepted (r : Report) : Bool :=
  r.rejections.isEmpty && !r.obligations.isEmpty && r.obligations.all (·.status == .proved)

abbrev CheckM := ExceptT Reason IO

/-- The report lives in a reference, so it survives a failed step. -/
abbrev RunM := ReaderT (IO.Ref Report) CheckM

def update (f : Report → Report) : RunM Unit := do (← read).modify f

def reject (code detail : String) (status := Status.unknown) : CheckM α :=
  throw { code, detail, status }

/-! ## Required statements -/

/-- `∀ (a : BitVec n) (b : BitVec m), lhs a b = rhs a b` -/
def forallEq (c : Contract) (lhs rhs : Expr) : Expr :=
  let at2 (f : Expr) := mkApp2 f (.bvar 1) (.bvar 0)
  .forallE `a (Rtl.bv c.in1) (.forallE `b (Rtl.bv c.in2)
    (mkApp3 (mkConst ``Eq [1]) (Rtl.bv c.out) (at2 lhs) (at2 rhs)) .default) .default

/-- A failed Sail execution cannot match any hardware result. -/
def resultType (p : Profile) (c : Contract) : Expr :=
  if p.optionalResult then mkApp (mkConst ``Option [0]) (Rtl.bv c.out) else Rtl.bv c.out

def semanticEq (p : Profile) (c : Contract) (lhs rhs : Expr) : Expr :=
  let at2 (f : Expr) := mkApp2 f (.bvar 1) (.bvar 0)
  let v := if p.optionalResult then mkApp2 (mkConst ``Option.some [0]) (Rtl.bv c.out) (at2 lhs) else at2 lhs
  .forallE `a (Rtl.bv c.in1) (.forallE `b (Rtl.bv c.in2)
    (mkApp3 (mkConst ``Eq [1]) (resultType p c) v (at2 rhs)) .default) .default

/-- A hardware function with the control inputs of one requirement. -/
def atControls (c : Contract) (r : Requirement) (f : Name) : Expr :=
  mkApp2 (mkConst f) (Rtl.bvLit c.fn r.fn) (Rtl.bvLit c.dw r.dw)

def claimName (p : Profile) (r : Requirement) (evidence : String) : Name :=
  p.ns ++ `Cert ++ r.id.toName ++ evidence.toName

/-- Derive every obligation from the approved contract. The package is not an input. -/
def obligations (p : Profile) (c : Contract) (lowerRtl hasReference : Bool) : Array Obligation := Id.run do
  let mut out := #[]
  for r in c.requirements do
    let ref := mkConst r.reference
    let model := atControls c r p.model
    let add (evidence short : String) (type : Expr) (reason? : Option Reason := none) : Obligation :=
      { requirement := r.id, evidence, claim := claimName p r short, type, reason?
        status := (reason?.map (·.status)).getD .unknown }
    out := out.push <| match p.semantics.lookup r.id with
      | some s => add "sail-semantics" "sailSemantics" (semanticEq p c ref (mkConst s))
          (if hasReference then none else some
            { code := "REFERENCE_MISSING", detail := "this run has no protected reference" })
      | none => add "sail-semantics" "sailSemantics" default <| some
          { code := "SEMANTICS_UNBOUND", detail := "no reviewed generated Sail definition is pinned" }
    out := out.push <| add "model-result" "modelResult" (forallEq c model ref)
      (if hasReference then none else some
        { code := "REFERENCE_MISSING", detail := "this run has no protected reference" })
    out := out.push <| add "rtl-correspondence" "rtlCorrespondence"
      (forallEq c (atControls c r p.rtl) model)
      (if p.frontend matches .builtin || lowerRtl then none else some
        { code := "NO_RTL_FRONTEND", status := .unsupported
          detail := "this run did not lower the RTL; use --lower-rtl" })
  return out.push { requirement := "*", evidence := "independent-replay" }

/-! ## Untrusted declaration data -/

abbrev Decls := Std.HashMap Name ConstantInfo

/-- Remove what the kernel ignores and the exporter drops: metadata and the `nondep` hint. -/
partial def erase (e : Expr) : Expr :=
  e.replace fun
    | .mdata _ b => some (erase b)
    | .letE n t v b true => some (erase (.letE n t v b false))
    | _ => none

/-- Same meaning, so the trusted copy can replace it. -/
def sameConstant (a b : ConstantInfo) : Bool :=
  let eq (x y : Expr) := x == y || erase x == erase y
  let kind : ConstantInfo → Nat
    | .axiomInfo _ => 0 | .defnInfo _ => 1 | .thmInfo _ => 2 | .opaqueInfo _ => 3
    | .quotInfo _ => 4 | .inductInfo _ => 5 | .ctorInfo _ => 6 | .recInfo _ => 7
  kind a == kind b && a.levelParams == b.levelParams && eq a.type b.type &&
    match a, b with
    | .defnInfo x, .defnInfo y => eq x.value y.value
    | .opaqueInfo x, .opaqueInfo y => eq x.value y.value
    | .inductInfo x, .inductInfo y => x.ctors == y.ctors
    | _, _ => true

/-- Read an export from bytes that are already hashed. Nothing is executed. -/
def parseExport (what : String) (bytes : ByteArray) : CheckM Decls := do
  let some text := String.fromUTF8? bytes | reject "MALFORMED" s!"{what}: not UTF-8"
  let header := do
    let meta' ← (← Json.parse ((text.splitOn "\n").headD "")).getObjVal? "meta"
    let format ← (← (← meta'.getObjVal? "format").getObjVal? "version").getStr?
    let githash ← (← (← meta'.getObjVal? "lean").getObjVal? "githash").getStr?
    return (format, githash)
  match header with
  | .error e => reject "MALFORMED" s!"{what}: bad header: {e}"
  | .ok (format, githash) =>
    unless format == "3.1.0" do reject "MALFORMED" s!"{what}: export format {format}"
    unless githash == Lean.githash do
      reject "TOOLCHAIN_MISMATCH" s!"{what}: exported by Lean {githash}"
  let stream := IO.FS.Stream.ofBuffer (← IO.mkRef { data := bytes })
  let env ← ExceptT.mk do
    try return .ok (← LeanExport.parseStream stream)
    catch e => return .error { code := "MALFORMED", detail := s!"{what}: {e}" }
  -- `replay` indexes these names without a check.
  for (n, ci) in env.constMap do
    if let .inductInfo i := ci then
      let typesOk := i.all.contains n && i.all.all fun t =>
        env.constMap[t]? matches some (.inductInfo _)
      let ctorsOk := i.ctors.all fun k => env.constMap[k]? matches some (.ctorInfo _)
      unless typesOk && ctorsOk do reject "MALFORMED" s!"{what}: incomplete inductive {n}"
  return env.constMap

/-- Expr caps binder indices at 2^20 and then loses track of them. -/
def hasHugeBVar (e : Expr) : Bool :=
  (e.find? fun | .bvar i => i ≥ 65536 | _ => false).isSome

structure Screened where
  fresh : Decls := {}
  bad : NameMap Reason := {}

/--
Compare every declaration with the trusted environment. Drop exact copies. Refuse changed copies,
axioms, unsafe code and reserved names before the kernel sees anything.
-/
def screen (what : String) (env : Kernel.Environment) (reserved : Name → Bool) (ds : Decls) :
    Screened := Id.run do
  let mut out : Screened := {}
  for (n, ci) in ds do
    let exprs := ci.type :: (ci.value? (allowOpaque := true)).toList
    let refuse (code detail : String) (s : Screened) : Screened :=
      { s with bad := s.bad.insert n { code, detail := s!"{what}: {n} {detail}" } }
    if let some old := env.find? n then
      unless sameConstant old ci do
        out := refuse "REDEFINED" "differs from the trusted definition" out
    else if ci.isAxiom then out := refuse "UNAPPROVED_AXIOM" "is an axiom" out
    else if ci.isUnsafe || ci.isPartial then
      out := refuse "UNSAFE_DECLARATION" "is unsafe or partial" out
    else if reserved n then out := refuse "RESERVED_NAME" "uses a reserved name" out
    else if exprs.any fun e => hasHugeBVar e || e.hasLooseBVars then
      out := refuse "MALFORMED" "has an unbound variable" out
    else out := { out with fresh := out.fresh.insert n ci }
  return out

/-- Everything in `ds` that `roots` needs, or the first refused dependency. -/
partial def closure (s : Screened) (roots : List Name) (seen : Decls := {}) : Except Reason Decls :=
  match roots with
  | [] => .ok seen
  | n :: ns => do
    if let some r := s.bad.find? n then throw r
    if seen.contains n then return ← closure s ns seen
    let some ci := s.fresh[n]? | closure s ns seen
    let extra := match ci with
      | .inductInfo i => i.all
      | .ctorInfo k => [k.induct]
      | _ => []
    closure s (ci.getUsedConstantsAsSet.toList ++ extra ++ ns) (seen.insert n ci)

/-! ## Kernel -/

/-- Run `act` until the deadline. The process exits after the report, so a late task cannot act. -/
def withDeadline (deadline : Nat) (act : IO α) : CheckM α := do
  let task ← IO.asTask act .dedicated
  repeat
    if ← IO.hasFinished task then break
    if (← IO.monoMsNow) ≥ deadline then
      reject "TIMEOUT" "the kernel did not finish within the limit" .timeout
    IO.sleep 5
  match ← IO.wait task with
  | .ok a => return a
  | .error e => reject "KERNEL_REJECTED" (toString e)

/-- Find matching transitive dependencies in the checked environment. -/
partial def dependenciesMatching (env : Kernel.Environment) (roots : List Name)
    (matchesName : Name → ConstantInfo → Bool) : List Name :=
  go roots {} []
where
  go : List Name → NameSet → List Name → List Name
    | [], _, out => out
    | n :: ns, seen, out =>
      if seen.contains n then go ns seen out else
      let seen := seen.insert n
      match env.find? n with
      | none => go ns seen (n :: out)
      | some ci =>
        let out := if matchesName n ci then n :: out else out
        let extra := match ci with | .inductInfo i => i.all | _ => []
        go (ci.getUsedConstantsAsSet.toList ++ extra ++ ns) seen out

def axiomsOf (env : Kernel.Environment) (roots : List Name) : List Name :=
  dependenciesMatching env roots (fun _ ci => ci.isAxiom || ci.isUnsafe)

/-- Add one recipient-side export. Each one must stand on its own, without axioms. -/
def addProtected (what code : String) (status : Status) (env : Kernel.Environment)
    (forbidden : Name → Bool) (bytes : ByteArray) (deadline : Nat) : CheckM (Kernel.Environment × Decls) := do
  let ds ← try parseExport what bytes catch r => throw { r with status }
  let s := screen what env (fun _ => false) ds
  -- The exporter includes trusted library axioms. Only new axioms are refused here.
  for (_, r) in s.bad do throw { r with code, status }
  for (n, ci) in s.fresh do
    for u in ci.getUsedConstantsAsSet do
      if forbidden u && !ds.contains u then reject code s!"{what}: {n} depends on {u}" status
  let env ← try withDeadline deadline (env.replay s.fresh)
    catch r => throw { r with code := if r.status == .timeout then r.code else code
                              detail := s!"{what}: {r.detail}"
                              status := if r.status == .timeout then r.status else status }
  for a in axiomsOf env (s.fresh.toList.map (·.1)) do
    unless approvedAxioms.contains a do reject code s!"{what} uses axiom {a}" status
  return (env, s.fresh)

/-- Require that a trusted name is a plain function of the expected type. -/
def requireFunction (code : String) (status : Status) (env : Kernel.Environment) (n : Name)
    (type : Expr) : CheckM Unit := do
  match env.find? n with
  | some (.defnInfo d) =>
    unless d.levelParams.isEmpty && erase d.type == type do
      reject code s!"{n} has type {d.type}, expected {type}" status
  | _ => reject code s!"{n} is not defined" status

/-! ## Check -/

structure Input where
  contract : System.FilePath
  binding : System.FilePath
  rtl : System.FilePath
  model : System.FilePath
  /-- Without a reference only the RTL correspondence can close. -/
  reference : Option System.FilePath
  package : System.FilePath
  sysroot : System.FilePath
  fixture : Bool
  /-- Run the Yosys frontend. Without it the check starts no process. -/
  lowerRtl : Bool
  yosys : String
  timeoutMs : Nat

def liftParse (code : String) : Except String α → CheckM α
  | .ok a => pure a
  | .error e => reject code e

def parseJson (code : String) (bytes : ByteArray) : CheckM Json := do
  let some s := String.fromUTF8? bytes | reject code "not UTF-8"
  liftParse code (Json.parse s)

/-- Import the library of the checker's own toolchain. Extensions and initialisers stay off.
`withRtl` adds the cell semantics that this checker was built with. -/
def baseEnvironment (sysroot : System.FilePath) (withRtl : Bool) : IO Kernel.Environment := do
  let lib := sysroot / "lib" / "lean"
  let header ← IO.FS.withFile (lib / "Init.olean") .read (·.read 128)
  let hash := Lean.githash.toUTF8
  unless (List.range 80).any fun i => header.extract i (i + hash.size) == hash do
    throw <| IO.userError s!"{lib} does not belong to Lean {Lean.githash}"
  let mut modules : Array Import := #[{ module := `Init }, { module := `Std }]
  if withRtl then
    let (path, hash) := RtlView.semantics
    unless sha256 (← IO.FS.readBinFile path) == hash do
      throw <| IO.userError s!"{path} changed after this checker was built"
    modules := modules.push { module := `SpinalLeanRtl.Semantics }
  searchPathRef.set (if withRtl then [lib, RtlView.library] else [lib])
  return (← importModules modules {}).toKernelEnv

/-- The package may hold exactly two regular files. Anything else is refused unread. -/
def readPackage (dir : System.FilePath) : CheckM (ByteArray × ByteArray) := do
  let names := ["manifest.json", "proof.ndjson"]
  for e in ← dir.readDir do
    unless names.contains e.fileName do
      reject "UNEXPECTED_FILE" s!"the package contains {e.fileName}"
    unless (← e.path.symlinkMetadata).type matches .file do
      reject "UNEXPECTED_FILE" s!"{e.fileName} is not a regular file"
  for n in names do
    unless ← (dir / n).pathExists do reject "MISSING_FILE" s!"the package has no {n}"
  return (← IO.FS.readBinFile (dir / names[0]), ← IO.FS.readBinFile (dir / names[1]))

/-- Compose the three checked claims: the RTL result equals the pinned semantics. -/
def composition (p : Profile) (c : Contract) (r : Requirement) (sem : Name) : Declaration :=
  let ty := Rtl.bv c.out
  let at2 (f : Expr) := mkApp2 f (.bvar 1) (.bvar 0)
  let rtl := at2 (atControls c r p.rtl)
  let model := at2 (atControls c r p.model)
  let ref := at2 (mkConst r.reference)
  let spec := at2 (mkConst sem)
  let proof (s : String) := at2 (mkConst (claimName p r s))
  let trans (x y z h₁ h₂ : Expr) := mkApp6 (mkConst ``Eq.trans [1]) ty x y z h₁ h₂
  let same := trans rtl model ref (proof "rtlCorrespondence") (proof "modelResult")
  let value := if p.optionalResult then
    let opt := resultType p c
    let wrap := mkApp (mkConst ``Option.some [0]) ty
    let lifted := mkApp6 (mkConst ``congrArg [1,1]) ty opt rtl ref wrap same
    mkApp6 (mkConst ``Eq.trans [1]) opt (mkApp wrap rtl) (mkApp wrap ref) spec lifted (proof "sailSemantics")
  else trans rtl ref spec same (proof "sailSemantics")
  .thmDecl {
    name := p.ns ++ `Checker ++ r.id.toName, levelParams := []
    type := semanticEq p c (atControls c r p.rtl) (mkConst sem)
    value := .lam `a (Rtl.bv c.in1) (.lam `b (Rtl.bv c.in2) value .default) .default }

/-- Decide one obligation from the package. `full?` is the replay of the whole package. -/
def decideClaim (env : Kernel.Environment) (full? : Option Kernel.Environment) (ds : Decls)
    (s : Screened) (o : Obligation) (deadline : Nat) : CheckM Unit := do
  let some ci := ds[o.claim]? | reject "MISSING_CLAIM" s!"the package has no {o.claim}"
  unless ci.isTheorem do reject "NOT_A_THEOREM" s!"{o.claim} is not a theorem"
  unless ci.levelParams.isEmpty && erase ci.type == o.type do
    reject "CLAIM_MISMATCH" s!"{o.claim} states {ci.type}, required {o.type}"
  let needed ← match closure s [o.claim] with
    | .ok ds => pure ds
    | .error r => throw r
  let env ← match full? with
    | some e => pure e
    | none => withDeadline deadline (env.replay needed)
  -- Read the result back from the kernel environment, not from the package.
  let some (.thmInfo t) := env.find? o.claim | reject "KERNEL_REJECTED" s!"{o.claim} was not added"
  unless erase t.type == o.type do reject "CLAIM_MISMATCH" s!"{o.claim} changed in replay"
  for a in axiomsOf env [o.claim] do
    unless approvedAxioms.contains a do reject "UNAPPROVED_AXIOM" s!"{o.claim} uses axiom {a}"

/-! ## RTL view -/

/--
Check an RTL view against the Yosys netlist and define `rtlOut`. The view comes from the frontend
that this checker ran. This function still does not rely on the frontend's own checks:

* The kernel replays every term. The cell semantics must equal the checker's copy.
* The audit inspects the netlist that the kernel holds.
* The kernel compares `correspondence` with the statement for the approved port map.
-/
def addView (p : Profile) (c : Contract) (module : Name) (m : RtlView.PortMap) (env : Kernel.Environment)
    (forbidden : Name → Bool) (view netlist : ByteArray) (deadline : Nat) :
    CheckM (Kernel.Environment × Nat) := do
  let bad {α} (detail : String) : CheckM α := reject "RTL_INVALID" detail .invalidModel
  let (env, _) ← addProtected "RTL view" "RTL_INVALID" .invalidModel env forbidden view deadline
  let nl ← match (RtlView.netlist (mkConst (module ++ `netlist))).run env with
    | .ok nl => pure nl
    | .error e => bad s!"cannot read the netlist term: {e}"
  let addThm (what : String) (d : Declaration) : CheckM Unit := do
    if let .error _ ← withDeadline deadline (do return env.addDecl {} d) then
      bad s!"the kernel refused {what}"
  addThm "the netlist that the audit reads" (RtlView.netlistDecl module (p.ns ++ `Checker.netlist) nl)
  let some text := String.fromUTF8? netlist | bad "the Yosys netlist is not UTF-8"
  if let .error e := Json.parse text >>= SpinalLean.Rtl.Audit.check nl then bad s!"audit: {e}"
  match RtlView.statementDecl module (p.ns ++ `Checker.correspondence) m nl with
  | .error e => bad e
  | .ok d => addThm "the statement of the correspondence theorem" d
  requireFunction "RTL_INVALID" .invalidModel env (module ++ `out) (Rtl.hardwareType c)
  let rtlOut : Declaration := .defnDecl {
    name := p.rtl, levelParams := [], type := Rtl.hardwareType c
    value := mkConst (module ++ `out), hints := .abbrev, safety := .safe }
  match env.addDecl {} rtlOut with
  | .ok env => return (env, nl.cells.length)
  | .error _ => bad "the kernel refused rtlOut"

/-- Run the frontend on the exact bytes that were hashed, export its result and check it. -/
def lowerYosys (inp : Input) (p : Profile) (c : Contract) (b : Binding) (env : Kernel.Environment)
    (forbidden : Name → Bool) (module : Name) (portMap portMapSha : String) (rtl : ByteArray) (deadline : Nat) :
    RunM Kernel.Environment := do
  let mapBytes ← IO.FS.readBinFile (RtlView.project / portMap)
  unless sha256 mapBytes == portMapSha do
    reject "RTL_INVALID" s!"{portMap} is not the approved port map" .invalidModel
  let m ← liftParse "RTL_INVALID" (RtlView.parsePortMap (← parseJson "RTL_INVALID" mapBytes))
  unless m.matches c b do
    reject "BINDING_MISMATCH" "the binding does not use the approved top module and port map"
  let contract ← IO.FS.readBinFile inp.contract
  unless sha256 contract == b.contractSha do reject "CONTRACT_INVALID" "the contract changed during the check"
  let yosys ← if inp.yosys.contains '/' then pure (← IO.FS.realPath inp.yosys).toString else pure inp.yosys
  let dir ← IO.FS.realPath (← IO.FS.createTempDir)
  try
    IO.FS.writeBinFile (dir / "rtl.v") rtl
    IO.FS.writeBinFile (dir / "map.json") mapBytes
    IO.FS.writeBinFile (dir / "contract.json") contract
    let src := dir / "spinallean_rtl"
    IO.FS.createDir src
    for (file, digest) in RtlView.frontendPins do
      let bytes ← IO.FS.readBinFile (RtlView.project / "spinallean_rtl" / file)
      unless sha256 bytes == digest do
        reject "FRONTEND_UNAPPROVED" s!"unapproved frontend file: {file}" .invalidModel
      IO.FS.writeBinFile (src / file) bytes
    IO.FS.writeBinFile (dir / "rocket-v1.binding.json") mapBytes
    let out := dir / "view"
    let project ← IO.FS.realPath RtlView.project
    let late {α} : CheckM α := reject "TIMEOUT" "the RTL frontend did not finish within the limit" .timeout
    let some (code, stdout, stderr) ← RtlView.runTool deadline "python3"
        #["-I", "-c", RtlView.pythonEntry, dir.toString, project.toString, "check", "--rtl", (dir / "rtl.v").toString,
          "--binding", (dir / "map.json").toString, "--contract", (dir / "contract.json").toString,
          "--module", module.toString, "--out", out.toString, "--yosys", yosys]
        RtlView.cleanEnv project | late
    unless code == 0 do
      let text := (String.fromUTF8? stdout).getD ""
      let failure := do
        let j ← Json.parse text
        let field (k : String) := (j.getObjVal? k).bind (·.getStr?)
        return (← field "status", s!"{← field "code"}: {← field "message"}")
      match failure with
      | .ok ("UNSUPPORTED", detail) => reject "RTL_UNSUPPORTED" detail .unsupported
      | .ok ("INVALID_MODEL", detail) => reject "RTL_INVALID" detail .invalidModel
      | .ok ("TIMEOUT", detail) => reject "TIMEOUT" detail .timeout
      | .ok (_, detail) => reject "RTL_FRONTEND_FAILED" detail
      | .error _ => reject "RTL_FRONTEND_FAILED" s!"exit status {code}: {stderr}"
    -- `leanexport` finds its library with the `lean` command on the path.
    let bin := inp.sysroot / "bin"
    let path := bin.toString ++ ":" ++ ((← IO.getEnv "PATH").getD "")
    let name (n : Name) := (module ++ n).toString
    let some (code, view, stderr) ← RtlView.runTool deadline (bin / "leanexport").toString
        #[module.toString, "--", name `correspondence, name `out, name `netlist]
        (RtlView.cleanEnv ++ #[("PATH", some path), ("LEAN_PATH", some s!"{RtlView.library}:{out}")])
        dir | late
    unless code == 0 do reject "RTL_FRONTEND_FAILED" s!"leanexport: {stderr}"
    let netlist ← IO.FS.readBinFile (out / "netlist.json")
    let netlistSha := sha256 netlist
    unless p.targets.isEmpty || p.targets.lookup b.rtlSha == some netlistSha do
      reject "TARGET_MISMATCH" "unapproved RTL and netlist combination" .invalidModel
    let (env, cells) ← addView p c module m env forbidden view netlist deadline
    let manifest := (String.fromUTF8? (← IO.FS.readBinFile (out / "manifest.json"))).getD ""
    let tool := ((Json.parse manifest).bind (·.getObjVal? "yosys")).toOption.getD .null
    update ({ · with rtlView := Json.mkObj [("top", b.top), ("cells", cells),
      ("frontendSha256", Json.mkObj (RtlView.frontendPins.map fun (n, h) => (n, .str h))),
      ("netlistSha256", netlistSha), ("portMapSha256", portMapSha),
      ("semanticsSha256", RtlView.semantics.2), ("yosys", tool)] })
    return env
  finally
    IO.FS.removeDirAll dir

structure Trusted where
  env : Kernel.Environment
  proof : ByteArray
  rtlReason? : Option Reason

/-- Check all recipient-side inputs and the package identities before reading any proof. -/
def prepare (inp : Input) (p : Profile) (c : Contract) (contractSha : String) (deadline : Nat) :
    RunM Trusted := do
  let binding ← IO.FS.readBinFile inp.binding
  let b ← liftParse "BINDING_INVALID" <| parseBinding (← parseJson "BINDING_INVALID" binding)
  let observed := Json.mkObj [("top", b.top), ("ports", Json.mkObj (b.ports.map fun (k,v) => (k, .str v)))]
  update ({ · with parameters := b.parameters, observed := observed })
  unless b.contractSha == contractSha && b.source == c.source do
    reject "BINDING_MISMATCH" "the binding names another contract or hardware source"
  unless b.leanVersion == Lean.versionString && b.leanGithash == Lean.githash do
    reject "TOOLCHAIN_MISMATCH" s!"the binding requires Lean {b.leanVersion} {b.leanGithash}"
  let rtl ← IO.FS.readBinFile inp.rtl
  let model ← IO.FS.readBinFile inp.model
  let reference? ← inp.reference.mapM fun path => IO.FS.readBinFile path
  unless reference?.isSome == b.referenceSha.isSome do
    reject "BINDING_MISMATCH" "the binding and the command do not agree on the presence of a reference"
  let ids := [("rtl", sha256 rtl, b.rtlSha), ("model", sha256 model, b.modelSha)] ++
    match reference?, b.referenceSha with
    | some r, some want => [("reference", sha256 r, want)]
    | _, _ => []
  update ({ · with identities := ("binding", sha256 binding) :: ids.map fun (n, h, _) => (n, h) })
  for (n, h, want) in ids do
    unless h == want do reject "TARGET_MISMATCH" s!"{n} is {h}, the binding requires {want}"
  match p.referenceSha, b.referenceSha with
  | _, none => pure ()
  | some h, some actual => unless actual == h do
      reject "REFERENCE_UNAPPROVED" "reference differs from the reviewed profile"
  | none, some _ => unless p.semantics.isEmpty do
      reject "REFERENCE_UNAPPROVED" "profile has no approved reference digest"
  if let some approved := p.modelSha then
    unless b.modelSha == approved do
      reject "MODEL_UNAPPROVED" "model export differs from the approved profile" .invalidModel
  let (manifest, proof) ← readPackage inp.package
  update fun r => { r with identities := r.identities ++ [("proof", sha256 proof)] }
  let m ← liftParse "MANIFEST_INVALID" <| parseManifest (← parseJson "MANIFEST_INVALID" manifest)
  let claimed := [("contract", m.contractSha, contractSha), ("rtl", m.rtlSha, b.rtlSha),
    ("model", m.modelSha, b.modelSha),
    ("reference", m.referenceSha.getD "none", b.referenceSha.getD "none")]
  for (n, h, want) in claimed do
    unless h == want do reject "STALE_EVIDENCE" s!"the package was built for {n} {h}, not {want}"
  let lowers := inp.lowerRtl && p.frontend matches .yosys ..
  let env ← baseEnvironment inp.sysroot lowers
  let fnType := Expr.forallE `a (Rtl.bv c.in1) (.forallE `b (Rtl.bv c.in2) (Rtl.bv c.out) .default) .default
  let (env, refDecls) ← match reference? with
    | none => pure (env, {})
    | some reference => do
      let (env, ds) ← addProtected "reference" "REFERENCE_INVALID" .unknown env (fun _ => false) reference deadline
      for r in c.requirements do
        requireFunction "REFERENCE_INVALID" .unknown env r.reference fnType
        if let some s := p.semantics.lookup r.id then
          requireFunction "REFERENCE_INVALID" .unknown env s
            (.forallE `a (Rtl.bv c.in1) (.forallE `b (Rtl.bv c.in2) (resultType p c) .default) .default)
      pure (env, ds)
  let definesView (env : Kernel.Environment) := match p.frontend with
    | .yosys module .. => (env.find? (module ++ `out)).isSome
    | .builtin => false
  if (env.find? p.model).isSome || definesView env then
    reject "REFERENCE_INVALID" "the reference defines the hardware model or the RTL view"
  let (env, modelDecls) ← addProtected "model" "MODEL_INVALID" .invalidModel env refDecls.contains model deadline
  requireFunction "MODEL_INVALID" .invalidModel env p.model (Rtl.hardwareType c)
  if definesView env then reject "MODEL_INVALID" "the model defines the RTL view" .invalidModel
  let forbidden := c.requirements.map (·.reference) ++ p.semantics.map (·.2)
  for n in dependenciesMatching env [p.model] (fun n _ => forbidden.contains n) do
    reject "MODEL_INVALID" s!"model depends on protected reference {n}" .invalidModel
  -- Lower the recipient's RTL. The package's view of it is never used.
  match p.frontend with
  | .builtin =>
    let lowered := do
      let some text := String.fromUTF8? rtl | throw "not UTF-8"
      Rtl.lowerRtl c p.rtl b.top b.ports text
    match lowered with
    | .error e =>
      return { env, proof, rtlReason? := some { code := "RTL_UNSUPPORTED", detail := e, status := .unsupported } }
    | .ok d =>
      match env.addDecl {} d with
      | .ok env => return { env, proof, rtlReason? := none }
      | .error _ => reject "RTL_INVALID" "the kernel refused the lowered RTL" .invalidModel
  | .yosys module portMap sha =>
    unless lowers do return { env, proof, rtlReason? := none }
    let forbidden (n : Name) := refDecls.contains n || modelDecls.contains n
    try
      let env' ← lowerYosys inp p c b env forbidden module portMap sha rtl deadline
      return { env := env', proof, rtlReason? := none }
    catch r => return { env, proof, rtlReason? := some r }

def checkPackage (p : Profile) (c : Contract) (t : Trusted) (deadline : Nat) :
    RunM Unit := do
  let ds ← parseExport "proof" t.proof
  let reserved (n : Name) := n == p.rtl || (p.ns ++ `Checker).isPrefixOf n
    || p.semantics.any (·.2 == n)
  let s := screen "proof" t.env reserved ds
  for (_, r) in s.bad do update fun rep => { rep with rejections := rep.rejections.push r }
  -- Replay everything, including unused declarations.
  let full? ← if s.bad.isEmpty then
      try pure (some (← withDeadline deadline (t.env.replay s.fresh)))
      catch r =>
        update fun rep => { rep with rejections := rep.rejections.push r }
        pure none
    else pure none
  let mut done := #[]
  for o in (← (← read).get).obligations do
    if o.reason?.isSome || o.evidence == "independent-replay" then done := done.push o; continue
    if let (some r, "rtl-correspondence") := (t.rtlReason?, o.evidence) then
      done := done.push { o with status := r.status, reason? := some r }; continue
    match ← (decideClaim t.env full? ds s o deadline).run with
    | .ok () => done := done.push { o with status := .proved }
    | .error r => done := done.push { o with status := r.status, reason? := some r }
  update ({ · with obligations := done })
  -- The last obligation closes only when every claim composes in one environment.
  let closed := done.all fun o => o.evidence == "independent-replay" || o.status == .proved
  let some env := full? | return
  unless closed && (← (← read).get).rejections.isEmpty do return
  for r in c.requirements do
    let some sem := p.semantics.lookup r.id | return
    if let .error _ := env.addDecl {} (composition p c r sem) then
      reject "COMPOSITION_FAILED" s!"the claims for {r.id} do not compose"
  update fun rep => { rep with obligations := rep.obligations.map fun o =>
    if o.evidence == "independent-replay" then { o with status := .proved } else o }

def check (inp : Input) : IO Report := do
  let deadline := (← IO.monoMsNow) + inp.timeoutMs
  let fail (rep : Report) (r : Reason) : Report :=
    { rep with
      rejections := rep.rejections.push r
      obligations := rep.obligations.map fun o =>
        if o.reason?.isSome then o else { o with status := r.status, reason? := some r } }
  let front : CheckM (Profile × Contract × String) := do
    let bytes ← IO.FS.readBinFile inp.contract
    let sha := sha256 bytes
    let some p := profiles.find? fun p => p.contractSha == sha && p.fixture == inp.fixture
      | reject "CONTRACT_UNAPPROVED" s!"contract {sha} is not approved in this mode"
    let c ← liftParse "CONTRACT_INVALID" (parseContract (← parseJson "CONTRACT_INVALID" bytes))
    return (p, c, sha)
  match ← front.run with
  | .error r => return fail { fixture := inp.fixture } r
  | .ok (p, c, sha) =>
    let rep : Report := { contract? := some (c, sha), fixture := p.fixture
                          obligations := obligations p c inp.lowerRtl inp.reference.isSome }
    let ref ← IO.mkRef rep
    let run : RunM Unit := do checkPackage p c (← prepare inp p c sha deadline) deadline
    match ← (run.run ref).run with
    | .ok () => ref.get
    | .error r => return fail (← ref.get) r

/-! ## Report -/

def Report.toJson (r : Report) : Json :=
  let reason (x : Reason) : List (String × Json) :=
    [("code", x.code), ("detail", (x.detail.take 1000).toString)]
  Json.mkObj <| [
    ("schema", "spinallean.report.v1"),
    ("accepted", r.accepted),
    ("fixture", r.fixture),
    ("notice", if r.fixture then "Fixture result. It is not evidence for M3 or for any hardware."
      else "Combinational ALU results only. No decode, retirement or processor claim."),
    ("contract", match r.contract? with
      | some (c, sha) => Json.mkObj [("id", c.id), ("scope", c.scope), ("sha256", sha)]
      | none => .null),
    ("identities", Json.mkObj (r.identities.map fun (n, h) => (n, .str h))),
    ("observed", r.observed),
    ("parametersRecordedNotVerified", r.parameters),
    ("rtlView", r.rtlView),
    ("lean", Json.mkObj [("version", Lean.versionString), ("githash", Lean.githash)]),
    ("approvedAxioms", .arr (approvedAxioms.toArray.map fun n => .str n.toString)),
    ("obligations", .arr <| r.obligations.map fun o => Json.mkObj <|
      [("requirement", Json.str o.requirement), ("evidence", o.evidence), ("status", o.status.text)]
        ++ (if o.claim.isAnonymous then [] else [("claim", Json.str o.claim.toString)])
        ++ (o.reason?.map reason).getD []),
    ("rejections", .arr (r.rejections.map fun x => Json.mkObj (reason x)))]

end SpinalLeanChecker
