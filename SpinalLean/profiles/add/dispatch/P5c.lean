import SpinalLeanRiscv.Dispatch

/-! Rewrite the top-level generated computation after obtaining the instruction.
These equalities leave the decoder, state and continuation to the caller. -/

namespace SpinalLean.P5c
open LeanRV64D LeanRV64D.Functions

theorem dispatch_add (rs2 rs1 rd : regidx) :
    execute (.RTYPE (rs2, rs1, rd, .ADD)) = execute_RTYPE rs2 rs1 rd .ADD :=
  Riscv.execute_dispatch_add rs2 rs1 rd

/-- Keep both reads in Sail order. Any failure in the accessors still propagates. -/
theorem add_effects (rs2 rs1 rd : regidx) :
    execute (.RTYPE (rs2, rs1, rd, .ADD)) = (do
      let a ← rX_bits rs1
      let b ← rX_bits rs2
      wX_bits rd (a + b)
      pure RETIRE_SUCCESS) := by
  rw [dispatch_add]
  simp [execute_RTYPE]

theorem dispatch_ntl_p1 :
    execute (.NTL .NTL_P1) = pure (execute_NTL .NTL_P1) := rfl

theorem dispatch_ntl_pall :
    execute (.NTL .NTL_PALL) = pure (execute_NTL .NTL_PALL) := rfl

theorem dispatch_ntl_s1 :
    execute (.NTL .NTL_S1) = pure (execute_NTL .NTL_S1) := rfl

theorem dispatch_ntl_all :
    execute (.NTL .NTL_ALL) = pure (execute_NTL .NTL_ALL) := rfl

/-- No effect precedes success, even in a state with missing registers. -/
theorem ntl_effects (hint : ntl_type) :
    execute (.NTL hint) = pure (.Retire_Success ()) := rfl

end SpinalLean.P5c
