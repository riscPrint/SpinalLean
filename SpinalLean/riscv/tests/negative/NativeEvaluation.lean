-- expect: REJECTED bad: unapproved dependencies
import SpinalLeanRiscv
import SpinalLeanRiscv.Audit
open SpinalLean

theorem bad : (0x7fffffff : BitVec 64) + 1 = 0x80000000 := by native_decide
#audit bad
