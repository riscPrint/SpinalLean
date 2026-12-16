import RvfiReset

namespace SpinalLean.RVFI.Reset.Tests

def first : Report (BitVec 32) := ⟨0, false, 0x002080b3⟩
def trap : Report (BitVec 32) := ⟨1, true, 0⟩
def assertReset : Observation (BitVec 32) := ⟨⟨true, true, trap⟩, 91⟩
def holdReset : Observation (BitVec 32) := ⟨⟨true, false, first⟩, 0⟩
def stallEdge : Observation (BitVec 32) := ⟨⟨false, false, trap⟩, 72⟩
def old : Observation (BitVec 32) := ⟨⟨false, true, first⟩, 1⟩
def fresh := { old with sourceEpoch := 2 }

-- RV2 alone starts in epoch zero. This reset-first policy rejects even idle.
example : step initial old.sample = .ok ⟨0, false, 1, [⟨0, first⟩]⟩ := rfl
example : run initial [stallEdge, assertReset] = .error .resetRequired := rfl
example : run initial [old] = .error .resetRequired := rfl
example : run initial [assertReset, holdReset] = .ok ⟨1, true, 0, []⟩ := rfl
example : run initial [assertReset, ⟨⟨false, true, trap⟩, 1⟩] =
    .error (.order ⟨0, 1⟩) := rfl

-- Release directly into an event, retire a trap, then reset during the run.
-- This time release into an idle edge with unrelated data and source epoch.
def beforeReplay := [assertReset, holdReset, old, ⟨⟨false, true, trap⟩, 1⟩,
                     assertReset, holdReset, stallEdge]
def history : List (Event (BitVec 32)) := [⟨1, first⟩, ⟨1, trap⟩]
def good := beforeReplay ++ [fresh]
def bad := beforeReplay ++ [old]
def expected : State (BitVec 32) := ⟨2, false, 1, history ++ [⟨2, first⟩]⟩

example : run initial beforeReplay = .ok ⟨2, false, 0, history⟩ := rfl
example : run initial good = .ok expected := rfl
example : run initial bad = .error (.wrongEpoch 2 1) := rfl
example : run initial (bad ++ [assertReset]) = .error (.wrongEpoch 2 1) := rfl

-- Erasing provenance gives identical inputs to RV2 on the entire trace.
def plain (xs : List (Observation α)) : Except OrderError (State α) :=
  (xs.map Observation.sample).foldl (fun acc x => acc.bind (fun s => step s x)) (.ok initial)

theorem same_samples : bad.map Observation.sample = good.map Observation.sample := rfl
theorem plain_accepts : plain bad = .ok expected := rfl

theorem refute_replay : run initial bad ≠ run initial good := by
  intro eq
  change (Except.error (.wrongEpoch 2 1) : Except Error (State (BitVec 32))) = .ok expected at eq
  exact nomatch eq

-- A synthetic boundary state keeps the executable example small.
-- reachable_count supplies the independent reachability proof for the count.
def nearEnd : State (BitVec 32) := ⟨1, false, 2^64 - 1, []⟩
def lastReport := { trap with order := 0xffffffffffffffff#64 }
def finalEdge : Observation (BitVec 32) := ⟨⟨false, true, lastReport⟩, 1⟩
example : run nearEnd [finalEdge] = .ok ⟨1, false, 2^64, [⟨1, lastReport⟩]⟩ := rfl
example : run nearEnd [finalEdge, stallEdge, stallEdge, old] =
    .error (.order ⟨2^64, 0⟩) := rfl
example : run nearEnd [finalEdge, finalEdge] =
    .error (.order ⟨2^64, 0xffffffffffffffff#64⟩) := rfl
example : run nearEnd [finalEdge, assertReset, holdReset, fresh] =
    .ok ⟨2, false, 1, [⟨1, lastReport⟩, ⟨2, first⟩]⟩ := rfl

#eval (plain bad).toOption.map (fun t => t.events.map (fun ev => (ev.epoch, ev.report.order.toNat)))
#eval match run initial bad with
  | .error (.wrongEpoch expectedEpoch observed) => some (expectedEpoch, observed)
  | _ => none

#print axioms before_reset
#print axioms reset_cycle
#print axioms enter
#print axioms first_reset
#print axioms held
#print axioms idle
#print axioms wrong_epoch
#print axioms current
#print axioms accept_exact
#print axioms replay
#print axioms last_exact
#print axioms exhausted
#print axioms bounded
#print axioms no_wrap
#print axioms reachable_count
#print axioms same_samples
#print axioms plain_accepts
#print axioms refute_replay

end SpinalLean.RVFI.Reset.Tests
