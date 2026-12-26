-- expect: swappedSub a b = sailSub a b
import SpinalLeanRiscvSub
import SpinalLeanRiscv.Audit
open SpinalLean

/-- The correct theorem cannot close a claim with exchanged operands. -/
example : ∀ a b : BitVec 64, swappedSub a b = sailSub a b := fun a b => (sailSub_eq a b).symm
