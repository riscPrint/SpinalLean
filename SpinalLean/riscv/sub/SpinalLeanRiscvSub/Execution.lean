import SpinalLeanRiscv.Execution

/-!
The generated SUB and SUBW clauses, for every register index and every state where both source reads succeed.

The interpreter and its laws come from the ADD and ADDW pilot.
-/

namespace SpinalLean.Riscv

open Sail.ArchSem LeanRV64D LeanRV64D.Functions

/--
The generated SUB clause. If the Sail register reads of `rs1` and `rs2` return `a` and `b`,
then Sail passes `a - b` to its register write and retires.
The written value is stated before the model discards writes to `x0`.
-/
theorem execute_sub {rs1 rs2 : regidx} {s : State} {a b : BitVec 64}
    (h1 : run (rX_bits rs1) s = .ok a s) (h2 : run (rX_bits rs2) s = .ok b s) (rd : regidx) :
    run (execute_RTYPE rs2 rs1 rd .SUB) s =
      run (do wX_bits rd (a - b); pure RETIRE_SUCCESS) s := by
  unfold execute_RTYPE
  simp only [bind_assoc, pure_bind]
  rw [run_bind_ok h1, run_bind_ok h2]

/-- The generated SUBW clause. -/
theorem execute_subw {rs1 rs2 : regidx} {s : State} {a b : BitVec 64}
    (h1 : run (rX_bits rs1) s = .ok a s) (h2 : run (rX_bits rs2) s = .ok b s) (rd : regidx) :
    run (execute_RTYPEW rs2 rs1 rd .SUBW) s =
      run (do
        wX_bits rd (sign_extend (m := 64)
          (Sail.BitVec.extractLsb a 31 0 - Sail.BitVec.extractLsb b 31 0))
        pure RETIRE_SUCCESS) s := by
  unfold execute_RTYPEW
  simp only [pure_bind]
  rw [run_bind_ok h1, run_bind_ok h2]

end SpinalLean.Riscv
