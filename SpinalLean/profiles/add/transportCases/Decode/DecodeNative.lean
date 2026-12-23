import P5b

/-!
# P5tDecode: the compiled decoder of one Lean version on every P0 word

This file runs unchanged on Lean 4.29.0 and on Lean 4.36.0, each with its own P5a project and the reviewed
P5b lemmas. Each run proves statements about the `encdec_backwards` that this Lean version compiled.
The report must be the same on both versions, except the axiom and support lines.

* For every P0 word, `encdec_backwards w` is equal, as a term of the free monad, to `decodeTerm` of the three
  register fields of `w`. The four NTL hints give `pure (NTL h)`. Every other P0 word reads the Zicfilp enable
  and then gives the ADD with the source and destination indices of the word. There is no state premise.
* The sequential interpreter gives the P5b result `addResult` for this term, with the P5b register premises.
* A faulty decoder that changes an operand index in the ADD branch of the actual compiled term is rejected.
  A control shows that the rejection comes from that index.

`Decode.lean` relates the two compiled terms of `encdec_backwards`.
-/

open Lean Elab
open LeanRV64D LeanRV64D.Functions Sail.ArchSem SpinalLean.Riscv SpinalLean.P5b

set_option maxRecDepth 100000
set_option maxHeartbeats 8000000
set_option Elab.async false
set_option autoImplicit false

noncomputable section

namespace SpinalLean.Add.Decode

/-! ## The decoder term on a P0 word -/

/-- The value of `encdec_backwards` on the P0 word with fields `d`, `i` and `j`, in the free monad. -/
def decodeTerm (d i j : BitVec 5) : SailM instruction :=
  if d = 0 ∧ i = 0 ∧ j = 2 then pure (.NTL .NTL_P1)
  else if d = 0 ∧ i = 0 ∧ j = 3 then pure (.NTL .NTL_PALL)
  else if d = 0 ∧ i = 0 ∧ j = 4 then pure (.NTL .NTL_S1)
  else if d = 0 ∧ i = 0 ∧ j = 5 then pure (.NTL .NTL_ALL)
  else currentlyEnabled .Ext_Zicfilp >>= fun _ =>
    pure (.RTYPE (.Regidx j, .Regidx i, .Regidx d, .ADD))

/-! ## Steps through the chain of generated branches

Each generated branch is `cond >>= k`. A branch that does not match gives `pure none`, and `k none` is the next
branch. Lean 4.36.0 makes `k` a join point and moves it into the two arms of the condition, so `miss` and `hit`
have a second form. From the PAUSE branch on, Lean 4.36.0 also reads the PAUSE enable before the join point. -/

section Steps

variable {α β : Type} {x y : SailM (Option α)} {k : Option α → SailM β} {r : SailM β} {b : Bool}

theorem miss (h : x = pure none) (hk : k none = r) : x >>= k = r := by
  rw [h, pure_bind]; exact hk

theorem missIf (h : (if b then x else y) = pure none) (hk : k none = r) :
    (if b then x >>= k else y >>= k) = r := by
  cases b <;> simp only [Bool.false_eq_true, ↓reduceIte] at h ⊢ <;> exact miss h hk

theorem hit {v : α} (h : x = pure (some v)) (hk : k (some v) = r) : x >>= k = r := by
  rw [h, pure_bind]; exact hk

theorem hitIf {v : α} (h : (if b then x else y) = pure (some v)) (hk : k (some v) = r) :
    (if b then x >>= k else y >>= k) = r := by
  cases b <;> simp only [Bool.false_eq_true, ↓reduceIte] at h ⊢ <;> exact hit h hk

/-- A branch that reads one value and then does not match. The read stays in the term. The LPAD branch reads the
Zicfilp enable in this way. -/
theorem read {γ : Type} {c : SailM γ} (h : x = c >>= fun _ => pure none) (hk : k none = r) :
    x >>= k = c >>= fun _ => r := by
  rw [h, bind_assoc]; simp only [pure_bind, hk]

theorem iteFalse {γ : Type} {b : Bool} {x y r : SailM γ} (h : b = false) (hy : y = r) :
    (if b = true then x else y) = r := by
  subst h; exact hy

end Steps

