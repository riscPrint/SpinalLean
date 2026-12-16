import MuxSlice
import RocketALU

/-! Optional test against the model from the frozen Rocket fixture.
Use only the emitted term. No arithmetic proofs are imported. -/
namespace SpinalLean.MuxSlice.Rocket
open Lean Lean.Elab.Command HardwareEq

def out (fn : BitVec 5) (dw : BitVec 1) (a b : BitVec 64) : BitVec 64 :=
  (Generated.RocketALU.eval { io_fn := fn, io_dw := dw, io_in1 := a, io_in2 := b }).io_out

def ports : Binding :=
  { model := ``out, controls := [⟨"fn", 5⟩, ⟨"dw", 1⟩]
    left := ⟨"in1", 64⟩, right := ⟨"in2", 64⟩, output := ⟨"out", 64⟩ }

def sum (a b : BitVec 64) := a + b
def word (a b : BitVec 64) := ((a + b).setWidth 32).signExtend 64

def req (dw : Nat) (ref : Name) : Request :=
  { left := "in1", right := "in2", output := "out"
    controls := [("fn", 0), ("dw", dw)], reference := ref }

set_option maxHeartbeats 2000000 in
run_cmd liftTermElabM do
  generate ports (req 1 ``sum) `SpinalLean.MuxSlice.Rocket.add
    `SpinalLean.MuxSlice.Rocket.full_bridge `SpinalLean.Generated.RocketALU
  generate ports (req 0 ``word) `SpinalLean.MuxSlice.Rocket.addw
    `SpinalLean.MuxSlice.Rocket.word_bridge `SpinalLean.Generated.RocketALU

run_cmd liftCoreM do
  for (n, live) in [(``add, false), (``addw, true)] do
    let used := (← getConstInfo n).value!.getUsedConstants
    unless (used.contains ``ite) == live do throwError "unexpected live mux in {n}"
    if used.any (`SpinalLean.Generated.RocketALU).isPrefixOf then
      throwError "unsliced generated dependencies in {n}"

example (a b : BitVec 64) : out 0#5 1#1 a b = add a b := full_bridge a b
example (a b : BitVec 64) : out 0#5 0#1 a b = addw a b := word_bridge a b
example : add 0x7fffffff 1 = 0x80000000 := by decide
example : addw 0x7fffffff 1 = 0xffffffff80000000 := by decide
#print add
#print addw
#print axioms full_bridge
#print axioms word_bridge
end SpinalLean.MuxSlice.Rocket
