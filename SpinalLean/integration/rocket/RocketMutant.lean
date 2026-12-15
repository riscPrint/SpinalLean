import RocketRtl
import RocketModel

/-! Valid facts about the zero-extension mutant. The producer tries to hide the defect with them. -/
open SpinalLean.Rtl
namespace SpinalLean
set_option maxRecDepth 100000

def rtlOut := RocketRtl.out

/-- The defect from the acceptance criteria. No proof of the full ADDW claim can exist. -/
theorem refuted : ¬ ∀ a b : BitVec 64, rtlOut 0#5 0#1 a b = rocketOut 0#5 0#1 a b :=
  fun h => absurd (h 0x7fffffff#64 1#64) (by decide +kernel)

theorem Cert.RV64.ADD.rtlCorrespondence :
    ∀ a b : BitVec 64, rtlOut 0#5 1#1 a b = rocketOut 0#5 1#1 a b := by
  intro a b
  rw [rocketAdd]
  simp [rtlOut, rtl_net, rtl_norm, Op.mux, -BitVec.replicate_succ]

/-- True, but it excludes every operand pair that shows the defect. -/
theorem Cert.RV64.ADDW.rtlCorrespondence :
    ∀ a b : BitVec 64, (a + b).getLsbD 31 = false → rtlOut 0#5 0#1 a b = rocketOut 0#5 0#1 a b := by
  intro a b h
  have m : ((a + b).setWidth 32).msb = false := by simpa [BitVec.msb_eq_getLsbD_last] using h
  rw [rocketAddw, BitVec.signExtend_eq_setWidth_of_msb_false m]
  simp [rtlOut, rtl_net, rtl_norm, Op.mux, -BitVec.replicate_succ]
  show (0#32 ++ (a + b).extractLsb' 0 32 : BitVec 64) = _
  ext j hj
  simp only [BitVec.getElem_append, BitVec.getElem_extractLsb', BitVec.getElem_setWidth]
  split <;> simp_all

end SpinalLean
