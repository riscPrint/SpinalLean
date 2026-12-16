import Parameters
import SpinalLeanRiscv.P5b

/-! Decode a P0 word with any implementation of sys_enable_experimental_extensions.
Reuse the P5b mask, result and interpreter lemmas. The generated functions that
read the external operation come from P5u. -/

namespace SpinalLean.P5d

open LeanRV64D Riscv Sail.ArchSem P5b
open LeanRV64D.Functions (bool_bit_backwards _get_Seccfg_MLPE encdec_ntl_backwards_matches)
open SpinalLean.Add.Open.LeanRV64D.Functions

set_option maxHeartbeats 8000000
set_option maxRecDepth 8192

variable (experimental : Unit → Bool) {s : State} {cfg : BitVec 64}

-- The selected extensions have fixed support even with the parameter left free.
private theorem ntl : currentlyEnabled experimental .Ext_Zihintntl = pure true := by rfl

private theorem pauseOn : currentlyEnabled experimental .Ext_Zihintpause = pure true := by rfl

private theorem skipPause {i : instruction} {k : Bool → SailM instruction}
    (hk : run (k true) s = .ok i s) :
    run (currentlyEnabled experimental .Ext_Zihintpause >>= k) s = .ok i s := by
  rw [pauseOn]
  exact hk

private theorem lpad
    (hm : s.regs.get? Register.cur_privilege = some Privilege.Machine)
    (hc : s.regs.get? Register.mseccfg = some cfg) :
    run (currentlyEnabled experimental .Ext_Zicfilp) s =
      .ok (bool_bit_backwards (_get_Seccfg_MLPE cfg)) s := by
  have enabled : currentlyEnabled experimental .Ext_Zicfilp = (do
      let p ← readReg Register.cur_privilege
      get_xLPE experimental p) := by
    delta currentlyEnabled check_stateen_bit._mutual
    rewrite [WellFounded.Nat.fix_eq]
    rfl
  have machine : get_xLPE experimental .Machine = (do
      pure (bool_bit_backwards (_get_Seccfg_MLPE (← readReg Register.mseccfg)))) := by rfl
  rw [enabled, run_bind_ok (read_ok hm), machine, run_bind_ok (read_ok hc)]
  rfl

-- As in P5b, the two toolchains place some binds on opposite sides of an if.
local macro "miss" : tactic => `(tactic| first | refine branch none ?_ ?_ | refine step none ?_ ?_)
local macro "acceptOp" : tactic => `(tactic| first | refine choose ?_ ?_ | refine hit ?_ ?_)

theorem decode_add
    (hm : s.regs.get? Register.cur_privilege = some Privilege.Machine)
    (hc : s.regs.get? Register.mseccfg = some cfg) (d i j : BitVec 5) :
    run (ext_decode experimental (encode 0 d i j)) s = .ok (addResult d i j) s := by
  obtain ⟨h7, hj, hi, h3, hd, hop, hcb, hp, hl, hn⟩ := fields 0 d i j
  unfold ext_decode encdec_backwards
  -- Exclude Zicbop, then handle the four hints before the RTYPE path.
  miss
  · simp only [hcb, Bool.and_false]
    rfl
  by_cases hint : d = 0 ∧ i = 0 ∧ (j = 2 ∨ j = 3 ∨ j = 4 ∨ j = 5)
  · rcases hint with ⟨rfl, rfl, rfl | rfl | rfl | rfl⟩
    all_goals
      acceptOp
      · simp only [ntl]
        rfl
      · rfl
  miss
  · have h : (encdec_ntl_backwards_matches j && (d == 0 && i == 0)) = false := by
      apply Bool.eq_false_iff.mpr
      intro ht
      simp only [Bool.and_eq_true, beq_iff_eq, ntl_match] at ht
      exact hint ⟨ht.2.1, ht.2.2, ht.1⟩
    simp only [hj, h7, hn, BitVec.reduceBEq, Bool.true_and, h]
    rfl
  -- PAUSE, LPAD and U-type still require the privilege and mseccfg reads.
  try refine skipPause experimental ?_
  miss
  · try rw [pauseOn, pure_bind]
    simp only [hp, Bool.and_false, Bool.false_eq_true, ↓reduceIte, hl, hop, reg_match]
    rw [run_bind_ok (lpad experimental hm hc)]
    rfl
  -- Skip JAL, JALR, branch, immediate and the three shift-immediate forms.
  iterate 7
    miss
    · simp only [hop, reg_match, h3, Bool.and_false, Bool.true_and,
        BitVec.reduceBEq, Bool.false_eq_true, ↓reduceIte, run_pure]
  have ha : addResult d i j = .RTYPE (.Regidx j, .Regidx i, .Regidx d, .ADD) := by
    unfold addResult
    grind
  acceptOp
  · simp only [h7, h3, hop, hj, hi, hd, reg_match, reg, pure_bind, ha]
    rfl
  · rfl

theorem decode_word
    (hm : s.regs.get? Register.cur_privilege = some Privilege.Machine)
    (hc : s.regs.get? Register.mseccfg = some cfg)
    (w : BitVec 32) (h : w &&& 0xfe00707f = 0x33) :
    run (ext_decode experimental w) s =
      .ok (addResult (w.extractLsb 11 7) (w.extractLsb 19 15) (w.extractLsb 24 20)) s := by
  have hd := P5d.decode_add experimental hm hc (w.extractLsb 11 7) (w.extractLsb 19 15) (w.extractLsb 24 20)
  rw [reconstruct w h] at hd
  exact hd

end SpinalLean.P5d
