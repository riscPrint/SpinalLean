import CounterRtl

namespace SpinalLean.Rtl.Counter

-- Check pre-edge outputs and the update for all 16 initial counts, including the six above 9.
theorem transitions : ∀ (q : BitVec 4) (up reset : BitVec 1),
    let s : Q := fun _ => q
    let i : Inputs := ⟨up, reset⟩
    (bank.eval s i).count = q ∧
    (bank.eval s i).last = (if q = 9 then up else 0) ∧
    bank.next s i () =
      (if reset = 1 then 0 else if up = 0 then q else if q = 9 then 0 else q + 1) := by
  decide

-- At 9 the pre-edge output still reports last, even on a reset edge.
theorem resetEdge :
    let s : Q := fun _ => 9
    let i : Nat → Inputs := fun _ => ⟨1, 1⟩
    (bank.observe s i 0).count = 9 ∧ (bank.observe s i 0).last = 1 ∧
    (bank.observe s i 1).count = 0 ∧ (bank.observe s i 1).last = 0 := by decide

#print axioms transitions
#print axioms resetEdge

end SpinalLean.Rtl.Counter
