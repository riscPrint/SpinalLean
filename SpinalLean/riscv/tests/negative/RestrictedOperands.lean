-- expect: ∀ (a b : BitVec 64), zeroExtendedAddw a b = sailAddw a b
import SpinalLeanRiscv
import SpinalLeanRiscv.Audit
open SpinalLean

/-- A true but weaker theorem. It hides the zero-extension defect. -/
theorem restricted (a b : BitVec 64) (h : (a + b).getLsbD 31 = false) : zeroExtendedAddw a b = sailAddw a b :=
  Classical.byContradiction fun n => absurd ((zeroExtendedAddw_ne_iff a b).mp n) (by rw [h]; decide)
#audit restricted
example : ∀ a b : BitVec 64, zeroExtendedAddw a b = sailAddw a b := restricted
