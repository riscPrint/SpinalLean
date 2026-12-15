import SpinalLeanRiscv.Arithmetic
import SpinalLeanRiscvSub.Destination
import SpinalLeanRiscvSub.Reference

/-!
Closed forms of `sailSub` and `sailSubw` for every pair of 64-bit operands, with boundary cases.
-/

namespace SpinalLean

open Riscv LeanRV64D.Functions

/-- Sail SUB is 64-bit modular subtraction of `rs2` from `rs1`. -/
theorem sailSub_eq (a b : BitVec 64) : sailSub a b = a - b := by
  simp [sailSub, sailSub?_eq]

/-- The written value of the SUBW clause, as `sailSubw`. -/
theorem sailSubw_clause (a b : BitVec 64) : sailSubw a b =
    sign_extend (m := 64) (Sail.BitVec.extractLsb a 31 0 - Sail.BitVec.extractLsb b 31 0) := by
  simp [sailSubw, sailSubw?_eq]

/-- Sail SUBW subtracts the low words modulo 2^32, then sign-extends the 32-bit result. -/
theorem sailSubw_eq (a b : BitVec 64) :
    sailSubw a b = (a.setWidth 32 - b.setWidth 32).signExtend 64 := by
  simp [sailSubw_clause, sign_extend, Sail.BitVec.signExtend,
    Sail.BitVec.extractLsb, BitVec.extractLsb, extractLow]

theorem low_sub (a b : BitVec 64) : a.setWidth 32 - b.setWidth 32 = (a - b).setWidth 32 := by
  apply BitVec.eq_of_toNat_eq
  simp only [BitVec.toNat_sub, BitVec.toNat_setWidth]
  omega

/-- The same SUBW result, stated as a 64-bit difference whose low word is sign-extended. -/
theorem sailSubw_eq_low (a b : BitVec 64) :
    sailSubw a b = ((a - b).setWidth 32).signExtend 64 := by
  rw [sailSubw_eq, low_sub]

/-! ### Integer readings -/

/-- SUB on unsigned operands. A borrow wraps modulo 2^64. -/
theorem sailSub_toNat (a b : BitVec 64) :
    (sailSub a b).toNat = if b.toNat ≤ a.toNat then a.toNat - b.toNat else 2 ^ 64 + a.toNat - b.toNat := by
  rw [sailSub_eq, BitVec.toNat_sub]
  split <;> omega

/-- SUB on signed operands. An overflow wraps modulo 2^64. -/
theorem sailSub_toInt (a b : BitVec 64) :
    (sailSub a b).toInt = Int.bmod (a.toInt - b.toInt) (2 ^ 64) := by
  rw [sailSub_eq, BitVec.toInt_sub]

/-- SUBW as a signed number: the operand difference, wrapped to the signed 32-bit range. -/
theorem sailSubw_toInt (a b : BitVec 64) :
    (sailSubw a b).toInt = Int.bmod ((a.toNat : Int) - b.toNat) (2 ^ 32) := by
  rw [sailSubw_eq, BitVec.toInt_signExtend_of_le (by decide), BitVec.toInt_eq_toNat_bmod]
  simp only [BitVec.toNat_sub, BitVec.toNat_setWidth]
  simp only [Int.bmod_def]
  omega

/-- The upper operand words have no effect on SUBW. -/
theorem sailSubw_low_words (a b a' b' : BitVec 64)
    (ha : a.setWidth 32 = a'.setWidth 32) (hb : b.setWidth 32 = b'.setWidth 32) :
    sailSubw a b = sailSubw a' b' := by
  rw [sailSubw_eq, sailSubw_eq, ha, hb]

/-- Sail SUB undoes Sail ADD. -/
theorem sailSub_sailAdd (a b : BitVec 64) : sailSub (sailAdd a b) b = a := by
  rw [sailSub_eq, sailAdd_eq, BitVec.add_sub_cancel]

/-! ### Boundaries -/

theorem sailSub_self (a : BitVec 64) : sailSub a a = 0 := by rw [sailSub_eq, BitVec.sub_self]; rfl

