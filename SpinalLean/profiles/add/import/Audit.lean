import SpinalLeanRiscv.P5a
import SpinalLeanRiscv.Audit

set_option maxHeartbeats 2000000

open LeanRV64D LeanRV64D.Functions SpinalLean

#print axioms LeanRV64D.Functions.ext_decode
#print axioms LeanRV64D.Functions.execute
#print axioms LeanRV64D.Functions.execute_RTYPE
#print axioms LeanRV64D.Functions.execute_NTL
#print axioms SpinalLean.P5a.preparePC
#print axioms LeanRV64D.Functions.tick_pc
#print axioms SpinalLean.Riscv.run

-- Report external axioms without granting them to any proof.
#audit_extern ext_decode execute
#audit execute_RTYPE execute_NTL P5a.preparePC tick_pc Riscv.run

-- These are static dependencies. No assertion about branch selection follows.
#audit_uses ext_decode => encdec_backwards encdec_ntl_backwards encdec_ntl_backwards_matches
  encdec_reg_backwards currentlyEnabled Register.cur_privilege Register.mseccfg _get_Seccfg_MLPE
#audit_uses execute => execute_RTYPE execute_NTL
#audit_uses execute_RTYPE => rX_bits wX_bits xreg_write_callback
#audit_uses execute_NTL => RETIRE_SUCCESS
#audit_uses P5a.preparePC => readReg Register.PC Sail.BitVec.addInt writeReg Register.nextPC
#audit_uses tick_pc => readReg Register.nextPC writeReg Register.PC pc_write_callback
#audit_uses Riscv.run => Sail.ArchSem.interpretSailEffects Sail.ArchSem.interpretInstructionEffect

-- Restrict the report to effect helpers actually referenced by each root.
-- The interpreter handles all constructors, including ones no P0 word should issue.
run_cmd do
  let env ← Lean.getEnv
  for root in [``ext_decode, ``execute, ``execute_RTYPE, ``execute_NTL,
               ``P5a.preparePC, ``tick_pc, ``Riscv.run] do
    let names := (SpinalLean.Audit.closure env root).toList.filter fun n =>
      (`Sail.ArchSem.PreSail).isPrefixOf n && !n.isInternalDetail &&
        (env.find? n matches some (.defnInfo _))
    Lean.logInfo m!"effects {root}: [{String.intercalate " " ((names.map toString).mergeSort)}]"
