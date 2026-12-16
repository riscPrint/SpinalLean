import AddStart

/-! P0 RETIRE. Keep safety, the local machine checks and external fairness separate. -/
namespace SpinalLean.RVFI.Add.Progress

variable {H : Type} {m : Machine H} {s : Schedule}

abbrev count (r : Run m s) := accepted s fun i => (r.output i).ready

def Handshake (r : Run m s) (t : Nat) : Prop :=
  ((s.edge t).offer (count r t) && (r.output t).ready) = true

/-- A proof about single hardware steps only. No schedule or future output
    is available. Once service is latched, even a grant-low stall costs rank. -/
structure Local (m : Machine H) where
  tracks : H → Bool → Prop
  rank : H → Nat
  capture : ∀ h offer pc w g y, m.step h (.active offer pc w g) y →
    (offer && y.output.ready) = true → y.output.valid = false → tracks y.next g
  retain : ∀ h offer pc w g y b, m.step h (.active offer pc w g) y →
    tracks h b → y.output.valid = false →
    tracks y.next (b || g) ∧ (b = true → rank y.next < rank h)

structure Ticket where
  epoch : Nat
  order : Nat
  request : Request

def Ticket.pending (q : Ticket) (b : Bool) : Pending := ⟨q.epoch, q.request, b⟩

def PendingAt (ref : Nat → Boundary) (t : Nat) (q : Ticket) (b : Bool) : Prop :=
  (ref t).trace.nextOrder = q.order ∧ (ref t).pending = some (q.pending b)

/-- Check identity against the original ticket, not the current offer.
    Include the entire V0 effect and the actual RV2 history update. -/
def EventAt (r : Run m s) (ref : Nat → Boundary) (t : Nat) (q : Ticket) : Prop :=
  let o := r.output t
  let old := ref t
  let next := ref (t+1)
  (s.edge t).reset = false ∧ o.valid = true ∧ old.trace.epoch = q.epoch ∧
  o.report.order.toNat = q.order ∧ o.report.payload.pc_rdata = q.request.address ∧
  o.report.payload.insn = q.request.word ∧ Effect old.arch next.arch q.request.word o.report ∧
  next.pending = none ∧ next.trace.nextOrder = q.order + 1 ∧
  next.trace.events = old.trace.events ++ [⟨q.epoch, o.report⟩]

def Retires (r : Run m s) (ref : Nat → Boundary) (t : Nat) (q : Ticket) : Prop :=
  ∃ u, t ≤ u ∧ EventAt r ref u q ∧ ∀ i, t ≤ i → i < u → (r.output i).valid = false

variable {r : Run m s} {ref : Nat → Boundary} {t : Nat} {q : Ticket} {b : Bool}

private theorem later (silent : (r.output t).valid = false)
    (rest : Retires r ref (t+1) q) : Retires r ref t q := by
  obtain ⟨u, le, event, prior⟩ := rest
  refine ⟨u, Nat.le_of_succ_le le, event, fun i lo hi => ?_⟩
  rcases Nat.eq_or_lt_of_le lo with eq | lt
  · exact eq ▸ silent
  · exact prior i lt hi

private theorem drive_active (e : Edge) (a : Nat) (active : e.reset = false) :
    ∃ pc w, e.drive a = .active (e.offer a) pc w e.grant := by
  rw [Edge.drive, active]
  cases e.offer a
  · exact ⟨0, 0, rfl⟩
  · exact ⟨_, _, rfl⟩

/-- Derive correspondence even for a request that predates the fair suffix.
    The induction covers resets, arbitrarily long grant gaps and earlier events. -/
