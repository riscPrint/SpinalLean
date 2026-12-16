import AddProgress

/-! P0 READY and REPEAT on one V0 run and one continuing reference. -/
namespace SpinalLean.RVFI.Add.Recurrent
open Progress

variable {H : Type} {m : Machine H} {s : Schedule}

/-- A sufficient local check. While declining an offer, the machine cannot
    increase its rank and must reduce it on a grant. This also checks refusals
    while busy. No schedule, reference, or future sample is an input. -/
structure ReadyRank (m : Machine H) where
  rank : H → Nat
  decline : ∀ h pc w g y, m.step h (.active true pc w g) y →
    y.output.ready = false →
    rank y.next ≤ rank h ∧ (g = true → rank y.next < rank h)

def current (b : Boundary) : Ticket :=
  ⟨b.trace.epoch, b.trace.nextOrder, b.config.request b.trace.nextOrder⟩

def Idle (r : Run m s) (ref : Nat → Boundary) (t : Nat) : Prop :=
  count r t = (ref t).trace.nextOrder ∧ (ref t).trace.nextOrder < (ref t).config.demand

/-- The first handshake is for the original request. -/
def Accepts (r : Run m s) (ref : Nat → Boundary) (t : Nat) : Prop :=
  ∃ u, t ≤ u ∧ Handshake r u ∧ ticketAt r ref u = current (ref t) ∧
    ∀ i, t ≤ i → i < u → ¬ Handshake r i ∧ (r.output i).valid = false

def Ready (r : Run m s) (ref : Nat → Boundary) : Prop :=
  ∀ t, s.FairFrom t → Idle r ref t → Accepts r ref t

def Complete (r : Run m s) (ref : Nat → Boundary) (t : Nat) : Prop :=
  ∃ u, t < u ∧ (ref u).trace.nextOrder = (ref t).config.demand ∧
    count r u = (ref t).config.demand ∧ (ref u).pending = none

def Repeat (r : Run m s) (ref : Nat → Boundary) : Prop :=
  ∀ t, s.FairFrom t → (ref t).trace.nextOrder < (ref t).config.demand →
    Retires r ref t (current (ref t)) ∧ Complete r ref t

variable {r : Run m s} {ref : Nat → Boundary} {t u : Nat}

-- Keep the distance witness independent of subtraction and propext.
private theorem offset (le : t ≤ u) : ∃ d, u = t + d := by
  induction le with
  | refl => exact ⟨0, rfl⟩
  | step _ ih =>
    obtain ⟨d, rfl⟩ := ih
    exact ⟨d+1, rfl⟩

private theorem suffix (fair : s.FairFrom t) (le : t ≤ u) : s.FairFrom u :=
  ⟨fun _ h => fair.1 _ (Nat.le_trans le h), fun _ h => fair.2 _ (Nat.le_trans le h)⟩

private theorem related (safe : Matches r ref) (fair : s.FairFrom t) :
    Related m (r.state t) (count r t) (ref t) := by
  cases t with
  | zero => exact nomatch s.starts.symm.trans (fair.1 0 (Nat.le_refl _))
  | succ i => exact (safe.2 i).2

private theorem stable (safe : Matches r ref) (fair : s.FairFrom t) (le : t ≤ u) :
    (ref u).config = (ref t).config := by
  induction le with
  | refl => rfl
  | @step i lo ih =>
    have adv := (safe.2 i).1
    exact adv.2.1.trans ((adv.2.2.2.1 (fair.1 i lo)).symm.trans ih)

private theorem offered (safe : Matches r ref) (fair : s.FairFrom t) (idle : Idle r ref t) :
    (s.edge t).offer (count r t) = true := by
  have active := fair.1 t (Nat.le_refl _)
  rw [Edge.offer, active, ← (safe.2 t).1.2.2.2.1 active, idle.1, decide_eq_true idle.2]
  rfl

/-- Safety rules out an event before acceptance. The same ticket and offer
    survive the stall, including when a grant goes unused. -/
