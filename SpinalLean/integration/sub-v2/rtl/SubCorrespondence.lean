import RocketRtl
import SubModelSteps

/-! S1b. `RocketRtl` is a fresh lowering of the production Verilog. `rocketOut` is the pinned model. -/
open SpinalLean.Rtl
namespace SpinalLean
set_option maxRecDepth 100000

/-- The independently lowered RTL. `rtl.py` requires exactly this definition. -/
def rtlOut := RocketRtl.out

theorem Cert.RV64.SUB.rtlCorrespondence :
    ∀ a b : BitVec 64, rtlOut 10#5 1#1 a b = rocketOut 10#5 1#1 a b := by
  intro a b
  rw [SubRtl.model_sub]
  simp [rtlOut, rtl_net, rtl_norm, Op.mux, -BitVec.replicate_succ, SubRtl.add_not]

theorem Cert.RV64.SUBW.rtlCorrespondence :
    ∀ a b : BitVec 64, rtlOut 10#5 0#1 a b = rocketOut 10#5 0#1 a b := by
  intro a b
  rw [SubRtl.model_subw]
  simp [rtlOut, rtl_net, rtl_norm, Op.mux, -BitVec.replicate_succ, SubRtl.add_not]
  -- Reducible unfolding makes a wrong target fail at once. A timeout would prove nothing.
  with_reducible exact sign_extend_low (a - b) 31 32

end SpinalLean
