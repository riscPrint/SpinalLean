import RvfiLanes

/-! A one-entry reorder buffer for a single post-reset epoch. -/
namespace SpinalLean.RVFI.Buffer

open Lanes

inductive Cycle (α : Type) where
  | reset
  | idle
  | arrival (sourceEpoch : Nat) (report : Report α)

inductive Slot (α : Type) where
  | empty
  | pending (report : Report α) (waited : Bool)

structure Machine (α : Type) where
  retired : State α
  slot : Slot α

inductive Fault where
  | reset
  | wrongEpoch (observed : Nat)
  | stale (expected observed : Nat)
  | duplicate (observed : Nat)
  | overflow (expected observed : Nat)
  | timeout (missing : Nat)
  | unfinished (missing : Nat)
  | count (expected actual : Nat)
  | merge (cause : MergeError)

variable {α : Type}

def start : Machine α := ⟨⟨1, false, 0, []⟩, .empty⟩

/-- Enter epoch one with reset, then release into an idle cycle. -/
theorem startup (a b : Lane α) :
    (do let s ← merge initial true a b
        merge s false ⟨false, a.report⟩ ⟨false, b.report⟩) =
      .ok (start : Machine α).retired := rfl

/-- Supply the missing report on the low lane. RV2a checks both orders and
    appends the pair atomically when the high lane holds a deferred report. -/
private def drain (s : State α) (r : Report α) (hi : Lane α) : Except Fault (Machine α) :=
  match merge s false ⟨true, r⟩ hi with
  | .ok t => .ok ⟨t, .empty⟩
  | .error cause => .error (.merge cause)

private def push (s : State α) (slot : Slot α) (r : Report α) : Except Fault (Machine α) :=
  let n := r.order.toNat
  if n < s.nextOrder then .error (.stale s.nextOrder n)
  else if n = s.nextOrder then
    match slot with
    | .empty => drain s r ⟨false, r⟩
    | .pending p _ => drain s r ⟨true, p⟩
  else
    match slot with
    | .empty =>
      if n = s.nextOrder + 1 then .ok ⟨s, .pending r false⟩
      else .error (.overflow s.nextOrder n)
    | .pending p _ =>
      if n = p.order.toNat then .error (.duplicate n)
      else .error (.overflow s.nextOrder n)

def tick (m : Machine α) : Cycle α → Except Fault (Machine α)
  | .reset => .error .reset
  | .idle =>
    match m.slot with
    | .empty => .ok m
    | .pending p false => .ok ⟨m.retired, .pending p true⟩
    | .pending _ true => .error (.timeout m.retired.nextOrder)
  | .arrival e r =>
    if e = 1 then push m.retired m.slot r else .error (.wrongEpoch e)

def run (m : Machine α) : List (Cycle α) → Except Fault (Machine α)
  | [] => .ok m
  | x :: xs => do
    let t ← tick m x
    run t xs

/-- A prefix may hold a gap. A complete trace must also reach the independent
    count, so even a missing suffix without an outstanding gap is visible. -/
def finish (expected : Nat) (m : Machine α) : Except Fault (List (Event α)) :=
  match m.slot with
  | .pending _ _ => .error (.unfinished m.retired.nextOrder)
  | .empty =>
    if m.retired.nextOrder = expected then .ok m.retired.events
    else .error (.count expected m.retired.nextOrder)

def check (expected : Nat) (xs : List (Cycle α)) :=
  (run start xs).bind (finish expected)

def incoming : Cycle α → List (Event α)
  | .arrival e r => [⟨e, r⟩]
  | _ => []

def inventory (m : Machine α) : List (Event α) :=
  match m.slot with
  | .empty => m.retired.events
  | .pending p _ => m.retired.events ++ [Event.mk 1 p]

def index (e : Event α) := e.report.order.toNat

