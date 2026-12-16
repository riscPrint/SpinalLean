import SpinalLeanRiscv.P5a

/-! Exact generated decode for P0. Input words come from the independent image.
The sequential interpreter must find both registers used by the Zicfilp check.
No constraint is placed on the value of mseccfg. -/

noncomputable section

namespace SpinalLean.P5b

open LeanRV64D LeanRV64D.Functions Riscv Sail.ArchSem

set_option maxHeartbeats 8000000
set_option maxRecDepth 8192

theorem ntl_enabled : currentlyEnabled .Ext_Zihintntl = pure true := by
  rw [currentlyEnabled, hartSupports]

theorem pause_enabled : currentlyEnabled .Ext_Zihintpause = pure true := by
  rw [currentlyEnabled, hartSupports]

theorem csr_enabled : currentlyEnabled .Ext_Zicsr = pure true := by
  rw [currentlyEnabled, hartSupports]

theorem lpad_enabled : currentlyEnabled .Ext_Zicfilp = (do
    let p ← readReg Register.cur_privilege
    get_xLPE p) := by
  rw [currentlyEnabled, csr_enabled, hartSupports]
  rfl

theorem check_machine : get_xLPE .Machine = (do
    pure (bool_bit_backwards (_get_Seccfg_MLPE (← readReg Register.mseccfg)))) := by
  rw [get_xLPE]

theorem read_ok {s : State} {r : Register} {v : RegisterType r}
    (h : s.regs.get? r = some v) : run (readReg r) s = .ok v s := by
  simp [run, readReg, PreSail.readReg, interpretSailEffects, FreeM.liftM, interpretInstructionEffect, h] <;> rfl

theorem lpad_read {s : State} {cfg : BitVec 64}
    (hm : s.regs.get? Register.cur_privilege = some Privilege.Machine)
    (hc : s.regs.get? Register.mseccfg = some cfg) :
    run (currentlyEnabled .Ext_Zicfilp) s =
      .ok (bool_bit_backwards (_get_Seccfg_MLPE cfg)) s := by
  rw [lpad_enabled, run_bind_ok (read_ok hm), check_machine, run_bind_ok (read_ok hc)]
  rfl

