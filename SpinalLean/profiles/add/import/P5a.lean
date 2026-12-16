import LeanRV64D.DecodeExt
import SpinalLeanRiscv.Execution

/-! P0 imports only. The caller supplies the word from the independent image.
The generated Step module inlines PC setup. Keep its expression here without
bringing platform fetch, trigger checks or the rest of the hart into the roots. -/

open LeanRV64D LeanRV64D.Functions

noncomputable section

namespace SpinalLean.P5a

def preparePC : SailM PUnit := do
  writeReg Register.nextPC (Sail.BitVec.addInt (← readReg Register.PC) 4)

example : BitVec 32 → SailM instruction := ext_decode
example : instruction → SailM ExecutionResult := execute
example : regidx → regidx → regidx → rop → SailM ExecutionResult := execute_RTYPE
example : ntl_type → ExecutionResult := execute_NTL
example : Unit → SailM Unit := tick_pc
example : SailM ExecutionResult → Riscv.State →
    EStateM.Result (Sail.Error exception) Riscv.State ExecutionResult := Riscv.run

end SpinalLean.P5a
