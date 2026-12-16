import RvfiTrace

/-! Reset-first policy for one ordered RV2 lane. -/
namespace SpinalLean.RVFI.Reset

/-- The source epoch is independent evidence about the reported work.
    It is not an RVFI field or the epoch stamped by RV2 on append. -/
structure Observation (α : Type) where
  sample : Sample α
  sourceEpoch : Nat

inductive Error where
  | resetRequired
  | wrongEpoch (expected observed : Nat)
  | order (mismatch : OrderError)

variable {α : Type}

def check (s : State α) (x : Observation α) : Except Error (State α) :=
  if x.sample.reset then (step s x.sample).mapError Error.order
  else if s.epoch = 0 then .error .resetRequired
  else if x.sample.valid then
    if x.sourceEpoch = s.epoch then (step s x.sample).mapError Error.order
    else .error (.wrongEpoch s.epoch x.sourceEpoch)
  else (step s x.sample).mapError Error.order

def run (s : State α) : List (Observation α) → Except Error (State α)
  | [] => .ok s
  | x :: xs => do
    let t ← check s x
    run t xs

theorem before_reset (s : State α) (v : Bool) (r : Report α) (e : Nat) (h : s.epoch = 0) :
    check s ⟨⟨false, v, r⟩, e⟩ = .error .resetRequired := ite_eq_left h

theorem reset_cycle (s : State α) (v : Bool) (r : Report α) (e : Nat) :
    check s ⟨⟨true, v, r⟩, e⟩ =
      .ok ⟨if s.inReset then s.epoch else s.epoch + 1, true, 0, s.events⟩ := rfl

theorem enter (s : State α) (v : Bool) (r : Report α) (e : Nat) (h : s.inReset = false) :
    check s ⟨⟨true, v, r⟩, e⟩ = .ok ⟨s.epoch + 1, true, 0, s.events⟩ := by
  rw [reset_cycle, h]
  rfl

theorem first_reset (v : Bool) (r : Report α) (e : Nat) :
    check initial ⟨⟨true, v, r⟩, e⟩ = .ok ⟨1, true, 0, []⟩ := rfl

theorem held (epoch : Nat) (history : List (Event α)) (v : Bool) (r : Report α) (e : Nat) :
    check ⟨epoch, true, 0, history⟩ ⟨⟨true, v, r⟩, e⟩ =
      .ok ⟨epoch, true, 0, history⟩ := rfl

theorem idle (s : State α) (r : Report α) (e : Nat) (started : s.epoch ≠ 0) :
    check s ⟨⟨false, false, r⟩, e⟩ = .ok { s with inReset := false } :=
  ite_eq_right started

private theorem active (s : State α) (r : Report α) (e : Nat) (started : s.epoch ≠ 0) :
    check s ⟨⟨false, true, r⟩, e⟩ =
      if e = s.epoch then (step s ⟨false, true, r⟩).mapError Error.order
      else .error (.wrongEpoch s.epoch e) :=
  ite_eq_right started

theorem wrong_epoch (s : State α) (r : Report α) (e : Nat)
    (started : s.epoch ≠ 0) (wrong : e ≠ s.epoch) :
    check s ⟨⟨false, true, r⟩, e⟩ = .error (.wrongEpoch s.epoch e) :=
  (active s r e started).trans (ite_eq_right wrong)

theorem current (s : State α) (r : Report α) (started : s.epoch ≠ 0) :
    check s ⟨⟨false, true, r⟩, s.epoch⟩ =
      (step s ⟨false, true, r⟩).mapError Error.order :=
  (active s r s.epoch started).trans (ite_eq_left rfl)