theorem reg (i : BitVec 5) : encdec_reg_backwards i = pure (.Regidx i) := by
  show pure (regidx.Regidx (Sail.BitVec.extractLsb i 4 0)) = _
  rw [show Sail.BitVec.extractLsb i 4 0 = i from BitVec.extractLsb'_eq_self]

/-- The P0 fields in descending bit order. Bit 30 selects SUB for the negative control. -/
def encode (f : BitVec 7) (rd rs1 rs2 : BitVec 5) : BitVec 32 :=
  f ++ (rs2 ++ (rs1 ++ (0#3 ++ (rd ++ 0x33#7))))

def addResult (rd rs1 rs2 : BitVec 5) : instruction :=
  if rd = 0 ∧ rs1 = 0 ∧ rs2 = 2 then .NTL .NTL_P1
  else if rd = 0 ∧ rs1 = 0 ∧ rs2 = 3 then .NTL .NTL_PALL
  else if rd = 0 ∧ rs1 = 0 ∧ rs2 = 4 then .NTL .NTL_S1
  else if rd = 0 ∧ rs1 = 0 ∧ rs2 = 5 then .NTL .NTL_ALL
  else .RTYPE (.Regidx rs2, .Regidx rs1, .Regidx rd, .ADD)

private theorem parts {a b : BitVec m} {c d : BitVec n} :
    a ++ c = b ++ d ↔ a = b ∧ c = d := by
  constructor
  · intro h
    have hi := congrArg (fun x : BitVec (m+n) => x.extractLsb' n m) h
    have lo := congrArg (fun x : BitVec (m+n) => x.extractLsb' 0 n) h
    simp only [BitVec.extractLsb'_append_eq_left] at hi
    simp only [BitVec.extractLsb'_append_eq_right] at lo
    exact ⟨hi, lo⟩
  · rintro ⟨rfl, rfl⟩
    rfl

theorem fields (f : BitVec 7) (d i j : BitVec 5) :
    let w := encode f d i j
    Sail.BitVec.extractLsb w 31 25 = f ∧
    Sail.BitVec.extractLsb w 24 20 = j ∧
    Sail.BitVec.extractLsb w 19 15 = i ∧
    Sail.BitVec.extractLsb w 14 12 = 0#3 ∧
    Sail.BitVec.extractLsb w 11 7 = d ∧
    Sail.BitVec.extractLsb w 6 0 = 0x33#7 ∧
    (Sail.BitVec.extractLsb w 14 0 == 0x6013#15) = false ∧
    (w == 0x0100000F#32) = false ∧
    (Sail.BitVec.extractLsb w 11 0 == 0x017#12) = false ∧
    (Sail.BitVec.extractLsb w 19 0 == 0x33#20) = (d == 0 && i == 0) := by
  have low : (0x33#20) = (0#5 ++ (0#3 ++ (0#5 ++ 0x33#7))) := rfl
  have cb : (0x6013#15) = (6#3 ++ (0#5 ++ 0x13#7)) := rfl
  have lp : (0x017#12) = (0#5 ++ 0x17#7) := rfl
  have p : encode f d i j ≠ 0x0100000F#32 := by
    intro e
    have h := congrArg (fun x : BitVec 32 => x.extractLsb' 0 7) e
    simp (disch := decide) only [encode, BitVec.extractLsb'_append_eq_of_add_le,
      BitVec.extractLsb'_eq_self] at h
    exact (by decide : 0x33#7 ≠ (0x0100000F#32).extractLsb' 0 7) h
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_, beq_eq_false_iff_ne.mpr p, ?_, ?_⟩
  all_goals
    simp (disch := decide) only [encode, Sail.BitVec.extractLsb, BitVec.extractLsb,
      BitVec.extractLsb'_eq_self, BitVec.extractLsb'_append_eq_of_add_le,
      BitVec.extractLsb'_append_eq_of_le, Nat.reduceSub]
  all_goals try exact BitVec.extractLsb'_eq_self
  · rw [beq_eq_false_iff_ne, cb]
    exact fun h => (by decide : 0#3 ≠ 6#3) (parts.mp h).1
  · rw [beq_eq_false_iff_ne, lp]
    exact fun h => (by decide : 0x33#7 ≠ 0x17#7) (parts.mp h).2
  · rw [low, Bool.eq_iff_iff]
    simp only [beq_iff_eq, Bool.and_eq_true, parts, and_true, true_and]
    exact and_comm

theorem mask_encode (f : BitVec 7) (rd rs1 rs2 : BitVec 5) :
    encode f rd rs1 rs2 &&& 0xfe00707f = f ++ 0x33#25 := by
  have mask : (0xfe00707f#32) = (BitVec.allOnes 7 ++ (0#5 ++ (0#5 ++
      (BitVec.allOnes 3 ++ (0#5 ++ BitVec.allOnes 7))))) := rfl
  unfold encode
  rw [show (0xfe00707f : BitVec 32) = 0xfe00707f#32 from rfl, mask]
  rw [BitVec.and_append, BitVec.and_append, BitVec.and_append, BitVec.and_append,
    BitVec.and_append, BitVec.and_allOnes, BitVec.and_zero, BitVec.and_zero, BitVec.and_zero]
  rfl

theorem reconstruct (w : BitVec 32) (h : w &&& 0xfe00707f = 0x33) :
    encode 0 (w.extractLsb 11 7) (w.extractLsb 19 15) (w.extractLsb 24 20) = w := by
  have h7 := congrArg (fun x : BitVec 32 => x.extractLsb' 25 7) h
  have h3 := congrArg (fun x : BitVec 32 => x.extractLsb' 12 3) h
  have hop := congrArg (fun x : BitVec 32 => x.extractLsb' 0 7) h
  simp only [BitVec.extractLsb'_and] at h7 h3 hop
  change w.extractLsb' 25 7 &&& BitVec.allOnes 7 = 0 at h7
  change w.extractLsb' 12 3 &&& BitVec.allOnes 3 = 0#3 at h3
  change w.extractLsb' 0 7 &&& BitVec.allOnes 7 = 0x33#7 at hop
  rw [BitVec.and_allOnes] at h7 h3 hop
  unfold encode BitVec.extractLsb
  rw [← h7, ← h3, ← hop]
  simp (disch := decide) only [BitVec.extractLsb'_append_extractLsb'_eq_extractLsb',
    BitVec.extractLsb'_eq_self]

theorem ntl_match (j : BitVec 5) :
    encdec_ntl_backwards_matches j = true ↔ j = 2 ∨ j = 3 ∨ j = 4 ∨ j = 5 := by
  unfold encdec_ntl_backwards_matches
  split <;> simp_all

theorem reg_match (i : BitVec 5) : encdec_reg_backwards_matches i = true := rfl

theorem step {s : State} {i : instruction} {x : SailM (Option instruction)}
    {k : Option instruction → SailM instruction} (v : Option instruction)
    (h : run x s = .ok v s) (hk : run (k v) s = .ok i s) :
    run (x >>= k) s = .ok i s := by rw [run_bind_ok h, hk]

theorem hit {s : State} {i : instruction} {x : SailM (Option instruction)}
    {k : Option instruction → SailM instruction}
    (h : run x s = .ok (some i) s) (hk : run (k (some i)) s = .ok i s) :
    run (x >>= k) s = .ok i s := step (some i) h hk

-- Lean 4.36 moves the continuation inside the two arms of some generated
-- conditions. Both forms require the same result from the selected arm.
theorem branch {s : State} {i : instruction} {x y : SailM (Option instruction)}
    {k : Option instruction → SailM instruction} {b : Bool} (v : Option instruction)
    (h : run (if b then x else y) s = .ok v s) (hk : run (k v) s = .ok i s) :
    run (if b then x >>= k else y >>= k) s = .ok i s := by
  split <;> rename_i hc <;> simp only [hc, ↓reduceIte] at h <;> exact step v h hk

theorem choose {s : State} {i : instruction} {x y : SailM (Option instruction)}
    {k : Option instruction → SailM instruction} {b : Bool}
    (h : run (if b then x else y) s = .ok (some i) s) (hk : run (k (some i)) s = .ok i s) :
    run (if b then x >>= k else y >>= k) s = .ok i s := branch (some i) h hk

theorem pause {s : State} {i : instruction} {k : Bool → SailM instruction}
    (hk : run (k true) s = .ok i s) :
    run (currentlyEnabled .Ext_Zihintpause >>= k) s = .ok i s := by
  rw [pause_enabled]
  exact hk

local macro "miss" : tactic => `(tactic| first | refine branch none ?_ ?_ | refine step none ?_ ?_)
local macro "acceptOp" : tactic => `(tactic| first | refine choose ?_ ?_ | refine hit ?_ ?_)

theorem decode_aux {s : State} {cfg : BitVec 64}
    (hm : s.regs.get? Register.cur_privilege = some Privilege.Machine)
    (hc : s.regs.get? Register.mseccfg = some cfg)
    (f : BitVec 7) (hf : f = 0 ∨ f = 32) (d i j : BitVec 5) :
    run (ext_decode (encode f d i j)) s =
      .ok (if f = 0 then addResult d i j
        else .RTYPE (.Regidx j, .Regidx i, .Regidx d, .SUB)) s := by
  obtain ⟨h7, hj, hi, h3, hd, hop, hcb, hp, hl, hn⟩ := fields f d i j
  unfold ext_decode encdec_backwards
  -- Zicbop fails on the low 15 bits. Enabled NTL has priority over ADD.
  miss
  · simp only [hcb, Bool.and_false]
    rfl
  by_cases hint : f = 0 ∧ d = 0 ∧ i = 0 ∧ (j = 2 ∨ j = 3 ∨ j = 4 ∨ j = 5)
  · rcases hint with ⟨rfl, rfl, rfl, rfl | rfl | rfl | rfl⟩
    all_goals
      acceptOp
      · simp only [ntl_enabled]
        rfl
      · rfl
  miss
  · have h : (encdec_ntl_backwards_matches j && ((f == 0#7) && (d == 0 && i == 0))) = false := by
      apply Bool.eq_false_iff.mpr
      intro ht
      simp only [Bool.and_eq_true, beq_iff_eq, ntl_match] at ht
      exact hint ⟨ht.2.1, ht.2.2.1, ht.2.2.2, ht.1⟩
    simp only [hj, h7, hn, h]
    rfl
  -- PAUSE, LPAD and U-type. Zicfilp still reads the two registers.
  try refine pause ?_
  miss
  · try rw [pause_enabled, pure_bind]
    simp only [hp, Bool.and_false, Bool.false_eq_true,
      ↓reduceIte, hl, hop, reg_match]
    rw [run_bind_ok (lpad_read hm hc)]
    rfl
  -- JAL, JALR, branch, immediate and three shift-immediate forms.
  iterate 7
    miss
    · simp only [hop, reg_match, h3, Bool.and_false, Bool.true_and,
        BitVec.reduceBEq, Bool.false_eq_true, ↓reduceIte, run_pure]
  rcases hf with rfl | rfl
  · have ha : addResult d i j = .RTYPE (.Regidx j, .Regidx i, .Regidx d, .ADD) := by
      unfold addResult
      grind
    acceptOp
    · simp only [h7, h3, hop, hj, hi, hd, reg_match, reg, pure_bind, ha]
      rfl
    · rfl
  -- SUB follows ADD, SLT, SLTU, AND, OR, XOR, SLL and SRL.
  · iterate 8
      miss
      · simp only [h7, BitVec.reduceBEq, Bool.false_and, Bool.and_false, Bool.false_eq_true,
          ↓reduceIte, run_pure]
    acceptOp
    · simp only [h7, h3, hop, hj, hi, hd, reg_match, reg, pure_bind]
      rfl
    rfl

variable {s : State} {cfg : BitVec 64}

/-- Every register triple, including aliases and the four NTL encodings. -/
theorem decode_add
    (hm : s.regs.get? Register.cur_privilege = some Privilege.Machine)
    (hc : s.regs.get? Register.mseccfg = some cfg) (rd rs1 rs2 : BitVec 5) :
    run (ext_decode (encode 0 rd rs1 rs2)) s = .ok (addResult rd rs1 rs2) s :=
  decode_aux hm hc 0 (.inl rfl) rd rs1 rs2

/-- Start from any independent FETCH word satisfying the P0 mask. -/
theorem decode_word
    (hm : s.regs.get? Register.cur_privilege = some Privilege.Machine)
    (hc : s.regs.get? Register.mseccfg = some cfg)
    (w : BitVec 32) (h : w &&& 0xfe00707f = 0x33) :
    run (ext_decode w) s =
      .ok (addResult (w.extractLsb 11 7) (w.extractLsb 19 15) (w.extractLsb 24 20)) s := by
  have hd := decode_add hm hc (w.extractLsb 11 7) (w.extractLsb 19 15) (w.extractLsb 24 20)
  rw [reconstruct w h] at hd
  exact hd

theorem decode_sub
    (hm : s.regs.get? Register.cur_privilege = some Privilege.Machine)
    (hc : s.regs.get? Register.mseccfg = some cfg) (rd rs1 rs2 : BitVec 5) :
    run (ext_decode (encode 32 rd rs1 rs2)) s =
      .ok (.RTYPE (.Regidx rs2, .Regidx rs1, .Regidx rd, .SUB)) s :=
  decode_aux hm hc 32 (.inr rfl) rd rs1 rs2

theorem sub_not_add
    (hm : s.regs.get? Register.cur_privilege = some Privilege.Machine)
    (hc : s.regs.get? Register.mseccfg = some cfg) (rd rs1 rs2 : BitVec 5) :
    run (ext_decode (encode 32 rd rs1 rs2)) s ≠ .ok (addResult rd rs1 rs2) s := by
  rw [decode_sub hm hc]
  unfold addResult
  repeat' first | split | (intro e; cases e)

end SpinalLean.P5b
