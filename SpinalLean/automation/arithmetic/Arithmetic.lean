import Lean

/-- Unfold both sides of a two-input goal. Resolve fixed selectors and
push truncation through addition only when the width cannot increase. -/
macro "prove_bv_add " model:ident " against " reference:ident : tactic =>
  `(tactic| (
    intro a b
    unfold $model $reference
    simp (disch := decide) only [ite_eq_left, ite_eq_right, BitVec.setWidth_add]
    done))