theorem ntl_enabled : currentlyEnabled .Ext_Zihintntl = pure true := by rw [currentlyEnabled, hartSupports]

theorem pause_enabled : currentlyEnabled .Ext_Zihintpause = pure true := by rw [currentlyEnabled, hartSupports]

theorem pauseStep {γ : Type} {f : Bool → SailM γ} {r : SailM γ} (h : f true = r) :
    currentlyEnabled .Ext_Zihintpause >>= f = r := by
  rw [pause_enabled, pure_bind]; exact h

macro "decode_miss" : tactic => `(tactic| first | refine missIf ?_ ?_ | refine miss ?_ ?_)
macro "decode_hit" : tactic => `(tactic| first | apply hitIf | apply hit)

/-- The P0 walk through a decoder term. The goal is `F (encode 0 d i j) = T d i j` after `F` is unfolded. `T` gives
the four NTL hints for the hint fields and `currentlyEnabled .Ext_Zicfilp >>= fun _ => pure x` for the other fields.
The walk passes the Zicbop, NTL, PAUSE, LPAD, U-type, JAL, JALR, branch, immediate and shift-immediate branches and
takes the ADD branch. A step fails unless the branch condition has the expected value. -/
syntax "decode_walk " ident ppSpace term:max ppSpace term:max ppSpace term:max : tactic

macro_rules
  | `(tactic| decode_walk $t $d $i $j) => `(tactic| (
    obtain ⟨h7, hj, hi, h3, hd, hop, hcb, hp, hl, hn⟩ := fields 0 $d $i $j
    -- Zicbop fails on the low 15 bits.
    decode_miss
    · simp only [hcb, Bool.and_false]
      rfl
    -- The four NTL hints come before the RTYPE branches.
    by_cases hint : $d = 0 ∧ $i = 0 ∧ ($j = 2 ∨ $j = 3 ∨ $j = 4 ∨ $j = 5)
    · rcases hint with ⟨hd0, hi0, hj0 | hj0 | hj0 | hj0⟩
      all_goals
        subst hd0 hi0 hj0
        decode_hit
        · simp only [ntl_enabled]
          rfl
        · rfl
    have n2 : ¬($d = 0 ∧ $i = 0 ∧ $j = 2) := fun h => hint ⟨h.1, h.2.1, .inl h.2.2⟩
    have n3 : ¬($d = 0 ∧ $i = 0 ∧ $j = 3) := fun h => hint ⟨h.1, h.2.1, .inr (.inl h.2.2)⟩
    have n4 : ¬($d = 0 ∧ $i = 0 ∧ $j = 4) := fun h => hint ⟨h.1, h.2.1, .inr (.inr (.inl h.2.2))⟩
    have n5 : ¬($d = 0 ∧ $i = 0 ∧ $j = 5) := fun h => hint ⟨h.1, h.2.1, .inr (.inr (.inr h.2.2))⟩
    conv => rhs; simp only [$t:ident, decodeTerm, hint, n2, n3, n4, n5, ↓reduceIte]
    decode_miss
    · have h : (encdec_ntl_backwards_matches $j && ($d == 0 && $i == 0)) = false := by
        apply Bool.eq_false_iff.mpr
        intro ht
        simp only [Bool.and_eq_true, beq_iff_eq, ntl_match] at ht
        exact hint ⟨ht.2.1, ht.2.2, ht.1⟩
      simp only [hj, h7, hn, BitVec.reduceBEq, Bool.true_and, h]
      rfl
    -- PAUSE, LPAD and U-type. The Zicfilp enable is read, and its value is not used.
    first
    | refine read ?_ ?_
      · rw [pause_enabled, pure_bind]
        simp only [hp, Bool.and_false, Bool.false_eq_true, ↓reduceIte, hl, hop, reg_match]
        rfl
    | refine pauseStep ?_
      refine iteFalse ?_ ?_
      · simp only [hp, Bool.and_false]
      refine read ?_ ?_
      · simp only [Bool.false_eq_true, ↓reduceIte, hl, Bool.and_false, hop, reg_match]
        rfl
    -- JAL, JALR, branch, immediate and three shift-immediate forms.
    iterate 7
      decode_miss
      · simp only [hop, reg_match, h3, Bool.and_false, Bool.true_and,
          BitVec.reduceBEq, Bool.false_eq_true, ↓reduceIte]
    -- ADD, with the register fields of the word.
    decode_hit
    · simp only [h7, h3, hop, hj, hi, hd, reg_match, reg, pure_bind]
      rfl
    · rfl))

