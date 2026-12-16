import Invariants
import Counter

namespace SpinalLean.CounterProof
open Invariants Generated.Counter

def request : Request State Inputs where
  next := next
  reset := fun i => i.reset = true
  invariant := fun s => s.count < 10
  property := fun s => s.count ≤ 9

-- Spell out each expected goal independently of its generator.
theorem reset : request.Reset := by
  change ∀ (s : State) (i : Inputs), i.reset = true → (next s i).count < 10
  intro s i
  cases s with | mk c =>
    cases i with | mk a b => revert c a b; decide

theorem preservation : request.Preservation := by
  change ∀ (s : State) (i : Inputs), s.count < 10 → (next s i).count < 10
  intro s i
  cases s with | mk c =>
    cases i with | mk a b => revert c a b; decide

theorem consequence : request.Consequence := by
  change ∀ s : State, s.count < 10 → s.count ≤ 9
  intro s
  cases s with | mk c => revert c; decide

theorem proofs : Obligations request where
  reset := reset
  preservation := preservation
  consequence := consequence

/-- The original statement from SequentialProofSpec. -/
theorem bounded (s : State) (i : Nat → Inputs) (k : Nat) (h : (i k).reset = true) (n : Nat) :
    (stateAt s i (k + 1 + n)).count ≤ 9 :=
  afterReset request proofs (stateAt s i) i (fun _ => rfl) k h n

/-- Reset at edge zero followed by nine increments reaches the bound. -/
theorem reached (s : State) :
    (stateAt s (fun n => { reset := n == 0, up := true }) 10).count = 9 := by
  cases s with | mk c => revert c; decide

def idle : Nat → Inputs := fun _ => { reset := false, up := false }

theorem witness : (stateAt { count := 12 } idle 1).count = 12 := by decide

theorem withoutReset :
    ¬ (∀ (s : State) (i : Nat → Inputs) (k n : Nat), (stateAt s i (k + 1 + n)).count ≤ 9) := by
  intro bad
  have h : (stateAt { count := 12 } idle 1).count ≤ 9 := bad { count := 12 } idle 0 0
  rw [witness] at h
  exact absurd h (by decide)

end SpinalLean.CounterProof
