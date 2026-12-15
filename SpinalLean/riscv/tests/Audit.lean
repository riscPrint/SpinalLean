import SpinalLeanRiscv
import SpinalLeanRiscv.Audit

/-! Restate the claims here, then audit them. A weaker theorem with the same name does not typecheck. -/

open SpinalLean

example : BitVec 64 → BitVec 64 → BitVec 64 := sailAdd
example : BitVec 64 → BitVec 64 → BitVec 64 := sailAddw
example : ∀ a b : BitVec 64, sailAdd a b = a + b := sailAdd_eq
example : ∀ a b : BitVec 64, sailAddw a b = (a.setWidth 32 + b.setWidth 32).signExtend 64 := sailAddw_eq
example : sailAddw 0x7fffffff 1 = 0xffffffff80000000 := sailAddw_witness
example : ¬ ∀ a b : BitVec 64, (a.setWidth 32 + b.setWidth 32).setWidth 64 = sailAddw a b := zeroExtendedAddw_refuted

/-!
`#audit_uses` finds a dependency, but it also accepts a formula that only mentions Sail in an unused proof.
These checks fix the meaning. Each reference is, by definition, the value that the official interpreter leaves in
`x3` after the generated clause for `rd = x3`, `rs1 = x1` and `rs2 = x2`. At the start `x1` and `x2` hold the
operands and no other register exists. No helper of this package appears on the right, except the proof that a value exists.
-/
section
open LeanRV64D LeanRV64D.Functions Sail.ArchSem

example (a b : BitVec 64) : sailAdd a b = (Riscv.sailAdd? a b).get (Riscv.sailAdd?_isSome a b) := rfl
example (a b : BitVec 64) : sailAddw a b = (Riscv.sailAddw? a b).get (Riscv.sailAddw?_isSome a b) := rfl

example (a b : BitVec 64) : Riscv.sailAdd? a b =
    match (interpretSailEffects (execute_RTYPE (.Regidx 2) (.Regidx 1) (.Regidx 3) .ADD)).run
      { regs := ((∅ : Std.ExtDHashMap Register RegisterType).insert Register.x1 a).insert Register.x2 b
        mem := ∅, tags := (), cycleCount := 0, sailOutput := #[] } with
    | .ok (.Retire_Success ()) s => s.regs.get? Register.x3
    | _ => none := rfl
example (a b : BitVec 64) : Riscv.sailAddw? a b =
    match (interpretSailEffects (execute_RTYPEW (.Regidx 2) (.Regidx 1) (.Regidx 3) .ADDW)).run
      { regs := ((∅ : Std.ExtDHashMap Register RegisterType).insert Register.x1 a).insert Register.x2 b
        mem := ∅, tags := (), cycleCount := 0, sailOutput := #[] } with
    | .ok (.Retire_Success ()) s => s.regs.get? Register.x3
    | _ => none := rfl

end

#audit sailAdd sailAddw sailAdd_eq sailAddw_eq sailAddw_eq_low sailAdd_toNat sailAddw_toInt
#audit sailAddw_witness zeroExtendedAddw_ne_iff zeroExtendedAddw_refuted
#audit Riscv.execute_add Riscv.execute_addw Riscv.run_add Riscv.run_addw
#audit_extern Riscv.execute_add_x3 Riscv.execute_addw_x3

#audit_uses sailAdd => LeanRV64D.Functions.execute_RTYPE LeanRV64D.Functions.rX_bits
  LeanRV64D.Functions.wX_bits Sail.ArchSem.interpretSailEffects
#audit_uses sailAddw => LeanRV64D.Functions.execute_RTYPEW LeanRV64D.Functions.sign_extend
  LeanRV64D.Functions.rX_bits LeanRV64D.Functions.wX_bits Sail.ArchSem.interpretSailEffects
