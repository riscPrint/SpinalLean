import SpinalLeanRiscv.P5b
import SpinalLeanRiscv.Audit

open LeanRV64D LeanRV64D.Functions SpinalLean.P5b SpinalLean.Riscv

#print axioms decode_word
#print axioms decode_add
#print axioms decode_sub
#print axioms sub_not_add
#audit mask_encode reconstruct fields
#audit_extern decode_word decode_add decode_sub sub_not_add

-- Both privilege and security configuration reads succeed on this state.
noncomputable def witness (cfg : BitVec 64) : State where
  regs := ((∅ : Std.ExtDHashMap Register RegisterType).insert
    Register.cur_privilege Privilege.Machine).insert Register.mseccfg cfg
  mem := ∅
  tags := ()
  cycleCount := 0
  sailOutput := #[]

example (cfg : BitVec 64) :
    run (ext_decode 0x002081b3) (witness cfg) =
      .ok (.RTYPE (.Regidx 2, .Regidx 1, .Regidx 3, .ADD)) (witness cfg) := by
  exact decode_add (s := witness cfg) (cfg := cfg) (by simp [witness, Std.ExtDHashMap.get?_insert])
    (by simp [witness]) 3 1 2

example (rd rs1 rs2 : BitVec 5) : encode 0 rd rs1 rs2 &&& 0xfe00707f = 0x33 := by
  rw [mask_encode]
  rfl

example (rd rs1 rs2 : BitVec 5) : encode 32 rd rs1 rs2 &&& 0xfe00707f ≠ 0x33 := by
  rw [mask_encode]
  decide

example : addResult 0 0 2 = .NTL .NTL_P1 := rfl
example : addResult 0 0 3 = .NTL .NTL_PALL := rfl
example : addResult 0 0 4 = .NTL .NTL_S1 := rfl
example : addResult 0 0 5 = .NTL .NTL_ALL := rfl

-- Keep the theorem as general as P0. No register restriction or special
-- value for the security configuration can be hidden by the examples.
example {s : State} {cfg : BitVec 64}
    (hm : s.regs.get? Register.cur_privilege = some Privilege.Machine)
    (hc : s.regs.get? Register.mseccfg = some cfg)
    (w : BitVec 32) (h : w &&& 0xfe00707f = 0x33) :
    run (ext_decode w) s =
      .ok (addResult (w.extractLsb 11 7) (w.extractLsb 19 15) (w.extractLsb 24 20)) s :=
  decode_word hm hc w h
