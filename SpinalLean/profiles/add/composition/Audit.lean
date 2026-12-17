import P5j

namespace SpinalLean.P5j.Tests

open Lean Lean.Meta LeanRV64D LeanRV64D.Functions Parameterize

set_option maxHeartbeats 20000000

-- This is a valid ADD theorem. It gives the decoder the opposite setting.
def opposite (flag : Unit → Bool) (u : Unit) := !(flag u)
run_cmd Elab.Command.liftTermElabM do
  proveOpen `SpinalLean.P5j.Tests.different (mkApp (mkConst ``opposite))

-- Swap P1 and PALL only in the selected computations. All hints return
-- success, so Lean can still check the old proof at this changed type.
run_cmd Elab.Command.liftTermElabM do
  let swapped := (← getConstInfo ``selected).value!.replace fun e =>
    if e.isConstOf ``ntl_type.NTL_P1 then some (mkConst ``ntl_type.NTL_PALL)
    else if e.isConstOf ``ntl_type.NTL_PALL then some (mkConst ``ntl_type.NTL_P1)
    else none
  let ty := (← getConstInfo ``open_word).type.replace fun e =>
    if e.isConstOf ``selected then some swapped else none
  emit (.thmDecl {name := `SpinalLean.P5j.Tests.swapped, levelParams := [],
                  type := ty, value := mkConst ``open_word})

-- Restate the composition here. A change to Composes must fail the comparison.
def Goal (decode : BitVec 32 → SailM instruction)
    (dispatch : instruction → SailM ExecutionResult)
    (clause : BitVec 5 → BitVec 5 → BitVec 5 → SailM ExecutionResult) : Prop :=
  ∀ {s : Riscv.State} {cfg : BitVec 64},
    s.regs.get? Register.cur_privilege = some Privilege.Machine →
    s.regs.get? Register.mseccfg = some cfg →
    ∀ w : BitVec 32, w &&& 0xfe00707f = 0x33 →
      let d := w.extractLsb 11 7
      let i := w.extractLsb 19 15
      let j := w.extractLsb 24 20
      Riscv.run (decode w) s = .ok (P5b.addResult d i j) s ∧
      dispatch (P5b.addResult d i j) = clause d i j ∧
      Riscv.run (decode w >>= fun inst => P5a.preparePC >>= fun _ => dispatch inst) s =
        Riscv.run (P5a.preparePC >>= fun _ => clause d i j) s

-- Drop NTL_ALL with one extra premise. The weaker theorem is still valid.
def WithoutAll (decode : BitVec 32 → SailM instruction)
    (dispatch : instruction → SailM ExecutionResult)
    (clause : BitVec 5 → BitVec 5 → BitVec 5 → SailM ExecutionResult) : Prop :=
  ∀ {s : Riscv.State} {cfg : BitVec 64},
    s.regs.get? Register.cur_privilege = some Privilege.Machine →
    s.regs.get? Register.mseccfg = some cfg →
    ∀ w : BitVec 32, w &&& 0xfe00707f = 0x33 → w ≠ 0x00500033 →
      let d := w.extractLsb 11 7
      let i := w.extractLsb 19 15
      let j := w.extractLsb 24 20
      Riscv.run (decode w) s = .ok (P5b.addResult d i j) s ∧
      dispatch (P5b.addResult d i j) = clause d i j ∧
      Riscv.run (decode w >>= fun inst => P5a.preparePC >>= fun _ => dispatch inst) s =
        Riscv.run (P5a.preparePC >>= fun _ => clause d i j) s

theorem weaken {decode dispatch clause} (h : Composes decode dispatch clause) :
    WithoutAll decode dispatch clause := fun hm hc w hw _ => h hm hc w hw