theorem tracked (L : Local m) (safe : Matches r ref) (t : Nat) (p : Pending)
    (held : (ref t).pending = some p) : L.tracks (r.state t) p.serviced := by
  induction t generalizing p with
  | zero => rw [safe.1.2] at held; cases held
  | succ t ih =>
    have adv := (safe.2 t).1.2.2.2.2
    unfold observe at adv
    cases active : (s.edge t).reset with
    | true =>
      rw [active] at adv
      exact nomatch adv.2.symm.trans held
    | false =>
      cases v : (r.output t).valid with
      | true =>
        rw [active, v] at adv
        exact nomatch adv.2.1.symm.trans held
      | false =>
        rw [active, v] at adv
        have step := r.steps t
        obtain ⟨pc, w, drive⟩ := drive_active (s.edge t) (count r t) active
        rw [driveAt, drive] at step
        have post := held.symm.trans adv.2
        cases take : ((s.edge t).offer (count r t) && (r.output t).ready) with
        | true =>
          rw [take] at post
          cases Option.some.inj post
          exact L.capture _ _ _ _ _ _ step take v
        | false =>
          rw [take] at post
          cases prior : (ref t).pending with
          | none => rw [prior] at post; cases post
          | some old =>
            rw [prior] at post
            cases Option.some.inj post
            exact (L.retain _ _ _ _ _ _ _ step (ih old prior) v).1

/-- The work entering service on this edge, before combining the grant. -/
private def Input (r : Run m s) (ref : Nat → Boundary) (t : Nat) (q : Ticket)
    (b : Bool) : Prop :=
  (ref t).trace.nextOrder = q.order ∧
  (if (s.edge t).offer (count r t) && (r.output t).ready then
    some (Pending.mk (ref t).trace.epoch ((s.edge t).epoch.request (count r t)) false)
   else (ref t).pending) = some (q.pending b)

private theorem entering (safe : Matches r ref) (held : PendingAt ref t q b) :
    Input r ref t q b := by
  refine ⟨held.1, ?_⟩
  split
  · next take => exact nomatch held.2.symm.trans ((safe.2 t).1.2.2.1 take)
  · exact held.2

private theorem edge (safe : Matches r ref) (active : (s.edge t).reset = false)
    (work : Input r ref t q b) :
    EventAt r ref t q ∨
    ((r.output t).valid = false ∧ PendingAt ref (t+1) q (b || (s.edge t).grant)) := by
  have trace := (safe.2 t).1.1
  have adv := (safe.2 t).1.2.2.2.2
  unfold observe at adv
  rw [active, work.2] at adv
  rw [active] at trace
  cases v : (r.output t).valid with
  | false =>
    rw [v] at adv trace
    have same := Except.ok.inj trace
    exact .inr ⟨rfl, (congrArg State.nextOrder same.symm).trans work.1, adv.2⟩
  | true =>
    rw [v] at adv trace
    have id := Option.some.inj adv.1
    have epoch : (ref t).trace.epoch = q.epoch := congrArg Pending.epoch id.symm
    have req : q.request =
        ⟨(ref t).arch.pc, (ref t).config.image.fetch (ref t).arch.pc⟩ :=
      congrArg Pending.request id
    obtain ⟨order, next⟩ := (valid_exact _ _ _).mp trace
    have effect := adv.2.2
    refine .inl ⟨active, v, epoch, order.trans work.1, ?_, ?_, ?_, adv.2.1, ?_, ?_⟩
    · obtain ⟨_, _, _, _, _, _, _, _, _, _, _, _, _, _, pc, _⟩ := effect
      rw [req]
      exact pc
    · rw [req]; exact effect.2.1
    · rw [req]; exact effect
    · rw [next, ← work.1]
    · rw [next, ← epoch]

/-- No further grant is needed once service is remembered. -/
theorem serviced (L : Local m) (safe : Matches r ref)
    (active : ∀ i, t ≤ i → (s.edge i).reset = false)
    (held : PendingAt ref t q true) : Retires r ref t q := by
  suffices ∀ n, L.rank (r.state t) ≤ n → Retires r ref t q from this _ (Nat.le_refl _)
  intro n
  induction n generalizing t
  all_goals
    intro bound
    have now := active t (Nat.le_refl _)
    rcases edge safe now (entering safe held) with event | ⟨silent, next⟩
    · exact ⟨t, Nat.le_refl _, event, fun _ lo hi => False.elim (Nat.not_lt_of_ge lo hi)⟩
    obtain ⟨pc, w, drive⟩ := drive_active (s.edge t) (count r t) now
    have step := r.steps t
    rw [driveAt, drive] at step
    have drop := (L.retain _ _ _ _ _ _ _ step (tracked L safe t _ held.2) silent).2 rfl
    have smaller := Nat.lt_of_lt_of_le drop bound
  case zero => exact False.elim (Nat.not_lt_zero _ smaller)
  case succ n ih =>
    exact later silent (ih (fun i h => active i (Nat.le_of_succ_le h)) next
      (Nat.le_of_lt_succ smaller))

