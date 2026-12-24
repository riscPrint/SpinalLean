import Lean
import SpinalLeanRiscv.P5a
import SpinalLeanRiscv.Audit

/-!
P5u. Pass external operations as ordinary, universally quantified inputs.
Start from the already elaborated P5a declarations on this toolchain.
Keep unaffected constants unchanged. Specialize the new functions back to
the original externals and require the kernel to accept both equalities.
Prove one equality for each rebuilt definition, children first, and compose
the root equalities from them. The statements of the two root equalities are
unchanged. The specializations still depend on the original axioms.
-/
namespace SpinalLean.Parameterize
open Lean Meta LeanRV64D.Functions

def openName (n : Name) : Name := `SpinalLean.Add.Open ++ n

def emit (d : Declaration) : MetaM Unit := withOptions (Elab.async.set · false) (addDecl d)

def rootNames := #[``execute, ``ext_decode]

def argument (env : Environment) (n : Name) : MetaM Expr := do
  let some (.axiomInfo v) := env.find? n | throwError "not an external function {n}"
  let some i := env.getModuleIdxFor? n | throwError "no module {n}"
  unless env.header.moduleNames[i.toNat]! == `LeanRV64D.RiscvExtras do
    throwError "unexpected module for {n}"
  if v.levelParams.isEmpty then return mkConst n
  unless n == `plat_term_write && v.levelParams.length == 1 do
    throwError "external universe: {n}"
  return mkConst n [Level.succ .zero]

/-- Each parameter admits a value even in the absence of all the original externals.
The witnesses below prove non-emptiness. They never become part of the model. -/
def proveInhabited (n : Name) (ty : Expr) : MetaM Unit := do
  let name := `SpinalLean.Add.Inhabited ++ n
  let goal ← mkAppM ``Nonempty #[ty]
  let term ← mkFreshExprMVar goal
  let script ← `(tactic| (constructor; intros; first | exact default | exact pure default))
  let (rest, _) ← Elab.runTactic term.mvarId! script
  unless rest.isEmpty do throwError "unproved nonemptiness: {n}"
  emit (.thmDecl {name, type := goal, value := ← instantiateMVars term, levelParams := []})
  unless (← collectAxioms name).all SpinalLean.Audit.foundations.contains do
    throwError "external dependency in witness: {n}"

/-- Recompute the argument vector from the original root. Equal types cannot identify operations. -/
def checkBinding (root : Name) (term : Expr) : MetaM Bool := do
  let externals := ((← collectAxioms root).filter (!SpinalLean.Audit.foundations.contains ·)).qsort
      fun a b => a.toString < b.toString
  let expected ← externals.mapM (argument (← getEnv))
  return term == mkAppN (mkConst (openName root)) expected

/-- Copy one affected body with a minimal ordered list of parameters.
Use free variables under binders, then abstract them in both the signature and body. -/
private def copyDefinition (env : Environment) (n : Name) (ds inputs : Array Name)
    (affected : NameSet) (original : Std.HashMap Name Expr)
    (args : Std.HashMap Name (Array Name)) : MetaM (Array Name) := do
  let some (.defnInfo v) := env.find? n | throwError "unexpected affected kind: {n}"
  unless v.levelParams.isEmpty && v.safety == .safe do throwError "unhandled definition: {n}"
  if v.type.getUsedConstants.any (affected.contains ·) then throwError "affected type of {n}"
  if (v.value.find? fun e =>
      match e with
      | .const ext _ => original[ext]?.any (· != e)
      | _ => false).isSome then throwError "unexpected external universe in {n}"
  let ps := inputs.filter fun p => ds.any fun d => args[d]!.contains p
  let decls ← ps.mapM fun p => do return (p, ← inferType original[p]!)
  let (ty, value) ← withLocalDeclsDND decls fun xs => do
    let mut instanceArgs : Std.HashMap Name Expr := {}
    for n' in ps, x in xs do instanceArgs := instanceArgs.insert n' x
    let mut replacements : Std.HashMap Name Expr := {}
    for d in ds do
      let r := if original.contains d then instanceArgs[d]!
               else mkAppN (mkConst (openName d)) (args[d]!.map (instanceArgs[·]!))
      replacements := replacements.insert d r
    let body := v.value.replace fun t =>
      match t with
      | .const name _ => replacements[name]?
      | _ => none
    return (← mkForallFVars xs v.type, ← mkLambdaFVars xs body)
  emit (.defnDecl {name := openName n, type := ty, value, levelParams := [], hints := v.hints, safety := .safe})
  return ps

/-- `open n e₁ … eₘ = n` with the original externals. The body of `n` is abstracted over its
affected children `d₁ … dₖ` as `B`. Then `open n e…` and `n` unfold to `B (open d₁ …) …` and
`B d₁ …`, and `congrArg`/`congr` with the children's equalities prove the step. -/
def proveStep (env : Environment) (n : Name) (ds : Array Name) (externs : NameSet)
    (original : Std.HashMap Name Expr) (args : Std.HashMap Name (Array Name)) : MetaM Unit := do
  let some (.defnInfo v) := env.find? n | throwError "unexpected affected kind: {n}"
  let children := ds.filter (!externs.contains ·)
  let spec (d : Name) := mkAppN (mkConst (openName d)) (args[d]!.map (original[·]!))
  let name := `SpinalLean.Add.Specialize ++ n
  let type ← mkEq (spec n) (mkConst n)
  let value ← if children.isEmpty then mkEqRefl (mkConst n) else do
    let decls ← children.mapM fun d => do
      let some ci := env.find? d | throwError "missing {d}"
      return (`c, ci.type)
    let B ← withLocalDeclsDND decls fun cs => do
      let mut sub : Std.HashMap Name Expr := {}
      for d in children, c in cs do sub := sub.insert d c
      mkLambdaFVars cs (v.value.replace fun t => match t with
        | .const name _ => sub[name]?
        | _ => none)
    let mut p ← mkCongrArg B (mkConst (`SpinalLean.Add.Specialize ++ children[0]!))
    for d in children[1:] do
      p ← mkCongr p (mkConst (`SpinalLean.Add.Specialize ++ d))
    pure p
  emit (.thmDecl {name, type, value, levelParams := []})

def build : MetaM Unit := do
  let env ← getEnv
  let mut names : NameSet := {}
  let mut externs : NameSet := {}
  for root in rootNames do
    for n in SpinalLean.Audit.closure env root do names := names.insert n
    for n in ← collectAxioms root do
      unless SpinalLean.Audit.foundations.contains n do externs := externs.insert n
  let inputs := externs.toArray.qsort fun a b => a.toString < b.toString
  let mut original : Std.HashMap Name Expr := {}
  for n in inputs do original := original.insert n (← argument env n)
  unless inputs.size == 73 do throwError "external set changed"
  for n in inputs do proveInhabited n (← inferType original[n]!)
  logInfo m!"inhabited domains for {inputs.size} external operations"
  let mut graph : Std.HashMap Name (Array Name) := {}
  -- Reverse reachability. Only declarations whose transitive dependencies
  -- contain an external operation must change.
  let mut affected := externs
  for n in names do
    let some ci := env.find? n | throwError "missing constant {n}"
    graph := graph.insert n ci.getUsedConstantsAsSet.toArray
  let mut change := true
  while change do
    change := false
    for (n, ds) in graph do
      if !affected.contains n && ds.any (affected.contains ·) then
        affected := affected.insert n
        change := true
  let mut args : Std.HashMap Name (Array Name) := {}
  for n in inputs do args := args.insert n #[n]
  let mut todo := affected.toArray.filter (!externs.contains ·)
  unless todo.size == 434 do throwError "affected definitions changed"
  -- Process parents after their children. Never use hash iteration to order
  -- parameters. Reuse the same free variable at every use of one operation.
  let count := todo.size
  let mut order : Array (Name × Array Name) := #[]
  while !todo.isEmpty do
    let mut next := #[]
    for n in todo do
      let ds := graph[n]!.filter (affected.contains ·)
      if ds.any (!args.contains ·) then
        next := next.push n
        continue
      let ps ← copyDefinition env n ds inputs affected original args
      args := args.insert n ps
      order := order.push (n, ds)
    if next.size == todo.size then throwError "dependency cycle"
    todo := next
  logInfo m!"rebuilt {count} definitions"
  -- One equality per affected definition, children first. Each proof abstracts the original
  -- body over its affected children and rewrites them with the children's equalities.
  for (n, ds) in order do
    proveStep env n ds externs original args
  logInfo m!"proved {order.size} specialization steps"
  for root in rootNames do
    let ps := args[root]!
    let gen := mkAppN (mkConst (openName root)) (ps.map (original[·]!))
    unless ← checkBinding root gen do throwError "wrong parameter binding for {root}"
    let old := mkConst root
    let axs ← collectAxioms (openName root)
    unless axs.all SpinalLean.Audit.foundations.contains do throwError "external leak for {root}"
    logInfo m!"{root}: {ps.size} parameters"
    let specialize := `SpinalLean.Add.Specialize ++ root
    let some (.thmInfo t) := (← getEnv).find? specialize | throwError "missing {specialize}"
    unless t.type == (← mkEq gen old) && t.levelParams.isEmpty do throwError "wrong statement: {specialize}"
    let deps ← collectAxioms specialize
    let used := deps.filter (!SpinalLean.Audit.foundations.contains ·)
    unless used.size == ps.size && used.all ps.contains do
      throwError "specialization dependencies changed: {root}"
    logInfo m!"checked original: {root}, retains {used.size} external dependencies"

end SpinalLean.Parameterize
set_option maxHeartbeats 20000000 in
run_cmd Lean.Elab.Command.liftTermElabM SpinalLean.Parameterize.build