def Invariant (m : Machine α) : Prop :=
  m.retired.epoch = 1 ∧
  m.retired.events.map index = List.range m.retired.nextOrder ∧
  match m.slot with
  | .empty => True
  | .pending p _ => p.order.toNat = m.retired.nextOrder + 1

private theorem drain_one (s : State α) (r : Report α) (hr : r.order.toNat = s.nextOrder) :
    drain s r ⟨false, r⟩ =
      .ok ⟨⟨s.epoch, false, s.nextOrder + 1, s.events ++ [Event.mk s.epoch r]⟩, .empty⟩ := by
  unfold drain
  rw [(low_exact s _ r r).mpr ⟨hr, rfl⟩]

private theorem drain_two (s : State α) (r p : Report α)
    (hr : r.order.toNat = s.nextOrder) (hp : p.order.toNat = s.nextOrder + 1) :
    drain s r ⟨true, p⟩ =
      .ok ⟨⟨s.epoch, false, s.nextOrder + 2, s.events ++ [Event.mk s.epoch r, Event.mk s.epoch p]⟩,
        .empty⟩ := by
  unfold drain
  rw [(both_exact s _ r p).mpr (.inl ⟨hr, hp, rfl⟩)]

private theorem push_safe (s : State α) (slot : Slot α) (r : Report α) (t : Machine α)
    (inv : Invariant ⟨s, slot⟩) (ok : push s slot r = .ok t) :
    Invariant t ∧ (inventory t).Perm (inventory ⟨s, slot⟩ ++ [Event.mk 1 r]) := by
  obtain ⟨epoch, orders, pending⟩ := inv
  change s.epoch = 1 at epoch
  change s.events.map index = List.range s.nextOrder at orders
  unfold push at ok
  dsimp only at ok
  split at ok
  · contradiction
  split at ok
  · rename_i hr
    cases slot with
    | empty =>
      change drain s r ⟨false, r⟩ = .ok t at ok
      rw [drain_one s r hr] at ok
      obtain rfl := Except.ok.inj ok
      refine ⟨⟨epoch, ?_, trivial⟩, ?_⟩
      · change (s.events ++ [Event.mk s.epoch r]).map index = List.range (s.nextOrder + 1)
        rw [List.map_append, orders, List.range_succ]
        exact congrArg (fun n => List.range s.nextOrder ++ [n]) hr
      · change (s.events ++ [Event.mk s.epoch r]).Perm (s.events ++ [Event.mk 1 r])
        exact List.Perm.of_eq (by rw [epoch])
    | pending p waited =>
      change p.order.toNat = s.nextOrder + 1 at pending
      change drain s r ⟨true, p⟩ = .ok t at ok
      rw [drain_two s r p hr pending] at ok
      obtain rfl := Except.ok.inj ok
      refine ⟨⟨epoch, ?_, trivial⟩, ?_⟩
      · change (s.events ++ [Event.mk s.epoch r, Event.mk s.epoch p]).map index =
          List.range (s.nextOrder + 2)
        rw [List.map_append, orders, List.range_succ, List.range_succ, List.append_assoc]
        change List.range s.nextOrder ++ [r.order.toNat, p.order.toNat] = _
        exact (congrArg (fun a => List.range s.nextOrder ++ [a, p.order.toNat]) hr).trans
          (congrArg (fun b => List.range s.nextOrder ++ [s.nextOrder, b]) pending)
      · change (s.events ++ [Event.mk s.epoch r, Event.mk s.epoch p]).Perm
          ((s.events ++ [Event.mk 1 p]) ++ [Event.mk 1 r])
        rw [epoch, List.append_assoc]
        exact List.Perm.append_left _ (.swap _ _ [])
  · cases slot with
    | empty =>
      dsimp only at ok
      split at ok
      · rename_i ahead
        obtain rfl := Except.ok.inj ok
        exact ⟨⟨epoch, orders, ahead⟩, .rfl⟩
      · contradiction
    | pending =>
      dsimp only at ok
      split at ok <;> contradiction

