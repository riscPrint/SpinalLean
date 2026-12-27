-- expect: candidate a b = Riscv.sailAdd? a b
import SpinalLeanRiscv
import SpinalLeanRiscv.Audit
open SpinalLean

open LeanRV64D LeanRV64D.Functions Sail.ArchSem

/-- The operands are exchanged. The sum is the same, so only the exact call shows the defect. -/
noncomputable def candidate (a b : BitVec 64) : Option (BitVec 64) :=
  match (interpretSailEffects (execute_RTYPE (.Regidx 1) (.Regidx 2) (.Regidx 3) .ADD)).run
    { regs := (((∅ : Std.ExtDHashMap Register RegisterType).insert Register.x1 a).insert Register.x2 b)
      mem := ∅, tags := (), cycleCount := 0, sailOutput := #[] } with
  | .ok (.Retire_Success ()) s => s.regs.get? Register.x3
  | _ => none
example (a b : BitVec 64) : candidate a b = Riscv.sailAdd? a b := rfl
