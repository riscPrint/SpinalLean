import Counter
import CounterRtl

namespace SpinalLean.CounterAgreement
open Generated.Counter
open Rtl.Counter (Q bank)

/-- The backend register and the single RTL cell store the same four bits. -/
def Related (s : State) (q : Q) : Prop := s.count = q ()

def encode (i : Inputs) : Rtl.Counter.Inputs :=
  { up := BitVec.ofBool i.up, reset := BitVec.ofBool i.reset }

def Agree (o : Outputs) (r : Rtl.Counter.Outputs) : Prop :=
  o.count = r.count ∧ BitVec.ofBool o.last = r.last

/-- Each side admits every starting count. Neither side needs a reset. -/
theorem initial :
    (∀ s : State, ∃ q : Q, Related s q) ∧ (∀ q : Q, ∃ s : State, Related s q) :=
  ⟨fun s => ⟨fun _ => s.count, rfl⟩, fun q => ⟨⟨q ()⟩, rfl⟩⟩

/-- Encoding also covers every pair of RTL port values. -/
theorem encode_decode (j : Rtl.Counter.Inputs) :
    encode ⟨j.up.getLsbD 0, j.reset.getLsbD 0⟩ = j := by
  have bit : ∀ b : BitVec 1, BitVec.ofBool (b.getLsbD 0) = b := by decide
  simp only [encode, bit]

/-- Compare settled outputs before the edge and register values after it. -/
theorem step_agrees {s : State} {q : Q} (h : Related s q) (i : Inputs) :
    Agree (eval s i) (bank.eval q (encode i)) ∧
    Related (next s i) (bank.next q (encode i)) := by
  obtain ⟨c⟩ := s
  change c = q () at h
  have same : q = fun _ => c := funext fun | () => h.symm
  clear h
  subst q
  obtain ⟨up, reset⟩ := i
  revert c up reset
  unfold Agree Related
  decide

/-- Both traces start from the supplied states and use the same inputs at every edge. -/
theorem trace {s : State} {q : Q} (h : Related s q) (i : Nat → Inputs) (n : Nat) :
    Related (stateAt s i n) (bank.stateAt q (encode ∘ i) n) ∧
    Agree (observe s i n) (bank.observe q (encode ∘ i) n) := by
  have states : Related (stateAt s i n) (bank.stateAt q (encode ∘ i) n) := by
    induction n with
    | zero => exact h
    | succ k ih => exact (step_agrees ih (i k)).2
  exact ⟨states, (step_agrees states (i n)).1⟩

#print axioms initial
#print axioms encode_decode
#print axioms step_agrees
#print axioms trace

end SpinalLean.CounterAgreement