run_cmd Elab.Command.liftTermElabM do
  let full := (← getConstInfo ``open_word).type
  let ty := full.replace fun e => if e.isConstOf ``Composes then some (mkConst ``WithoutAll) else none
  let value ← forallBoundedTelescope full (some 73) fun xs body =>
    mkLambdaFVars xs (mkAppN (mkConst ``weaken) (body.getAppArgs.push (mkAppN (mkConst ``open_word) xs)))
  emit (.thmDecl {name := `SpinalLean.P5j.Tests.dropped, levelParams := [], type := ty, value})

-- Check the exact pre-reduction calls, including each hint argument.
noncomputable def expected (d i j : BitVec 5) : SailM ExecutionResult :=
  if d = 0 ∧ i = 0 ∧ j = 2 then pure (execute_NTL .NTL_P1)
  else if d = 0 ∧ i = 0 ∧ j = 3 then pure (execute_NTL .NTL_PALL)
  else if d = 0 ∧ i = 0 ∧ j = 4 then pure (execute_NTL .NTL_S1)
  else if d = 0 ∧ i = 0 ∧ j = 5 then pure (execute_NTL .NTL_ALL)
  else execute_RTYPE (.Regidx j) (.Regidx i) (.Regidx d) .ADD

-- Instantiate the five words in the review table. This applies to both theorems.
example {D : BitVec 32 → SailM instruction} {E : instruction → SailM ExecutionResult}
    (h : Composes D E selected) {s : Riscv.State} {cfg : BitVec 64}
    (hm : s.regs.get? Register.cur_privilege = some Privilege.Machine)
    (hc : s.regs.get? Register.mseccfg = some cfg) :
    (Riscv.run (D 0x00200033) s = .ok (.NTL .NTL_P1) s ∧
      E (.NTL .NTL_P1) = pure (execute_NTL .NTL_P1)) ∧
    (Riscv.run (D 0x00300033) s = .ok (.NTL .NTL_PALL) s ∧
      E (.NTL .NTL_PALL) = pure (execute_NTL .NTL_PALL)) ∧
    (Riscv.run (D 0x00400033) s = .ok (.NTL .NTL_S1) s ∧
      E (.NTL .NTL_S1) = pure (execute_NTL .NTL_S1)) ∧
    (Riscv.run (D 0x00500033) s = .ok (.NTL .NTL_ALL) s ∧
      E (.NTL .NTL_ALL) = pure (execute_NTL .NTL_ALL)) ∧
    (Riscv.run (D 0x002081b3) s = .ok (.RTYPE (.Regidx 2, .Regidx 1, .Regidx 3, .ADD)) s ∧
      E (.RTYPE (.Regidx 2, .Regidx 1, .Regidx 3, .ADD)) =
        execute_RTYPE (.Regidx 2) (.Regidx 1) (.Regidx 3) .ADD) :=
  have at' (w : BitVec 32) (hw : w &&& 0xfe00707f = 0x33) :=
    And.intro (h hm hc w hw).1 (h hm hc w hw).2.1
  ⟨at' 0x00200033 rfl, at' 0x00300033 rfl, at' 0x00400033 rfl, at' 0x00500033 rfl,
   at' 0x002081b3 rfl⟩

def checkGoal (name : Name) (params : Array Name) : MetaM String := do
  let some (.thmInfo th) := (← getEnv).find? name | throwError "missing theorem {name}"
  forallBoundedTelescope th.type (some params.size) fun xs body => do
    let .const composes _ := body.getAppFn | throwError "unexpected goal for {name}"
    let #[decode, dispatch, clause] := body.getAppArgs | throwError "wrong arity"
    let some (.defnInfo statement) := (← getEnv).find? composes | throwError "unexpected goal for {name}"
    let mut args := #[]
    for x in xs do args := args.push (← x.fvarId!.getUserName)
    unless args == params && dispatch == mkAppN (mkConst (openName ``execute)) xs do
      throwError "unexpected dispatch binding for {name}"
    -- Generated bounds proofs have different names, so ask the kernel. The
    -- clause is still a bound variable here. This cannot merge the hints.
    let .ok same := Kernel.isDefEq (← getEnv) {} statement.value (← getConstInfo ``Goal).value!
      | throwError "comparison failed for {name}"
    if !same then return "dropped NTL hint"
    let flag := xs[params.idxOf ``sys_enable_experimental_extensions]!
    if decode != mkApp (mkConst (openName ``ext_decode)) flag then
      return "different experimental input"
    let definition := (← getConstInfo ``selected).value!
    let actual := if clause.isConstOf ``selected then definition else clause
    if actual != (← getConstInfo ``expected).value! then return "swapped NTL hints"
    return ""

run_cmd Elab.Command.liftTermElabM do
  let axioms ← collectAxioms ``execute
  let params := (axioms.filter (!SpinalLean.Audit.foundations.contains ·)).qsort
    fun a b => a.toString < b.toString
  unless params.size == 73 && params.contains ``sys_enable_experimental_extensions do
    throwError "unexpected execute inputs"
  for (name, fault) in [(``open_word, ""), (``different, "different experimental input"),
                         (``swapped, "swapped NTL hints"), (``dropped, "dropped NTL hint")] do
    let reason ← checkGoal name params
    unless reason == fault do throwError "unexpected result for {name}: {reason}"
    if !reason.isEmpty then logInfo m!"REJECTED: {reason}"
  let some (.thmInfo original) := (← getEnv).find? ``original_word | throwError "missing original"
  unless original.type == mkApp3 (mkConst ``Composes) (mkConst ``ext_decode)
      (mkConst ``execute) (mkConst ``selected) do throwError "wrong original statement"
  let deps ← collectAxioms ``original_word
  unless deps.size == axioms.size && deps.all axioms.contains do
    throwError "original dependencies differ from execute"

#print axioms SpinalLean.P5j.open_word
#print axioms SpinalLean.P5j.original_word
#audit SpinalLean.P5j.open_word
#audit_extern SpinalLean.P5j.original_word

end SpinalLean.P5j.Tests
