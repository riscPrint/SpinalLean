import Transport
import EnableNative

/-!
# P5tEnable: the mutual block `check_stateen_bit._mutual` on Lean 4.29.0 and Lean 4.36.0

The P5a dumps give the Lean 4.29.0 (base) and Lean 4.36.0 (target) terms of the mutual block. The block
has 11 members: `check_stateen_bit`, `currentlyEnabled`, `get_hstateen`, `get_mstateen`, `get_sstateen`,
`get_xLPE`, `is_hstateen_accessible`, `is_sstateen_accessible`, `is_zfinx_enabled_by_stateen`,
`legalize_mstateen0` and `read_mstateen0`. Each member is a wrapper that applies `_mutual` to one summand
of a `PSum`. Both versions define `_mutual` with `WellFounded.Nat.fix` and the same measure.

This file runs in the target environment, after `EnableNative.lean`. It does these steps:

1. Check that the target dump agrees with the target environment. Rebuild the base term of `_mutual` and
   the base terms of the 11 wrappers with the unpatched dump reader of `compat/lean/Transport.lean`. A
   base wrapper refers to the rebuilt base `_mutual`. Other model names refer to the target constants.
2. Repeat the P5t trial: the bare reflexivity proof of `_mutual` goes to the kernel with the P5t budget.
3. Prove that the base `_mutual` equals the target `_mutual`. The fixpoint operator and the measure are
   the same. The step functions agree after a case split on the summand. Only `get_sstateen` needs more:
   Lean 4.36.0 moves the continuation after its `if` into both branches.
4. Prove that each base wrapper equals its target constant, and give the statements of
   `EnableNative.lean` for the base `check_stateen_bit` through these equalities.
5. Audit the dependencies. Follow the base dump from `_mutual`. Compare each model dependency with the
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

namespace SpinalLean.Add.Enable

/-- The root of P5tEnable. -/
def root : String := "LeanRV64D.Functions.check_stateen_bit._mutual"

/-- The 11 members of the mutual block. Each one is a wrapper around `_mutual`. -/
def members : List String :=
  ["check_stateen_bit", "currentlyEnabled", "get_hstateen", "get_mstateen", "get_sstateen", "get_xLPE",
   "is_hstateen_accessible", "is_sstateen_accessible", "is_zfinx_enabled_by_stateen", "legalize_mstateen0",
   "read_mstateen0"]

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

/-- Check the target dump of `full` against the target environment and rebuild its base term. -/
private def rebuild (base target : Std.HashMap String (Block × Bool × String)) (names : Std.HashMap String Name)
    (full : String) : MetaM (Expr × Expr × Expr) := do
  let some (b, true, _) := base[full]? | throwError "the base dump has no model definition {full}"
  let some (t, true, _) := target[full]? | throwError "the target dump has no model definition {full}"
  let some c := names[full]? >>= (← getEnv).find? | throwError "the target has no constant {full}"
  let (_, header, terms) := describe c
  let terms ← terms.mapM fun e => dropMetadata e
  let same := match build names [] t with | .ok es => es == terms | .error _ => false
  unless t.header == header && same do
    throwError "the target dump of {full} differs from the target environment"
  unless b.header == header do throwError "the base header of {full} differs: {b.header}"
  let [type, value] ← ofExcept (build names [] b) | throwError "{full} is not a definition"
  unless type == terms[0]! do throwError "the base type of {full} differs"
  return (type, value, terms[1]!)

