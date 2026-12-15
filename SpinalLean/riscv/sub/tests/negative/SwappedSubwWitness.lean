-- expect: Tactic `decide` proved that the proposition
import SpinalLeanRiscvSub
import SpinalLeanRiscv.Audit
open SpinalLean

/-- Evaluation of one operand pair refutes exchanged operands. -/
example : swappedSubw 0 1 = sailSubw 0 1 := by rw [sailSubw_eq]; decide
