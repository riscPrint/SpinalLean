/- Two-state semantics for a bank of rising-edge $dff cells on one clock.
   The caller supplies settled D and output functions over the old Q values
   and the current inputs. There is no implicit power-on or reset value. -/
namespace SpinalLean.Rtl.Dff

abbrev State (Cell : Type) (width : Cell → Nat) := (c : Cell) → BitVec (width c)

structure Bank (Cell : Type) (width : Cell → Nat) (Input Output : Type) where
  d : (c : Cell) → State Cell width → Input → BitVec (width c)
  eval : State Cell width → Input → Output

namespace Bank
variable {Cell Input Output : Type} {width : Cell → Nat}
variable (bank : Bank Cell width Input Output)

/-- Every cell samples the same snapshot on the rising edge. -/
def next (s : State Cell width) (i : Input) : State Cell width :=
  fun c => bank.d c s i

/-- State immediately before edge n. Edge zero starts in the supplied state. -/
def stateAt (initial : State Cell width) (inputs : Nat → Input) : Nat → State Cell width
  | 0 => initial
  | n + 1 => bank.next (stateAt initial inputs n) (inputs n)

def observe (initial : State Cell width) (inputs : Nat → Input) (n : Nat) : Output :=
  bank.eval (bank.stateAt initial inputs n) (inputs n)

theorem initialState (s : State Cell width) (i : Nat → Input) :
    bank.stateAt s i 0 = s := rfl

theorem capture (s : State Cell width) (i : Nat → Input) (n : Nat) (c : Cell) :
    bank.stateAt s i (n + 1) c = bank.d c (bank.stateAt s i n) (i n) := rfl

theorem preEdge (s : State Cell width) (i : Nat → Input) (n : Nat) :
    bank.observe s i n = bank.eval (bank.stateAt s i n) (i n) := rfl

end Bank
end SpinalLean.Rtl.Dff
