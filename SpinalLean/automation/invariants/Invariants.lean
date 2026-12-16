/-! Induction for a synchronous transition from an arbitrary starting state. -/
namespace SpinalLean.Invariants

structure Request (State Input : Type) where
  next : State → Input → State
  reset : Input → Prop
  invariant : State → Prop
  property : State → Prop

variable {State Input : Type} (q : Request State Input)

/-- Construct the three goals from the request, independently of any proofs. -/
def Request.Reset : Prop :=
  ∀ s i, q.reset i → q.invariant (q.next s i)

def Request.Preservation : Prop :=
  ∀ s i, q.invariant s → q.invariant (q.next s i)

def Request.Consequence : Prop :=
  ∀ s, q.invariant s → q.property s

structure Obligations : Prop where
  reset : q.Reset
  preservation : q.Preservation
  consequence : q.Consequence

/-- The trace can start anywhere. Its value at k is the state before edge k.
The caller proves the step equation for the supplied trace. -/
theorem afterReset (proofs : Obligations q) (trace : Nat → State) (inputs : Nat → Input)
    (advance : ∀ t, trace (t + 1) = q.next (trace t) (inputs t))
    (k : Nat) (h : q.reset (inputs k)) (n : Nat) :
    q.property (trace (k + 1 + n)) := by
  apply proofs.consequence
  induction n with
  | zero =>
    rw [Nat.add_zero, advance]
    exact proofs.reset _ _ h
  | succ n ih =>
    rw [Nat.add_succ, advance]
    exact proofs.preservation _ _ ih

end SpinalLean.Invariants
