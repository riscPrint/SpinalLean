import RocketRtl
import RocketModel

open SpinalLean.Rtl
namespace SpinalLean

def rtlOut := RocketRtl.out

theorem Cert.RV64.ADD.rtlCorrespondence :
    ∀ a b : BitVec 64, rtlOut 0#5 1#1 a b = rocketOut 0#5 1#1 a b := by
  intro a b
  rw [rocketAdd]
  simp [rtlOut, rtl_net, rtl_norm, Op.mux, -BitVec.replicate_succ]

theorem Cert.RV64.ADDW.rtlCorrespondence :
    ∀ a b : BitVec 64, rtlOut 0#5 0#1 a b = rocketOut 0#5 0#1 a b := by
  intro a b
  rw [rocketAddw]
  simp [rtlOut, rtl_net, rtl_norm, Op.mux, -BitVec.replicate_succ]
  with_reducible exact sign_extend_low (a + b) 31 32

end SpinalLean