run_cmd Command.liftTermElabM do
  let base ← loadDump (← required "P5T_BASE")
  let target ← loadDump (← required "P5T_TARGET")
  let names := targetNames (← getEnv)
  let (type, value, targetValue) ← rebuild base target names root
  IO.println s!"TARGET {root}: the target dump matches the target environment"
  if value == targetValue then throwError "the base value of {root} is the target value"
  IO.println s!"CHANGED {root}: same header and type, different value"
  let baseBlock := `SpinalLean.Add.Enable.Base.block
  addDecl (.defnDecl { name := baseBlock, levelParams := [], type, value, hints := .abbrev, safety := .safe })
  -- P5t sent the bare reflexivity proof to the kernel. Repeat it in a separate trial.
  let eqType ← Meta.mkEq (mkConst baseBlock) (mkConst names[root]!)
  let refl ← Meta.mkEqRefl (mkConst baseBlock)
  let trial := Declaration.thmDecl
    { name := `SpinalLean.Add.Enable.Rfl.block, levelParams := [], type := eqType, value := refl }
  match ← kernelTry trial with
  | .ok _ => IO.println s!"RFL {root}: the bare reflexivity proof is accepted"
  | .error (.declTypeMismatch ..) =>
    IO.println s!"RFL {root}: the bare reflexivity proof fails with a declaration type mismatch, as in P5t"
  | .error .deterministicTimeout => IO.println s!"RFL {root}: the bare reflexivity proof exceeds the P5t kernel budget"
  | .error _ => throwError "unexpected kernel error for the reflexivity trial of {root}"
  -- The wrappers. Their dumps are the same on both sides. The base wrapper refers to the base `_mutual`.
  let baseNames := names.insert root baseBlock
  let mut dumped := #[]
  let mut absent := #[]
  for short in members do
    let full := s!"LeanRV64D.Functions.{short}"
    let some c := names[full]? >>= (← getEnv).find? | throwError "the target has no constant {full}"
    let (type, value) ← match base[full]?, target[full]? with
      | some (b, true, baseText), some (_, true, targetText) =>
        -- In both dumps: the dumps must be the same, and the base wrapper is rebuilt from the base dump.
        unless baseText == targetText do throwError "the dumps of the wrapper {full} differ"
        let (type, _, _) ← rebuild base target names full
        let [_, value] ← ofExcept (build baseNames [] b) | throwError "{full} is not a definition"
        dumped := dumped.push short
        pure (type, value)
      | none, none =>
        -- In neither dump: no root reaches the wrapper. Use the target wrapper around the base block.
        let .defnInfo d := c | throwError "{full} is not a definition"
        absent := absent.push short
        pure (d.type, d.value.replace fun e =>
          if e.isConstOf ``check_stateen_bit._mutual then some (mkConst baseBlock) else none)
      | _, _ => throwError "only one dump has {full}"
    unless value.getUsedConstants.contains baseBlock && !value.getUsedConstants.contains ``check_stateen_bit._mutual &&
        c.value!.getUsedConstants.contains ``check_stateen_bit._mutual do
      throwError "{full} is not a wrapper around the mutual block"
    let baseName := Name.mkStr `SpinalLean.Add.Enable.Base short
    addDecl (.defnDecl { name := baseName, levelParams := [], type, value, hints := .abbrev, safety := .safe })
  IO.println s!"WRAPPERS in both dumps, identical, rebuilt around the base block: {dumped.toList}"
  IO.println s!"WRAPPERS in neither dump, the target wrapper around the base block: {absent.toList}"

/-! ## Identity of the actual terms -/

/-- The Lean 4.29.0 term of the mutual block equals the Lean 4.36.0 term. Both are `WellFounded.Nat.fix`
with the same measure. The step functions are equal for each of the 11 summands. For `currentlyEnabled`
a further case split on the extension closes the goal by `rfl`. For `get_sstateen`, the base term binds
`pure (0xFFFFFFFF#32 +++ ·)` after the `if`, and the target term has it in both branches. -/
theorem mutual_transport : Base.block = check_stateen_bit._mutual := by
  delta Base.block check_stateen_bit._mutual
  congr 1
  funext x rec
  rcases x with ⟨p, b, r⟩ | n | u | e | p | u | n | u | n | u | ⟨m, v⟩
  case inr.inr.inr.inl => cases e <;> rfl
  case inr.inr.inr.inr.inr.inr.inl =>
    dsimp only
    rw [bind_assoc]
    congr 1
    funext a
    cases a <;> rfl
  all_goals rfl

theorem check_stateen_bit_transport : Base.check_stateen_bit = check_stateen_bit := by
  delta Base.check_stateen_bit check_stateen_bit; rw [mutual_transport]
theorem currentlyEnabled_transport : Base.currentlyEnabled = currentlyEnabled := by
  delta Base.currentlyEnabled currentlyEnabled; rw [mutual_transport]
theorem get_hstateen_transport : Base.get_hstateen = get_hstateen := by
  delta Base.get_hstateen get_hstateen; rw [mutual_transport]
theorem get_mstateen_transport : Base.get_mstateen = get_mstateen := by
  delta Base.get_mstateen get_mstateen; rw [mutual_transport]
theorem get_sstateen_transport : Base.get_sstateen = get_sstateen := by
  delta Base.get_sstateen get_sstateen; rw [mutual_transport]
theorem get_xLPE_transport : Base.get_xLPE = get_xLPE := by
  delta Base.get_xLPE get_xLPE; rw [mutual_transport]
theorem is_hstateen_accessible_transport : Base.is_hstateen_accessible = is_hstateen_accessible := by
  delta Base.is_hstateen_accessible is_hstateen_accessible; rw [mutual_transport]
theorem is_sstateen_accessible_transport : Base.is_sstateen_accessible = is_sstateen_accessible := by
  delta Base.is_sstateen_accessible is_sstateen_accessible; rw [mutual_transport]
theorem is_zfinx_enabled_by_stateen_transport : Base.is_zfinx_enabled_by_stateen = is_zfinx_enabled_by_stateen := by
  delta Base.is_zfinx_enabled_by_stateen is_zfinx_enabled_by_stateen; rw [mutual_transport]
theorem legalize_mstateen0_transport : Base.legalize_mstateen0 = legalize_mstateen0 := by
  delta Base.legalize_mstateen0 legalize_mstateen0; rw [mutual_transport]
theorem read_mstateen0_transport : Base.read_mstateen0 = read_mstateen0 := by
  delta Base.read_mstateen0 read_mstateen0; rw [mutual_transport]

/-! ## The base `check_stateen_bit` satisfies the statements of `EnableNative.lean` -/

theorem base_check_stateen_bit_reads (p : Privilege) (b : stateen_bit) (r : Nat) :
    Base.check_stateen_bit p b r = stateenMask p r >>= fun mask => pure (stateenBit mask b) := by
  rw [check_stateen_bit_transport]; exact check_stateen_bit_reads p b r

theorem base_check_stateen_bit_run (p : Privilege) (b : stateen_bit) (r : Nat) (s : State) :
    Riscv.run (Base.check_stateen_bit p b r) s = ofOption ((maskValue s p r).map fun m => stateenBit m b) s := by
  rw [check_stateen_bit_transport]; exact check_stateen_bit_run p b r s

theorem base_faultGuestUserNoHMask_rejected : faultGuestUserNoHMask ≠ Base.check_stateen_bit := by
  rw [check_stateen_bit_transport]; exact faultGuestUserNoHMask_rejected

#print axioms mutual_transport
#print axioms check_stateen_bit_transport
#print axioms base_faultGuestUserNoHMask_rejected

/-! ## Report -/

run_cmd Command.liftTermElabM do
  let env ← getEnv
  audit [
    (``mutual_transport, "LOCAL check_stateen_bit._mutual: the Lean 4.29.0 term equals the Lean 4.36.0 term"),
    (``check_stateen_bit_transport, "LOCAL check_stateen_bit: the base wrapper equals the target constant"),
    (``currentlyEnabled_transport, "LOCAL currentlyEnabled: the base wrapper equals the target constant"),
    (``get_hstateen_transport, "LOCAL get_hstateen: the base wrapper equals the target constant"),
    (``get_mstateen_transport, "LOCAL get_mstateen: the base wrapper equals the target constant"),
    (``get_sstateen_transport, "LOCAL get_sstateen: the base wrapper equals the target constant"),
    (``get_xLPE_transport, "LOCAL get_xLPE: the base wrapper equals the target constant"),
    (``is_hstateen_accessible_transport, "LOCAL is_hstateen_accessible: the base wrapper equals the target constant"),
    (``is_sstateen_accessible_transport, "LOCAL is_sstateen_accessible: the base wrapper equals the target constant"),
    (``is_zfinx_enabled_by_stateen_transport, "LOCAL is_zfinx_enabled_by_stateen: the base wrapper equals the target constant"),
    (``legalize_mstateen0_transport, "LOCAL legalize_mstateen0: the base wrapper equals the target constant"),
    (``read_mstateen0_transport, "LOCAL read_mstateen0: the base wrapper equals the target constant"),
    (``base_check_stateen_bit_reads, "READS base check_stateen_bit: the masks of EnableNative.lean"),
    (``base_check_stateen_bit_run, "ERRORS base check_stateen_bit: the interpreter results of EnableNative.lean"),
    (``base_faultGuestUserNoHMask_rejected, "REJECTED base: omit the hstateen mask for VirtualUser")]
  -- The model closure from the base dump, compared with the target dump.
  let base ← loadDump (← required "P5T_BASE")
  let target ← loadDump (← required "P5T_TARGET")
  let names := targetNames env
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
    -- Repeat the P5t check of a changed model dependency in the target kernel.
    let some (b, _, _) := base[n]? | throwError "no block {n}"
    let some c := names[n]? >>= (← getEnv).find? | throwError "the target has no constant {n}"
    unless b.kind == "def" && b.header.endsWith " safety=safe" do throwError "{n} is not a safe definition"
    let ps := c.levelParams
    unless ps.length == b.levels do throwError "{n} has other universe parameters"
    let [type, value] ← ofExcept (build names ps b) | throwError "{n} is not a definition"
    let baseName := Name.mkStr `SpinalLean.Add.Enable.Dependency n
    addDecl (.defnDecl { name := baseName, levelParams := ps, type, value, hints := .abbrev, safety := .safe })
    let ls := ps.map Level.param
    let .sort u ← Meta.whnf (← Meta.inferType type) | throwError "no universe for {n}"
    let proof := Declaration.thmDecl
      { name := Name.mkStr `SpinalLean.Add.Enable.DependencyEqual n, levelParams := ps,
        type := mkApp3 (mkConst ``Eq [u]) type (mkConst baseName ls) (mkConst c.name ls),
        value := mkApp2 (mkConst ``Eq.refl [u]) type (mkConst baseName ls) }
    match ← kernelTry proof with
    | .ok env' =>
      setEnv env'
      let axioms := (← collectAxioms (Name.mkStr `SpinalLean.Add.Enable.DependencyEqual n)).filter
        (!foundations.contains ·)
      unless axioms.isEmpty do throwError "{n} uses the axioms {axioms}"
      IO.println s!"  LOCAL {n}: the base term equals the target constant by rfl"
    | .error _ => IO.println s!"  OPEN {n}: no rfl proof"
  let targetOnly := (dumpClosure target root).filter fun n => (target[n]?).any (·.2.1) && !base.contains n
  IO.println s!"  TARGET ONLY {root}: {targetOnly.toList}"
  IO.println s!"  TOOLCHAIN {root}: {changedCore.size} of {core.size} differ or are absent in the target dump"
  let targetCore := (dumpClosure target root).filter fun n => (target[n]?).any (!·.2.1)
  let targetChanged := targetCore.filter fun n => match base[n]?, target[n]? with
    | some (_, _, a), some (_, _, b) => a != b
    | _, _ => true
  IO.println s!"  TOOLCHAIN target side {root}: {targetChanged.size} of {targetCore.size} differ or are absent in the base dump"
  IO.println s!"  OPEN full transport of {root}: the changed toolchain declarations are not compared"
  IO.println "P5TENABLE FINISHED"

end SpinalLean.Add.Enable
