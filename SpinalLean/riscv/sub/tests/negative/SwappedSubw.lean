-- expect: swappedSubw a b = sailSubw a b
import SpinalLeanRiscvSub
import SpinalLeanRiscv.Audit
open SpinalLean

/-- The correct theorem cannot close a claim with exchanged operands. -/
example : ∀ a b : BitVec 64, swappedSubw a b = sailSubw a b := fun a b => (sailSubw_eq a b).symm
