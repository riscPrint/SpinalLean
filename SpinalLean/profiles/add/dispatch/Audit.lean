import SpinalLeanRiscv.P5c
import SpinalLeanRiscv.Audit

set_option maxHeartbeats 2000000

open LeanRV64D LeanRV64D.Functions SpinalLean SpinalLean.P5c

-- A decoder proof can rewrite to these constructors under any continuation.
example (j i d : BitVec 5) (s : Riscv.State) :
    Riscv.run (execute (.RTYPE (.Regidx j, .Regidx i, .Regidx d, .ADD))) s =
    Riscv.run (execute_RTYPE (.Regidx j) (.Regidx i) (.Regidx d) .ADD) s := by
  rw [dispatch_add]

example (hint : ntl_type) (s : Riscv.State) :
    Riscv.run (execute (.NTL hint)) s = .ok (.Retire_Success ()) s := by
  rw [ntl_effects, Riscv.run_pure]

-- Check the literal theorem types before unfolding. All NTL clauses reduce
-- to the same value, so definitional equality alone loses the hint identity.
def addGoal : Prop := ∀ rs2 rs1 rd : regidx,
  execute (.RTYPE (rs2, rs1, rd, .ADD)) = execute_RTYPE rs2 rs1 rd .ADD

def hintGoal (h : ntl_type) : Prop := execute (.NTL h) = pure (execute_NTL h)

open Lean

def checkAdd (n : Name) : Elab.Command.CommandElabM Unit := do
  unless (← getConstInfo n).type == (← getConstInfo ``addGoal).value! do
    throwError "REJECTED {n}: expected unconditional RTYPE ADD dispatch"

def checkHint (n hint : Name) : Elab.Command.CommandElabM Unit := do
  let expected := (← getConstInfo ``hintGoal).value!.bindingBody!.instantiate1 (mkConst hint)
  unless (← getConstInfo n).type == expected do
    throwError "REJECTED {n}: expected NTL dispatch for {hint}"

run_cmd do
  checkAdd ``dispatch_add
  checkHint ``dispatch_ntl_p1 ``ntl_type.NTL_P1
  checkHint ``dispatch_ntl_pall ``ntl_type.NTL_PALL
  checkHint ``dispatch_ntl_s1 ``ntl_type.NTL_S1
  checkHint ``dispatch_ntl_all ``ntl_type.NTL_ALL

-- Both decoys prove true statements. Neither supplies the required theorem.
theorem wrongClause (rs2 rs1 rd : regidx) :
    execute (.RTYPE (rs2, rs1, rd, .SUB)) = execute_RTYPE rs2 rs1 rd .SUB := rfl

-- The same operands give distinct observable x3 values under the pinned interpreter.
open SpinalLean.Riscv in
example :
    retiredX3 (run (execute (.RTYPE (xreg 2, xreg 1, xreg 3, .ADD))) (operandState 7 9)) ≠
    retiredX3 (run (execute (.RTYPE (xreg 2, xreg 1, xreg 3, .SUB))) (operandState 7 9)) := by
  have sub : execute_RTYPE (xreg 2) (xreg 1) (xreg 3) .SUB = (do
      let a ← rX_bits (xreg 1)
      let b ← rX_bits (xreg 2)
      wX_bits (xreg 3) (a - b)
      pure RETIRE_SUCCESS) := by simp [execute_RTYPE]
  rw [dispatch_add, run_add, retiredX3_setX3, wrongClause, sub]
  rw [run_bind_ok (read_x1 7 9), run_bind_ok (read_x2 7 9), write_x3, retiredX3_setX3]
  decide

theorem extraPremise (rs2 rs1 rd : regidx)
    (_normal : ∀ s : Riscv.State, ∃ t,
      Riscv.run (execute (.RTYPE (rs2, rs1, rd, .ADD))) s = .ok (.Retire_Success ()) t) :
    execute (.RTYPE (rs2, rs1, rd, .ADD)) = execute_RTYPE rs2 rs1 rd .ADD :=
  dispatch_add rs2 rs1 rd

/-- error: REJECTED wrongClause: expected unconditional RTYPE ADD dispatch -/
#guard_msgs in
run_cmd checkAdd ``wrongClause

/-- error: REJECTED extraPremise: expected unconditional RTYPE ADD dispatch -/
#guard_msgs in
run_cmd checkAdd ``extraPremise

/-- error: REJECTED SpinalLean.P5c.dispatch_ntl_pall: expected NTL dispatch for LeanRV64D.ntl_type.NTL_P1 -/
#guard_msgs in
run_cmd checkHint ``dispatch_ntl_pall ``ntl_type.NTL_P1

#print axioms dispatch_add
#print axioms add_effects
#print axioms dispatch_ntl_p1
#print axioms dispatch_ntl_pall
#print axioms dispatch_ntl_s1
#print axioms dispatch_ntl_all
#print axioms ntl_effects

-- P5a records the full list for execute. Compare sets without approving any axiom.
run_cmd do
  let expected ← collectAxioms ``execute
  for n in [``dispatch_add, ``add_effects, ``dispatch_ntl_p1, ``dispatch_ntl_pall,
            ``dispatch_ntl_s1, ``dispatch_ntl_all, ``ntl_effects] do
    let actual ← collectAxioms n
    unless actual.size == expected.size && actual.all expected.contains do
      throwError "axioms differ from execute for {n}"
    logInfo m!"{n}: same {actual.size} axioms as execute"

-- Check the ordered register reads before interpretation. Testing
-- addition alone cannot reveal an exchange of the two sources.
def effectsGoal : Prop := ∀ rs2 rs1 rd : regidx,
  execute (.RTYPE (rs2, rs1, rd, .ADD)) = (do
    let a ← rX_bits rs1
    let b ← rX_bits rs2
    wX_bits rd (a + b)
    pure RETIRE_SUCCESS)

run_cmd do
  unless (← getConstInfo ``add_effects).type == (← getConstInfo ``effectsGoal).value! do
    throwError "REJECTED: expected ordered source reads and one ADD write"