private theorem refused (safe : Matches r ref) (fair : s.FairFrom t) (idle : Idle r ref t)
    (low : (r.output t).ready = false) :
    (r.output t).valid = false ∧ Idle r ref (t+1) ∧ current (ref (t+1)) = current (ref t) := by
  have active := fair.1 t (Nat.le_refl _)
  have empty : (ref t).pending = none := by
    have rel := (related safe fair).2.2.2.2
    cases slot : (ref t).pending with
    | none => rfl
    | some p =>
      rw [slot] at rel
      exact False.elim (Nat.succ_ne_self _ (rel.1.symm.trans idle.1))
  have adv := (safe.2 t).1.2.2.2.2
  have trace := (safe.2 t).1.1
  unfold observe at adv
  rw [active, low, Bool.and_false, empty] at adv
  rw [active] at trace
  cases valid : (r.output t).valid with
  | true => rw [valid] at adv; exact nomatch adv.1
  | false =>
    rw [valid] at trace
    have same := (Except.ok.inj trace).symm
    have cfg := stable safe fair (Nat.le_succ t)
    have held : count r (t+1) = count r t := by
      change (s.edge t).nextCount (count r t) (r.output t).ready = _
      rw [Edge.nextCount, active, low, Bool.and_false]
      rfl
    refine ⟨rfl, ?_, ?_⟩
    · unfold Idle
      rw [held, same, cfg]
      exact idle
    · unfold current
      rw [same, cfg]

private theorem prepend (low : (r.output t).ready = false) (quiet : (r.output t).valid = false)
    (same : current (ref (t+1)) = current (ref t)) (rest : Accepts r ref (t+1)) :
    Accepts r ref t := by
  obtain ⟨u, le, take, ticket, before⟩ := rest
  refine ⟨u, Nat.le_of_succ_le le, take, ticket.trans same, fun i lo hi => ?_⟩
  rcases Nat.eq_or_lt_of_le lo with eq | lt
  · subst i
    refine ⟨?_, quiet⟩
    unfold Handshake
    rw [low, Bool.and_false]
    exact fun h => nomatch h
  · exact before i lt hi

private theorem attempt (L : ReadyRank m) (safe : Matches r ref)
    (fair : s.FairFrom t) (idle : Idle r ref t)
    (retry : Idle r ref (t+1) → L.rank (r.state (t+1)) ≤ L.rank (r.state t) →
      ((s.edge t).grant = true → L.rank (r.state (t+1)) < L.rank (r.state t)) →
      Accepts r ref (t+1)) : Accepts r ref t := by
  have offer := offered safe fair idle
  have active := fair.1 t (Nat.le_refl _)
  cases now : (r.output t).ready with
  | true =>
    refine ⟨t, Nat.le_refl _, ?_, ?_, fun _ lo hi => False.elim (Nat.not_lt_of_ge lo hi)⟩
    · rw [Handshake, offer, now]; rfl
    · rw [ticketAt, current, idle.1, (safe.2 t).1.2.2.2.1 active]
  | false =>
    obtain ⟨quiet, next, same⟩ := refused safe fair idle now
    have step := r.steps t
    rw [driveAt, Edge.drive, active, offer] at step
    have drop := L.decline _ _ _ _ _ step now
    exact prepend now quiet same (retry next drop.1 drop.2)

/-- Use the distance to one external grant inside the induction on rank.
    A handshake can also occur before that grant. -/
theorem ready (L : ReadyRank m) (safe : Matches r ref) : Ready r ref := by
  intro t fair idle
  suffices ∀ n, L.rank (r.state t) ≤ n → Accepts r ref t from this _ (Nat.le_refl _)
  intro n
  induction n using Nat.strongRecOn generalizing t with
  | ind n lower =>
    obtain ⟨u, le, grant⟩ := fair.2 t (Nat.le_refl _)
    obtain ⟨d, rfl⟩ := offset le
    clear le
    induction d generalizing t
    all_goals
      intro bound
      apply attempt L safe fair idle
      intro next weak strict
      have rest := suffix fair (Nat.le_succ t)
    case zero =>
      exact lower _ (Nat.lt_of_lt_of_le (strict grant) bound) _ rest next (Nat.le_refl _)
    case succ d ih =>
      rw [← Nat.add_assoc, Nat.add_right_comm t d 1] at grant
      exact ih _ rest next grant (Nat.le_trans weak bound)

