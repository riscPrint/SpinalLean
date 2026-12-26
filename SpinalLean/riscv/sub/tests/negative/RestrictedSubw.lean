-- expect: ∀ (a b : BitVec 64), zeroExtendedSubw a b = sailSubw a b
import SpinalLeanRiscvSub
import SpinalLeanRiscv.Audit
open SpinalLean

/-- A true but weaker theorem. It hides the zero extension. -/
theorem restricted (a b : BitVec 64) (h : (a - b).getLsbD 31 = false) : zeroExtendedSubw a b = sailSubw a b :=
  Classical.byContradiction fun n => absurd ((zeroExtendedSubw_ne_iff a b).mp n) (by rw [h]; decide)
#audit restricted
example : ∀ a b : BitVec 64, zeroExtendedSubw a b = sailSubw a b := restricted
