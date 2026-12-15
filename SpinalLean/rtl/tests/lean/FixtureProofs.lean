import DUT

/-!
Results for every operand pair, with fixed controls. `tests/test_lowering.py` compiles this file
against each lowered fixture. The expected values are local definitions, not Sail.
-/
open SpinalLean.Rtl
namespace DUT
set_option maxRecDepth 100000

theorem add (a b : BitVec 64) : out 0#5 1#1 a b = a + b := by
  simp [rtl_net, rtl_norm, Op.mux, -BitVec.replicate_succ]

theorem addw (a b : BitVec 64) : out 0#5 0#1 a b = ((a + b).setWidth 32).signExtend 64 := by
  simp [rtl_net, rtl_norm, Op.mux, -BitVec.replicate_succ]
  -- Reducible unfolding makes a wrong goal fail at once. A timeout would prove nothing.
  with_reducible exact sign_extend_low (a + b) 31 32

end DUT
