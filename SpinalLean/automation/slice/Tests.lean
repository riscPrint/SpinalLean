import MuxSlice
import Model

namespace SpinalLean.MuxSlice.Tests
open Lean Lean.Elab.Command HardwareEq SpinalLean.Fixture

def ports : Binding :=
  { model := ``aluOut, controls := [⟨"fn", 5⟩, ⟨"dw", 1⟩]
    left := ⟨"in1", 64⟩, right := ⟨"in2", 64⟩, output := ⟨"out", 64⟩ }

-- Deliberately unrelated reference. Slicing must never read its body.
def other (a b : BitVec 64) := a - b

def req (fn dw : Nat) : Request :=
  { left := "in1", right := "in2", output := "out"
    controls := [("fn", fn), ("dw", dw)], reference := ``other }

run_cmd liftTermElabM do
  generate ports (req 0 1) `SpinalLean.MuxSlice.Tests.sum64 `SpinalLean.MuxSlice.Tests.full
  generate ports (req 0 0) `SpinalLean.MuxSlice.Tests.sum32 `SpinalLean.MuxSlice.Tests.word
  generate ports (req 1 1) `SpinalLean.MuxSlice.Tests.passA `SpinalLean.MuxSlice.Tests.bypass

example (a b : BitVec 64) : sum64 a b = a + b := rfl
example (a b : BitVec 64) : sum32 a b = ((a + b).setWidth 32).signExtend 64 := rfl
example (a b : BitVec 64) : passA a b = a := rfl
example (a b : BitVec 64) : aluOut 0#5 1#1 a b = sum64 a b := full a b
example : sum64 2 3 ≠ other 2 3 := by decide

-- Reject a no-op implementation, even when it can prove equality by rfl.
def expectShape (n : Name) (mux : Bool) : CoreM Unit := do
  let value := (← getConstInfo n).value!
  let has (k : Name) := value.getUsedConstants.contains k
  unless (has ``ite || has ``cond) == mux && !has ``aluOut && !has ``other do
    throwError "unexpected dependencies for {n}"

run_cmd liftCoreM do
  for n in [``sum64, ``sum32, ``passA] do expectShape n false

-- Different widths, both selector forms and a let-bound operand-dependent test.
def choose (ctrl : BitVec 1) (a b : BitVec 8) :=
  let live := a.getLsbD 0
  cond (ctrl == 1#1) (if live then a - b else a + b) (a ^^^ b)

def mixed : Binding :=
  { model := ``choose, controls := [⟨"enable", 1⟩]
    left := ⟨"a", 8⟩, right := ⟨"b", 8⟩, output := ⟨"q", 8⟩ }

def dropLive (a b : BitVec 8) := a + b
def active : Request :=
  { left := "a", right := "b", output := "q"
    controls := [("enable", 1)], reference := ``dropLive }

run_cmd liftTermElabM do
  generate mixed active `SpinalLean.MuxSlice.Tests.kept `SpinalLean.MuxSlice.Tests.bridge

run_cmd liftCoreM do
  expectShape ``kept true
  let v := (← getConstInfo ``kept).value!
  if v.getUsedConstants.contains ``cond || v.getUsedConstants.contains ``choose then
    throwError "closed outer mux was not removed"

example (a b : BitVec 8) : kept a b = if a.getLsbD 0 then a - b else a + b := rfl
example : kept 0 1 = dropLive 0 1 := rfl
example : kept 1 1 = 0 ∧ dropLive 1 1 = 2 := by decide

/-- error: cannot certify mux slice SpinalLean.MuxSlice.Tests.dropLive for SpinalLean.MuxSlice.Tests.choose -/
#guard_msgs in
run_cmd liftTermElabM do
  certify mixed active ``dropLive `SpinalLean.MuxSlice.Tests.unsound

theorem refuted : ¬ (∀ a b : BitVec 8, choose 1#1 a b = dropLive a b) := by
  intro h
  have bad : choose 1#1 1 1 ≠ dropLive 1 1 := by decide
  exact bad (h 1 1)

/-- error: control dw does not fit its width -/
#guard_msgs in
run_cmd liftTermElabM do
  generate ports (req 0 2) `tooWide `bogus

/-- error: operand restrictions are not permitted -/
#guard_msgs in
run_cmd liftTermElabM do
  generate mixed {active with restrictions := ["a is even"]} `evens `filtered

-- One fixed selector controls another. Only the disabled arm reads a.
def nested (ctrl : BitVec 1) (a b : BitVec 8) :=
  if (if ctrl == 1#1 then true else a.getLsbD 0) then a - b else a + b

run_cmd liftTermElabM do
  generate {mixed with model := ``nested} active
    `SpinalLean.MuxSlice.Tests.flat `SpinalLean.MuxSlice.Tests.flatBridge

run_cmd liftCoreM do expectShape ``flat false
example (a b : BitVec 8) : flat a b = a - b := rfl
example (a b : BitVec 8) : nested 1#1 a b = flat a b := flatBridge a b

def stillLive (_ : BitVec 1) (a b : BitVec 8) := if a.getLsbD 0 then a - b else a + b

/-- error: no fixed mux in SpinalLean.MuxSlice.Tests.stillLive -/
#guard_msgs in
run_cmd liftTermElabM do
  generate {mixed with model := ``stillLive} active `noOp `unneeded

-- A bridge cannot stand in for the original hardware-to-reference claim.
/-- error: claim type mismatch for SpinalLean.MuxSlice.Tests.bridge -/
#guard_msgs in
run_cmd liftCoreM <| HardwareEq.check mixed active ``bridge

#print axioms full
#print axioms word
#print axioms bypass
#print axioms bridge
#print axioms refuted

end SpinalLean.MuxSlice.Tests
