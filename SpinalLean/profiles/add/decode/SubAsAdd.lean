import SpinalLeanRiscv.P5b

open LeanRV64D LeanRV64D.Functions SpinalLean.P5b SpinalLean.Riscv

-- Fault. Keep the word and both source indices. Change only the operation.
example {s : State} {cfg : BitVec 64}
    (hm : s.regs.get? Register.cur_privilege = some Privilege.Machine)
    (hc : s.regs.get? Register.mseccfg = some cfg) (rd rs1 rs2 : BitVec 5) :
    run (ext_decode (encode 32 rd rs1 rs2)) s =
      .ok (.RTYPE (.Regidx rs2, .Regidx rs1, .Regidx rd, .ADD)) s := by
  rw [decode_sub hm hc]
  rfl
