-- expect: REJECTED bad: unapproved dependencies [bad._native.native_decide.ax_1_1]
import SpinalLeanRiscv
import SpinalLeanRiscv.Audit
open SpinalLean

theorem bad : (0x7fffffff : BitVec 64) + 1 = 0x80000000 := by native_decide
#audit bad
