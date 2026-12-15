import Reference
import Model
import LowerRtl

lower_rtl SpinalLean.Fixture.rtlOut "@CONTRACT@" "@RTL@"

namespace SpinalLean.Fixture

theorem low_word (s : BitVec 64) :
    (BitVec.append (BitVec.replicate 32 (BitVec.extractLsb' 31 1 s)) (BitVec.extractLsb' 0 32 s)
      : BitVec 64) = (s.setWidth 32).signExtend 64 := by
  apply BitVec.eq_of_getLsbD_eq
  intro i hi
  show (BitVec.replicate 32 (BitVec.extractLsb' 31 1 s) ++ BitVec.extractLsb' 0 32 s).getLsbD i = _
  rw [BitVec.getLsbD_append, BitVec.getLsbD_signExtend, BitVec.getLsbD_replicate]
  by_cases h : i < 32
  · simp [h, hi]
  · have : i - 32 < 32 := by omega
    simp [h, hi, this, Nat.mod_one, BitVec.msb_eq_getLsbD_last]

theorem Cert.FIXTURE.ADD.sailSemantics : ∀ a b : BitVec 64, refAdd a b = specAdd a b := by
  intro a b
  exact BitVec.eq_of_toNat_eq (by simp [refAdd, specAdd])

theorem Cert.FIXTURE.ADD.modelResult : ∀ a b : BitVec 64, aluOut 0#5 1#1 a b = refAdd a b := by
  intro a b
  simp [aluOut, refAdd]

theorem Cert.FIXTURE.ADD.rtlCorrespondence :
    ∀ a b : BitVec 64, rtlOut 0#5 1#1 a b = aluOut 0#5 1#1 a b := by
  intro a b
  rfl

theorem Cert.FIXTURE.ADDW.sailSemantics : ∀ a b : BitVec 64, refAddw a b = specAddw a b := by
  intro a b
  simp [refAddw, specAddw, BitVec.setWidth_add, ← BitVec.setWidth_eq_extractLsb' (Nat.le_of_ble_eq_true rfl : 32 ≤ 64)]

theorem Cert.FIXTURE.ADDW.modelResult : ∀ a b : BitVec 64, aluOut 0#5 0#1 a b = refAddw a b := by
  intro a b
  simp [aluOut, refAddw, BitVec.setWidth_add]

theorem Cert.FIXTURE.ADDW.rtlCorrespondence :
    ∀ a b : BitVec 64, rtlOut 0#5 0#1 a b = aluOut 0#5 0#1 a b := by
  intro a b
  exact low_word (a + b)

end SpinalLean.Fixture
