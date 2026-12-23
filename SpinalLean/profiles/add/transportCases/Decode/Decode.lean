import Transport
import DecodeNative

/-!
# P5tDecode: `encdec_backwards` on Lean 4.29.0 and Lean 4.36.0

The P5a dumps give the Lean 4.29.0 (base) and Lean 4.36.0 (target) terms of `encdec_backwards`. This file runs in
the target environment, after `DecodeNative.lean`. It does these steps:

1. Check that the target dump agrees with the target environment. The four proof helpers
   `encdec_backwards._proof_1` to `_proof_4` have reversed numbers in the target. Pair each base helper with the
   one target helper that has the same rebuilt statement. Rebuild the base term with the unpatched dump reader of
   `compat/lean/Transport.lean` and these pairs. Other model names refer to the target constants of that name.
2. The unrestricted comparison, for every 32-bit word. Repeat the P5t trial: the bare reflexivity proof goes to
   the kernel with the P5t budget. Count the places where the two terms differ.
3. The comparison on every P0 word. Prove the `decode_term` statement of `DecodeNative.lean` for the base term
   with the same walk, and conclude that the base term equals the target constant on every P0 word.
4. The listed fault. Exchange the ADD source fields in the base term. The relation rejects the result on every P0
   word outside the hints with two different source indices, and the control accepts it elsewhere.
5. Audit the dependencies. Follow the base dump from `encdec_backwards`. Compare each model dependency with the
   target dump, and check each changed model definition again by `rfl`. Count the changed toolchain
   dependencies. These stay open. Report the axioms of every theorem.

The result is local: the base term uses the target library and the target definitions of the other model
constants. A full transport also needs the toolchain declarations, which this file does not compare.
-/

open Lean Elab
open LeanRV64D LeanRV64D.Functions Sail.ArchSem SpinalLean.Riscv SpinalLean.P5b

set_option maxRecDepth 100000
set_option maxHeartbeats 8000000
set_option Elab.async false
set_option autoImplicit false

namespace SpinalLean.Add.Decode

/-- The root of P5tDecode. -/
def root : String := "LeanRV64D.Functions.encdec_backwards"

private def required (key : String) : IO String := do
  let some s ← IO.getEnv key | throw <| IO.userError s!"missing {key}"
  return s

/-- All blocks of a dump directory, with a flag for the model file. -/
private def loadDump (dir : String) : IO (Std.HashMap String (Block × Bool × String)) := do
  let mut out := {}
  for (file, model) in [("model.txt", true), ("core.txt", false)] do
    for text in ((← IO.FS.readFile s!"{dir}/{file}").splitOn "\n\n").filter (!·.isEmpty) do
      let b ← IO.ofExcept (parseBlock text)
      if out.contains b.name then throw <| IO.userError s!"{dir} names {b.name} twice"
      out := out.insert b.name (b, model, text.trimAscii.toString)
  return out

/-- The target constants by their printed name, without ambiguous names, as in `Transport.run`. -/
private def targetNames (env : Environment) : Std.HashMap String Name := Id.run do
  let mut names : Std.HashMap String Name := {}
  let mut ambiguous : Std.HashSet String := {}
  for (n, _) in env.constants.map₁.toList do
    if names.contains n.toString then ambiguous := ambiguous.insert n.toString
    names := names.insert n.toString n
  for n in ambiguous do names := names.erase n
  return names

/-- Add a declaration in a separate task with the P5t kernel budget. -/
private def kernelTry (d : Declaration) : Meta.MetaM (Except Kernel.Exception Environment) := do
  let env ← getEnv
  return (Task.spawn fun _ => env.addDeclCore 3500000 100000 d none).get

/-- Names reached from `root` in a dump. Proof terms are not in the dump, so theorems are leaves. -/
private def dumpClosure (dump : Std.HashMap String (Block × Bool × String)) (root : String) : Array String :=
  (reach #[root] (fun n => (dump[n]?).elim #[] (·.1.uses))
    (fun n => (dump[n]?).any (·.1.kind != "theorem"))).toArray.qsort (· < ·)

/-- The four proof helpers of `encdec_backwards`. -/
def helpers : List String := (List.range 4).map fun k => s!"{root}._proof_{k + 1}"

