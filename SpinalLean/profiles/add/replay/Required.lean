import SpinalLeanRiscv.P5a

/-! P5e required statements. These restate the P5j claim from its review
table and the P0 contract. They do not import P5u, P5b, P5d or P5j.
The replay compares the exported definitions with these. A submitted
export cannot choose them. -/

namespace SpinalLean.P5e.Required

open LeanRV64D LeanRV64D.Functions

noncomputable section

/-- Expected decode result of a P0 word with fields rd, rs1 and rs2.
Four words are NTL hints. All other masked words are ordinary ADD. -/
def addResult (rd rs1 rs2 : BitVec 5) : instruction :=
  if rd = 0 ∧ rs1 = 0 ∧ rs2 = 2 then .NTL .NTL_P1
  else if rd = 0 ∧ rs1 = 0 ∧ rs2 = 3 then .NTL .NTL_PALL
  else if rd = 0 ∧ rs1 = 0 ∧ rs2 = 4 then .NTL .NTL_S1
  else if rd = 0 ∧ rs1 = 0 ∧ rs2 = 5 then .NTL .NTL_ALL
  else .RTYPE (.Regidx rs2, .Regidx rs1, .Regidx rd, .ADD)

/-- The selected Sail computation for each word, before interpretation.
The replay compares this term structurally, because all four hint
computations return the same value. -/
def selected (d i j : BitVec 5) : SailM ExecutionResult :=
  if d = 0 ∧ i = 0 ∧ j = 2 then pure (execute_NTL .NTL_P1)
  else if d = 0 ∧ i = 0 ∧ j = 3 then pure (execute_NTL .NTL_PALL)
  else if d = 0 ∧ i = 0 ∧ j = 4 then pure (execute_NTL .NTL_S1)
  else if d = 0 ∧ i = 0 ∧ j = 5 then pure (execute_NTL .NTL_ALL)
  else execute_RTYPE (.Regidx j) (.Regidx i) (.Regidx d) .ADD

/-- Decode, nextPC setup and dispatch of every masked word, for any state
with machine privilege and a defined `mseccfg`. -/
def Composes (decode : BitVec 32 → SailM instruction)
    (dispatch : instruction → SailM ExecutionResult)
    (clause : BitVec 5 → BitVec 5 → BitVec 5 → SailM ExecutionResult) : Prop :=
  ∀ {s : SpinalLean.Riscv.State} {cfg : BitVec 64},
    s.regs.get? Register.cur_privilege = some Privilege.Machine →
    s.regs.get? Register.mseccfg = some cfg →
    ∀ w : BitVec 32, w &&& 0xfe00707f = 0x33 →
      let d := w.extractLsb 11 7
      let i := w.extractLsb 19 15
      let j := w.extractLsb 24 20
      SpinalLean.Riscv.run (decode w) s = .ok (addResult d i j) s ∧
      dispatch (addResult d i j) = clause d i j ∧
      SpinalLean.Riscv.run (decode w >>= fun inst => SpinalLean.P5a.preparePC >>= fun _ => dispatch inst) s =
        SpinalLean.Riscv.run (SpinalLean.P5a.preparePC >>= fun _ => clause d i j) s

end

end SpinalLean.P5e.Required
