-- expect: ∀ (a b : BitVec 64), swappedSub a b = sailSub a b
import SpinalLeanRiscvSub
import SpinalLeanRiscv.Audit
open SpinalLean

/-- A true but weaker theorem. It hides the exchanged operands. -/
theorem restricted (a b : BitVec 64) (h : a - b = 0x8000000000000000) : swappedSub a b = sailSub a b :=
  Classical.byContradiction fun n => ((swappedSub_ne_iff a b).mp n).2 h
#audit restricted
example : ∀ a b : BitVec 64, swappedSub a b = sailSub a b := restricted