/-- Wait up to any promised grant. An earlier grant can also discharge the request. -/
private theorem byGrant (L : Local m) (safe : Matches r ref)
    (active : ∀ i, t ≤ i → (s.edge i).reset = false)
    (held : PendingAt ref t q b) (d : Nat) (grant : (s.edge (t+d)).grant = true) :
    Retires r ref t q := by
  induction d generalizing t b
  all_goals
    rcases edge safe (active t (Nat.le_refl _)) (entering safe held) with event | ⟨v, next⟩
    · exact ⟨t, Nat.le_refl _, event, fun _ lo hi => False.elim (Nat.not_lt_of_ge lo hi)⟩
    apply later v
    have rest := fun i (h : t+1 ≤ i) => active i (Nat.le_of_succ_le h)
  case zero =>
    change (s.edge t).grant = true at grant
    rw [grant, Bool.or_true] at next
    exact serviced L safe rest next
  case succ d ih =>
    rw [← Nat.add_assoc, Nat.add_right_comm t d 1] at grant
    exact ih rest next grant

theorem pending (L : Local m) (safe : Matches r ref) (fair : s.FairFrom t)
    (held : PendingAt ref t q b) : Retires r ref t q := by
  obtain ⟨u, le, grant⟩ := fair.2 t (Nat.le_refl _)
  have offset : ∃ d, u = t + d := by
    clear grant
    induction le with
    | refl => exact ⟨0, rfl⟩
    | step _ ih =>
      obtain ⟨d, rfl⟩ := ih
      exact ⟨d+1, rfl⟩
  obtain ⟨d, rfl⟩ := offset
  exact byGrant L safe fair.1 held d grant

def ticketAt (r : Run m s) (ref : Nat → Boundary) (t : Nat) : Ticket :=
  ⟨(ref t).trace.epoch, count r t, (s.edge t).epoch.request (count r t)⟩

/-- Allow the handshake, grant and event on the same edge. The order is
    the handshake index, including after earlier retirements. -/
theorem handshake (L : Local m) (safe : Matches r ref) (fair : s.FairFrom t)
    (take : Handshake r t) : Retires r ref t (ticketAt r ref t) := by
  have now := fair.1 t (Nat.le_refl _)
  have order : (ref t).trace.nextOrder = count r t := by
    cases t with
    | zero => exact nomatch s.starts.symm.trans now
    | succ i =>
      have rel := (safe.2 i).2.2.2.2.2
      rw [(safe.2 (i+1)).1.2.2.1 take] at rel
      exact Eq.symm rel
  have work : Input r ref t (ticketAt r ref t) false := by
    refine ⟨order, ?_⟩
    unfold Handshake at take
    rw [take]
    rfl
  rcases edge safe now work with event | ⟨v, next⟩
  · exact ⟨t, Nat.le_refl _, event, fun _ lo hi => False.elim (Nat.not_lt_of_ge lo hi)⟩
  exact later v (pending L safe ⟨fun i h => fair.1 i (Nat.le_of_succ_le h),
    fun i h => fair.2 i (Nat.le_of_succ_le h)⟩ next)

/-- P0 RETIRE at every fair boundary. No readiness premise or conclusion. -/
def Retire (r : Run m s) (ref : Nat → Boundary) : Prop :=
  ∀ t, s.FairFrom t →
    (Handshake r t → Retires r ref t (ticketAt r ref t)) ∧
    (∀ q b, PendingAt ref t q b → Retires r ref t q)

theorem retire (L : Local m) (safe : Matches r ref) : Retire r ref :=
  fun _ fair => ⟨handshake L safe fair, fun _ _ => pending L safe fair⟩

end SpinalLean.RVFI.Add.Progress