theorem sailSubw_self (a : BitVec 64) : sailSubw a a = 0 := by rw [sailSubw_eq, BitVec.sub_self]; decide

/-- The borrow passes through all 64 bits. -/
theorem sailSub_zero_one : sailSub 0 1 = 0xffffffffffffffff := by rw [sailSub_eq]; decide

/-- Signed overflow at the minimum. -/
theorem sailSub_min_one : sailSub 0x8000000000000000 1 = 0x7fffffffffffffff := by rw [sailSub_eq]; decide

/-- Signed overflow at the maximum. -/
theorem sailSub_max_neg_one : sailSub 0x7fffffffffffffff 0xffffffffffffffff = 0x8000000000000000 := by
  rw [sailSub_eq]; decide

/-- The borrow crosses bit 32 in SUB. -/
theorem sailSub_cross_word : sailSub 0x100000000 1 = 0xffffffff := by rw [sailSub_eq]; decide

/-- The same operands in SUBW: the upper word is ignored and the result is negative. -/
theorem sailSubw_cross_word : sailSubw 0x100000000 1 = 0xffffffffffffffff := by rw [sailSubw_eq]; decide

theorem sailSubw_zero_one : sailSubw 0 1 = 0xffffffffffffffff := by rw [sailSubw_eq]; decide

/-- 32-bit signed overflow at the minimum. The result is positive. -/
theorem sailSubw_min_one : sailSubw 0x80000000 1 = 0x7fffffff := by rw [sailSubw_eq]; decide

/-- 32-bit signed overflow at the maximum. The result is negative and is sign-extended. -/
theorem sailSubw_max_neg_one : sailSubw 0x7fffffff 0xffffffffffffffff = 0xffffffff80000000 := by
  rw [sailSubw_eq]; decide

/-! ### Every register choice and every state -/

namespace Riscv

open Sail.ArchSem LeanRV64D

/-- `sub x3, x1, x2` retires, writes `sailSub a b` to `x3`, and changes nothing else. -/
theorem run_sub_reference (a b : BitVec 64) :
    run (execute_RTYPE (xreg 2) (xreg 1) (xreg 3) .SUB) (operandState a b) =
      .ok (.Retire_Success ()) (setX3 (operandState a b) (sailSub a b)) := by
  rw [run_sub, sailSub_eq]

/-- `subw x3, x1, x2` retires, writes `sailSubw a b` to `x3`, and changes nothing else. -/
theorem run_subw_reference (a b : BitVec 64) :
    run (execute_RTYPEW (xreg 2) (xreg 1) (xreg 3) .SUBW) (operandState a b) =
      .ok (.Retire_Success ()) (setX3 (operandState a b) (sailSubw a b)) := by
  rw [run_subw, sailSubw_clause]

/--
SUB retires and writes `sailSub a b` to `rd`. This covers all 32768 register choices, including shared
registers, and every state where Sail can read both sources.
-/
theorem execute_sub_wrote {rs1 rs2 : regidx} {s : State} {a b : BitVec 64}
    (h1 : run (rX_bits rs1) s = .ok a s) (h2 : run (rX_bits rs2) s = .ok b s) (rd : regidx) :
    ∃ s', run (execute_RTYPE rs2 rs1 rd .SUB) s = .ok (.Retire_Success ()) s' ∧ Wrote rd (sailSub a b) s s' := by
  rw [execute_sub h1 h2, sailSub_eq]
  exact write_retires rd _ s

/-- SUBW retires and writes `sailSubw a b` to `rd`. -/
theorem execute_subw_wrote {rs1 rs2 : regidx} {s : State} {a b : BitVec 64}
    (h1 : run (rX_bits rs1) s = .ok a s) (h2 : run (rX_bits rs2) s = .ok b s) (rd : regidx) :
    ∃ s', run (execute_RTYPEW rs2 rs1 rd .SUBW) s = .ok (.Retire_Success ()) s' ∧ Wrote rd (sailSubw a b) s s' := by
  rw [execute_subw h1 h2, sailSubw_clause]
  exact write_retires rd _ s

end Riscv

end SpinalLean
