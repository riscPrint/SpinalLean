import SpinalLeanRiscv.Arithmetic

/-!
Connect the per-instruction clauses to the top-level generated function `execute`.

These theorems are separate from the references on purpose. `execute` covers every instruction,
so its dependencies include the external functions that sail-riscv declares as axioms,
for example the floating-point operations. The references do not need them.
-/

namespace SpinalLean.Riscv

open LeanRV64D LeanRV64D.Functions

theorem execute_dispatch_add (rs2 rs1 rd : regidx) :
    execute (.RTYPE (rs2, rs1, rd, .ADD)) = execute_RTYPE rs2 rs1 rd .ADD := rfl

theorem execute_dispatch_addw (rs2 rs1 rd : regidx) :
    execute (.RTYPEW (rs2, rs1, rd, .ADDW)) = execute_RTYPEW rs2 rs1 rd .ADDW := rfl

/-- Sail `execute` on `add x3, x1, x2` retires and writes `sailAdd a b`. -/
theorem execute_add_x3 (a b : BitVec 64) :
    run (execute (.RTYPE (xreg 2, xreg 1, xreg 3, .ADD))) (operandState a b) =
      .ok (.Retire_Success ()) (setX3 (operandState a b) (sailAdd a b)) := by
  rw [execute_dispatch_add, run_add, sailAdd_eq]

/-- Sail `execute` on `addw x3, x1, x2` retires and writes `sailAddw a b`. -/
theorem execute_addw_x3 (a b : BitVec 64) :
    run (execute (.RTYPEW (xreg 2, xreg 1, xreg 3, .ADDW))) (operandState a b) =
      .ok (.Retire_Success ()) (setX3 (operandState a b) (sailAddw a b)) := by
  rw [execute_dispatch_addw, run_addw]
  simp [sailAddw, sailAddw?_eq]

end SpinalLean.Riscv