/-- Derive the source epoch and the order from success. Neither is a premise. -/
theorem accept_exact (s t : State α) (r : Report α) (e : Nat) :
    check s ⟨⟨false, true, r⟩, e⟩ = .ok t ↔
      s.epoch ≠ 0 ∧ e = s.epoch ∧ r.order.toNat = s.nextOrder ∧
      t = ⟨s.epoch, false, s.nextOrder + 1, s.events ++ [⟨s.epoch, r⟩]⟩ := by
  constructor
  · intro ok
    have started : s.epoch ≠ 0 := by
      intro h
      exact nomatch ok.symm.trans (before_reset s true r e h)
    by_cases he : e = s.epoch
    · subst e
      rw [current s r started] at ok
      refine ⟨started, rfl, (valid_exact s t r).mp ?_⟩
      cases h : step s ⟨false, true, r⟩ with
      | error => rw [h] at ok; exact nomatch ok
      | ok => rw [h] at ok; exact congrArg Except.ok (Except.ok.inj ok)
    · exact nomatch ok.symm.trans (wrong_epoch s r e started he)
  · rintro ⟨started, rfl, order, rfl⟩
    rw [current s r started, valid_append s r order]
    rfl

/-- RV2 can accept the same bits after reset. The independent tag matters
    even if every payload field and the order match the fresh report. -/
theorem replay (s : State α) (r : Report α) (e : Nat)
    (older : e < s.epoch) (order : r.order.toNat = s.nextOrder) :
    step s ⟨false, true, r⟩ =
      .ok ⟨s.epoch, false, s.nextOrder + 1, s.events ++ [⟨s.epoch, r⟩]⟩ ∧
    check s ⟨⟨false, true, r⟩, e⟩ = .error (.wrongEpoch s.epoch e) :=
  ⟨valid_append s r order, wrong_epoch s r e (Nat.ne_of_gt (Nat.zero_lt_of_lt older))
    (Nat.ne_of_lt older)⟩

/-- The largest 64-bit order is legal. Its successor is a natural number. -/
theorem last_exact (s t : State α) (r : Report α) (e : Nat)
    (last : s.nextOrder = 2^64 - 1) :
    check s ⟨⟨false, true, r⟩, e⟩ = .ok t ↔
      s.epoch ≠ 0 ∧ e = s.epoch ∧ r.order = 0xffffffffffffffff#64 ∧
      t = ⟨s.epoch, false, 2^64, s.events ++ [⟨s.epoch, r⟩]⟩ := by
  refine Iff.trans (accept_exact s t r e) ?_
  rw [last]
  constructor
  · rintro ⟨started, he, ho, ht⟩
    exact ⟨started, he, BitVec.eq_of_toNat_eq ho, ht⟩
  · rintro ⟨started, he, ho, ht⟩
    exact ⟨started, he, congrArg BitVec.toNat ho, ht⟩

theorem exhausted (s : State α) (r : Report α) (started : s.epoch ≠ 0)
    (full : s.nextOrder = 2^64) :
    check s ⟨⟨false, true, r⟩, s.epoch⟩ = .error (.order ⟨2^64, r.order⟩) := by
  have mismatch : r.order.toNat ≠ s.nextOrder := by
    rw [full]
    exact Nat.ne_of_lt r.order.isLt
  rw [current s r started, reject_order s r mismatch, full]
  rfl

private theorem split_run {s t : State α} {x : Observation α} {xs : List (Observation α)}
    (ok : run s (x :: xs) = .ok t) :
    ∃ mid, check s x = .ok mid ∧ run mid xs = .ok t := by
  rw [run] at ok
  cases h : check s x with
  | error => rw [h] at ok; exact nomatch ok
  | ok mid => rw [h] at ok; exact ⟨mid, rfl, ok⟩

/-- No successful prefix can advance the counter beyond the end marker. -/
theorem bounded (s t : State α) (xs : List (Observation α))
    (bound : s.nextOrder ≤ 2^64) (ok : run s xs = .ok t) : t.nextOrder ≤ 2^64 := by
  induction xs generalizing s with
  | nil => exact (Except.ok.inj ok : s = t) ▸ bound
  | cons x xs ih =>
    obtain ⟨mid, edge, tail⟩ := split_run ok
    refine ih mid ?_ tail
    rcases x with ⟨⟨rst, v, r⟩, e⟩
    cases rst with
    | true =>
      rw [reset_cycle] at edge
      rw [← Except.ok.inj edge]
      exact Nat.zero_le _
    | false =>
      cases v with
      | false =>
        by_cases h : s.epoch = 0
        · exact nomatch edge.symm.trans (before_reset s false r e h)
        rw [idle s r e h] at edge
        rw [← Except.ok.inj edge]
        exact bound
      | true =>
        obtain ⟨_, _, order, rfl⟩ := (accept_exact s mid r e).mp edge
        change s.nextOrder < 2^64
        rw [← order]
        exact r.order.isLt

