import RocketRtl
import SubModelSteps

/-! The lost-borrow RTL. Bit 32 never receives the borrow of the low word. `RocketRtl` is its fresh lowering. -/
open SpinalLean.Rtl
namespace SpinalLean.SubRtl.LostBorrow
set_option maxRecDepth 100000

theorem add_not32 (a b : BitVec 32) : a + ~~~b + 1#32 = a - b := by
  rw [BitVec.sub_eq_add_neg, BitVec.neg_eq_not_add, BitVec.add_assoc]

theorem extract_not (b : BitVec 64) (s : Nat) (h : s + 32 ≤ 64 := by decide) :
    (~~~b).extractLsb' s 32 = ~~~(b.extractLsb' s 32) := by
  ext j hj
  simp; omega

theorem not_lo (b : BitVec 64) : (~~~b).extractLsb' 0 32 = ~~~(b.extractLsb' 0 32) := extract_not b 0
theorem not_hi (b : BitVec 64) : (~~~b).extractLsb' 32 32 = ~~~(b.extractLsb' 32 32) := extract_not b 32

theorem word_sub (a b : BitVec 64) :
    (a - b).extractLsb' 0 32 = a.extractLsb' 0 32 - b.extractLsb' 0 32 := by
  apply BitVec.eq_of_toNat_eq
  simp only [BitVec.toNat_sub, BitVec.extractLsb'_toNat]
  omega

theorem sign_word (x : BitVec 64) :
    BitVec.replicate 32 ((x.extractLsb' 0 32).extractLsb' 31 1) ++ x.extractLsb' 0 32 =
      (x.setWidth 32).signExtend 64 := by
  have h : (x.extractLsb' 0 32).extractLsb' 31 1 = x.extractLsb' 31 1 := by
    ext j hj; simp
  rw [h]
  with_reducible exact sign_extend_low x 31 32

/-- SUB subtracts each word alone. -/
theorem sub (a b : BitVec 64) : RocketRtl.out 10#5 1#1 a b =
    (a.extractLsb' 32 32 - b.extractLsb' 32 32) ++ (a.extractLsb' 0 32 - b.extractLsb' 0 32) := by
  simp [rtl_net, rtl_norm, Op.mux, -BitVec.replicate_succ, not_lo, not_hi, add_not32]

/-- The SUB correspondence is false. The borrow pair of S1 separates the two words. -/
theorem sub_refuted :
    ¬ ∀ a b : BitVec 64, RocketRtl.out 10#5 1#1 a b = rocketOut 10#5 1#1 a b := by
  intro h
  have e := h 0x100000000#64 1#64
  rw [model_sub] at e
  exact absurd e (by decide +kernel)

/-- SUBW keeps the correspondence: it reads only the low word. -/
theorem subw : ∀ a b : BitVec 64, RocketRtl.out 10#5 0#1 a b = rocketOut 10#5 0#1 a b := by
  intro a b
  rw [model_subw]
  simp [rtl_net, rtl_norm, Op.mux, -BitVec.replicate_succ, not_lo, not_hi, add_not32]
  generalize a.extractLsb' 32 32 - b.extractLsb' 32 32 = hi
  rw [← word_sub]
  generalize hl : (a - b).extractLsb' 0 32 = lo
  have low : BitVec.extractLsb' (n := 64) 0 32 (hi ++ lo) = lo := by
    exact BitVec.extractLsb'_append_eq_right
  have bit : BitVec.extractLsb' (n := 64) 31 1 (hi ++ lo) = lo.extractLsb' 31 1 := by
    exact BitVec.extractLsb'_append_eq_of_add_le (by decide)
  rw [low, bit, ← hl]
  exact sign_word (a - b)

end SpinalLean.SubRtl.LostBorrow
