import SpinalLeanRiscv.Execution

/-!
The effect of the generated Sail register write `wX_bits`, for every destination index and every state.

The statement uses Sail's own register read `rX_bits`. It does not name a register table.
-/

namespace SpinalLean.Riscv

open Sail.ArchSem LeanRV64D LeanRV64D.Functions

/-- `s'` is `s` after an instruction wrote `v` to `rd` and changed nothing else. -/
structure Wrote (rd : regidx) (v : BitVec 64) (s s' : State) : Prop where
  /-- A Sail read of the destination returns the value. -/
  destination : rd ≠ .Regidx 0#5 → run (rX_bits rd) s' = .ok v s'
  /-- A write to `x0` changes nothing. -/
  zero : rd = .Regidx 0#5 → s' = s
  /-- A Sail read of any other integer register returns the old value. -/
  others : ∀ r, r ≠ rd → ∀ x, run (rX_bits r) s = .ok x s → run (rX_bits r) s' = .ok x s'
  /-- At most one entry of the complete register map changes. The map also holds the PC and the CSRs. -/
  oneRegister : ∃ R, ∀ Q, Q ≠ R → s'.regs.get? Q = s.regs.get? Q
  mem : s'.mem = s.mem
  tags : s'.tags = s.tags
  cycleCount : s'.cycleCount = s.cycleCount
  sailOutput : s'.sailOutput = s.sailOutput

/-- The register map entry of an index. Only the proofs below use it. `x0` has no entry, so it gets an unrelated one. -/
private def entry (i : BitVec 5) : Register :=
  match i.toNat with
  | 0 => .PC
  | 1 => .x1 | 2 => .x2 | 3 => .x3 | 4 => .x4 | 5 => .x5 | 6 => .x6 | 7 => .x7 | 8 => .x8
  | 9 => .x9 | 10 => .x10 | 11 => .x11 | 12 => .x12 | 13 => .x13 | 14 => .x14 | 15 => .x15 | 16 => .x16
  | 17 => .x17 | 18 => .x18 | 19 => .x19 | 20 => .x20 | 21 => .x21 | 22 => .x22 | 23 => .x23 | 24 => .x24
  | 25 => .x25 | 26 => .x26 | 27 => .x27 | 28 => .x28 | 29 => .x29 | 30 => .x30
  | _ => .x31

private theorem entry_injective : ∀ i j, entry i = entry j → i = j := by decide

/-- Split a goal about the index `i` into one goal for each register, and close each one with `tac`. `h` names the bound of the index. -/
local macro "each_index " i:ident h:ident " => " tac:tacticSeq : tactic => `(tactic| (
  obtain ⟨⟨i, $h⟩⟩ := $i
  iterate 32 (rcases i with _ | i; · ($tac))
  exact absurd $h (by omega)))

/-- A Sail register read returns the entry of the register map and changes nothing. It fails if the entry is absent. -/
theorem run_readReg (R : Register) (s : State) :
    run (readReg R) s = match s.regs.get? R with | some x => .ok x s | none => .error .Unreachable s := by
  simp only [run, readReg, PreSail.readReg, interpretSailEffects, FreeM.liftM, interpretInstructionEffect]
  cases e : s.regs.get? R <;> simp [e] <;> rfl

private theorem read_index (i : BitVec 5) {s s' : State} (h : s'.regs.get? (entry i) = s.regs.get? (entry i))
    {x : BitVec 64} (hr : run (rX_bits (.Regidx i)) s = .ok x s) : run (rX_bits (.Regidx i)) s' = .ok x s' := by
  have key {R : Register} (h : s'.regs.get? R = s.regs.get? R) {x : RegisterType R}
      (hr : run (readReg R) s = .ok x s) : run (readReg R) s' = .ok x s' := by
    rw [run_readReg] at hr ⊢
    rw [h]
    cases e : s.regs.get? R <;> rw [e] at hr <;> cases hr
    rfl
  each_index i hn => first | exact key (R := entry ⟨⟨_, hn⟩⟩) h hr | (cases hr; rfl)

private theorem wrote_insert {i : BitVec 5} (hi : i ≠ 0#5) {v : BitVec 64} {s : State} {w : RegisterType (entry i)}
    (hd : run (rX_bits (.Regidx i)) { s with regs := s.regs.insert (entry i) w } =
      .ok v { s with regs := s.regs.insert (entry i) w }) :
    Wrote (.Regidx i) v s { s with regs := s.regs.insert (entry i) w } where
  destination _ := hd
  zero h := absurd (regidx.Regidx.inj h) hi
  others := by
    rintro ⟨j⟩ hj x hr
    refine read_index j ?_ hr
    have : entry i ≠ entry j := fun h => hj (congrArg _ (entry_injective _ _ h).symm)
    simp [Std.ExtDHashMap.get?_insert, this]
  oneRegister := ⟨entry i, fun Q hQ => by simp [Std.ExtDHashMap.get?_insert, hQ.symm]⟩
  mem := rfl
  tags := rfl
  cycleCount := rfl
  sailOutput := rfl

private theorem write_index (i : BitVec 5) (hi : i ≠ 0#5) (v : BitVec 64) (s : State) :
    ∃ w : RegisterType (entry i),
      run (wX_bits (.Regidx i) v) s = .ok () { s with regs := s.regs.insert (entry i) w } ∧
      run (rX_bits (.Regidx i)) { s with regs := s.regs.insert (entry i) w } =
        .ok v { s with regs := s.regs.insert (entry i) w } := by
  have key {R : Register} (w : RegisterType R) :
      run (readReg R) { s with regs := s.regs.insert R w } = .ok w { s with regs := s.regs.insert R w } := by
    rw [run_readReg]; simp
  each_index i hn => first | exact absurd rfl hi | exact ⟨v, rfl, key (R := entry ⟨⟨_, hn⟩⟩) v⟩

/-- The Sail register write always succeeds and writes exactly `rd`. -/
theorem write_ok (rd : regidx) (v : BitVec 64) (s : State) :
    ∃ s', run (wX_bits rd v) s = .ok () s' ∧ Wrote rd v s s' := by
  obtain ⟨i⟩ := rd
  by_cases hi : i = 0#5
  · subst hi
    exact ⟨s, rfl, fun h => absurd rfl h, fun _ => rfl, fun _ _ _ h => h, ⟨.PC, fun _ _ => rfl⟩, rfl, rfl, rfl, rfl⟩
  · obtain ⟨w, hw, hr⟩ := write_index i hi v s
    exact ⟨_, hw, wrote_insert hi hr⟩

/-- A clause that ends with `wX_bits rd v` and a normal retirement always succeeds and writes exactly `rd`. -/
theorem write_retires (rd : regidx) (v : BitVec 64) (s : State) :
    ∃ s', run (do wX_bits rd v; pure RETIRE_SUCCESS) s = .ok (.Retire_Success ()) s' ∧ Wrote rd v s s' := by
  obtain ⟨s', hw, h⟩ := write_ok rd v s
  exact ⟨s', by rw [run_bind_ok hw]; rfl, h⟩

end SpinalLean.Riscv
