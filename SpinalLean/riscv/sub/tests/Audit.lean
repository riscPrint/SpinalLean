import SpinalLeanRiscvSub
import SpinalLeanRiscv.Audit

/-! Restate the claims here, then audit them. A weaker theorem with the same name does not typecheck. -/

open SpinalLean SpinalLean.Riscv Sail.ArchSem LeanRV64D LeanRV64D.Functions

noncomputable example : BitVec 64 → BitVec 64 → BitVec 64 := sailSub
noncomputable example : BitVec 64 → BitVec 64 → BitVec 64 := sailSubw

-- Fix the interpreter call, operand order and destination by definitional equality.
example (a b : BitVec 64) : sailSub a b = (Riscv.sailSub? a b).get (Riscv.sailSub?_isSome a b) := rfl
example (a b : BitVec 64) : sailSubw a b = (Riscv.sailSubw? a b).get (Riscv.sailSubw?_isSome a b) := rfl

example (a b : BitVec 64) : Riscv.sailSub? a b =
    match (interpretSailEffects (execute_RTYPE (.Regidx 2) (.Regidx 1) (.Regidx 3) .SUB)).run
      { regs := ((∅ : Std.ExtDHashMap Register RegisterType).insert Register.x1 a).insert Register.x2 b
        mem := ∅, tags := (), cycleCount := 0, sailOutput := #[] } with
    | .ok (.Retire_Success ()) s => s.regs.get? Register.x3
    | _ => none := rfl
example (a b : BitVec 64) : Riscv.sailSubw? a b =
    match (interpretSailEffects (execute_RTYPEW (.Regidx 2) (.Regidx 1) (.Regidx 3) .SUBW)).run
      { regs := ((∅ : Std.ExtDHashMap Register RegisterType).insert Register.x1 a).insert Register.x2 b
        mem := ∅, tags := (), cycleCount := 0, sailOutput := #[] } with
    | .ok (.Retire_Success ()) s => s.regs.get? Register.x3
    | _ => none := rfl

-- Arithmetic, for all operands.
example : ∀ a b : BitVec 64, sailSub a b = a - b := sailSub_eq
example : ∀ a b : BitVec 64, sailSubw a b = (a.setWidth 32 - b.setWidth 32).signExtend 64 := sailSubw_eq
example : ∀ a b : BitVec 64, (sailSubw a b).toInt = Int.bmod ((a.toNat : Int) - b.toNat) (2 ^ 32) := sailSubw_toInt

-- Success and destination: x3 of the reference state, then every register choice and state.
example : ∀ a b : BitVec 64, run (execute_RTYPE (xreg 2) (xreg 1) (xreg 3) .SUB) (operandState a b) =
    .ok (.Retire_Success ()) (setX3 (operandState a b) (sailSub a b)) := run_sub_reference
example : ∀ a b : BitVec 64, run (execute_RTYPEW (xreg 2) (xreg 1) (xreg 3) .SUBW) (operandState a b) =
    .ok (.Retire_Success ()) (setX3 (operandState a b) (sailSubw a b)) := run_subw_reference
example : ∀ (rs1 rs2 rd : regidx) (s : State) (a b : BitVec 64),
    run (rX_bits rs1) s = .ok a s → run (rX_bits rs2) s = .ok b s →
    ∃ s', run (execute_RTYPE rs2 rs1 rd .SUB) s = .ok (.Retire_Success ()) s' ∧
      (rd ≠ .Regidx 0#5 → run (rX_bits rd) s' = .ok (sailSub a b) s') ∧ (rd = .Regidx 0#5 → s' = s) :=
  fun _ _ rd _ _ _ h1 h2 => have ⟨s', h, w⟩ := execute_sub_wrote h1 h2 rd; ⟨s', h, w.destination, w.zero⟩
example : ∀ (rs1 rs2 rd : regidx) (s : State) (a b : BitVec 64),
    run (rX_bits rs1) s = .ok a s → run (rX_bits rs2) s = .ok b s →
    ∃ s', run (execute_RTYPEW rs2 rs1 rd .SUBW) s = .ok (.Retire_Success ()) s' ∧
      (rd ≠ .Regidx 0#5 → run (rX_bits rd) s' = .ok (sailSubw a b) s') ∧ (rd = .Regidx 0#5 → s' = s) :=
  fun _ _ rd _ _ _ h1 h2 => have ⟨s', h, w⟩ := execute_subw_wrote h1 h2 rd; ⟨s', h, w.destination, w.zero⟩

-- Boundaries.
example : sailSub 0 1 = 0xffffffffffffffff := sailSub_zero_one
example : sailSub 0x8000000000000000 1 = 0x7fffffffffffffff := sailSub_min_one
example : sailSub 0x7fffffffffffffff 0xffffffffffffffff = 0x8000000000000000 := sailSub_max_neg_one
example : sailSub 0x100000000 1 = 0xffffffff := sailSub_cross_word
example : sailSubw 0x100000000 1 = 0xffffffffffffffff := sailSubw_cross_word
example : sailSubw 0 1 = 0xffffffffffffffff := sailSubw_zero_one
example : sailSubw 0x80000000 1 = 0x7fffffff := sailSubw_min_one
example : sailSubw 0x7fffffff 0xffffffffffffffff = 0xffffffff80000000 := sailSubw_max_neg_one

-- Defects.
example : ¬ ∀ a b : BitVec 64, b - a = sailSub a b := swappedSub_refuted
example : ¬ ∀ a b : BitVec 64, (b.setWidth 32 - a.setWidth 32).signExtend 64 = sailSubw a b := swappedSubw_refuted
example : ¬ ∀ a b : BitVec 64, (a.setWidth 32 - b.setWidth 32).setWidth 64 = sailSubw a b := zeroExtendedSubw_refuted

#audit sailSub sailSubw sailSub_eq sailSubw_eq sailSubw_eq_low sailSub_toNat sailSub_toInt sailSubw_toInt
#audit sailSubw_low_words sailSub_sailAdd sailSub_self sailSubw_self
#audit sailSub_zero_one sailSub_min_one sailSub_max_neg_one sailSub_cross_word
#audit sailSubw_cross_word sailSubw_zero_one sailSubw_min_one sailSubw_max_neg_one
#audit swappedSub_ne_iff swappedSubw_ne_iff zeroExtendedSubw_ne_iff
#audit swappedSub_refuted swappedSubw_refuted zeroExtendedSubw_refuted
#audit execute_sub execute_subw run_sub run_subw run_sub_reference run_subw_reference
#audit write_retires execute_sub_wrote execute_subw_wrote
#audit_extern execute_sub_dispatched execute_subw_dispatched

#audit_uses sailSub => LeanRV64D.Functions.execute_RTYPE LeanRV64D.Functions.rX_bits
  LeanRV64D.Functions.wX_bits Sail.ArchSem.interpretSailEffects
#audit_uses sailSubw => LeanRV64D.Functions.execute_RTYPEW LeanRV64D.Functions.sign_extend
  LeanRV64D.Functions.rX_bits LeanRV64D.Functions.wX_bits Sail.ArchSem.interpretSailEffects
