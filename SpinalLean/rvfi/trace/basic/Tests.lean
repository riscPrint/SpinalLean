import RvfiTrace

namespace SpinalLean.RVFI.Tests

-- Synthetic payloads with distinct instruction words.
def normal : Report (BitVec 32) := ⟨0, false, 0x13⟩
def fault : Report (BitVec 32) := ⟨1, true, 0⟩

def afterNormal : State (BitVec 32) := ⟨0, false, 1, [⟨0, normal⟩]⟩

-- A stall with arbitrary order and trap data leaves the second slot free.
example :
    (do
      let s ← step initial ⟨false, true, normal⟩
      let t ← step s ⟨false, false, { fault with order := 77 }⟩
      step t ⟨false, true, fault⟩) =
      .ok ⟨0, false, 2, [⟨0, normal⟩, ⟨0, fault⟩]⟩ := rfl

-- A reset masks valid and keeps earlier events in their original epoch.
example :
    (do
      let s ← step afterNormal ⟨true, true, fault⟩
      let t ← step s ⟨true, false, normal⟩
      let u ← step t ⟨false, false, fault⟩
      step u ⟨false, true, normal⟩) =
      .ok ⟨1, false, 1, [⟨0, normal⟩, ⟨1, normal⟩]⟩ := rfl

example : step initial ⟨false, true, fault⟩ = .error ⟨0, 1⟩ := rfl
example : step afterNormal ⟨false, true, normal⟩ = .error ⟨1, 0⟩ := rfl

-- A wrapped order is invalid until reset begins another epoch.
def finalOrder : Report Unit := ⟨0xffffffffffffffff#64, true, ()⟩
def wrapped : Report Unit := ⟨0, false, ()⟩
def finalState : State Unit := ⟨3, false, 18446744073709551615, []⟩
example :
    (do let s ← step finalState ⟨false, true, finalOrder⟩
        step s ⟨false, true, wrapped⟩) = .error ⟨18446744073709551616, 0⟩ := rfl
example :
    (do let s ← step finalState ⟨false, true, finalOrder⟩
        let t ← step s ⟨true, true, finalOrder⟩
        step t ⟨false, true, wrapped⟩) =
        .ok ⟨4, false, 1, [⟨3, finalOrder⟩, ⟨4, wrapped⟩]⟩ := rfl

-- Force valid high, or suppress valid on traps. Leave order checking intact.
def consumeInvalid (s : State α) (x : Sample α) :=
  step s { x with valid := true }

def dropTrap (s : State α) (x : Sample α) :=
  step s { x with valid := x.valid && !x.report.trap }

def invalid : Sample (BitVec 32) := ⟨false, false, normal⟩
def trap : Sample (BitVec 32) := ⟨false, true, { fault with order := 0 }⟩

example : step initial invalid = .ok initial := rfl
example : consumeInvalid initial invalid = .ok afterNormal := rfl
example : step initial trap = .ok ⟨0, false, 1, [⟨0, trap.report⟩]⟩ := rfl
example : dropTrap initial trap = .ok initial := rfl

theorem refute_consume : consumeInvalid initial invalid ≠ step initial invalid := by
  intro h
  exact nomatch congrArg State.events (Except.ok.inj h)

theorem refute_drop : dropTrap initial trap ≠ step initial trap := by
  intro h
  exact nomatch congrArg State.events (Except.ok.inj h)

#print axioms valid_append
#print axioms reject_order
#print axioms valid_exact
#print axioms stall
#print axioms reset
#print axioms invalid_irrelevant
#print axioms refute_consume
#print axioms refute_drop

end SpinalLean.RVFI.Tests
