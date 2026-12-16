import Lean
import CounterProof

namespace SpinalLean.CounterProof
open Generated.Counter Invariants Lean Elab.Command

-- Omit only the base proof. The remaining goal must be the reset obligation.
/--
error: unsolved goals
⊢ request.Reset
-/
#guard_msgs in
example : Obligations request := by
  refine ⟨?_, preservation, consequence⟩

#print axioms afterReset
#print axioms reset
#print axioms preservation
#print axioms consequence
#print axioms bounded
#print axioms reached
#print axioms witness
#print axioms withoutReset

run_cmd liftCoreM do
  for claim in [``afterReset, ``reset, ``preservation, ``consequence, ``bounded,
                ``reached, ``witness, ``withoutReset] do
    for ax in ← collectAxioms claim do
      unless [``propext, ``Classical.choice, ``Quot.sound].contains ax do
        throwError "unapproved axiom {ax} in {claim}"

end SpinalLean.CounterProof

open SpinalLean.Generated.Counter SpinalLean.CounterProof in
def main : IO Unit := do
  for c in [:16] do
    let s : State := { count := BitVec.ofNat 4 c }
    for rst in [false, true] do
      for up in [false, true] do
        let d := (next s { reset := rst, up := up }).count.toNat
        unless (!rst || d == 0) && (c > 9 || d ≤ 9) do
          throw <| IO.userError s!"failed at count={c}, reset={rst}, up={up}, next={d}"
  let start : State := { count := 12 }
  let pulse : Nat → Inputs := fun t => { reset := t == 2, up := t >= 2 }
  let counts := (List.range 14).map fun t => (stateAt start pulse t).count.toNat
  unless counts == [12, 12, 12, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 0] do
    throw <| IO.userError s!"unexpected reset trace {counts}"
  let held := (stateAt start idle 1).count.toNat
  unless held == 12 do throw <| IO.userError "unexpected reset-free count"
  IO.println s!"64 transitions checked. Reset at edge 2 gives {counts}. Without reset, 12 holds at {held}."
