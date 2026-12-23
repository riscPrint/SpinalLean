import HardwareEq

namespace SpinalLean.HardwareEq.Tests
open Lean Elab.Command

-- Two different selector settings choose the same path. Even so, the
-- recipient requires the stated selector value and the stated output.
def result (sel : BitVec 2) (enable : BitVec 1) (x y : BitVec 4) : BitVec 4 :=
  if enable = 0 then 0 else if sel = 0 then y + -x else x + -y

def difference (x y : BitVec 4) := x - y

def ports : Binding :=
  { model := ``result, controls := [⟨"sel", 2⟩, ⟨"enable", 1⟩]
    left := ⟨"x", 4⟩, right := ⟨"y", 4⟩, output := ⟨"result", 4⟩ }

def request : Request :=
  { left := "x", right := "y", output := "result"
    controls := [("sel", 2), ("enable", 1)], reference := ``difference }

-- Independent, hand-written target. Both controls and operand order are live.
theorem correct (x y : BitVec 4) : result 2#2 1#1 x y = difference x y :=
  BitVec.add_neg_eq_sub

theorem live :
    result 2#2 1#1 8 1 = 7 ∧ result 2#2 1#1 1 8 = 9 ∧
    result 0#2 1#1 8 1 = 9 ∧ result 2#2 0#1 8 1 = 0 := by decide

run_cmd liftCoreM <| check ports request ``correct

-- The two input widths and the output width can all differ.
def pack (enable : BitVec 1) (x : BitVec 2) (y : BitVec 3) : BitVec 5 :=
  if enable = 1 then x ++ y else 0

def joined (x : BitVec 2) (y : BitVec 3) : BitVec 5 := x ++ y
theorem packCorrect (x : BitVec 2) (y : BitVec 3) : pack 1#1 x y = joined x y := rfl

run_cmd liftCoreM do
  let packPorts : Binding :=
    { model := ``pack, controls := [⟨"enable", 1⟩]
      left := ⟨"x", 2⟩, right := ⟨"y", 3⟩, output := ⟨"z", 5⟩ }
  let packRequest : Request :=
    { left := "x", right := "y", output := "z"
      controls := [("enable", 1)], reference := ``joined }
  check packPorts packRequest ``packCorrect

-- With no controls the model and reference can have the same type.
-- A reflexive proof must not certify a reference against itself.
theorem circular (x y : BitVec 4) : difference x y = difference x y := rfl

/-- error: the hardware output and the reference must be distinct definitions -/
#guard_msgs in
run_cmd liftCoreM do
  let model := { ports with model := ``difference, controls := [] }
  let req := { request with controls := [] }
  check model req ``circular

-- A different name does not make a wrapper independent. Each of these
-- closes with `rfl`, so the check must refuse the dependency itself.
def wrapper (x y : BitVec 4) := difference x y
theorem viaWrapper (x y : BitVec 4) : wrapper x y = difference x y := rfl

/-- error: the hardware model SpinalLean.HardwareEq.Tests.wrapper depends on the reference SpinalLean.HardwareEq.Tests.difference -/
#guard_msgs in
run_cmd liftCoreM do
  check { ports with model := ``wrapper, controls := [] } { request with controls := [] } ``viaWrapper

def outer (x y : BitVec 4) := wrapper x y
theorem viaOuter (x y : BitVec 4) : outer x y = difference x y := rfl

/-- error: the hardware model SpinalLean.HardwareEq.Tests.outer depends on the reference SpinalLean.HardwareEq.Tests.difference -/
#guard_msgs in
run_cmd liftCoreM do
  check { ports with model := ``outer, controls := [] } { request with controls := [] } ``viaOuter

-- The controls do not hide the call.
def gated (sel : BitVec 2) (enable : BitVec 1) (x y : BitVec 4) :=
  if enable = 0 then 0 else if sel = 0 then 0 else outer x y
theorem viaGated (x y : BitVec 4) : gated 2#2 1#1 x y = difference x y := rfl

/-- error: the hardware model SpinalLean.HardwareEq.Tests.gated depends on the reference SpinalLean.HardwareEq.Tests.difference -/
#guard_msgs in
run_cmd liftCoreM <| check { ports with model := ``gated } request ``viaGated

-- The reverse direction: a reference written in terms of the model.
def copied (x y : BitVec 4) := result 2#2 1#1 x y
theorem viaCopy (x y : BitVec 4) : result 2#2 1#1 x y = copied x y := rfl

/-- error: the reference SpinalLean.HardwareEq.Tests.copied depends on the hardware model SpinalLean.HardwareEq.Tests.result -/
#guard_msgs in
run_cmd liftCoreM <| check ports { request with reference := ``copied } ``viaCopy

-- Controls: a model may use its own helpers and the same library operators
-- as the reference.
def negated (y : BitVec 4) := -y
def helped (sel : BitVec 2) (enable : BitVec 1) (x y : BitVec 4) :=
  if enable = 0 then 0 else if sel = 0 then y + negated x else x + negated y
