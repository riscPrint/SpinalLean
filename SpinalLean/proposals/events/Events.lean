/- spinallean.events.v1. A simultaneous rise on A and B swaps (0,1) to (1,0).
   Writing A before sampling B would give (1,1). No compiler or RTL imports. -/
namespace SpinalLean.Events

-- Membership in the edge set. 'high' selects a rising edge.
def edge (before after high : Bool) : Bool :=
  before != after && after == high

-- One register, after polarity and hasInit checks. 'init' and 'data' already
-- include all partial writes and holds, evaluated on the same old state.
def update {α : Type} (hit wasAsync asyncNow enabled sync soft : Bool)
    (old init data : α) : α :=
  if asyncNow && (!wasAsync || hit) then init
  else if !hit || !enabled then old
  else if sync || soft then init
  else data

-- Compare with the guard nesting in Translator.Reader.register.
theorem singleRise {α : Type} (enabled sync : Bool) (old init data : α) :
    update (edge false true true) false false enabled sync false old init data =
      (if enabled then (if sync then init else data) else old) := by
  cases enabled <;> cases sync <;> rfl

-- Independent guard checks for a falling register. q=1, init=0, D=2.
def fall (before after wasAsync asyncNow enabled sync soft : Bool) :=
  update (edge before after false) wasAsync asyncNow enabled sync soft 1 0 2

#guard fall false true  false false true  false false == 1  -- wrong edge
#guard fall true  false false false true  false false == 2  -- data
#guard fall true  false false false false true  true  == 1  -- disabled
#guard fall true  false false false true  false true  == 0  -- soft
#guard fall false false false true  false false false == 0  -- assertion alone
#guard fall false false true  false true  false false == 1  -- release alone
#guard fall true  false true  true  false false false == 0  -- held reset at edge

-- One rising register with active-low asynchronous reset and output q XOR D.
-- A legal instant returns (observation, next q, settled output).
structure Pins where
  clk : Bool
  resetN : Bool
  d : Bool

def tick (q : Bool) (i j : Pins) : Option (Bool × Bool × Bool) :=
  let trigger := i.clk != j.clk || i.resetN != j.resetN
  if trigger && i.d != j.d then none
  else if i.clk != j.clk && edge i.resetN j.resetN true then none
  else
    let next := update (edge i.clk j.clk true) (!i.resetN) (!j.resetN)
      true false false q false j.d
    some (q ^^ j.d, next, next ^^ j.d)

def idle : Pins := ⟨false, true, false⟩
def driven : Pins := { idle with d := true }
def clocked : Pins := { driven with clk := true }
def reset : Pins := { clocked with resetN := false }

#guard tick false idle driven == some (true, false, true)
#guard tick false driven clocked == some (true, true, false)
#guard tick true clocked reset == some (false, false, true)
#guard tick false reset clocked == some (true, false, true)
#guard tick true driven reset == some (false, false, true)  -- assertion and rise
#guard tick false idle clocked == none    -- drive and rise
#guard tick false reset driven == none    -- release and fall

abbrev Pair := Bool × Bool
def rise (hit old data : Bool) :=
  update hit false false true false false old false data

-- Output wires expose both registers. Return (pre-edge output, next state).
def step (clocks nextClocks s : Pair) : Pair × Pair :=
  let a := edge clocks.1 nextClocks.1 true
  let b := edge clocks.2 nextClocks.2 true
  (s, (rise a s.1 s.2, rise b s.2 s.1))

def low : Pair := (false, false)
def high : Pair := (true, true)
def seed : Pair := (false, true)

theorem swap (s : Pair) : step low high s = (s, (s.2, s.1)) := rfl

-- Fault: commit one register, then resample for the other at the same time.
def serialized (middle : Pair) (s : Pair) :=
  (step middle high (step low middle s).2).2

theorem rejectOrder :
    serialized (true, false) seed ≠ (step low high seed).2 ∧
    serialized (false, true) seed ≠ (step low high seed).2 := by decide

#eval step low high seed
#eval serialized (true, false) seed
#eval serialized (false, true) seed
#print axioms singleRise
#print axioms swap
#print axioms rejectOrder
end SpinalLean.Events
