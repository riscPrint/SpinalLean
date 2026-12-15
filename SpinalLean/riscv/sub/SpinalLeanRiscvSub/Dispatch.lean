import SpinalLeanRiscvSub.Arithmetic

/-!
Connect the SUB and SUBW clauses to the top-level generated function `execute`.

These theorems are separate because `execute` covers every instruction. Its dependencies include the external
functions that sail-riscv declares as axioms. The references do not need them.
-/

namespace SpinalLean.Riscv

open LeanRV64D LeanRV64D.Functions

theorem execute_dispatch_sub (rs2 rs1 rd : regidx) :
    execute (.RTYPE (rs2, rs1, rd, .SUB)) = execute_RTYPE rs2 rs1 rd .SUB := rfl

theorem execute_dispatch_subw (rs2 rs1 rd : regidx) :
    execute (.RTYPEW (rs2, rs1, rd, .SUBW)) = execute_RTYPEW rs2 rs1 rd .SUBW := rfl

/-- Sail `execute` on any SUB retires and writes `sailSub a b` to `rd`. -/
theorem execute_sub_dispatched {rs1 rs2 : regidx} {s : State} {a b : BitVec 64}
    (h1 : run (rX_bits rs1) s = .ok a s) (h2 : run (rX_bits rs2) s = .ok b s) (rd : regidx) :
    ∃ s', run (execute (.RTYPE (rs2, rs1, rd, .SUB))) s = .ok (.Retire_Success ()) s' ∧
      Wrote rd (sailSub a b) s s' := by
  rw [execute_dispatch_sub]; exact execute_sub_wrote h1 h2 rd

/-- Sail `execute` on any SUBW retires and writes `sailSubw a b` to `rd`. -/
theorem execute_subw_dispatched {rs1 rs2 : regidx} {s : State} {a b : BitVec 64}
    (h1 : run (rX_bits rs1) s = .ok a s) (h2 : run (rX_bits rs2) s = .ok b s) (rd : regidx) :
    ∃ s', run (execute (.RTYPEW (rs2, rs1, rd, .SUBW))) s = .ok (.Retire_Success ()) s' ∧
      Wrote rd (sailSubw a b) s s' := by
  rw [execute_dispatch_subw]; exact execute_subw_wrote h1 h2 rd

end SpinalLean.Riscv
