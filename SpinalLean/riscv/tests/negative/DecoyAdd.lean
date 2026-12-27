-- expect: decoy a b = (Riscv.sailAdd? a b).get ⋯
import SpinalLeanRiscv
import SpinalLeanRiscv.Audit
open SpinalLean

/-- A formula that mentions Sail only in an unused proof. The dependency audit accepts it. -/
noncomputable def decoy (a b : BitVec 64) : BitVec 64 :=
  (fun (_ : (Riscv.sailAdd? a b).isSome) => a + b) (Riscv.sailAdd?_isSome a b)
#audit decoy
#audit_uses decoy => LeanRV64D.Functions.execute_RTYPE LeanRV64D.Functions.rX_bits
  LeanRV64D.Functions.wX_bits Sail.ArchSem.interpretSailEffects
example (a b : BitVec 64) : decoy a b = (Riscv.sailAdd? a b).get (Riscv.sailAdd?_isSome a b) := rfl