theorem tick_safe (m t : Machine α) (x : Cycle α)
    (inv : Invariant m) (ok : tick m x = .ok t) :
    Invariant t ∧ (inventory t).Perm (inventory m ++ incoming x) := by
  cases x with
  | reset => exact nomatch ok
  | idle =>
    rw [show incoming (.idle : Cycle α) = [] from rfl, List.append_nil]
    rcases m with ⟨s, slot⟩
    cases slot with
    | empty =>
      obtain rfl : (⟨s, .empty⟩ : Machine α) = t := Except.ok.inj ok
      exact ⟨inv, .rfl⟩
    | pending p waited =>
      cases waited with
      | false =>
        obtain rfl : (⟨s, .pending p true⟩ : Machine α) = t := Except.ok.inj ok
        exact ⟨inv, .rfl⟩
      | true => exact nomatch ok
  | arrival e r =>
    rw [tick] at ok
    split at ok
    · subst e
      exact push_safe m.retired m.slot r t inv ok
    · contradiction

private theorem run_safe (m t : Machine α) (xs : List (Cycle α))
    (inv : Invariant m) (ok : run m xs = .ok t) :
    Invariant t ∧ (inventory t).Perm (inventory m ++ xs.flatMap incoming) := by
  induction xs generalizing m with
  | nil =>
    obtain rfl : m = t := Except.ok.inj ok
    rw [List.flatMap_nil, List.append_nil]
    exact ⟨inv, .rfl⟩
  | cons x xs ih =>
    rw [run] at ok
    cases h : tick m x with
    | error => rw [h] at ok; exact nomatch ok
    | ok mid =>
      rw [h] at ok
      obtain ⟨valid, edge⟩ := tick_safe m mid x inv h
      obtain ⟨final, tail⟩ := ih mid valid ok
      rw [List.flatMap_cons, ← List.append_assoc]
      exact ⟨final, tail.trans (edge.append_right _)⟩

/-- No accepted prefix loses, invents or repeats an event. This includes
    the slot, the independent epoch tag, the trap bit and the entire payload. -/
theorem prefix_safe (xs : List (Cycle α)) (t : Machine α) (ok : run start xs = .ok t) :
    Invariant t ∧ (inventory t).Perm (xs.flatMap incoming) ∧
    ((xs.flatMap incoming).map index).Nodup := by
  obtain ⟨inv, kept⟩ := run_safe start t xs ⟨rfl, rfl, trivial⟩ ok
  change (inventory t).Perm (xs.flatMap incoming) at kept
  refine ⟨inv, kept, (kept.map index).nodup ?_⟩
  obtain ⟨_, orders, pending⟩ := inv
  rcases t with ⟨s, slot⟩
  change s.events.map index = List.range s.nextOrder at orders
  cases slot with
  | empty =>
    change (s.events.map index).Nodup
    rw [orders]
    exact List.nodup_range
  | pending p waited =>
    change p.order.toNat = s.nextOrder + 1 at pending
    change ((s.events ++ [Event.mk 1 p]).map index).Nodup
    rw [List.map_append, orders]
    change (List.range s.nextOrder ++ [p.order.toNat]).Nodup
    rw [pending]
    apply (List.perm_append_singleton _ _).symm.nodup
    exact List.nodup_cons.mpr ⟨fun h => Nat.not_lt_of_ge (Nat.le_succ _)
      (List.mem_range.mp h), List.nodup_range⟩

/-- Complete output is exactly a permutation of arrivals, in order 0 .. n-1. -/
theorem complete (n : Nat) (xs : List (Cycle α)) (out : List (Event α))
    (ok : check n xs = .ok out) :
    out.Perm (xs.flatMap incoming) ∧ out.map index = List.range n ∧
    (out.map index).Nodup ∧ ((xs.flatMap incoming).map index).Nodup := by
  unfold check at ok
  cases h : run start xs with
  | error => rw [h] at ok; exact nomatch ok
  | ok m =>
    rw [h] at ok
    obtain ⟨⟨_, orders, _⟩, kept, unique⟩ := prefix_safe xs m h
    rcases m with ⟨s, slot⟩
    cases slot with
    | pending => exact nomatch ok
    | empty =>
      change finish n ⟨s, .empty⟩ = .ok out at ok
      simp only [finish] at ok
      split at ok
      · rename_i count
        obtain rfl := Except.ok.inj ok
        change s.events.map index = List.range s.nextOrder at orders
        rw [count] at orders
        exact ⟨kept, orders, by rw [orders]; exact List.nodup_range, unique⟩
      · contradiction

