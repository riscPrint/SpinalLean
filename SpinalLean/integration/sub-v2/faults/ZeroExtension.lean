import RocketRtl

/-! Results of the zero-extension RTL for every operand pair. `RocketRtl` is its fresh lowering. -/
open SpinalLean.Rtl
namespace SpinalLean.SubFault
set_option maxRecDepth 100000

theorem add_not (a b : BitVec 64) : a + ~~~b + 1#64 = a - b := by
  rw [BitVec.sub_eq_add_neg, BitVec.neg_eq_not_add, BitVec.add_assoc]

theorem zero_extend_low (x : BitVec 64) :
    0#32 ++ x.extractLsb' 0 32 = (x.setWidth 32).setWidth 64 := by
  change (_ : BitVec (32 + 32)) = _
  ext j hj
  simp only [BitVec.getElem_append, BitVec.getElem_extractLsb', BitVec.getElem_setWidth]
  split <;> simp_all

/-- The fault preserves SUB. -/
theorem sub (a b : BitVec 64) : RocketRtl.out 10#5 1#1 a b = a - b := by
  simp [rtl_net, rtl_norm, Op.mux, -BitVec.replicate_succ, add_not]

theorem subw (a b : BitVec 64) :
    RocketRtl.out 10#5 0#1 a b = ((a - b).setWidth 32).setWidth 64 := by
  simp [rtl_net, rtl_norm, Op.mux, -BitVec.replicate_succ, add_not]
  -- Reducible unfolding makes a wrong target fail at once. A timeout would prove nothing.
  with_reducible exact zero_extend_low (a - b)

theorem subw_refuted : ¬ ∀ a b : BitVec 64,
    RocketRtl.out 10#5 0#1 a b = ((a - b).setWidth 32).signExtend 64 :=
  fun h => absurd (h 0#64 1#64) (by decide +kernel)

end SpinalLean.SubFault
