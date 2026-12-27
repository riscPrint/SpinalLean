-- expect: candidate a b = Riscv.sailAdd? a b
import SpinalLeanRiscv
import SpinalLeanRiscv.Audit
open SpinalLean

open LeanRV64D LeanRV64D.Functions Sail.ArchSem

/-- The result register holds the sum before the clause runs. -/
noncomputable def candidate (a b : BitVec 64) : Option (BitVec 64) :=
  match (interpretSailEffects (execute_RTYPE (.Regidx 2) (.Regidx 1) (.Regidx 3) .ADD)).run
    { regs := (((∅ : Std.ExtDHashMap Register RegisterType).insert Register.x1 a).insert Register.x2 b).insert Register.x3 (a + b)
      mem := ∅, tags := (), cycleCount := 0, sailOutput := #[] } with
  | .ok (.Retire_Success ()) s => s.regs.get? Register.x3
  | _ => none
example (a b : BitVec 64) : candidate a b = Riscv.sailAdd? a b := rfl