/-- `encdec_backwards` on every P0 word with fields `d`, `i` and `j`. No state premise. -/
theorem decode_term (d i j : BitVec 5) : encdec_backwards (encode 0 d i j) = decodeTerm d i j := by
  unfold encdec_backwards
  decode_walk decodeTerm d i j

/-- Every P0 word, as P5b reconstructs it from its fields. -/
theorem decode_word_term (w : BitVec 32) (h : w &&& 0xfe00707f = 0x33) :
    encdec_backwards w = decodeTerm (w.extractLsb 11 7) (w.extractLsb 19 15) (w.extractLsb 24 20) := by
  conv => lhs; rw [← reconstruct w h]
  exact decode_term _ _ _

/-! ## The sequential interpreter -/

theorem decodeTerm_run {s : State} {cfg : BitVec 64}
    (hm : s.regs.get? Register.cur_privilege = some Privilege.Machine)
    (hc : s.regs.get? Register.mseccfg = some cfg) (d i j : BitVec 5) :
    Riscv.run (decodeTerm d i j) s = .ok (addResult d i j) s := by
  unfold decodeTerm addResult
  split
  · rfl
  split
  · rfl
  split
  · rfl
  split
  · rfl
  rw [run_bind_ok (lpad_read hm hc)]
  rfl

/-- The P5b result for `encdec_backwards` itself, with the P5b register premises. -/
theorem decode_word_run {s : State} {cfg : BitVec 64}
    (hm : s.regs.get? Register.cur_privilege = some Privilege.Machine)
    (hc : s.regs.get? Register.mseccfg = some cfg) (w : BitVec 32) (h : w &&& 0xfe00707f = 0x33) :
    Riscv.run (encdec_backwards w) s =
      .ok (addResult (w.extractLsb 11 7) (w.extractLsb 19 15) (w.extractLsb 24 20)) s := by
  rw [decode_word_term w h]
  exact decodeTerm_run hm hc _ _ _

/-! ## The listed fault: a changed operand index in the ADD branch

The fault changes the actual compiled term. In the ADD branch, the generated code builds
`RTYPE (rs2, rs1, rd, ADD)`. The fault builds `RTYPE (rs1, rs2, rd, ADD)`. The two source indices are exchanged,
so the faulty instruction reads the same two registers and computes the same sum. -/