/-- The very next event is for the current reference order, even when
    the request is still waiting for its first handshake. -/
theorem nextEvent (accept : Ready r ref) (finish : Retire r ref) (safe : Matches r ref)
    (fair : s.FairFrom t) (more : (ref t).trace.nextOrder < (ref t).config.demand) :
    Retires r ref t (current (ref t)) := by
  have slot := (related safe fair).2.2.2.2
  cases pending : (ref t).pending with
  | some p =>
    rw [pending] at slot
    apply (finish t fair).2 _ p.serviced
    refine ⟨rfl, ?_⟩
    change (ref t).pending = some ⟨(ref t).trace.epoch,
      (ref t).config.request (ref t).trace.nextOrder, p.serviced⟩
    rw [pending, ← slot.2.1, ← slot.2.2]
  | none =>
    rw [pending] at slot
    obtain ⟨u, le, take, ticket, quiet⟩ := accept t fair ⟨slot, more⟩
    have done := (finish u (suffix fair le)).1 take
    rw [ticket] at done
    obtain ⟨v, uv, event, before⟩ := done
    refine ⟨v, Nat.le_trans le uv, event, fun i lo hi => ?_⟩
    rcases Nat.lt_or_ge i u with lt | ge
    · exact (quiet i lo lt).2
    · exact before i ge hi

/-- Restart at the boundary after each event. The original epoch's finite
    demand is unchanged. No bound on the number of edges is required. -/
theorem complete (accept : Ready r ref) (finish : Retire r ref) (safe : Matches r ref)
    (fair : s.FairFrom t) (more : (ref t).trace.nextOrder < (ref t).config.demand) :
    Complete r ref t := by
  obtain ⟨n, left⟩ := offset more
  clear more
  induction n generalizing t
  all_goals
    have more : (ref t).trace.nextOrder < (ref t).config.demand := by
      rw [left]
      exact Nat.le_add_right _ _
    obtain ⟨u, le, event, _prior⟩ := nextEvent accept finish safe fair more
    have after := event.2.2.2.2.2.2.2
    have empty := after.1
    have order : (ref (u+1)).trace.nextOrder = (ref t).trace.nextOrder + 1 := after.2.1
    have later := Nat.lt_succ_of_le le
    have rest := suffix fair (Nat.le_of_lt later)
    have cfg := stable safe fair (Nat.le_of_lt later)
  case zero =>
    have slot := (related safe rest).2.2.2.2
    rw [empty] at slot
    have last := order.trans left.symm
    exact ⟨u+1, later, last, Eq.trans slot last, empty⟩
  case succ n ih =>
    have remaining : (ref (u+1)).config.demand = (ref (u+1)).trace.nextOrder.succ + n := by
      rw [cfg, left, order, Nat.add_succ, Nat.succ_add ((ref t).trace.nextOrder + 1) n]
    obtain ⟨v, lt, last, countEq, clearSlot⟩ := ih rest remaining
    rw [cfg] at last countEq
    exact ⟨v, Nat.lt_trans later lt, last, countEq, clearSlot⟩

/-- A target may prove readiness and retirement using reachable-state invariants. -/
theorem repeat_of_progress (accept : Ready r ref) (finish : Retire r ref)
    (safe : Matches r ref) : Repeat r ref :=
  fun _ fair more => ⟨nextEvent accept finish safe fair more, complete accept finish safe fair more⟩

theorem recurrent (L : ReadyRank m) (P : Local m) (safe : Matches r ref) :
    Ready r ref ∧ Retire r ref ∧ Repeat r ref := by
  have accept := ready L safe
  have finish := retire P safe
  exact ⟨accept, finish, repeat_of_progress accept finish safe⟩

end SpinalLean.RVFI.Add.Recurrent
