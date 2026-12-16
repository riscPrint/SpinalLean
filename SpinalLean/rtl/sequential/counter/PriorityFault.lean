import CounterAgreement

namespace SpinalLean.CounterAgreement
open Generated.Counter
open Rtl.Counter (Q bank)

/-- Let up override reset. Keep the original data path and output function. -/
def upFirst : Rtl.Dff.Bank Unit (fun _ => 4) Rtl.Counter.Inputs Rtl.Counter.Outputs :=
  { bank with
    d := fun cell q i => bank.d cell q { i with reset := if i.up = 1 then 0 else i.reset } }

/-- Check the changed priority, including hold and wrap, for all 64 transitions. -/
theorem priority : ∀ (c : BitVec 4) (up reset : BitVec 1),
    upFirst.next (fun _ => c) ⟨up, reset⟩ () =
      (if up = 1 then (if c = 9 then 0 else c + 1) else if reset = 1 then 0 else c) := by
  decide

/-- Reset alone, then both controls high, then idle. -/
def stimulus : Nat → Inputs
  | 0 => ⟨false, true⟩
  | 1 => ⟨true, true⟩
  | _ => ⟨false, false⟩

/-- From any power-on count the collision occurs at zero. Its effect is visible at edge 2. -/
theorem witness : ∀ c : BitVec 4,
    let s : State := ⟨c⟩
    let q : Q := fun _ => c
    let j := encode ∘ stimulus
    (observe s stimulus 1).count = 0 ∧
    (bank.observe q j 1).count = 0 ∧
    (upFirst.observe q j 1).count = 0 ∧
    (observe s stimulus 2).count = 0 ∧
    (bank.observe q j 2).count = 0 ∧
    (upFirst.observe q j 2).count = 1 := by decide

/--
error: Tactic `decide` proved that the proposition
  (upFirst.observe (fun x => 0) (encode ∘ stimulus) 2).count = 0
is false
-/
#guard_msgs in
example : (upFirst.observe (fun _ => 0) (encode ∘ stimulus) 2).count = 0 := by decide

theorem rejects_fault : ¬ ∀ (s : State) (q : Q), Related s q → ∀ i : Inputs,
    Agree (eval s i) (upFirst.eval q (encode i)) ∧
    Related (next s i) (upFirst.next q (encode i)) := by
  intro h
  have bad := (h ⟨0⟩ (fun _ => 0) rfl (stimulus 1)).2
  exact absurd bad (by unfold Related; decide)

#print axioms priority
#print axioms witness
#print axioms rejects_fault

end SpinalLean.CounterAgreement
