import RocketCorrespondence
import SpinalLeanRiscv.Arithmetic

namespace SpinalLean.Cert.RV64

theorem ADD.sailSemantics (a b : BitVec 64) :
    some (sailAdd a b) = Riscv.sailAdd? a b := by
  rw [sailAdd_eq, Riscv.sailAdd?_eq]

theorem ADDW.sailSemantics (a b : BitVec 64) :
    some (sailAddw a b) = Riscv.sailAddw? a b := by
  simp [sailAddw, Riscv.sailAddw?_eq]

theorem ADD.modelResult (a b : BitVec 64) :
    rocketOut 0#5 1#1 a b = sailAdd a b :=
  (rocketAdd a b).trans (sailAdd_eq a b).symm

theorem ADDW.modelResult (a b : BitVec 64) :
    rocketOut 0#5 0#1 a b = sailAddw a b :=
  (rocketAddw a b).trans (sailAddw_eq_low a b).symm

theorem ADD.rtlResult (a b : BitVec 64) :
    rtlOut 0#5 1#1 a b = sailAdd a b :=
  (ADD.rtlCorrespondence a b).trans (ADD.modelResult a b)

theorem ADDW.rtlResult (a b : BitVec 64) :
    rtlOut 0#5 0#1 a b = sailAddw a b :=
  (ADDW.rtlCorrespondence a b).trans (ADDW.modelResult a b)

end SpinalLean.Cert.RV64
