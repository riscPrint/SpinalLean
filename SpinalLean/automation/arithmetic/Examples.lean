import Arithmetic
import HardwareEq
import Model
import Reference

namespace SpinalLean.Arithmetic.Examples
open SpinalLean.HardwareEq SpinalLean.Fixture Lean.Elab.Command

-- The fixed inputs come from checker/fixtures/contract.json.
def ports : Binding :=
  { model := ``aluOut, controls := [⟨"fn", 5⟩, ⟨"dw", 1⟩]
    left := ⟨"in1", 64⟩, right := ⟨"in2", 64⟩, output := ⟨"out", 64⟩ }

def addRequest : Request :=
  { left := "in1", right := "in2", output := "out"
    controls := [("fn", 0), ("dw", 1)], reference := ``refAdd }

def addwRequest : Request :=
  { left := "in1", right := "in2", output := "out"
    controls := [("fn", 0), ("dw", 0)], reference := ``refAddw }

theorem add : ∀ a b : BitVec 64, aluOut 0#5 1#1 a b = refAdd a b := by
  prove_bv_add aluOut against refAdd

theorem addw : ∀ a b : BitVec 64, aluOut 0#5 0#1 a b = refAddw a b := by
  prove_bv_add aluOut against refAddw

run_cmd liftCoreM do
  check ports addRequest ``add
  check ports addwRequest ``addw

-- Change only the extension in the word branch of Model.lean.
def zeroExt (fn : BitVec 5) (dw : BitVec 1) (a b : BitVec 64) : BitVec 64 :=
  let sum := a + b
  if fn = 0#5 then (if dw = 1#1 then sum else (sum.setWidth 32).zeroExtend 64) else a

def mutant := { ports with model := ``zeroExt }

theorem mutantAdd : ∀ a b : BitVec 64, zeroExt 0#5 1#1 a b = refAdd a b := by
  prove_bv_add zeroExt against refAdd

run_cmd liftCoreM <| check mutant addRequest ``mutantAdd

-- A saved result for the original output cannot discharge the mutant goal.
/-- error: claim type mismatch for SpinalLean.Arithmetic.Examples.addw -/
#guard_msgs in
run_cmd liftCoreM <| check mutant addwRequest ``addw

-- Require the specific residual equality from the same strategy.
/--
error: unsolved goals
a✝ b✝ : BitVec 64
⊢ BitVec.zeroExtend 64 (BitVec.setWidth 32 a✝ + BitVec.setWidth 32 b✝) =
    BitVec.signExtend 64 (BitVec.setWidth 32 a✝ + BitVec.setWidth 32 b✝)
-/
#guard_msgs in
example : ∀ a b : BitVec 64, zeroExt 0#5 0#1 a b = refAddw a b := by
  prove_bv_add zeroExt against refAddw

theorem witness :
    zeroExt 0#5 0#1 0x7fffffff 1 = 0x0000000080000000#64 ∧
    refAddw 0x7fffffff 1 = 0xffffffff80000000#64 := by decide

theorem refuted : ¬ (∀ a b : BitVec 64, zeroExt 0#5 0#1 a b = refAddw a b) := by
  intro claim
  have h := claim 0x7fffffff 1
  rw [witness.1, witness.2] at h
  exact absurd h (by decide)

#print axioms add
#print axioms addw
#print axioms mutantAdd
#print axioms witness
#print axioms refuted

end SpinalLean.Arithmetic.Examples

open SpinalLean.Fixture SpinalLean.Arithmetic.Examples in
def main : IO Unit := do
  let a := 0x7fffffff#64
  let b := 1#64
  let full := aluOut 0#5 1#1 a b
  let word := aluOut 0#5 0#1 a b
  let bad := zeroExt 0#5 0#1 a b
  unless full == refAdd a b && word == refAddw a b && bad != word do
    throw <| IO.userError "unexpected result at the word sign boundary"
  IO.println s!"ADD {full}, ADDW {word}, zero-extended ADDW {bad}"
