import RvfiTrace

/-! Two RVFI lanes share one reset and one architectural order counter. -/
namespace SpinalLean.RVFI.Lanes

structure Lane (α : Type) where
  valid : Bool
  report : Report α

inductive MergeError where
  | duplicate (order : BitVec 64)
  | order (mismatch : OrderError)

variable {α : Type}

private def retire (s : State α) (r : Report α) :=
  (step s ⟨false, true, r⟩).mapError MergeError.order

private def pair (s : State α) (a b : Report α) : Except MergeError (State α) := do
  let mid ← retire s a
  retire mid b

/-- Reset once per cycle. Compare orders only when both lanes are valid.
    Either failure rejects the whole cycle, with no partial successor. -/
def merge (s : State α) (rst : Bool) (lo hi : Lane α) : Except MergeError (State α) :=
  if rst then
    (step s ⟨true, lo.valid, lo.report⟩).mapError MergeError.order
  else match lo.valid, hi.valid with
    | false, false => (step s ⟨false, false, lo.report⟩).mapError MergeError.order
    | true, false => retire s lo.report
    | false, true => retire s hi.report
    | true, true =>
      if lo.report.order.toNat < hi.report.order.toNat then pair s lo.report hi.report
      else if hi.report.order.toNat < lo.report.order.toNat then pair s hi.report lo.report
      else .error (.duplicate lo.report.order)

theorem reset_cycle (s : State α) (lo hi : Lane α) :
    merge s true lo hi =
      .ok ⟨if s.inReset then s.epoch else s.epoch + 1, true, 0, s.events⟩ := rfl

theorem idle (s : State α) (a b : Report α) :
    merge s false ⟨false, a⟩ ⟨false, b⟩ = .ok { s with inReset := false } := rfl

private theorem retire_exact (s t : State α) (r : Report α) :
    retire s r = .ok t ↔
      r.order.toNat = s.nextOrder ∧
      t = ⟨s.epoch, false, s.nextOrder + 1, s.events ++ [⟨s.epoch, r⟩]⟩ := by
  refine Iff.trans ?_ (valid_exact s t r)
  unfold retire
  cases step s ⟨false, true, r⟩ with
  | ok => constructor <;> intro h <;> exact congrArg Except.ok (Except.ok.inj h)
  | error => constructor <;> intro h <;> exact nomatch h

theorem low_exact (s t : State α) (a b : Report α) :
    merge s false ⟨true, a⟩ ⟨false, b⟩ = .ok t ↔
      a.order.toNat = s.nextOrder ∧
      t = ⟨s.epoch, false, s.nextOrder + 1, s.events ++ [⟨s.epoch, a⟩]⟩ :=
  retire_exact s t a

theorem high_exact (s t : State α) (a b : Report α) :
    merge s false ⟨false, a⟩ ⟨true, b⟩ = .ok t ↔
      b.order.toNat = s.nextOrder ∧
      t = ⟨s.epoch, false, s.nextOrder + 1, s.events ++ [⟨s.epoch, b⟩]⟩ :=
  retire_exact s t b

/-- The entire suffix consists of these two reports, traps and payloads included. -/
def Consecutive (s t : State α) (a b : Report α) : Prop :=
  a.order.toNat = s.nextOrder ∧ b.order.toNat = s.nextOrder + 1 ∧
  t = ⟨s.epoch, false, s.nextOrder + 2, s.events ++ [⟨s.epoch, a⟩, ⟨s.epoch, b⟩]⟩

-- Keep the append proof independent of propositional extensionality.
private theorem append_two {β : Type} (xs : List β) (a b : β) :
    (xs ++ [a]) ++ [b] = xs ++ [a, b] := by
  induction xs with
  | nil => rfl
  | cons x _ ih => exact congrArg (List.cons x) ih

private theorem pair_exact (s t : State α) (a b : Report α) :
    pair s a b = .ok t ↔ Consecutive s t a b := by
  unfold pair
  constructor
  · intro accepted
    cases h : retire s a with
    | error =>
      rw [h] at accepted
      exact nomatch accepted
    | ok mid =>
      rw [h] at accepted
      obtain ⟨ha, rfl⟩ := (retire_exact s mid a).mp h
      obtain ⟨hb, ht⟩ := (retire_exact _ t b).mp accepted
      refine ⟨ha, hb, ?_⟩
      dsimp only at ht
      rw [append_two] at ht
      exact ht
  · rintro ⟨ha, hb, rfl⟩
    rw [(retire_exact s _ a).mpr ⟨ha, rfl⟩]
    apply (retire_exact _ _ b).mpr
    refine ⟨hb, ?_⟩
    dsimp only
    rw [append_two]

private theorem Consecutive.lt {s t : State α} {a b : Report α} (h : Consecutive s t a b) :
    a.order.toNat < b.order.toNat := by
  rw [h.1, h.2.1]
  exact Nat.lt_succ_self _

/-- Exactly the two architectural permutations. No assumption about lane priority,
    incoming history, payload equality, or either trap flag is needed. -/
theorem both_exact (s t : State α) (a b : Report α) :
    merge s false ⟨true, a⟩ ⟨true, b⟩ = .ok t ↔
      Consecutive s t a b ∨ Consecutive s t b a := by
  change (if a.order.toNat < b.order.toNat then pair s a b
          else if b.order.toNat < a.order.toNat then pair s b a
          else .error (.duplicate a.order)) = .ok t ↔ _
  constructor
  · intro accepted
    split at accepted
    · exact .inl ((pair_exact s t a b).mp accepted)
    · split at accepted
      · exact .inr ((pair_exact s t b a).mp accepted)
      · exact nomatch accepted
  · rintro (h | h)
    · rw [ite_eq_left h.lt]
      exact (pair_exact s t a b).mpr h
    · rw [ite_eq_right (Nat.lt_asymm h.lt), ite_eq_left h.lt]
      exact (pair_exact s t b a).mpr h

theorem reject_duplicate (s : State α) (a b : Report α) (h : a.order = b.order) :
    merge s false ⟨true, a⟩ ⟨true, b⟩ = .error (.duplicate a.order) := by
  have eq := congrArg BitVec.toNat h
  have neither : ¬a.order.toNat < b.order.toNat := by rw [eq]; exact Nat.lt_irrefl _
  have reverse : ¬b.order.toNat < a.order.toNat := by rw [eq]; exact Nat.lt_irrefl _
  exact (ite_eq_right neither).trans (ite_eq_right reverse)

end SpinalLean.RVFI.Lanes
