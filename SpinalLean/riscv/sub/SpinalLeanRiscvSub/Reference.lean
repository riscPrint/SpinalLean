import SpinalLeanRiscv.Reference
import SpinalLeanRiscvSub.Execution

/-!
Define `SpinalLean.sailSub` and `SpinalLean.sailSubw`.

The construction is the one of `sailAdd` and `sailAddw`. Each definition runs the generated Sail clause on a
state that holds the two operands, then reads the destination register. Neither contains an arithmetic formula.
-/

-- Lean 4.36 cannot compile the Sail instruction type. This line changes no kernel term.
noncomputable section

namespace SpinalLean.Riscv

open Sail.ArchSem LeanRV64D LeanRV64D.Functions

/-- Run the Sail clause for `sub x3, x1, x2`. -/
def sailSub? (a b : BitVec 64) : Option (BitVec 64) :=
  retiredX3 (run (execute_RTYPE (xreg 2) (xreg 1) (xreg 3) .SUB) (operandState a b))

/-- Run the Sail clause for `subw x3, x1, x2`. -/
def sailSubw? (a b : BitVec 64) : Option (BitVec 64) :=
  retiredX3 (run (execute_RTYPEW (xreg 2) (xreg 1) (xreg 3) .SUBW) (operandState a b))

/-- The complete outcome of `sub x3, x1, x2`: it retires, writes `x3`, and changes nothing else. -/
theorem run_sub (a b : BitVec 64) :
    run (execute_RTYPE (xreg 2) (xreg 1) (xreg 3) .SUB) (operandState a b) =
      .ok (.Retire_Success ()) (setX3 (operandState a b) (a - b)) := by
  rw [execute_sub (read_x1 a b) (read_x2 a b), write_x3]

/-- The complete outcome of `subw x3, x1, x2`. -/
theorem run_subw (a b : BitVec 64) :
    run (execute_RTYPEW (xreg 2) (xreg 1) (xreg 3) .SUBW) (operandState a b) =
      .ok (.Retire_Success ())
        (setX3 (operandState a b)
          (sign_extend (m := 64) (Sail.BitVec.extractLsb a 31 0 - Sail.BitVec.extractLsb b 31 0))) := by
  rw [execute_subw (read_x1 a b) (read_x2 a b), write_x3]

theorem sailSub?_eq (a b : BitVec 64) : sailSub? a b = some (a - b) := by
  rw [sailSub?, run_sub, retiredX3_setX3]

theorem sailSubw?_eq (a b : BitVec 64) : sailSubw? a b =
    some (sign_extend (m := 64) (Sail.BitVec.extractLsb a 31 0 - Sail.BitVec.extractLsb b 31 0)) := by
  rw [sailSubw?, run_subw, retiredX3_setX3]

theorem sailSub?_isSome (a b : BitVec 64) : (sailSub? a b).isSome := by rw [sailSub?_eq]; rfl

theorem sailSubw?_isSome (a b : BitVec 64) : (sailSubw? a b).isSome := by rw [sailSubw?_eq]; rfl

end SpinalLean.Riscv

namespace SpinalLean

/-- The value that the generated Sail SUB clause writes to `rd`. It always exists, so no default value is used. -/
def sailSub (a b : BitVec 64) : BitVec 64 := (Riscv.sailSub? a b).get (Riscv.sailSub?_isSome a b)

/-- The value that the generated Sail SUBW clause writes to `rd`. -/
def sailSubw (a b : BitVec 64) : BitVec 64 := (Riscv.sailSubw? a b).get (Riscv.sailSubw?_isSome a b)

end SpinalLean
