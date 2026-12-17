import RocketRtl

/-! Results of the input-swap RTL for every operand pair. `RocketRtl` is its fresh lowering. -/
open SpinalLean.Rtl
namespace SpinalLean.SubFault
set_option maxRecDepth 100000

theorem add_not (a b : BitVec 64) : a + ~~~b + 1#64 = a - b := by
  rw [BitVec.sub_eq_add_neg, BitVec.neg_eq_not_add, BitVec.add_assoc]

theorem sub (a b : BitVec 64) : RocketRtl.out 10#5 1#1 a b = b - a := by
  simp [rtl_net, rtl_norm, Op.mux, -BitVec.replicate_succ, add_not]

theorem subw (a b : BitVec 64) :
    RocketRtl.out 10#5 0#1 a b = ((b - a).setWidth 32).signExtend 64 := by
  simp [rtl_net, rtl_norm, Op.mux, -BitVec.replicate_succ, add_not]
  with_reducible exact sign_extend_low (b - a) 31 32

theorem sub_refuted : ¬ ∀ a b : BitVec 64, RocketRtl.out 10#5 1#1 a b = a - b :=
  fun h => absurd (h 0#64 1#64) (by decide +kernel)

theorem subw_refuted : ¬ ∀ a b : BitVec 64,
    RocketRtl.out 10#5 0#1 a b = ((a - b).setWidth 32).signExtend 64 :=
  fun h => absurd (h 0#64 1#64) (by decide +kernel)

end SpinalLean.SubFault
