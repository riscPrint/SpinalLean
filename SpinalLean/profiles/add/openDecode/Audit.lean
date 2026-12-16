import P5d

namespace SpinalLean.P5d.Tests

open LeanRV64D Riscv P5b
open SpinalLean.Add.Open.LeanRV64D.Functions (ext_decode)

#check @SpinalLean.P5d.decode_word
#print axioms SpinalLean.P5d.decode_word
#audit SpinalLean.P5d.decode_word SpinalLean.P5d.decode_add

-- These objects retain the external axiom. Keep them outside the open proof.
#audit_extern SpinalLean.Add.Specialize.LeanRV64D.Functions.ext_decode
  LeanRV64D.Functions.ext_decode SpinalLean.P5b.decode_word

-- Check the exact constructors on independent words, including the NTL overlap.
example (experimental : Unit → Bool) {s : State} {cfg : BitVec 64}
    (hm : s.regs.get? Register.cur_privilege = some Privilege.Machine)
    (hc : s.regs.get? Register.mseccfg = some cfg) :
    run (ext_decode experimental 0x002081b3) s = .ok (.RTYPE (.Regidx 2, .Regidx 1, .Regidx 3, .ADD)) s ∧
    run (ext_decode experimental 0x00200033) s = .ok (.NTL .NTL_P1) s ∧
    run (ext_decode experimental 0x00300033) s = .ok (.NTL .NTL_PALL) s ∧
    run (ext_decode experimental 0x00400033) s = .ok (.NTL .NTL_S1) s ∧
    run (ext_decode experimental 0x00500033) s = .ok (.NTL .NTL_ALL) s :=
  ⟨P5d.decode_word experimental hm hc 0x002081b3 rfl,
   P5d.decode_word experimental hm hc 0x00200033 rfl,
   P5d.decode_word experimental hm hc 0x00300033 rfl,
   P5d.decode_word experimental hm hc 0x00400033 rfl,
   P5d.decode_word experimental hm hc 0x00500033 rfl⟩

def expected : Prop :=
  ∀ (experimental : Unit → Bool) {s : State} {cfg : BitVec 64},
    s.regs.get? Register.cur_privilege = some Privilege.Machine →
    s.regs.get? Register.mseccfg = some cfg →
    ∀ w : BitVec 32, w &&& 0xfe00707f = 0x33 →
      run (ext_decode experimental w) s =
        .ok (addResult (w.extractLsb 11 7) (w.extractLsb 19 15) (w.extractLsb 24 20)) s

-- Both weaker statements are provable, and neither covers the requested domain.
theorem fixedOff {s : State} {cfg : BitVec 64}
    (hm : s.regs.get? Register.cur_privilege = some Privilege.Machine)
    (hc : s.regs.get? Register.mseccfg = some cfg)
    (w : BitVec 32) (h : w &&& 0xfe00707f = 0x33) :
    run (ext_decode (fun _ => false) w) s =
      .ok (addResult (w.extractLsb 11 7) (w.extractLsb 19 15) (w.extractLsb 24 20)) s :=
  P5d.decode_word (fun _ => false) hm hc w h

theorem restricted (experimental : Unit → Bool) {s : State} {cfg : BitVec 64}
    (hm : s.regs.get? Register.cur_privilege = some Privilege.Machine)
    (hc : s.regs.get? Register.mseccfg = some cfg)
    (w : BitVec 32) (h : w &&& 0xfe00707f = 0x33) (_ : w.extractLsb 19 15 ≠ 0) :
    run (ext_decode experimental w) s =
      .ok (addResult (w.extractLsb 11 7) (w.extractLsb 19 15) (w.extractLsb 24 20)) s :=
  P5d.decode_word experimental hm hc w h

open Lean in
run_cmd do
  let env ← getEnv
  let some (.defnInfo goal) := env.find? ``expected | throwError "missing expected type"
  for (name, fault) in [(``SpinalLean.P5d.decode_word, ""), (``fixedOff, "fixed experimental setting"),
                        (``restricted, "restricted rs1")] do
    let some (.thmInfo th) := env.find? name | throwError "missing theorem {name}"
    let .ok same := Kernel.isDefEq env {} th.type goal.value | throwError "comparison failed: {name}"
    unless same == fault.isEmpty do throwError "unexpected type comparison for {name}"
    if !same then logInfo m!"REJECTED: {fault}"

end SpinalLean.P5d.Tests
