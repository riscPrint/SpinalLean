import Transport
import ConfigNative

/-!
# P5tConfig: `architecture` and `read_senvcfg` on Lean 4.29.0 and Lean 4.36.0

The P5a dumps give the Lean 4.29.0 (base) and Lean 4.36.0 (target) terms of both definitions.
This file runs in the target environment, after `ConfigNative.lean`. It does these steps:

1. Check that the target dump agrees with the target environment. Rebuild the base terms with the
   unpatched dump reader of `compat/lean/Transport.lean`. A model name in a base term refers to the
   target constant of that name.
2. Prove that each rebuilt base term equals the target constant. Plain `rfl` is not sufficient. Lean
   4.36.0 moves the continuation of a `match` or an `if` into each branch. A case split on the
   privilege, or on the result of `inVirtualPrivilege`, removes this difference.
3. Prove the read statements of `ConfigNative.lean` for the rebuilt base terms directly.
4. Audit the dependencies. Follow the base dump from each root. Compare each model dependency with the
   target dump, and check each changed model dependency again by `rfl`. Count the changed toolchain
   dependencies. These stay open. Report the axioms of every theorem.

The result is local: the base terms use the target library and the target definitions of the other
model constants. A full transport also needs the toolchain declarations, which this file does not compare.
-/

open Lean Elab
open LeanRV64D LeanRV64D.Functions Sail.ArchSem SpinalLean.Riscv

set_option maxRecDepth 100000
set_option Elab.async false
set_option autoImplicit false

namespace SpinalLean.Add.Config

/-- The two P5tConfig roots, with the short name of their rebuilt base definition. -/
def roots : List (String × String) :=
  [("architecture", "LeanRV64D.Functions.architecture"), ("read_senvcfg", "LeanRV64D.Functions.read_senvcfg")]

private def required (key : String) : IO String := do
  let some s ← IO.getEnv key | throw <| IO.userError s!"missing {key}"
  return s

/-- All blocks of a dump directory, with a flag for the model file. -/
private def loadDump (dir : String) : IO (Std.HashMap String (Block × Bool × String)) := do
  let mut out := {}
  for (file, model) in [("model.txt", true), ("core.txt", false)] do
    for text in ((← IO.FS.readFile s!"{dir}/{file}").splitOn "\n\n").filter (!·.isEmpty) do
      let b ← IO.ofExcept (parseBlock text)
      if out.contains b.name then throw <| IO.userError s!"{dir} names {b.name} twice"
      out := out.insert b.name (b, model, text.trimAscii.toString)
  return out

/-- The target constants by their printed name, without ambiguous names, as in `Transport.run`. -/
private def targetNames (env : Environment) : Std.HashMap String Name := Id.run do
  let mut names : Std.HashMap String Name := {}
  let mut ambiguous : Std.HashSet String := {}
  for (n, _) in env.constants.map₁.toList do
    if names.contains n.toString then ambiguous := ambiguous.insert n.toString
    names := names.insert n.toString n
  for n in ambiguous do names := names.erase n
  return names

/-- Add a declaration in a separate task with the P5t kernel budget. -/
private def kernelTry (d : Declaration) : Meta.MetaM (Except Kernel.Exception Environment) := do
  let env ← getEnv
  return (Task.spawn fun _ => env.addDeclCore 3500000 100000 d none).get

/-- Names reached from `root` in a dump. Proof terms are not in the dump, so theorems are leaves. -/
private def dumpClosure (dump : Std.HashMap String (Block × Bool × String)) (root : String) : Array String :=
  (reach #[root] (fun n => (dump[n]?).elim #[] (·.1.uses))
    (fun n => (dump[n]?).any (·.1.kind != "theorem"))).toArray.qsort (· < ·)

