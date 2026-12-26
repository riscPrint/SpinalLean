-- expect: zeroExtendedSubw a b = sailSubw a b
import SpinalLeanRiscvSub
import SpinalLeanRiscv.Audit
open SpinalLean

/-- The correct theorem cannot close a claim with zero extension. -/
example : ∀ a b : BitVec 64, zeroExtendedSubw a b = sailSubw a b := fun a b => (sailSubw_eq a b).symm