theorem helpedCorrect (x y : BitVec 4) : helped 2#2 1#1 x y = difference x y :=
  BitVec.add_neg_eq_sub

run_cmd liftCoreM <| check { ports with model := ``helped } request ``helpedCorrect

-- Known limit: a helper that both sides call is not detected. Only the
-- offline checker loads the reference and the model as separate exports.
def common (x y : BitVec 4) := x - y
def sharedModel (x y : BitVec 4) := common x y
def sharedReference (x y : BitVec 4) := common x y
theorem viaCommon (x y : BitVec 4) : sharedModel x y = sharedReference x y := rfl

run_cmd liftCoreM do
  check { ports with model := ``sharedModel, controls := [] }
    { request with controls := [], reference := ``sharedReference } ``viaCommon

-- The restricted theorem is true even for this broken model.
def faulty (sel : BitVec 2) (enable : BitVec 1) (x y : BitVec 4) :=
  if x.toNat < 8 then result sel enable x y else 0

def broken := { ports with model := ``faulty }

theorem restricted (x y : BitVec 4) (h : x.toNat < 8) :
    faulty 2#2 1#1 x y = difference x y := by
  rw [faulty, ite_eq_left h, correct]

theorem witness : faulty 2#2 1#1 8 1 ≠ difference 8 1 := by decide

/-- error: claim type mismatch for SpinalLean.HardwareEq.Tests.restricted -/
#guard_msgs in
run_cmd liftCoreM <| check broken request ``restricted

/-- error: operand restrictions are not permitted -/
#guard_msgs in
run_cmd liftCoreM <| check broken { request with restrictions := ["x < 8"] } ``restricted

theorem swapped (x y : BitVec 4) : result 2#2 1#1 y x = difference y x := correct y x
theorem tied (x _y : BitVec 4) : result 2#2 1#1 x x = difference x x := correct x x
theorem changedControl (x y : BitVec 4) : result 3#2 1#1 x y = difference x y :=
  BitVec.add_neg_eq_sub

def otherOutput := result
theorem changedOutput (x y : BitVec 4) : otherOutput 2#2 1#1 x y = difference x y := correct x y

def otherReference := difference
theorem changedReference (x y : BitVec 4) : result 2#2 1#1 x y = otherReference x y := correct x y

/-- error: claim type mismatch for SpinalLean.HardwareEq.Tests.swapped -/
#guard_msgs in
run_cmd liftCoreM <| check ports request ``swapped

/-- error: claim type mismatch for SpinalLean.HardwareEq.Tests.tied -/
#guard_msgs in
run_cmd liftCoreM <| check ports request ``tied

/-- error: claim type mismatch for SpinalLean.HardwareEq.Tests.changedControl -/
#guard_msgs in
run_cmd liftCoreM <| check ports request ``changedControl

/-- error: claim type mismatch for SpinalLean.HardwareEq.Tests.changedOutput -/
#guard_msgs in
run_cmd liftCoreM <| check ports request ``changedOutput

/-- error: claim type mismatch for SpinalLean.HardwareEq.Tests.changedReference -/
#guard_msgs in
run_cmd liftCoreM <| check ports request ``changedReference

/-- error: operand or output name mismatch -/
#guard_msgs in
run_cmd liftCoreM <| check ports { request with output := "debug" } ``correct

/-- error: operand or output name mismatch -/
#guard_msgs in
run_cmd liftCoreM <| check ports { request with left := "y", right := "x" } ``correct

/-- error: port names must be nonempty and distinct -/
#guard_msgs in
run_cmd liftCoreM <| check { ports with right := ports.left } request ``correct

/-- error: port widths must be positive -/
#guard_msgs in
run_cmd liftCoreM <| check { ports with output := ⟨"result", 0⟩ } request ``correct

/-- error: expected every control exactly once in binding order -/
#guard_msgs in
run_cmd liftCoreM <| check ports { request with controls := [("sel", 2)] } ``correct

/-- error: expected every control exactly once in binding order -/
#guard_msgs in
run_cmd liftCoreM <| check ports { request with controls := [("sel", 2), ("sel", 1)] } ``correct

/-- error: control sel does not fit its width -/
#guard_msgs in
run_cmd liftCoreM <| check ports { request with controls := [("sel", 6), ("enable", 1)] } ``correct

/-- error: expected a theorem for SpinalLean.HardwareEq.Tests.result -/
#guard_msgs in
run_cmd liftCoreM <| check ports request ``result

/-- error: expected a safe definition SpinalLean.HardwareEq.Tests.result with the bound port types -/
#guard_msgs in
run_cmd liftCoreM <| check { ports with output := ⟨"result", 5⟩ } request ``correct

/-- error: expected a safe definition SpinalLean.HardwareEq.Tests.joined with the bound port types -/
#guard_msgs in
run_cmd liftCoreM <| check ports { request with reference := ``joined } ``correct

#print axioms packCorrect
#print axioms correct
#print axioms live
#print axioms restricted
#print axioms witness

end SpinalLean.HardwareEq.Tests