/-- Pair each base proof helper with the one target helper that has the same rebuilt statement. -/
private def pairHelpers (base : Std.HashMap String (Block × Bool × String)) (names : Std.HashMap String Name) :
    MetaM (List (String × String)) := do
  let env ← getEnv
  helpers.mapM fun b => do
    let some (block, true, _) := base[b]? | throwError "the base dump has no model theorem {b}"
    unless block.kind == "theorem" do throwError "{b} is not a theorem"
    let [type] ← ofExcept (build names [] block) | throwError "{b} has more than a statement"
    let same ← helpers.filterM fun t => do
      let some c := names[t]? >>= env.find? | throwError "the target has no constant {t}"
      let .thmInfo _ := c | throwError "{t} is not a theorem"
      return (← dropMetadata c.type) == type
    let [t] := same | throwError "{b} matches the target helpers {same}"
    return (b, t)

/-- Check the target dump of `encdec_backwards` against the target environment and rebuild its base term with
`names`. Return the type, the base value and the target value. -/
private def rebuild (base target : Std.HashMap String (Block × Bool × String)) (names : Std.HashMap String Name) :
    MetaM (Expr × Expr × Expr) := do
  let some (b, true, _) := base[root]? | throwError "the base dump has no model definition {root}"
  let some (t, true, _) := target[root]? | throwError "the target dump has no model definition {root}"
  let some c := (targetNames (← getEnv))[root]? >>= (← getEnv).find? | throwError "the target has no constant {root}"
  let (_, header, terms) := describe c
  let terms ← terms.mapM fun e => dropMetadata e
  let same := match build (targetNames (← getEnv)) [] t with | .ok es => es == terms | .error _ => false
  unless t.header == header && same do throwError "the target dump of {root} differs from the target environment"
  unless b.header == header do throwError "the base header of {root} differs: {b.header}"
  let [type, value] ← ofExcept (build names [] b) | throwError "{root} is not a definition"
  unless type == terms[0]! do throwError "the base type of {root} differs"
  return (type, value, terms[1]!)

/-- Replace each `let` by its value. The join points of Lean 4.36.0 are `let` declarations. -/
private def zeta (e : Expr) : CoreM Expr :=
  Core.transform e (post := fun e => return .done <| match e with | .letE _ _ v b _ => b.instantiate1 v | _ => e)

