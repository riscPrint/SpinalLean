-- expect: REJECTED bad: unapproved dependencies [sorryAx]
import SpinalLeanRiscv
import SpinalLeanRiscv.Audit
open SpinalLean

theorem bad (a b : BitVec 64) : zeroExtendedAddw a b = sailAddw a b := sorry
#audit bad
