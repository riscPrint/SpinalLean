-- expect: swappedSubw 0 1 = BitVec.signExtend 64 (BitVec.setWidth 32 0 - BitVec.setWidth 32 1)
import SpinalLeanRiscvSub
import SpinalLeanRiscv.Audit
open SpinalLean

/-- Evaluation of one operand pair refutes exchanged operands. -/
example : swappedSubw 0 1 = sailSubw 0 1 := by rw [sailSubw_eq]; decide
