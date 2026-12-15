import Reference
import Model
import MiniRtl

/-! Fixture proofs for the Yosys route. `specAdd` and `specAddw` are not Sail definitions. -/
open SpinalLean.Rtl
namespace SpinalLean.YosysFixture
set_option maxRecDepth 100000

def rtlOut : BitVec 5 → BitVec 1 → BitVec 64 → BitVec 64 → BitVec 64 := MiniRtl.out

theorem Cert.FIXTURE.ADD.sailSemantics : ∀ a b : BitVec 64, refAdd a b = specAdd a b := by
  intro a b
  exact BitVec.eq_of_toNat_eq (by simp [refAdd, specAdd])

theorem Cert.FIXTURE.ADD.modelResult : ∀ a b : BitVec 64, aluOut 0#5 1#1 a b = refAdd a b := by
  intro a b
  simp [aluOut, refAdd]

theorem Cert.FIXTURE.ADD.rtlCorrespondence :
    ∀ a b : BitVec 64, rtlOut 0#5 1#1 a b = aluOut 0#5 1#1 a b := by
  intro a b
  simp [aluOut, rtlOut, rtl_net, rtl_norm, Op.mux, -BitVec.replicate_succ]

theorem Cert.FIXTURE.ADDW.sailSemantics : ∀ a b : BitVec 64, refAddw a b = specAddw a b := by
  intro a b
  simp [refAddw, specAddw, BitVec.setWidth_add, ← BitVec.setWidth_eq_extractLsb' (Nat.le_of_ble_eq_true rfl : 32 ≤ 64)]

theorem Cert.FIXTURE.ADDW.modelResult : ∀ a b : BitVec 64, aluOut 0#5 0#1 a b = refAddw a b := by
  intro a b
  simp [aluOut, refAddw, BitVec.setWidth_add]

theorem Cert.FIXTURE.ADDW.rtlCorrespondence :
    ∀ a b : BitVec 64, rtlOut 0#5 0#1 a b = aluOut 0#5 0#1 a b := by
  intro a b
  show rtlOut 0#5 0#1 a b = ((a + b).setWidth 32).signExtend 64
  simp [rtlOut, rtl_net, rtl_norm, Op.mux, -BitVec.replicate_succ]
  with_reducible exact sign_extend_low (a + b) 31 32

end SpinalLean.YosysFixture