def Fills (n : Nat) : Cycle α → Prop
  | .arrival e r => e = 1 ∧ r.order.toNat = n
  | _ => False

private theorem pending_step (s : State α) (p : Report α) (waited : Bool)
    (x : Cycle α) (t : Machine α) (ok : tick ⟨s, .pending p waited⟩ x = .ok t) :
    Fills s.nextOrder x ∨
    (waited = false ∧ x = .idle ∧ t = ⟨s, .pending p true⟩) := by
  cases x with
  | reset => exact nomatch ok
  | idle =>
    cases waited with
    | false => exact .inr ⟨rfl, rfl, (Except.ok.inj ok).symm⟩
    | true => exact nomatch ok
  | arrival e r =>
    simp only [tick, push] at ok
    split at ok
    · rename_i epoch
      split at ok
      · contradiction
      split at ok
      · rename_i hr
        exact .inl ⟨epoch, hr⟩
      · split at ok <;> contradiction
    · contradiction

/-- No fairness premise. If the gap persists, no two-cycle continuation
    can succeed, regardless of later arrivals. -/
theorem deadline (s : State α) (p : Report α) (waited : Bool) (x y : Cycle α)
    (more : List (Cycle α)) (t : Machine α)
    (ok : run ⟨s, .pending p waited⟩ (x :: y :: more) = .ok t) :
    Fills s.nextOrder x ∨ Fills s.nextOrder y := by
  rw [run] at ok
  cases h : tick ⟨s, .pending p waited⟩ x with
  | error => rw [h] at ok; exact nomatch ok
  | ok mid =>
    rw [h] at ok
    rcases pending_step s p waited x mid h with now | ⟨_, _, rfl⟩
    · exact .inl now
    change run ⟨s, .pending p true⟩ (y :: more) = .ok t at ok
    rw [run] at ok
    cases h' : tick ⟨s, .pending p true⟩ y with
    | error => rw [h'] at ok; exact nomatch ok
    | ok u =>
      rcases pending_step s p true y u h' with next | ⟨impossible, _⟩
      · exact .inr next
      · contradiction

theorem persistent_gap (s : State α) (p : Report α) (more : List (Cycle α)) :
    run ⟨s, .pending p false⟩ (.idle :: .idle :: more) = .error (.timeout s.nextOrder) := rfl

theorem full_overflow (s : State α) (p r : Report α) (waited : Bool)
    (future : s.nextOrder < r.order.toNat) (different : r.order.toNat ≠ p.order.toNat) :
    tick ⟨s, .pending p waited⟩ (.arrival 1 r) =
      .error (.overflow s.nextOrder r.order.toNat) := by
  change push s (.pending p waited) r = _
  simp only [push, ite_eq_right (Nat.not_lt_of_ge (Nat.le_of_lt future)),
    ite_eq_right (Nat.ne_of_gt future), ite_eq_right different]

theorem reject_stale (m : Machine α) (r : Report α) (older : r.order.toNat < m.retired.nextOrder) :
    tick m (.arrival 1 r) = .error (.stale m.retired.nextOrder r.order.toNat) := by
  exact ite_eq_left older

theorem reject_unfinished (s : State α) (p : Report α) (waited : Bool) (n : Nat) :
    finish n ⟨s, .pending p waited⟩ = .error (.unfinished s.nextOrder) := rfl

end SpinalLean.RVFI.Buffer
