import Pair

namespace SpinalLean.Rtl.Dff.Pair

open Cell

-- Both equations refer to the same old state, including the feedback bit.
theorem simultaneous (s : Q) (i : BitVec 2) :
    pair.next s i «$procdff$2» =
      (s «$procdff$3»).extractLsb' 0 1 ++ i.extractLsb' 0 1 ++ i.extractLsb' 1 1 ∧
    pair.next s i «$procdff$3» = s «$procdff$2» := ⟨rfl, rfl⟩

theorem current (s : Q) (i : Nat → BitVec 2) (n : Nat) :
    pair.observe s i n =
      (pair.stateAt s i n «$procdff$2», pair.stateAt s i n «$procdff$3») := rfl

def initial : Q
  | «$procdff$2» => 5
  | «$procdff$3» => 2

def inputs : Nat → BitVec 2
  | 0 => 1
  | 1 => 2
  | _ => 0

-- Fault: keep the same transition and stimuli but read Q after the edge.
def postEdge (s : Q) (i : Nat → BitVec 2) (n : Nat) :=
  pair.eval (pair.stateAt s i (n + 1)) (i n)

theorem witness :
    pair.observe initial inputs 0 = (5, 2) ∧
    postEdge initial inputs 0 = (2, 5) ∧
    pair.observe initial inputs 1 = (2, 5) ∧
    pair.observe initial inputs 2 = (5, 2) ∧
    pair.observe initial inputs 3 = (0, 5) := by decide

/--
error: Tactic `decide` proved that the proposition
  postEdge initial inputs 0 = (5, 2)
is false
-/
#guard_msgs in
example : postEdge initial inputs 0 = (5, 2) := by decide

theorem refuted : ¬ (∀ (s : Q) (i : Nat → BitVec 2) (n : Nat),
    postEdge s i n = (pair.stateAt s i n «$procdff$2», pair.stateAt s i n «$procdff$3»)) := by
  intro h
  have bad := h initial inputs 0
  rw [← current, witness.1, witness.2.1] at bad
  exact absurd bad (by decide)

#print axioms Bank.initialState
#print axioms Bank.capture
#print axioms Bank.preEdge
#print axioms simultaneous
#print axioms current
#print axioms witness
#print axioms refuted

end SpinalLean.Rtl.Dff.Pair

open SpinalLean.Rtl.Dff.Pair in
def main : IO Unit := do
  for n in [0, 1, 2] do
    IO.println s!"edge {n}, d={inputs n}, pre={pair.observe initial inputs n}, post={postEdge initial inputs n}"