run_cmd Command.liftTermElabM do
  let baseDir ← required "P5T_BASE"
  let targetDir ← required "P5T_TARGET"
  let base ← loadDump baseDir
  let target ← loadDump targetDir
  let env ← getEnv
  let names := targetNames env
  for (short, full) in roots do
    let some (b, true, _) := base[full]? | throwError "the base dump has no model definition {full}"
    let some (t, true, _) := target[full]? | throwError "the target dump has no model definition {full}"
    let some c := names[full]? >>= env.find? | throwError "the target has no constant {full}"
    let (_, header, terms) := describe c
    let terms ← terms.mapM fun e => dropMetadata e
    let same := match build names [] t with | .ok es => es == terms | .error _ => false
    unless t.header == header && same do
      throwError "the target dump of {full} differs from the target environment"
    IO.println s!"TARGET {full}: the target dump matches the target environment"
    unless b.header == header do throwError "the base header of {full} differs: {b.header}"
    let [type, value] ← ofExcept (build names [] b) | throwError "{full} is not a definition"
    unless type == terms[0]! do throwError "the base type of {full} differs"
    if value == terms[1]! then throwError "the base value of {full} is the target value"
    IO.println s!"CHANGED {full}: same header and type, different value"
    let baseName := Name.mkStr `SpinalLean.Add.Config.Base short
    addDecl (.defnDecl { name := baseName, levelParams := [], type, value, hints := .abbrev, safety := .safe })
    -- P5t sent the bare reflexivity proof to the kernel. Repeat it in a separate trial.
    let eqType ← Meta.mkEq (mkConst baseName) (mkConst names[full]!)
    let refl ← Meta.mkEqRefl (mkConst baseName)
    let trial := Declaration.thmDecl
      { name := Name.mkStr `SpinalLean.Add.Config.Rfl short, levelParams := [], type := eqType, value := refl }
    match ← kernelTry trial with
    | .ok _ => IO.println s!"RFL {full}: the bare reflexivity proof is accepted"
    | .error (.declTypeMismatch ..) => IO.println s!"RFL {full}: the bare reflexivity proof fails with a declaration type mismatch, as in P5t"
    | .error .deterministicTimeout => IO.println s!"RFL {full}: the bare reflexivity proof exceeds the P5t kernel budget"
    | .error _ => throwError "unexpected kernel error for the reflexivity trial of {full}"

/-! ## Identity of the actual terms -/

/-- The Lean 4.29.0 term of `architecture` equals the Lean 4.36.0 term for every privilege. -/
theorem architecture_transport : Base.architecture = architecture := by
  funext p
  cases p <;> rfl

/-- The Lean 4.29.0 term of `read_senvcfg` equals the Lean 4.36.0 term. The base term binds after the
`if`. The target term has the continuation in both branches. -/
theorem read_senvcfg_transport : Base.read_senvcfg = read_senvcfg := by
  funext u
  cases u
  delta Base.read_senvcfg read_senvcfg
  simp only [bind_assoc]
  congr 1; funext s1; congr 1; funext m; congr 1; funext s2; congr 1; funext v
  cases v <;> rfl

/-! ## The base terms satisfy the statements of `ConfigNative.lean` -/

theorem base_architecture_reads (p : Privilege) : Base.architecture p = architectureReads p := by
  cases p <;> rfl

theorem base_read_senvcfg_reads : Base.read_senvcfg () = readSenvcfgReads := by
  delta Base.read_senvcfg inVirtualPrivilege
  simp only [bind_assoc, pure_bind]
  congr 1; funext s1; congr 1; funext m; congr 1; funext s2; congr 1; funext p
  cases privLevel_is_virtual p <;> rfl

theorem base_architecture_run (p : Privilege) (s : State) :
    Riscv.run (Base.architecture p) s = Riscv.run (architecture p) s := by
  rw [architecture_transport]

theorem base_read_senvcfg_run (s : State) : Riscv.run (Base.read_senvcfg ()) s = Riscv.run (read_senvcfg ()) s := by
  rw [read_senvcfg_transport]

#print axioms architecture_transport
#print axioms read_senvcfg_transport
#print axioms faultUnconditionalHenvcfg_rejected
#print axioms faultUnconditionalHstatus_rejected
#print axioms faultReadOrder_rejected
#print axioms faultNoHenvcfg_rejected
#print axioms faultVirtualUserRegister_rejected

/-! ## Report -/