/-- Move each `bind` of an `if` into the two arms: `(if c then x else y) >>= k` becomes
`if c then x >>= k else y >>= k`. Return the number of moved binds. -/
private def distribute (e : Expr) : CoreM (Expr × Nat) := do
  let sites ← IO.mkRef 0
  let e' ← Core.transform e (post := fun e => do
    let (bind, #[m, inst, α, β, x, k]) := e.getAppFnArgs | return .done e
    unless bind == ``Bind.bind do return .done e
    let (ite, #[_, c, dec, a, b]) := x.getAppFnArgs | return .done e
    unless ite == ``ite do return .done e
    sites.modify (· + 1)
    let f := e.getAppFn
    return .done (mkApp5 x.getAppFn (mkApp m β) c dec (mkAppN f #[m, inst, α, β, a, k]) (mkAppN f #[m, inst, α, β, b, k])))
  return (e', ← sites.get)

/-- The head of a term for the report: the constant name, or the kind of term. -/
private def head (e : Expr) : String :=
  if e.getAppFn.isConst then toString e.getAppFn.constName! else e.getAppFn.ctorName

/-- Places where two terms differ. Descend while both sides have the same head and the same number of arguments.
Each place gives one label. Pairs of subterms with the same structural hashes count once. -/
private partial def differences (a b : Expr) : StateM (Std.HashSet (UInt64 × UInt64) × Array String) Unit := do
  if a == b then return
  let key := (a.hash, b.hash)
  if (← get).1.contains key then return
  modify fun (seen, l) => (seen.insert key, l)
  let site := modify fun (seen, l) => (seen, l.push s!"{head a} against {head b}")
  match a, b with
  | .app .., .app .. =>
    let (f, xs, g, ys) := (a.getAppFn, a.getAppArgs, b.getAppFn, b.getAppArgs)
    let same := (f.isConst && g.isConst && f.constName! == g.constName!) || (!f.isConst && !g.isConst)
    if xs.size == ys.size && same then
      differences f g
      for (x, y) in xs.zip ys do differences x y
    else site
  | .lam _ t x _, .lam _ u y _ => differences t u; differences x y
  | .forallE _ t x _, .forallE _ u y _ => differences t u; differences x y
  | .letE _ t v x _, .letE _ u w y _ => differences t u; differences v w; differences x y
  | .proj _ i x, .proj _ j y => if i == j then differences x y else site
  | _, _ => site

/-- The labels with their number of places, sorted. -/
private def summary (labels : Array String) : List String :=
  let counts := labels.foldl (fun (m : Std.HashMap String Nat) l => m.insert l (m.getD l 0 + 1)) {}
  (counts.toArray.qsort (·.1 < ·.1)).toList.map fun (l, n) => s!"{n} × {l}"

run_cmd Command.liftTermElabM do
  let base ← loadDump (← required "P5T_BASE")
  let target ← loadDump (← required "P5T_TARGET")
  let names := targetNames (← getEnv)
  -- The proof helpers. The pairs must be a permutation of the four target helpers.
  let pairs ← pairHelpers base names
  unless (pairs.map (·.2)).toArray.qsort (· < ·) == helpers.toArray do throwError "the helper pairs are not a permutation"
  for (b, t) in pairs do
    IO.println s!"HELPER {b}: the base statement is the statement of the target {t}"
  let paired := pairs.foldl (fun m (b, t) => m.insert b names[t]!) names
  let (type, value, targetValue) ← rebuild base target paired
  IO.println s!"TARGET {root}: the target dump matches the target environment"
  if value == targetValue then throwError "the base value of {root} is the target value"
  IO.println s!"CHANGED {root}: same header and type, different value"
  -- Without the pairs, the kernel must reject the rebuilt base term.
  let (_, plain, _) ← rebuild base target names
  let plainDecl := Declaration.defnDecl {
    name := `SpinalLean.Add.Decode.Plain.encdec_backwards, levelParams := [], type := type, value := plain,
    hints := .abbrev, safety := .safe }
  match ← kernelTry plainDecl with
  | .ok _ => throwError "the kernel accepts the base term with the base helper names"
  | .error (.funExpected _ _ e) =>
    let f := e.getAppFn
    unless f.isConst && helpers.contains f.constName!.toString do
      throwError "the base term with the base helper names fails at another function"
    IO.println s!"REJECTED base term with the base helper names: the kernel expects a function at {f.constName!}"
  | .error _ => throwError "the base term with the base helper names fails for another reason"
  addDecl (.defnDecl {
    name := `SpinalLean.Add.Decode.Base.encdec_backwards, levelParams := [], type := type, value := value,
    hints := .abbrev, safety := .safe })
  -- The unrestricted comparison. P5t sent the bare reflexivity proof to the kernel. Repeat it in a separate trial.
  let baseConst := mkConst `SpinalLean.Add.Decode.Base.encdec_backwards
  let trial := Declaration.thmDecl {
    name := `SpinalLean.Add.Decode.Rfl.encdec_backwards, levelParams := [],
    type := ← Meta.mkEq baseConst (mkConst ``encdec_backwards), value := ← Meta.mkEqRefl baseConst }
  match ← kernelTry trial with
  | .ok _ => IO.println s!"UNRESTRICTED {root}: the bare reflexivity proof is accepted"
  | .error (.declTypeMismatch ..) =>
    IO.println s!"UNRESTRICTED {root}: the bare reflexivity proof fails with a declaration type mismatch, as in P5t"
  | .error .deterministicTimeout =>
    IO.println s!"UNRESTRICTED {root}: the bare reflexivity proof exceeds the P5t kernel budget"
  | .error _ => throwError "unexpected kernel error for the reflexivity trial of {root}"
  let ((), _, raw) := (differences value targetValue).run ({}, #[])
  IO.println s!"UNRESTRICTED {root}: the terms differ at {summary raw}"
  let (normal, moved) ← distribute (← zeta value)
  let ((), _, rest) := (differences normal (← zeta targetValue)).run ({}, #[])
  IO.println s!"UNRESTRICTED {root}: with each let inlined and {moved} binds of an if moved into its arms, the terms differ at {summary rest}"
  IO.println s!"OPEN {root} for every 32-bit word: no proof"
  -- The listed fault in the base term.
  addSwapped `SpinalLean.Add.Decode.Base.swapped type value
  IO.println "FAULT base encdec_backwards: one site, RTYPE (rs2, rs1, rd, ADD) becomes RTYPE (rs1, rs2, rd, ADD)"

/-! ## The base term on every P0 word -/

theorem base_decode_term (d i j : BitVec 5) : Base.encdec_backwards (encode 0 d i j) = decodeTerm d i j := by
  delta Base.encdec_backwards
  decode_walk decodeTerm d i j

theorem base_decode_word_term (w : BitVec 32) (h : w &&& 0xfe00707f = 0x33) :
    Base.encdec_backwards w = decodeTerm (w.extractLsb 11 7) (w.extractLsb 19 15) (w.extractLsb 24 20) := by
  conv => lhs; rw [← reconstruct w h]
  exact base_decode_term _ _ _

/-- The Lean 4.29.0 term equals the Lean 4.36.0 term on every P0 word, with all fields and all hints. -/
theorem transport_word (w : BitVec 32) (h : w &&& 0xfe00707f = 0x33) :
    Base.encdec_backwards w = encdec_backwards w := by
  rw [base_decode_word_term w h, decode_word_term w h]

theorem base_decode_word_run {s : State} {cfg : BitVec 64}
    (hm : s.regs.get? Register.cur_privilege = some Privilege.Machine)
    (hc : s.regs.get? Register.mseccfg = some cfg) (w : BitVec 32) (h : w &&& 0xfe00707f = 0x33) :
    Riscv.run (Base.encdec_backwards w) s =
      .ok (addResult (w.extractLsb 11 7) (w.extractLsb 19 15) (w.extractLsb 24 20)) s := by
  rw [transport_word w h]
  exact decode_word_run hm hc w h

/-! ## The listed fault in the base term -/

theorem base_fault_term (d i j : BitVec 5) : Base.swapped (encode 0 d i j) = swappedTerm d i j := by
  delta Base.swapped
  decode_walk swappedTerm d i j

/-- The relation rejects the faulty base term on every P0 word outside the hints with two different sources. -/
theorem base_fault_rejected (d i j : BitVec 5) (hint : ¬(d = 0 ∧ i = 0 ∧ (j = 2 ∨ j = 3 ∨ j = 4 ∨ j = 5)))
    (hij : i ≠ j) : Base.swapped (encode 0 d i j) ≠ encdec_backwards (encode 0 d i j) := by
  rw [base_fault_term, ← fault_term]
  exact fault_rejected d i j hint hij

theorem base_fault_rejected_add : Base.swapped (encode 0 1 2 3) ≠ encdec_backwards (encode 0 1 2 3) :=
  base_fault_rejected 1 2 3 (by decide) (by decide)

theorem base_fault_control (d i j : BitVec 5)
    (h : d = 0 ∧ i = 0 ∧ (j = 2 ∨ j = 3 ∨ j = 4 ∨ j = 5) ∨ i = j) :
    Base.swapped (encode 0 d i j) = encdec_backwards (encode 0 d i j) := by
  rw [base_fault_term, ← fault_term]
  exact fault_control d i j h

#print axioms transport_word
#print axioms base_fault_rejected

/-! ## Report -/

run_cmd Command.liftTermElabM do
  let env ← getEnv
  audit [
    (``base_decode_term, "TERM base encdec_backwards: every P0 field triple gives decodeTerm"),
    (``base_decode_word_term, "TERM base encdec_backwards: every word with w &&& 0xfe00707f = 0x33"),
    (``transport_word, "LOCAL encdec_backwards on every P0 word: the Lean 4.29.0 term equals the Lean 4.36.0 term"),
    (``base_decode_word_run, "RUN base encdec_backwards: every P0 word gives the P5b addResult"),
    (``base_fault_term, "FAULT base, exchanged ADD sources: the faulty term gives swappedTerm on every P0 field triple"),
    (``base_fault_rejected, "REJECTED base, exchanged ADD sources: every P0 word outside the hints with rs1 /= rs2"),
    (``base_fault_rejected_add, "REJECTED base, exchanged ADD sources: add x1, x2, x3"),
    (``base_fault_control, "CONTROL base, exchanged ADD sources: equal on the hints and on rs1 = rs2")]
  -- The model closure from the base dump, compared with the target dump.
  let base ← loadDump (← required "P5T_BASE")
  let target ← loadDump (← required "P5T_TARGET")
  let names := targetNames env
  let closure := dumpClosure base root
  let model := closure.filter fun n => (base[n]?).any (·.2.1)
  let core := closure.filter fun n => (base[n]?).any (!·.2.1)
  let missing := closure.filter (!base.contains ·)
  unless missing.isEmpty do throwError "the base dump lacks {missing}"
  let differs (n : String) : Bool := match base[n]?, target[n]? with
    | some (_, _, a), some (_, _, b) => a != b
    | _, _ => true
  let changedModel := model.filter fun n => n != root && differs n && !helpers.contains n
  let changedCore := core.filter differs
  let modelAxioms ← collectAxioms ``encdec_backwards
  let changedHelpers := helpers.filter differs
  IO.println s!"CLOSURE {root}: {model.size} model and {core.size} toolchain declarations in the base dump"
  IO.println s!"  HELPERS {root}: {changedHelpers.length} renamed proof helpers, paired by statement above"
  IO.println s!"  MODEL {root}: {model.size - 1 - changedHelpers.length - changedModel.size} identical dumps, changed {changedModel.toList}"
  for n in changedModel do
    -- Repeat the P5t check of a changed model dependency in the target kernel.
    let some (b, _, _) := base[n]? | throwError "no block {n}"
    let some c := names[n]? >>= (← getEnv).find? | throwError "the target has no constant {n}"
    unless b.kind == "def" && b.header.endsWith " safety=safe" do throwError "{n} is not a safe definition"
    let ps := c.levelParams
    unless ps.length == b.levels do throwError "{n} has other universe parameters"
    let [type, value] ← ofExcept (build names ps b) | throwError "{n} is not a definition"
    let baseName := Name.mkStr `SpinalLean.Add.Decode.Dependency n
    addDecl (.defnDecl { name := baseName, levelParams := ps, type, value, hints := .abbrev, safety := .safe })
    let ls := ps.map Level.param
    let .sort u ← Meta.whnf (← Meta.inferType type) | throwError "no universe for {n}"
    let proof := Declaration.thmDecl
      { name := Name.mkStr `SpinalLean.Add.Decode.DependencyEqual n, levelParams := ps,
        type := mkApp3 (mkConst ``Eq [u]) type (mkConst baseName ls) (mkConst c.name ls),
        value := mkApp2 (mkConst ``Eq.refl [u]) type (mkConst baseName ls) }
    match ← kernelTry proof with
    | .ok env' =>
      setEnv env'
      let axioms := (← collectAxioms (Name.mkStr `SpinalLean.Add.Decode.DependencyEqual n)).filter
        fun a => !foundations.contains a && !modelAxioms.contains a
      unless axioms.isEmpty do throwError "{n} uses the axioms {axioms}"
      IO.println s!"  LOCAL {n}: the base term equals the target constant by rfl"
    | .error _ => IO.println s!"  OPEN {n}: no rfl proof"
  let targetOnly := (dumpClosure target root).filter fun n => (target[n]?).any (·.2.1) && !base.contains n
  IO.println s!"  TARGET ONLY {root}: {targetOnly.toList}"
  IO.println s!"  TOOLCHAIN {root}: {changedCore.size} of {core.size} differ or are absent in the target dump"
  let targetCore := (dumpClosure target root).filter fun n => (target[n]?).any (!·.2.1)
  let targetChanged := targetCore.filter fun n => match base[n]?, target[n]? with
    | some (_, _, a), some (_, _, b) => a != b
    | _, _ => true
  IO.println s!"  TOOLCHAIN target side {root}: {targetChanged.size} of {targetCore.size} differ or are absent in the base dump"
  IO.println s!"  OPEN full transport of {root}: the changed toolchain declarations are not compared"
  IO.println "P5TDECODE FINISHED"

end SpinalLean.Add.Decode