/-- Across any number of reset-free edges after exhaustion, only stalls
    can succeed. Even an order-zero report cannot extend this history. -/
theorem no_wrap (s t : State α) (xs : List (Observation α))
    (full : s.nextOrder = 2^64) (activeOnly : ∀ x ∈ xs, x.sample.reset = false)
    (ok : run s xs = .ok t) :
    t.nextOrder = 2^64 ∧ t.epoch = s.epoch ∧ t.events = s.events ∧
    ∀ x ∈ xs, x.sample.valid = false := by
  induction xs generalizing s with
  | nil =>
    obtain rfl : s = t := Except.ok.inj ok
    exact ⟨full, rfl, rfl, fun _ h => nomatch h⟩
  | cons x xs ih =>
    obtain ⟨mid, edge, tail⟩ := split_run ok
    have rst := activeOnly x List.mem_cons_self
    have rest := fun y hy => activeOnly y (List.mem_cons_of_mem x hy)
    rcases x with ⟨⟨resetBit, v, r⟩, e⟩
    change resetBit = false at rst
    subst resetBit
    cases v with
    | true =>
      have order := ((accept_exact s mid r e).mp edge).2.2.1
      exact absurd (order.trans full) (Nat.ne_of_lt r.order.isLt)
    | false =>
      by_cases h : s.epoch = 0
      · exact nomatch edge.symm.trans (before_reset s false r e h)
      rw [idle s r e h] at edge
      obtain rfl := Except.ok.inj edge
      obtain ⟨count, epoch, history, invalid⟩ := ih { s with inReset := false } full rest tail
      refine ⟨count, epoch, history, ?_⟩
      intro y hy
      cases hy with
      | head => rfl
      | tail _ mem => exact invalid y mem

private theorem extend {s t : State α} {xs : List (Observation α)}
    (ok : run s xs = .ok t) (x : Observation α) :
    run s (xs ++ [x]) = check t x := by
  induction xs generalizing s with
  | nil =>
    have h : s = t := Except.ok.inj ok
    subst t
    change run s [x] = _
    rw [run]
    cases check s x <;> rfl
  | cons y ys ih =>
    obtain ⟨mid, edge, tail⟩ := split_run ok
    rw [List.cons_append, run, edge]
    exact ih tail

/-- The upper bound is tight. Build a reset-first witness for each count,
    including 2^64, without enumerating the reports during proof checking. -/
theorem reachable_count (payload : α) (n : Nat) (limit : n ≤ 2^64) :
    ∃ (xs : List (Observation α)) (t : State α),
      run initial xs = .ok t ∧ t.epoch = 1 ∧ t.nextOrder = n := by
  induction n with
  | zero =>
    exact ⟨[⟨⟨true, false, ⟨0, false, payload⟩⟩, 0⟩], ⟨1, true, 0, []⟩, rfl, rfl, rfl⟩
  | succ n ih =>
    obtain ⟨xs, s, ok, epoch, count⟩ := ih (Nat.le_of_succ_le limit)
    let r : Report α := ⟨BitVec.ofNatLT n limit, false, payload⟩
    let x : Observation α := ⟨⟨false, true, r⟩, s.epoch⟩
    refine ⟨xs ++ [x], ⟨s.epoch, false, s.nextOrder + 1, s.events ++ [⟨s.epoch, r⟩]⟩,
      ?_, epoch, congrArg Nat.succ count⟩
    rw [extend ok x]
    exact (accept_exact s _ r s.epoch).mpr
      ⟨by rw [epoch]; decide, rfl, count.symm, rfl⟩

end SpinalLean.RVFI.Reset
