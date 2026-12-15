-- expect: Tactic `decide` proved that the proposition
import SpinalLeanRiscvSub
import SpinalLeanRiscv.Audit
open SpinalLean

/-- Evaluation of one operand pair refutes exchanged operands. -/
example : swappedSub 0 1 = sailSub 0 1 := by rw [sailSub_eq]; decide
