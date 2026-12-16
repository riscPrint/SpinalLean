import Init

/-! Single ordered RVFI lane. The caller supplies all other fields in α. -/
namespace SpinalLean.RVFI

structure Report (α : Type) where
  order : BitVec 64
  trap : Bool
  payload : α

structure Sample (α : Type) where
  reset : Bool
  valid : Bool
  report : Report α

structure Event (α : Type) where
  epoch : Nat
  report : Report α

structure State (α : Type) where
  epoch : Nat
  inReset : Bool
  nextOrder : Nat
  events : List (Event α)

structure OrderError where
  expected : Nat
  observed : BitVec 64

variable {α : Type}

def initial : State α := ⟨0, false, 0, []⟩

/-- Reset has priority. A held reset starts only one epoch. Idle and stall
    both have valid low. The expected order is unbounded to prevent wrap. -/
def step (s : State α) (x : Sample α) : Except OrderError (State α) :=
  if x.reset then
    .ok ⟨if s.inReset then s.epoch else s.epoch + 1, true, 0, s.events⟩
  else if x.valid then
    if x.report.order.toNat = s.nextOrder then
      .ok ⟨s.epoch, false, s.nextOrder + 1, s.events ++ [⟨s.epoch, x.report⟩]⟩
    else
      .error ⟨s.nextOrder, x.report.order⟩
  else
    .ok { s with inReset := false }

theorem valid_append (s : State α) (r : Report α) (h : r.order.toNat = s.nextOrder) :
    step s ⟨false, true, r⟩ =
      .ok ⟨s.epoch, false, s.nextOrder + 1, s.events ++ [⟨s.epoch, r⟩]⟩ :=
  ite_eq_left h

theorem reject_order (s : State α) (r : Report α) (h : r.order.toNat ≠ s.nextOrder) :
    step s ⟨false, true, r⟩ = .error ⟨s.nextOrder, r.order⟩ :=
  ite_eq_right h

/-- Characterize every successful valid step. The trap bit is unrestricted. -/
theorem valid_exact (s t : State α) (r : Report α) :
    step s ⟨false, true, r⟩ = .ok t ↔
      r.order.toNat = s.nextOrder ∧
      t = ⟨s.epoch, false, s.nextOrder + 1, s.events ++ [⟨s.epoch, r⟩]⟩ := by
  constructor
  · intro accepted
    by_cases h : r.order.toNat = s.nextOrder
    · exact ⟨h, Except.ok.inj (accepted.symm.trans (valid_append s r h))⟩
    · exact nomatch accepted.symm.trans (reject_order s r h)
  · rintro ⟨h, rfl⟩
    exact valid_append s r h

theorem stall (s : State α) (r : Report α) :
    step s ⟨false, false, r⟩ = .ok { s with inReset := false } := rfl

theorem reset (s : State α) (valid : Bool) (r : Report α) :
    step s ⟨true, valid, r⟩ =
      .ok ⟨if s.inReset then s.epoch else s.epoch + 1, true, 0, s.events⟩ := rfl

theorem invalid_irrelevant (s : State α) (rst : Bool) (a b : Report α) :
    step s ⟨rst, false, a⟩ = step s ⟨rst, false, b⟩ := by
  cases rst <;> rfl

end SpinalLean.RVFI
