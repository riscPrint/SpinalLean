import RocketALU

namespace SpinalLean

def rocketOut (fn : BitVec 5) (dw : BitVec 1) (a b : BitVec 64) : BitVec 64 :=
  (Generated.RocketALU.eval { io_fn := fn, io_dw := dw, io_in1 := a, io_in2 := b }).io_out

open Generated.RocketALU

theorem rocketAdd (a b : BitVec 64) : rocketOut 0#5 1#1 a b = a + b := by
  simp [rocketOut, eval, Node.io_out, Node.when_ALU_l179, Node.out_1, Node.io_adder_out, Node.in2_inv]

theorem rocketAddw (a b : BitVec 64) :
    rocketOut 0#5 0#1 a b = ((a + b).setWidth 32).signExtend 64 := by
  simp [rocketOut, eval, Node.io_out, Node.when_ALU_l179, Node.out_1, Node.io_adder_out, Node.in2_inv]
  change (_ ++ _ : BitVec (32 + 32)) = _
  ext j hj
  simp only [BitVec.getElem_append, BitVec.getElem_signExtend, BitVec.getElem_extractLsb',
    BitVec.getElem_setWidth, BitVec.msb_setWidth]
  split
  · simp
  · split <;> simp_all
    exact BitVec.getElem_allOnes (v := 32) (j - 32) (by omega)
end SpinalLean
