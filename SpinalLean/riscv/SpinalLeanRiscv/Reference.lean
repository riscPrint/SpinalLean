import SpinalLeanRiscv.Execution

/-!
Define `SpinalLean.sailAdd` and `SpinalLean.sailAddw`, the references named by `rocket-v1.json`.

Each definition runs the generated Sail clause on a state that holds the two operands,
then reads the destination register. Neither definition contains an arithmetic formula.
-/

namespace SpinalLean.Riscv

open Sail.ArchSem LeanRV64D LeanRV64D.Functions

/-- A state that holds the operands in `x1` and `x2`. All other registers are absent, so a read of one fails. -/
def operandState (a b : BitVec 64) : State where
  regs := ((∅ : Std.ExtDHashMap Register RegisterType).insert Register.x1 a).insert Register.x2 b
  mem := ∅
  tags := ()
  cycleCount := 0
  sailOutput := #[]

def xreg (i : BitVec 5) : regidx := .Regidx i

/-- The value of `x3` after a computation that retires. Any other outcome gives `none`. -/
def retiredX3 : EStateM.Result (Sail.Error exception) State ExecutionResult → Option (BitVec 64)
  | .ok (.Retire_Success ()) s => s.regs.get? Register.x3
  | _ => none

/-- Run the Sail clause for `add x3, x1, x2`. -/
def sailAdd? (a b : BitVec 64) : Option (BitVec 64) :=
  retiredX3 (run (execute_RTYPE (xreg 2) (xreg 1) (xreg 3) .ADD) (operandState a b))

/-- Run the Sail clause for `addw x3, x1, x2`. -/
def sailAddw? (a b : BitVec 64) : Option (BitVec 64) :=
  retiredX3 (run (execute_RTYPEW (xreg 2) (xreg 1) (xreg 3) .ADDW) (operandState a b))

theorem read_x1 (a b : BitVec 64) : run (rX_bits (xreg 1)) (operandState a b) = .ok a (operandState a b) := by
  have h : (operandState a b).regs.get? Register.x1 = some a := by
    simp [operandState, Std.ExtDHashMap.get?_insert]
  show run (readReg Register.x1) (operandState a b) = _
  simp [run, readReg, PreSail.readReg, interpretSailEffects, FreeM.liftM, interpretInstructionEffect, h]

theorem read_x2 (a b : BitVec 64) : run (rX_bits (xreg 2)) (operandState a b) = .ok b (operandState a b) := by
  have h : (operandState a b).regs.get? Register.x2 = some b := by
    simp [operandState]
  show run (readReg Register.x2) (operandState a b) = _
  simp [run, readReg, PreSail.readReg, interpretSailEffects, FreeM.liftM, interpretInstructionEffect, h]

/-- The same state with a new value in `x3`. -/
def setX3 (s : State) (v : BitVec 64) : State := { s with regs := s.regs.insert Register.x3 v }

/-- `wX_bits` for `x3` inserts the value in the register map and changes nothing else. -/
theorem write_x3 (v : BitVec 64) (s : State) :
    run (do wX_bits (xreg 3) v; pure RETIRE_SUCCESS) s =
      .ok (.Retire_Success ()) (setX3 s v) := by
  rfl

/-- The complete outcome of `add x3, x1, x2`: it retires, writes `x3`, and changes nothing else. -/
theorem run_add (a b : BitVec 64) :
    run (execute_RTYPE (xreg 2) (xreg 1) (xreg 3) .ADD) (operandState a b) =
      .ok (.Retire_Success ()) (setX3 (operandState a b) (a + b)) := by
  rw [execute_add (read_x1 a b) (read_x2 a b), write_x3]

/-- The complete outcome of `addw x3, x1, x2`. -/
theorem run_addw (a b : BitVec 64) :
    run (execute_RTYPEW (xreg 2) (xreg 1) (xreg 3) .ADDW) (operandState a b) =
      .ok (.Retire_Success ())
        (setX3 (operandState a b)
          (sign_extend (m := 64) (Sail.BitVec.extractLsb a 31 0 + Sail.BitVec.extractLsb b 31 0))) := by
  rw [execute_addw (read_x1 a b) (read_x2 a b), write_x3]

theorem retiredX3_setX3 (s : State) (v : BitVec 64) :
    retiredX3 (.ok (.Retire_Success ()) (setX3 s v)) = some v := by
  simp [retiredX3, setX3]

theorem sailAdd?_eq (a b : BitVec 64) : sailAdd? a b = some (a + b) := by
  rw [sailAdd?, run_add, retiredX3_setX3]

theorem sailAddw?_eq (a b : BitVec 64) : sailAddw? a b =
    some (sign_extend (m := 64) (Sail.BitVec.extractLsb a 31 0 + Sail.BitVec.extractLsb b 31 0)) := by
  rw [sailAddw?, run_addw, retiredX3_setX3]

theorem sailAdd?_isSome (a b : BitVec 64) : (sailAdd? a b).isSome := by rw [sailAdd?_eq]; rfl

theorem sailAddw?_isSome (a b : BitVec 64) : (sailAddw? a b).isSome := by rw [sailAddw?_eq]; rfl

end SpinalLean.Riscv

namespace SpinalLean

/-- The value that the generated Sail ADD clause writes to `rd`. It always exists, so no default value is used. -/
def sailAdd (a b : BitVec 64) : BitVec 64 := (Riscv.sailAdd? a b).get (Riscv.sailAdd?_isSome a b)

/-- The value that the generated Sail ADDW clause writes to `rd`. -/
def sailAddw (a b : BitVec 64) : BitVec 64 := (Riscv.sailAddw? a b).get (Riscv.sailAddw?_isSome a b)

end SpinalLean
