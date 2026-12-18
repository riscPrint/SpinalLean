import RocketModel

/-! Closed forms of the pinned model at `fn = 10`. These are proof steps only. They use no RTL and no Sail. -/
namespace SpinalLean.SubRtl
open Generated.RocketALU

theorem add_not (a b : BitVec 64) : a + ~~~b + 1#64 = a - b := by
  rw [BitVec.sub_eq_add_neg, BitVec.neg_eq_not_add, BitVec.add_assoc]

theorem model_sub (a b : BitVec 64) : rocketOut 10#5 1#1 a b = a - b := by
  simp [rocketOut, eval, Node.io_out, Node.when_ALU_l179, Node.out_1, Node.io_adder_out, Node.in2_inv,
    add_not]

theorem model_subw (a b : BitVec 64) :
    rocketOut 10#5 0#1 a b = ((a - b).setWidth 32).signExtend 64 := by
  simp [rocketOut, eval, Node.io_out, Node.when_ALU_l179, Node.out_1, Node.io_adder_out, Node.in2_inv,
    add_not]
  change (_ ++ _ : BitVec (32 + 32)) = _
  ext j hj
  simp only [BitVec.getElem_append, BitVec.getElem_signExtend, BitVec.getElem_extractLsb',
    BitVec.getElem_setWidth, BitVec.msb_setWidth]
  split
  · simp
  · split <;> simp_all
    exact BitVec.getElem_allOnes (v := 32) (j - 32) (by omega)

end SpinalLean.SubRtl
