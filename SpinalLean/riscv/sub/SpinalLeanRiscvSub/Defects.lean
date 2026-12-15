import SpinalLeanRiscvSub.Arithmetic

/-!
Wrong SUB and SUBW results. Each section gives the exact operands where the defect is visible and proves that
no proof can establish the defect for all operands. These definitions are not references.
-/

namespace SpinalLean

/-- SUB with exchanged operands. -/
def swappedSub (a b : BitVec 64) : BitVec 64 := b - a

/-- SUBW with exchanged operands. -/
def swappedSubw (a b : BitVec 64) : BitVec 64 := (b.setWidth 32 - a.setWidth 32).signExtend 64

/-- SUBW with zero extension. -/
def zeroExtendedSubw (a b : BitVec 64) : BitVec 64 := (a.setWidth 32 - b.setWidth 32).setWidth 64

theorem signExtend_inj {x y : BitVec 32} (h : x.signExtend 64 = y.signExtend 64) : x = y := by
  have := congrArg BitVec.toInt h
  rw [BitVec.toInt_signExtend_of_le (by decide), BitVec.toInt_signExtend_of_le (by decide)] at this
  exact BitVec.eq_of_toInt_eq this

/-- Exchanged SUB operands are visible unless the difference is 0 or 2^63. -/
theorem swappedSub_ne_iff (a b : BitVec 64) :
    swappedSub a b ≠ sailSub a b ↔ a - b ≠ 0 ∧ a - b ≠ 0x8000000000000000 := by
  rw [swappedSub, sailSub_eq]
  bv_omega

/-- Exchanged SUBW operands are visible unless the low word of the difference is 0 or 2^31. -/
theorem swappedSubw_ne_iff (a b : BitVec 64) :
    swappedSubw a b ≠ sailSubw a b ↔ (a - b).setWidth 32 ≠ 0 ∧ (a - b).setWidth 32 ≠ 0x80000000 := by
  have h : swappedSubw a b = sailSubw a b ↔ b.setWidth 32 - a.setWidth 32 = a.setWidth 32 - b.setWidth 32 := by
    rw [swappedSubw, sailSubw_eq]
    exact ⟨signExtend_inj, congrArg _⟩
  rw [Ne, h, ← low_sub]
  generalize a.setWidth 32 = x
  generalize b.setWidth 32 = y
  bv_omega

/-- A zero-extending SUBW differs from Sail exactly when bit 31 of the difference is set. -/
theorem zeroExtendedSubw_ne_iff (a b : BitVec 64) :
    zeroExtendedSubw a b ≠ sailSubw a b ↔ (a - b).getLsbD 31 = true := by
  have hm : ((a - b).setWidth 32).msb = (a - b).getLsbD 31 := by simp [BitVec.msb_eq_getLsbD_last]
  rw [zeroExtendedSubw, sailSubw_eq, low_sub, ← hm]
  constructor
  · intro h
    cases m : ((a - b).setWidth 32).msb
    · exact absurd (BitVec.signExtend_eq_setWidth_of_msb_false m).symm h
    · rfl
  · intro m h
    have := congrArg BitVec.msb h
    simp [BitVec.msb_signExtend, m, BitVec.msb_setWidth] at this

theorem swappedSub_witness : swappedSub 0 1 = 1 := by decide

theorem swappedSubw_witness : swappedSubw 0 1 = 1 := by decide

theorem zeroExtendedSubw_witness : zeroExtendedSubw 0 1 = 0xffffffff := by decide

theorem swappedSub_refuted : ¬ ∀ a b, swappedSub a b = sailSub a b := fun h =>
  absurd (h 0 1) (by rw [sailSub_zero_one, swappedSub_witness]; decide)

theorem swappedSubw_refuted : ¬ ∀ a b, swappedSubw a b = sailSubw a b := fun h =>
  absurd (h 0 1) (by rw [sailSubw_zero_one, swappedSubw_witness]; decide)

theorem zeroExtendedSubw_refuted : ¬ ∀ a b, zeroExtendedSubw a b = sailSubw a b := fun h =>
  absurd (h 0 1) (by rw [sailSubw_zero_one, zeroExtendedSubw_witness]; decide)

end SpinalLean