/-- Exchange the first two fields of each `RTYPE (_, _, _, ADD)` in a term. Also return the number of sites. -/
def swapAddSources (e : Expr) : MetaM (Expr × Nat) := do
  let sites ← IO.mkRef 0
  let e' ← Meta.transform e (post := fun x => do
    let some (rtype, arg) := (match x with | .app f a => some (f, a) | _ => none) | return .continue
    unless rtype.isConstOf ``instruction.RTYPE do return .continue
    let (p1, #[t1, t2, a, rest]) := arg.getAppFnArgs | return .continue
    let (p2, #[u1, u2, b, rest2]) := rest.getAppFnArgs | return .continue
    let (_, #[_, _, _, op]) := rest2.getAppFnArgs | return .continue
    unless p1 == ``Prod.mk && p2 == ``Prod.mk && op.isConstOf ``rop.ADD do return .continue
    sites.modify (· + 1)
    return .done (mkApp rtype (mkApp4 arg.getAppFn t1 t2 b (mkApp4 rest.getAppFn u1 u2 a rest2))))
  return (e', ← sites.get)

/-- Add `name` as a copy of a definition with exchanged ADD source fields. Exactly one site must change. -/
def addSwapped (name : Name) (type value : Expr) : MetaM Unit := do
  let (value', sites) ← swapAddSources value
  unless sites == 1 do throwError "expected one ADD constructor, found {sites}"
  addDecl (.defnDecl { name, levelParams := [], type, value := value', hints := .abbrev, safety := .safe })

run_cmd Command.liftTermElabM do
  let some (.defnInfo d) := (← getEnv).find? ``encdec_backwards | throwError "no encdec_backwards"
  addSwapped `SpinalLean.Add.Decode.Fault.swapped d.type d.value
  IO.println "FAULT encdec_backwards: one site, RTYPE (rs2, rs1, rd, ADD) becomes RTYPE (rs1, rs2, rd, ADD)"

/-- The expected value of the fault: the model value with exchanged sources outside the hints. -/
def swappedTerm (d i j : BitVec 5) : SailM instruction :=
  if d = 0 ∧ i = 0 ∧ (j = 2 ∨ j = 3 ∨ j = 4 ∨ j = 5) then decodeTerm d i j
  else currentlyEnabled .Ext_Zicfilp >>= fun _ => pure (.RTYPE (.Regidx i, .Regidx j, .Regidx d, .ADD))

theorem fault_term (d i j : BitVec 5) : Fault.swapped (encode 0 d i j) = swappedTerm d i j := by
  delta Fault.swapped
  decode_walk swappedTerm d i j

/-- A register file with the two registers that the Zicfilp check reads. -/
def machineState : State :=
  { regs := ((∅ : Std.ExtDHashMap Register RegisterType).insert Register.cur_privilege Privilege.Machine).insert
      Register.mseccfg 0#64
    mem := ∅, tags := (), cycleCount := 0, sailOutput := #[] }

theorem machine_privilege : machineState.regs.get? Register.cur_privilege = some Privilege.Machine := by
  simp [machineState, Std.ExtDHashMap.get?_insert]

theorem machine_mseccfg : machineState.regs.get? Register.mseccfg = some 0#64 := by
  simp [machineState]

/-- The fault differs from the compiled decoder on every P0 word outside the hints with two different source
indices. The interpreter shows the exchanged fields. -/
theorem fault_rejected (d i j : BitVec 5) (hint : ¬(d = 0 ∧ i = 0 ∧ (j = 2 ∨ j = 3 ∨ j = 4 ∨ j = 5))) (hij : i ≠ j) :
    Fault.swapped (encode 0 d i j) ≠ encdec_backwards (encode 0 d i j) := by
  rw [fault_term, decode_term]
  intro h
  have := congrArg (fun m => Riscv.run m machineState) h
  simp only [swappedTerm, hint, ↓reduceIte] at this
  rw [run_bind_ok (lpad_read machine_privilege machine_mseccfg),
    decodeTerm_run machine_privilege machine_mseccfg, addResult] at this
  have hints : ¬(d = 0 ∧ i = 0 ∧ j = 2) ∧ ¬(d = 0 ∧ i = 0 ∧ j = 3) ∧ ¬(d = 0 ∧ i = 0 ∧ j = 4) ∧
      ¬(d = 0 ∧ i = 0 ∧ j = 5) := by
    refine ⟨?_, ?_, ?_, ?_⟩ <;> intro h <;> exact hint ⟨h.1, h.2.1, by simp [h.2.2]⟩
  simp only [hints.1, hints.2.1, hints.2.2.1, hints.2.2.2, ↓reduceIte] at this
  injection this with h1
  injection h1 with h2
  injection h2 with h3
  injection h3 with h4
  exact hij h4

/-- The listed fault on `add x1, x2, x3`. -/
theorem fault_rejected_add : Fault.swapped (encode 0 1 2 3) ≠ encdec_backwards (encode 0 1 2 3) :=
  fault_rejected 1 2 3 (by decide) (by decide)

/-- Control: with equal source indices, or on a hint word, the fault gives the model value. So the rejection
comes only from the exchanged source indices. -/
theorem fault_control (d i j : BitVec 5) (h : d = 0 ∧ i = 0 ∧ (j = 2 ∨ j = 3 ∨ j = 4 ∨ j = 5) ∨ i = j) :
    Fault.swapped (encode 0 d i j) = encdec_backwards (encode 0 d i j) := by
  rw [fault_term, decode_term, swappedTerm]
  rcases h with h | rfl
  · split
    · rfl
    · contradiction
  · split
    · rfl
    · rename_i hint
      unfold decodeTerm
      have hints : ¬(d = 0 ∧ i = 0 ∧ i = 2) ∧ ¬(d = 0 ∧ i = 0 ∧ i = 3) ∧ ¬(d = 0 ∧ i = 0 ∧ i = 4) ∧
          ¬(d = 0 ∧ i = 0 ∧ i = 5) := by
        refine ⟨?_, ?_, ?_, ?_⟩ <;> intro h <;> exact hint ⟨h.1, h.2.1, by simp [h.2.2]⟩
      simp only [hints.1, hints.2.1, hints.2.2.1, hints.2.2.2, ↓reduceIte]

/-! ## Report -/

/-- The proofs may use the Lean foundations. The model constants themselves also use the external operation
`sys_enable_experimental_extensions` through `hartSupports`. The report checks that it comes from the model. -/
def foundations : List Name := [``propext, ``Classical.choice, ``Quot.sound]

/-- Constants inside `scope` that a proof uses. Follow definitions and proofs of this file, of P5b and of `scope`. -/
partial def usedIn (env : Environment) (start : Name) (scope : Name → Bool) : Array Name := Id.run do
  let follow (n : Name) := n == start || scope n || (`SpinalLean.Add.Decode).isPrefixOf n ||
    (`SpinalLean.P5b).isPrefixOf n
  let mut seen : NameSet := {}
  let mut todo := #[start]
  while h : todo.size > 0 do
    let n := todo[todo.size - 1]
    todo := todo.pop
    if seen.contains n then continue
    seen := seen.insert n
    if follow n then
      todo := todo ++ (env.find? n).elim #[] fun c => c.getUsedConstantsAsSet.toArray
  return seen.toArray.filter scope |>.qsort (·.toString < ·.toString)

/-- Check the kind and the axioms of each theorem, and print its role, axioms and support lemmas. Every
axiom must be a foundation or an axiom of the model constant `encdec_backwards`. The report also lists the axioms
that the proof adds to those of the constants in the statement. -/
def audit (theorems : List (Name × String)) : CoreM Unit := do
  let env ← getEnv
  let model := (← collectAxioms ``encdec_backwards).filter (!foundations.contains ·)
  for (n, role) in theorems do
    let some (.thmInfo info) := env.find? n | throwError "{n} is not a theorem"
    let axioms := (← collectAxioms n).qsort (·.toString < ·.toString)
    let bad := axioms.filter fun a => !foundations.contains a && !model.contains a
    unless bad.isEmpty do throwError "{n} uses the axioms {bad}"
    let mut statement : Array Name := #[]
    for c in info.type.getUsedConstants do
      statement := statement ++ (← collectAxioms c)
    let added := axioms.filter (!statement.contains ·)
    let support := usedIn env n fun m => (`SpinalLean.Riscv).isPrefixOf m
    IO.println s!"{role}"
    IO.println s!"  AXIOMS {n.componentsRev.head!}: {axioms.toList}, added by the proof: {added.toList}, support lemmas: {support.toList}"

/-- The theorems of this file with their report lines. `Decode.lean` reports the same lines for the base term. -/
def theorems : List (Name × String) := [
  (``decode_term, "TERM encdec_backwards: every P0 field triple gives decodeTerm, the four NTL hints, otherwise the Zicfilp read and the ADD with rd, rs1 and rs2 of the word"),
  (``decode_word_term, "TERM encdec_backwards: every word with w &&& 0xfe00707f = 0x33"),
  (``decodeTerm_run, "RUN decodeTerm: Machine privilege and mseccfg present give the P5b addResult"),
  (``decode_word_run, "RUN encdec_backwards: every P0 word gives the P5b addResult"),
  (``fault_term, "FAULT exchanged ADD sources: the faulty term gives swappedTerm on every P0 field triple"),
  (``fault_rejected, "REJECTED exchanged ADD sources: every P0 word outside the hints with rs1 /= rs2"),
  (``fault_rejected_add, "REJECTED exchanged ADD sources: add x1, x2, x3"),
  (``fault_control, "CONTROL exchanged ADD sources: equal on the hints and on rs1 = rs2")]

run_cmd Command.liftCoreM do
  let model := ((← collectAxioms ``encdec_backwards).filter (!foundations.contains ·)).qsort
    (·.toString < ·.toString)
  IO.println s!"MODEL encdec_backwards: external operations {model.toList}"
  audit theorems
  IO.println "NATIVE FINISHED"

end SpinalLean.Add.Decode

end