run_cmd Command.liftTermElabM do
  let env ← getEnv
  let allowed := [``propext, ``Classical.choice, ``Quot.sound]
  audit [
    (``architecture_transport, "LOCAL architecture: the Lean 4.29.0 term equals the Lean 4.36.0 term for every privilege"),
    (``read_senvcfg_transport, "LOCAL read_senvcfg: the Lean 4.29.0 term equals the Lean 4.36.0 term"),
    (``base_architecture_reads, "READS base architecture: the reads of ConfigNative.lean"),
    (``base_read_senvcfg_reads, "READS base read_senvcfg: the reads of ConfigNative.lean"),
    (``base_architecture_run, "ERRORS base architecture: the interpreter results of the target constant"),
    (``base_read_senvcfg_run, "ERRORS base read_senvcfg: the interpreter results of the target constant")]
  -- The model closure from the base dump, compared with the target dump.
  let base ← loadDump (← required "P5T_BASE")
  let target ← loadDump (← required "P5T_TARGET")
  let names := targetNames env
  let mut checked : Std.HashMap String String := {}
  for (_, root) in roots do
    let closure := dumpClosure base root
    let model := closure.filter fun n => (base[n]?).any (·.2.1)
    let core := closure.filter fun n => (base[n]?).any (!·.2.1)
    let missing := closure.filter (!base.contains ·)
    unless missing.isEmpty do throwError "the base dump lacks {missing}"
    let differs (n : String) : Bool := match base[n]?, target[n]? with
      | some (_, _, a), some (_, _, b) => a != b
      | _, _ => true
    let changedModel := model.filter fun n => n != root && differs n
    let changedCore := core.filter differs
    IO.println s!"CLOSURE {root}: {model.size} model and {core.size} toolchain declarations in the base dump"
    IO.println s!"  MODEL {root}: {model.size - 1 - changedModel.size} identical dumps, changed {changedModel.toList}"
    for n in changedModel do
      if let some verdict := checked[n]? then
        IO.println verdict
        continue
      -- Repeat the P5t check of a changed model dependency in the target kernel.
      let some (b, _, _) := base[n]? | throwError "no block {n}"
      let some c := names[n]? >>= (← getEnv).find? | throwError "the target has no constant {n}"
      unless b.kind == "def" && b.header.endsWith " safety=safe" do throwError "{n} is not a safe definition"
      let ps := c.levelParams
      unless ps.length == b.levels do throwError "{n} has other universe parameters"
      let [type, value] ← ofExcept (build names ps b) | throwError "{n} is not a definition"
      let baseName := Name.mkStr `SpinalLean.Add.Config.Dependency n
      addDecl (.defnDecl { name := baseName, levelParams := ps, type, value, hints := .abbrev, safety := .safe })
      let ls := ps.map Level.param
      let .sort u ← Meta.whnf (← Meta.inferType type) | throwError "no universe for {n}"
      let proof := Declaration.thmDecl
        { name := Name.mkStr `SpinalLean.Add.Config.DependencyEqual n, levelParams := ps,
          type := mkApp3 (mkConst ``Eq [u]) type (mkConst baseName ls) (mkConst c.name ls),
          value := mkApp2 (mkConst ``Eq.refl [u]) type (mkConst baseName ls) }
      let verdict ← match ← kernelTry proof with
        | .ok env' =>
          setEnv env'
          let axioms := (← collectAxioms (Name.mkStr `SpinalLean.Add.Config.DependencyEqual n)).filter (!allowed.contains ·)
          unless axioms.isEmpty do throwError "{n} uses the axioms {axioms}"
          pure s!"  LOCAL {n}: the base term equals the target constant by rfl"
        | .error _ => pure s!"  OPEN {n}: no rfl proof"
      checked := checked.insert n verdict
      IO.println verdict
    let targetOnly := (dumpClosure target root).filter fun n => (target[n]?).any (·.2.1) && !base.contains n
    IO.println s!"  TARGET ONLY {root}: {targetOnly.toList}"
    IO.println s!"  TOOLCHAIN {root}: {changedCore.size} of {core.size} differ or are absent in the target dump"
    let targetCore := (dumpClosure target root).filter fun n => (target[n]?).any (!·.2.1)
    let targetChanged := targetCore.filter fun n => match base[n]?, target[n]? with
      | some (_, _, a), some (_, _, b) => a != b
      | _, _ => true
    IO.println s!"  TOOLCHAIN target side {root}: {targetChanged.size} of {targetCore.size} differ or are absent in the base dump"
    IO.println s!"  OPEN full transport of {root}: the changed toolchain declarations are not compared"
  IO.println "P5TCONFIG FINISHED"
