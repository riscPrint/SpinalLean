/- X1 v1. Two instances of a one-bit enabled register. During a hold its
   pre-edge value must equal the next pre-edge value. A second sample that
   changes from 0 to 1 after a hold must fail, even if both aliases agree. -/
namespace SpinalLean.Choices.V1

abbrev Pair := Bool × Bool  -- left, right

structure Step where
  q : Pair
  qAlias : Bool
  d : Pair
  dAlias : Bool
  next : Pair
  deriving DecidableEq, Repr

def step (s : Pair) (write : Bool) (d : Pair) : Step :=
  ⟨s, s.1, d, d.1, if write then d else s⟩

def stateAt (s : Pair) (write : Nat → Bool) (fresh : Nat → Pair) : Nat → Pair
  | 0 => s
  | n + 1 => (step (stateAt s write fresh n) (write n) (fresh n)).next

theorem hold (s : Pair) (write : Nat → Bool) (fresh : Nat → Pair) (n : Nat)
    (h : write n = false) :
    stateAt s write fresh (n + 1) = stateAt s write fresh n := by
  simp [stateAt, step, h]

structure Witness where
  initial : Pair
  d0 : Pair
  d1 : Pair
  deriving DecidableEq, Repr

def bit : Nat → Option Bool
  | 0 => some false
  | 1 => some true
  | _ => none

-- The header binds the slots to this fixture. No slot exists for an alias.
def decode : List Nat → Option Witness
  | [1, l, r, a, b, c, d] => do
    return ⟨(← bit l, ← bit r), (← bit a, ← bit b), (← bit c, ← bit d)⟩
  | _ => none

def encode (w : Witness) : List Nat :=
  [1, w.initial.1.toNat, w.initial.2.toNat, w.d0.1.toNat, w.d0.2.toNat,
   w.d1.1.toNat, w.d1.2.toNat]

theorem roundtrip (w : Witness) : decode (encode w) = some w := by
  rcases w with ⟨⟨_ | _, _ | _⟩, ⟨_ | _, _ | _⟩, ⟨_ | _, _ | _⟩⟩ <;> rfl

abbrev Trace := Step × Step

def run (writes : Pair) (w : Witness) : Trace :=
  let first := step w.initial writes.1 w.d0
  (first, step first.next writes.2 w.d1)

def check (writes : Pair) (raw : List Nat) (t : Trace) : Bool :=
  (decode raw).any fun w => decide (run writes w = t)

-- Enumerate in left-to-right slot order, starting with zero.
def pairs : List Pair := [(false,false), (false,true), (true,false), (true,true)]

def witnesses : List Witness :=
  pairs.flatMap fun s => pairs.flatMap fun a => pairs.map fun b => ⟨s, a, b⟩

theorem allPairs (p : Pair) : p ∈ pairs := by
  rcases p with ⟨_ | _, _ | _⟩ <;> decide

theorem complete (w : Witness) : w ∈ witnesses := by
  rcases w with ⟨s, a, b⟩
  simp [witnesses, allPairs]

def permitted (domain : List Witness) (writes : Pair) (t : Trace) : Bool :=
  domain.any fun w => decide (run writes w = t)

theorem exactRelation (writes : Pair) (t : Trace) :
    permitted witnesses writes t = true ↔ ∃ w, run writes w = t := by
  simp [permitted, complete]

theorem total (writes : Pair) (s : Pair) :
    ∃ t, permitted witnesses writes t = true ∧ t.1.q = s := by
  exact ⟨run writes ⟨s, s, s⟩, (exactRelation _ _).mpr ⟨⟨s, s, s⟩, rfl⟩, rfl⟩

-- Hold then write. The right d changes and the left q updates.
def controls : Pair := (false, true)
def raw : List Nat := [1, 0,1, 1,0, 1,1]
def good : Trace :=
  (⟨(false,true), false, (true,false), true, (false,true)⟩,
   ⟨(false,true), false, (true,true), true, (true,true)⟩)

-- Reselect the left bit at edge 1. Each row alone is a legal step.
def reselected : Trace :=
  (good.1, { good.2 with q := (true,true), qAlias := true })

def faulty (w : Witness) (newLeft : Bool) : Trace :=
  let first := step w.initial controls.1 w.d0
  (first, step (newLeft, first.next.2) controls.2 w.d1)

#guard (decode raw).any fun w => decide (faulty w true = reselected)

theorem impossible (w : Witness) : run controls w ≠ reselected := by
  intro h
  have same : (run controls w).1.next = (run controls w).2.q := rfl
  rw [h] at same
  contradiction

-- Independent two-edge table, including the write-then-hold case.
def table (writes : Pair) (w : Witness) : Trace :=
  let (middle, last) := match writes with
    | (false, false) => (w.initial, w.initial)
    | (false, true)  => (w.initial, w.d1)
    | (true, false)  => (w.d0, w.d0)
    | (true, true)   => (w.d0, w.d1)
  (⟨w.initial, w.initial.1, w.d0, w.d0.1, middle⟩,
   ⟨middle, middle.1, w.d1, w.d1.1, last⟩)

#guard witnesses.length == 64
#guard pairs.all fun writes => witnesses.all fun w =>
  check writes (encode w) (table writes w)
#guard check controls raw good
#guard permitted witnesses controls good
#guard !check controls [] good
#guard !check controls [2, 0,1, 1,0, 1,1] good
#guard !check controls [1, 0,1, 2,0, 1,1] good
#guard !check controls (raw ++ [0]) good
#guard !check controls [1, 1,1, 1,0, 1,1] good
#guard !permitted [] controls good
#guard !permitted witnesses controls reselected
#guard !permitted witnesses controls ({ good.1 with dAlias := false }, good.2)
#guard !permitted witnesses controls (good.1, { good.2 with next := (false,true) })

#eval (check controls raw good, permitted witnesses controls reselected, permitted [] controls good)
#print axioms hold
#print axioms roundtrip
#print axioms complete
#print axioms exactRelation
#print axioms total
#print axioms impossible
end SpinalLean.Choices.V1
