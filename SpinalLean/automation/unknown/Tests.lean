import Budget

namespace SpinalLean.EvenCounter
open Lean Elab.Command Invariants Budget

def step (s : BitVec 8) (reset : Bool) : BitVec 8 :=
  if reset then 0 else s + 2

def request : Request (BitVec 8) Bool where
  next := step
  reset := fun r => r = true
  invariant := fun s => s &&& 1 = 0
  property := fun s => s.toNat % 2 = 0

instance : Decidable request.Reset := by
  change Decidable (∀ s r, r = true → step s r &&& 1 = 0)
  infer_instance

instance : Decidable request.Preservation := by
  change Decidable (∀ (s : BitVec 8) r, s &&& 1 = 0 → step s r &&& 1 = 0)
  infer_instance

instance : Decidable request.Consequence := by
  change Decidable (∀ s : BitVec 8, s &&& 1 = 0 → s.toNat % 2 = 0)
  infer_instance

def ample : USize := 100000000

run_cmd liftTermElabM do
  let ns := `SpinalLean.EvenCounter
  withoutModifyingEnv do
    let pending ← Budget.run ``request ns fun goal =>
      if goal == ``Request.Reset then ample else 1000
    match ← Budget.check (ns ++ `Trivial) (mkConst ``True) (mkConst ``True.intro) 1000 with
    | .proved => logInfo "Trivial PROVED after the limited run (1000 heartbeats)"
    | .timeout => throwError "small proof did not get a fresh budget"
    unless pending == [``Request.Preservation, ``Request.Consequence] do
      throwError "expected UNKNOWN for preservation and consequence, got {pending}"
    for name in [`Preservation, `Consequence] do
      if (← getEnv).contains (ns ++ name) then throwError "leaked declaration {name}"
  let pending ← Budget.run ``request ns fun _ => ample
  unless pending.isEmpty do throwError "still open: {pending}"

theorem proofs : Obligations request := ⟨Reset, Preservation, Consequence⟩

run_cmd liftCoreM <| audit ``proofs
#print axioms Reset
#print axioms Preservation
#print axioms Consequence
#print axioms proofs

end SpinalLean.EvenCounter

open SpinalLean.EvenCounter in
def main : IO Unit := do
  for n in [:256] do
    let s := BitVec.ofNat 8 n
    unless step s true == 0 && (step s false).toNat == (n + 2) % 256 do
      throw <| IO.userError s!"unexpected transition at {n}"
  IO.println "Checked 512 transitions, including 254 + 2 = 0."
