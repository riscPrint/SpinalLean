import SpinalLeanRiscv.Reference

/-!
Closed forms of the Sail references, for every pair of 64-bit operands.
A hardware proof can rewrite with these theorems and stay connected to the generated Sail clauses.
-/

namespace SpinalLean

open Riscv LeanRV64D.Functions

/-- Sail ADD is 64-bit modular addition. -/
theorem sailAdd_eq (a b : BitVec 64) : sailAdd a b = a + b := by
  simp [sailAdd, sailAdd?_eq]

theorem extractLow (x : BitVec 64) : x.extractLsb' 0 32 = x.setWidth 32 := by
  ext i; simp

/-- Sail ADDW adds the low words modulo 2^32, then sign-extends the 32-bit result. -/
theorem sailAddw_eq (a b : BitVec 64) :
    sailAddw a b = (a.setWidth 32 + b.setWidth 32).signExtend 64 := by
  simp [sailAddw, sailAddw?_eq, sign_extend, Sail.BitVec.signExtend,
    Sail.BitVec.extractLsb, BitVec.extractLsb, extractLow]

/-- The same ADDW result, stated as a 64-bit sum whose low word is sign-extended. -/
theorem sailAddw_eq_low (a b : BitVec 64) :
    sailAddw a b = ((a + b).setWidth 32).signExtend 64 := by
  rw [sailAddw_eq, BitVec.setWidth_add _ _ (by decide)]

theorem sailAdd_toNat (a b : BitVec 64) : (sailAdd a b).toNat = (a.toNat + b.toNat) % 2 ^ 64 := by
  rw [sailAdd_eq, BitVec.toNat_add]

theorem sailAddw_toInt (a b : BitVec 64) :
    (sailAddw a b).toInt = Int.bmod (a.toNat + b.toNat) (2 ^ 32) := by
  rw [sailAddw_eq, BitVec.toInt_signExtend_of_le (by decide), BitVec.toInt_eq_toNat_bmod]
  simp only [BitVec.toNat_add, BitVec.toNat_setWidth, Int.natCast_emod, Int.natCast_add,
    Nat.add_mod_mod, Nat.mod_add_mod]
  exact Int.emod_bmod ..

/-- The result that a zero-extending ADDW would give. It is a defect, not a reference. -/
def zeroExtendedAddw (a b : BitVec 64) : BitVec 64 := (a.setWidth 32 + b.setWidth 32).setWidth 64

/-- The required witness: 0x7fffffff + 1. -/
theorem sailAddw_witness : sailAddw 0x7fffffff 1 = 0xffffffff80000000 := by
  rw [sailAddw_eq]; decide

theorem zeroExtendedAddw_witness : zeroExtendedAddw 0x7fffffff 1 = 0x80000000 := by decide

/-- A zero-extending ADDW differs from Sail exactly when bit 31 of the low-word sum is set. -/
theorem zeroExtendedAddw_ne_iff (a b : BitVec 64) :
    zeroExtendedAddw a b ≠ sailAddw a b ↔ (a + b).getLsbD 31 = true := by
  have hw : a.setWidth 32 + b.setWidth 32 = (a + b).setWidth 32 :=
    (BitVec.setWidth_add _ _ (by decide)).symm
  have hm : ((a + b).setWidth 32).msb = (a + b).getLsbD 31 := by simp [BitVec.msb_eq_getLsbD_last]
  rw [zeroExtendedAddw, sailAddw_eq, hw, ← hm]
  constructor
  · intro h
    cases m : ((a + b).setWidth 32).msb
    · exact absurd (BitVec.signExtend_eq_setWidth_of_msb_false m).symm h
    · rfl
  · intro m h
    have := congrArg BitVec.msb h
    simp [BitVec.msb_signExtend, m, BitVec.msb_setWidth] at this

/-- No proof can establish a zero-extending ADDW for all operands. -/
theorem zeroExtendedAddw_refuted : ¬ ∀ a b, zeroExtendedAddw a b = sailAddw a b := fun h =>
  absurd (h 0x7fffffff 1) (by rw [sailAddw_witness, zeroExtendedAddw_witness]; decide)

end SpinalLean
