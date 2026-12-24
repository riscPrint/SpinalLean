import Transport
import RootsNative

/-!
# P5roots: the selected P0 computation of Lean 4.29.0 against Lean 4.36.0

This file runs in the target project (Lean 4.36.0), after `RootsNative.lean` ran on both versions and
`Dump.lean` dumped the roots `obs`, `obsP0`, `p0_sel`, `obsOnlyAdd` and `obsOnlyHint` of each version. It reads four dumps: the two
P5roots dumps and the two P5a dumps. It does these steps.

1. Check that every model block of a P5roots dump is the P5a block of the same version, byte for byte.
   Check that the target dump equals the target environment for every block that `obs` reaches.
2. Compare the statements of `p0_sel` of the two versions. Their dumps must be identical.
3. Compute the reached names. `S` is the closure of `obs` and `R` is the closure of `obsP0`, each in both
   dumps. Proof terms are not followed, and neither are theorem types or constructors. This narrow
   closure decides SELECTED and the rebuild. The wide closure `W` uses the rule of `Dump.lean`: it also
   follows theorem types and the constructors of an inductive type. On each dump, `W` of the five roots
   must be the whole dump.
4. Rebuild the base closure of `obs` in the target kernel. A model or local constant of `S` is affected
   if it is changed or uses an affected constant. Each affected constant gets a `Deep` copy of its base
   term, in which the affected constants refer to their `Deep` copies. Toolchain constants refer to the
   target constants. They are the library assumptions of step 6.
5. Prove `Deep.c = c` for each affected constant, in dependency order. The first attempt is reflexivity
   in the kernel with the P5t budget. Otherwise rewrite the affected dependencies with their proved
   equalities and use the P5t method of `Transport.lean` on the base term: `rfl` or the monad laws.
   The last constant is `obs`. Its equality is `observable_transport`.
6. List the changed toolchain constants in the wide base closure of `obs`, and the toolchain constants
   of the wide target closure that the base lacks. For a safe definition on both sides, try the local
   reflexivity proof of P5t. These stay assumptions in every case.
7. List the changed model or local names in `W` of `obs` and outside `S`. The rebuild does not cover them.
8. The domain guard. Take the names that the statement of `p0_sel` uses besides `obs` and `obsP0`, and
   their wide closure in both dumps. Each changed name must be a LIBRARY row of this kernel or a model
   declaration that this kernel proved in step 5. Otherwise the guard fails.

The result is written to the file `P5ROOTS_FACTS` for `classify.py`, and summarized on standard output.
-/

open Lean Meta Elab

set_option maxRecDepth 100000
set_option Elab.async false
set_option autoImplicit false

namespace SpinalLean.P5roots.Cross

private def required (key : String) : IO String := do
  let some s ← IO.getEnv key | throw <| IO.userError s!"missing {key}"
  return s

/-- One dumped declaration: block, whether it is a model constant, and its exact text. -/
structure Entry where
  block : Block
  model : Bool
  text : String

private def loadDump (dir : String) : IO (Std.HashMap String Entry) := do
  let mut out := {}
  for (file, model) in [("model.txt", true), ("core.txt", false)] do
    for text in ((← IO.FS.readFile s!"{dir}/{file}").splitOn "\n\n").filter (!·.isEmpty) do
      let b ← IO.ofExcept (parseBlock text)
      if out.contains b.name then throw <| IO.userError s!"{dir} names {b.name} twice"
      out := out.insert b.name { block := b, model, text := text.trimAscii.toString }
  return out

/-- Local definitions of P5j and P5roots. They are in no Lean library and are compared like the model. -/
def isLocal (n : String) : Bool :=
  n.startsWith "SpinalLean.P5j." || n.startsWith "SpinalLean.P5roots."

private def targetNames (env : Environment) : Std.HashMap String Name := Id.run do
  let mut names : Std.HashMap String Name := {}
  let mut ambiguous : Std.HashSet String := {}
  for (n, _) in env.constants.map₁.toList do
    if names.contains n.toString then ambiguous := ambiguous.insert n.toString
    names := names.insert n.toString n
  for n in ambiguous do names := names.erase n
  return names

/-- Add a declaration with the P5t kernel budget of 3,500,000 raw heartbeats. Both Lean versions pass
`maxHeartbeats * 1000` to the kernel. Restore the state after a failure. -/
private def kernelTry (d : Declaration) : MetaM (Except String Unit) := do
  let saved ← saveState
  try
    withOptions (fun o => (maxHeartbeats.set o 3500).set `Elab.async false) (addDecl d)
    return .ok ()
  catch e =>
    let msg ← e.toMessageData.toString
    saved.restore
    return .error msg

private def closureOf (dump : Std.HashMap String Entry) (root : String) : Std.HashSet String :=
  reach #[root] (fun n => (dump[n]?).elim #[] (·.block.uses)) (fun n => (dump[n]?).any (·.block.kind != "theorem"))

/-- The constructors that the header of an inductive block names. -/
private def ctorsOf (b : Block) : Array String :=
  if b.kind != "inductive" then #[] else
  match b.header.splitOn " ctors=[" with
  | [_, rest] =>
    (match rest.splitOn "]" with
     | inner :: _ => if inner.isEmpty then #[] else (inner.splitOn ", ").toArray
     | [] => #[])
  | _ => #[]

/-- The rule of `Dump.lean` on the dumped blocks: the type of a theorem, the terms of every other block and
the constructors of an inductive type. The library rows and the domain guard use it. The rebuild keeps
`closureOf`. -/
private def wideOf (dump : Std.HashMap String Entry) (roots : Array String) : Std.HashSet String :=
  reach roots (fun n => (dump[n]?).elim #[] fun e => e.block.uses ++ ctorsOf e.block) dump.contains

private def sorted (s : Std.HashSet String) : Array String := s.toArray.qsort (· < ·)

/-- The universe parameters of a rebuilt block: those of the target constant if the counts agree. -/
private def paramsOf (names : Std.HashMap String Name) (b : Block) : MetaM (List Name) := do
  match names[b.name]? >>= (← getEnv).find? with
  | some c => if c.levelParams.length == b.levels then return c.levelParams
  | none => pure ()
  return (List.range b.levels).map fun i => Name.mkSimple s!"u{i}"

private def defineAs (name : Name) (ps : List Name) (type value : Expr) : MetaM Unit :=
  addDecl (.defnDecl { name, levelParams := ps, type, value, hints := .abbrev, safety := .safe })

private def eqType (type lhs rhs : Expr) : MetaM Expr := do
  let .sort u ← whnf (← inferType type) | throwError "no universe"
  return mkApp3 (mkConst ``Eq [u]) type lhs rhs

private def deepName (n : String) : Name := Name.mkStr `SpinalLean.P5roots.Deep n
private def baseName (n : String) : Name := Name.mkStr `SpinalLean.P5roots.Base n
private def deepEqName (n : String) : Name := Name.mkStr `SpinalLean.P5roots.DeepEq n
private def deepBaseName (n : String) : Name := Name.mkStr `SpinalLean.P5roots.DeepBase n

/-- `Deep.n = Base.n`: kernel reflexivity, else rewrite the affected dependencies. -/
private def proveDeepBase (n : String) (ps : List Name) (type : Expr) (rewrites : Array Name) :
    MetaM (Option String) := do
  let ls := ps.map Level.param
  let goal ← eqType type (mkConst (deepName n) ls) (mkConst (baseName n) ls)
  let .sort u ← whnf (← inferType type) | throwError "no universe"
  let proof := mkApp2 (mkConst ``Eq.refl [u]) type (mkConst (deepName n) ls)
  let refl := Declaration.thmDecl { name := deepBaseName n, levelParams := ps, type := goal, value := proof }
  match ← kernelTry refl with
  | .ok _ => return some "rfl"
  | .error _ =>
    if rewrites.isEmpty || !ps.isEmpty then return none
    let saved ← saveState
    try
      let m ← mkFreshExprMVar goal
      let rules : Array (TSyntax `Lean.Parser.Tactic.rwRule) ←
        rewrites.mapM fun r => `(Lean.Parser.Tactic.rwRule| $(mkIdent r):term)
      let script ← `(tactic| (delta $(mkIdent (deepName n)) $(mkIdent (baseName n)); rw [$rules,*]))
      let (rest, _) ← Elab.runTactic m.mvarId! script
      -- The rest differs only in dependencies that are equal by reflexivity. The kernel checks this.
      for g in rest do
        let some (ty, lhs, _) := (← instantiateMVars (← g.getType)).eq? | throwError "not an equality"
        let .sort v ← whnf (← inferType ty) | throwError "no universe"
        g.assign (mkApp2 (mkConst ``Eq.refl [v]) ty lhs)
      addDecl (.thmDecl { name := deepBaseName n, levelParams := ps, type := goal, value := ← instantiateMVars m })
      return some (if rest.isEmpty then "rewrite" else "rewrite and kernel reflexivity")
    catch ex =>
      IO.println s!"  REWRITE {n}: {← ex.toMessageData.toString}"
      saved.restore
      return none

structure Outcome where
  facts : Array String := #[]
  deepOk : Std.HashSet String := {}
  /-- Affected constants whose `DeepEq` theorem is not reflexivity. Dependents rewrite with them. -/
  rewrite : Std.HashSet String := {}

run_cmd Command.liftTermElabM do
  let env ← getEnv
  let base ← loadDump (← required "P5ROOTS_BASE")
  let target ← loadDump (← required "P5ROOTS_TARGET")
  let importBase ← loadDump (← required "P5T_BASE")
  let importTarget ← loadDump (← required "P5T_TARGET")
  let names := targetNames env
  let mut facts : Array String := #[]
  -- The kernel side reads its own dump as "target". The other version's dump is "base".
  let home ← required "P5ROOTS_KERNEL"
  let other ← required "P5ROOTS_OTHER"
  IO.println s!"KERNEL Lean {Lean.versionString}: rebuild the Lean {other} terms, compare with the Lean {home} constants"
  unless Lean.versionString == home do throwError "this is Lean {Lean.versionString}, not {home}"

  -- 1. The model blocks are those of P5a.
  for (side, mine, theirs) in [(s!"Lean {other}", base, importBase), (s!"Lean {home}", target, importTarget)] do
    let mut n := 0
    for (k, e) in mine.toList do
      unless e.model do continue
      let some t := theirs[k]? | throwError "the P5a {side} dump has no block {k}"
      unless t.text == e.text do throwError "the {side} block {k} differs from P5a"
      n := n + 1
    let theirsModel := (theirs.toList.filter (·.2.model)).length
    IO.println s!"IMPORT {side}: {n} model blocks equal the P5a dump, which has {theirsModel}"
    facts := facts.push s!"IMPORT\t{side}\t{n}\t{theirsModel}"

  -- 2. The statement of p0_sel.
  let stmt := "SpinalLean.P5roots.p0_sel"
  let some sb := base[stmt]? | throwError "the base dump has no {stmt}"
  let some st := target[stmt]? | throwError "the target dump has no {stmt}"
  let same := sb.text == st.text
  IO.println s!"STATEMENT p0_sel: {if same then s!"identical dumps for Lean {other} and Lean {home}" else "the dumps differ"}"
  facts := facts.push s!"STATEMENT\tp0_sel\t{if same then "identical" else "different"}"

  -- 3. Reached names.
  let obs := "SpinalLean.P5roots.obs"
  let p0 := "SpinalLean.P5roots.obsP0"
  let sBase := closureOf base obs
  let sTarget := closureOf target obs
  let rBase := closureOf base p0
  let rTarget := closureOf target p0
  -- The selected computation must not run the decoder or the dispatcher.
  let roots := ["LeanRV64D.Functions.ext_decode", "LeanRV64D.Functions.execute", "LeanRV64D.Functions.encdec_backwards"]
  for r in roots do
    if sBase.contains r || sTarget.contains r then throwError "obs reaches {r}"
    unless rBase.contains r && rTarget.contains r do throwError "obsP0 does not reach {r}"
  IO.println s!"BYPASS: obsP0 reaches ext_decode, execute and encdec_backwards on both versions, obs reaches none of them"
  for n in sorted sBase do
    if (base[n]?).any (·.model) || isLocal n then facts := facts.push s!"B\t{n}"
  for (tag, a, b) in [("S", sBase, sTarget), ("R", rBase, rTarget)] do
    let all := a.fold (init := b) fun acc n => acc.insert n
    for n in sorted all do
      let model := (base[n]?).any (·.model) || (target[n]?).any (·.model)
      if model || isLocal n then facts := facts.push s!"{tag}\t{n}"
  for (tag, root) in [("ONLYADD", "SpinalLean.P5roots.obsOnlyAdd"), ("ONLYHINT", "SpinalLean.P5roots.obsOnlyHint")] do
    let all := (closureOf base root).fold (init := closureOf target root) fun acc n => acc.insert n
    unless all.contains root do throwError "no dump of {root}"
    for n in sorted all do
      if (base[n]?).any (·.model) || (target[n]?).any (·.model) || isLocal n then facts := facts.push s!"{tag}\t{n}"

  -- 3b. The Dump.lean rule on the blocks must give each dump exactly from the five dumped roots.
  let dumpRoots := #[obs, p0, stmt, "SpinalLean.P5roots.obsOnlyAdd", "SpinalLean.P5roots.obsOnlyHint"]
  for (side, d) in [(s!"Lean {other}", base), (s!"Lean {home}", target)] do
    let w := wideOf d dumpRoots
    unless w.size == d.size && d.toList.all (fun (k, _) => w.contains k) do
      throwError "the Dump.lean rule on the {side} blocks reaches {w.size} names, the dump has {d.size}"
  let wBase := wideOf base #[obs]
  let wTarget := wideOf target #[obs]

  -- 1b. The target dump equals the target environment on S.
  for n in sorted sTarget do
    let some e := target[n]? | throwError "the target dump lacks {n}"
    let some c := names[n]? >>= env.find? | throwError "the target has no constant {n}"
    let (_, header, terms) := describe c
    let terms ← terms.mapM fun t => dropMetadata t
    let ok := match build names c.levelParams e.block with | .ok es => es == terms | .error _ => false
    unless e.block.header == header && ok do throwError "the target dump of {n} differs from the target environment"
  IO.println s!"KERNEL: the Lean {home} dump equals this environment for all {sTarget.size} names that obs reaches"

  -- 4. Affected constants of the base closure of obs.
  let differs (n : String) : Bool := match base[n]?, target[n]? with
    | some a, some b => a.text != b.text
    | _, _ => true
  let mine (n : String) : Bool := (base[n]?).any fun e => e.model || isLocal n
  let changed := (sorted sBase).filter fun n => mine n && differs n
  -- The rebuild uses the changed toolchain names of the narrow closure. Step 6 lists those of the wide one.
  let library := (sorted sBase).filter fun n => !mine n && differs n
  let libraryWide := (sorted wBase).filter fun n => !mine n && differs n
  let libraryTarget := (sorted wTarget).filter fun n => !((target[n]?).any fun e => e.model || isLocal n) && !base.contains n
  -- Toolchain constants that only the base has. Their base terms are rebuilt like the model.
  let onlyBaseLibrary := library.filter fun n => !names.contains n
  let rebuildable (n : String) : Bool := mine n || onlyBaseLibrary.contains n
  let mut affected : Std.HashSet String := .ofArray (changed ++ onlyBaseLibrary)
  let mut grew := true
  while grew do
    grew := false
    for n in sorted sBase do
      if affected.contains n || !rebuildable n then continue
      let some e := base[n]? | continue
      if e.block.uses.any affected.contains then
        affected := affected.insert n
        grew := true
  -- Only safe definitions and theorems can be rebuilt. Another kind stays open, and so does every
  -- declaration that uses it.
  let mut unsupported : Std.HashSet String := {}
  for n in sorted affected do
    let some e := base[n]? | throwError "no base block {n}"
    unless (e.block.kind == "def" && e.block.header.endsWith " safety=safe") || e.block.kind == "theorem" do
      unsupported := unsupported.insert n
      IO.println s!"UNSUPPORTED {e.block.kind} {n}: absent or changed in Lean {home}, and this kind cannot be rebuilt"
  IO.println s!"CLOSURE obs: Lean {other} {sBase.size} names, {changed.size} changed model or local declarations, {affected.size} affected, {library.size} changed toolchain names, {onlyBaseLibrary.size} of them absent in Lean {home}"
  facts := facts.push s!"CLOSURE\t{sBase.size}\t{changed.size}\t{affected.size}\t{library.size}"

  -- 5. Rebuild and prove, dependencies first.
  let mut done : Std.HashSet String := {}
  let mut deepNames := names
  let mut baseNames := names
  let mut proved : Std.HashSet String := {}
  let mut rewriteWith : Std.HashMap String Name := {}
  let mut pending := sorted affected
  for _ in [0:pending.size + 1] do
    if pending.isEmpty then break
    let mut next := #[]
    for n in pending do
      let some e := base[n]? | throwError "no base block {n}"
      let deps := e.block.uses.filter fun u => affected.contains u && u != n
      unless deps.all done.contains do next := next.push n; continue
      done := done.insert n
      if unsupported.contains n then
        facts := facts.push s!"OPEN\t{n}\tUNSUPPORTED_KIND:{e.block.kind}"
        continue
      let ps ← paramsOf names e.block
      let ls := ps.map Level.param
      let missing := deps.filter (!proved.contains ·)
      let what := if differs n then "changed" else "affected"
      if e.block.kind == "theorem" then
        -- A proof constant. Any proof of the base statement serves, so prove it again.
        let [deepType] ← ofExcept (build deepNames ps e.block) | throwError "{n} is not a theorem"
        let saved ← saveState
        let how? ← do
          if let some tgt := names[n]? then
            match ← kernelTry (.thmDecl { name := deepName n, levelParams := ps, type := deepType,
                                          value := mkConst tgt ls }) with
            | .ok _ => pure (some "target theorem")
            | .error _ => pure none
          else pure none
        let how? ← match how? with
          | some h => pure (some h)
          | none =>
            try
              let m ← mkFreshExprMVar deepType
              let (rest, _) ← Elab.runTactic m.mvarId! (← `(tactic| (intros; first | rfl | omega | simp_all | decide)))
              unless rest.isEmpty do throwError "open goals"
              addDecl (.thmDecl { name := deepName n, levelParams := ps, type := deepType, value := ← instantiateMVars m })
              pure (some "proved again")
            catch _ => saved.restore; pure none
        let some how := how? | facts := facts.push s!"OPEN\t{n}\tNO_PROOF_OF_STATEMENT"; continue
        deepNames := deepNames.insert n (deepName n)
        unless names.contains n do baseNames := baseNames.insert n (deepName n)
        unless missing.isEmpty do
          facts := facts.push s!"OPEN\t{n}\tDEPENDENCY:{",".intercalate missing.toList}"
          continue
        proved := proved.insert n
        facts := facts.push s!"PROOF\t{n}\t{what}\t{how}\t-"
        continue
      let [deepType, deepValue] ← ofExcept (build deepNames ps e.block) | throwError "{n} is not a definition"
      defineAs (deepName n) ps deepType deepValue
      deepNames := deepNames.insert n (deepName n)
      let some tgt := names[n]? |
        -- Only the base has it. Both rebuilt sides use this one base term.
        baseNames := baseNames.insert n (deepName n)
        if missing.isEmpty then
          proved := proved.insert n
          facts := facts.push s!"PROOF\t{n}\tonly-base\trebuilt\t-"
        else facts := facts.push s!"OPEN\t{n}\tDEPENDENCY:{",".intercalate missing.toList}"
      -- Base.n: the base term with target constants. Deep.n: the base term with Deep constants.
      let [type, value] ← ofExcept (build baseNames ps e.block) | throwError "{n} is not a definition"
      defineAs (baseName n) ps type value
      unless missing.isEmpty do
        facts := facts.push s!"OPEN\t{n}\tDEPENDENCY:{",".intercalate missing.toList}"
        continue
      -- Base.n = n, the P5t step. Identical text gives the same term.
      let local? ← if differs n then
          try
            match ← prove n (baseName n) tgt ps type with
            | none => pure (some "rfl")
            | some how => pure (some how)
          catch _ => pure none
        else
          let .sort u ← whnf (← inferType type) | throwError "no universe"
          let equal := Name.mkStr `SpinalLeanCompat.Equal n
          let eqTy := mkApp3 (mkConst ``Eq [u]) type (mkConst (baseName n) ls) (mkConst tgt ls)
          let refl := mkApp2 (mkConst ``Eq.refl [u]) type (mkConst (baseName n) ls)
          match ← kernelTry (.thmDecl { name := equal, levelParams := ps, type := eqTy, value := refl }) with
          | .ok _ => pure (some "identical")
          | .error _ => pure none
      let some how := local? | facts := facts.push s!"OPEN\t{n}\tNO_LOCAL_PROOF"; continue
      -- The monad-law proof is pointwise. Lift it to an equality of functions.
      let equal := Name.mkStr `SpinalLeanCompat.Equal n
      let funEq := Name.mkStr `SpinalLean.P5roots.EqualFun n
      let .sort u ← whnf (← inferType type) | throwError "no universe"
      let eqTy := mkApp3 (mkConst ``Eq [u]) type (mkConst (baseName n) ls) (mkConst tgt ls)
      if ← isDefEq (← inferType (mkConst equal ls)) eqTy then
        addDecl (.thmDecl { name := funEq, levelParams := ps, type := eqTy, value := mkConst equal ls })
      else
        let arity ← forallTelescope type fun xs _ => pure xs.size
        let m ← mkFreshExprMVar eqTy
        let script ← `(tactic| ((iterate $(Syntax.mkNumLit (toString arity)) (apply funext; intro)); apply $(mkIdent equal)))
        let (rest, _) ← Elab.runTactic m.mvarId! script
        unless rest.isEmpty do throwError "funext for {n}"
        addDecl (.thmDecl { name := funEq, levelParams := ps, type := eqTy, value := ← instantiateMVars m })
      let rewrites := deps.filterMap (rewriteWith[·]?)
      let some deepHow ← proveDeepBase n ps deepType rewrites
        | facts := facts.push s!"OPEN\t{n}\tNO_DEEP_PROOF"; continue
      -- Deep.n = n.
      let eq := mkApp3 (mkConst ``Eq [u]) type (mkConst (deepName n) ls) (mkConst tgt ls)
      let trans := mkApp6 (mkConst ``Eq.trans [u]) type (mkConst (deepName n) ls) (mkConst (baseName n) ls)
        (mkConst tgt ls) (mkConst (deepBaseName n) ls) (mkConst funEq ls)
      addDecl (.thmDecl { name := deepEqName n, levelParams := ps, type := eq, value := trans })
      proved := proved.insert n
      if deepHow != "rfl" || (how != "rfl" && how != "identical") then rewriteWith := rewriteWith.insert n (deepEqName n)
      facts := facts.push s!"PROOF\t{n}\t{what}\t{how}\t{deepHow}"
    if next.size == pending.size then throwError "no progress at {next}"
    pending := next
  let allowed := [``propext, ``Classical.choice, ``Quot.sound]
  for n in sorted proved do
    let thm := if (← getEnv).contains (deepEqName n) then deepEqName n else deepName n
    let bad := (← collectAxioms thm).filter (!allowed.contains ·)
    unless bad.isEmpty do throwError "the proof for {n} uses the axioms {bad}"
  let rootOk := proved.contains obs
  IO.println s!"DEEP: {proved.size} of {affected.size} affected declarations rebuilt and proved, definitions equal to the Lean {home} constants"
  for f in facts do
    if f.startsWith "OPEN\t" then IO.println s!"  {f.replace "\t" " "}"
  if rootOk then
    let some c := env.find? ``SpinalLean.P5roots.obs | throwError "no obs"
    let ty ← mkEq (mkConst (deepName obs)) (mkConst ``SpinalLean.P5roots.obs)
    let name := `SpinalLean.P5roots.observable_transport
    addDecl (.thmDecl { name, levelParams := [], type := ty, value := mkConst (deepEqName obs) })
    let _ := c
    let axioms := (← collectAxioms `SpinalLean.P5roots.observable_transport).qsort (·.toString < ·.toString)
    unless axioms.all allowed.contains do throwError "observable_transport uses the axioms {axioms}"
    IO.println s!"  AXIOMS observable_transport: {axioms.toList}"
    IO.println s!"PROVED observable_transport: the Lean {other} term of obs equals the Lean {home} term in the Lean {home} kernel"
  facts := facts.push s!"ROOT\tobs\t{if rootOk then "PROVED" else "OPEN"}"

  -- 6. The library assumptions: the changed toolchain names of the wide closure of obs.
  for n in libraryWide do
    let some e := base[n]? | throwError "no base block {n}"
    let some t := target[n]? |
      let status := if names.contains n then "OUTSIDE_KERNEL_CLOSURE" else if proved.contains n then "ABSENT_REBUILT" else "ABSENT_OPEN"
      facts := facts.push s!"LIB\t{n}\t{e.block.kind}\t{status}"
    let saved ← saveState
    let status ← try do
      if e.block.kind != t.block.kind then pure s!"KIND:{e.block.kind}->{t.block.kind}"
      else if e.block.kind == "theorem" then
        let ps ← paramsOf names e.block
        match build baseNames ps e.block with
        | .ok [type] =>
          let some tgt := names[n]? | pure "ABSENT"
          let name := Name.mkStr `SpinalLean.P5roots.LibStatement n
          let value := mkConst tgt (ps.map Level.param)
          match ← kernelTry (.thmDecl { name, levelParams := ps, type, value }) with
          | .ok _ => pure "LOCAL_STATEMENT"
          | .error _ => pure "OPEN_STATEMENT"
        | _ => pure "OPEN_UNREADABLE"
      else if e.block.kind == "def" && e.block.header.endsWith " safety=safe" && t.block.header == e.block.header then
        let ps ← paramsOf names e.block
        match build baseNames ps e.block with
        | .ok [type, value] =>
          let some tgt := names[n]? | pure "ABSENT"
          let lib := Name.mkStr `SpinalLean.P5roots.Lib n
          defineAs lib ps type value
          let ls := ps.map Level.param
          let .sort u ← whnf (← inferType type) | throwError "no universe"
          let name := Name.mkStr `SpinalLean.P5roots.LibEqual n
          let eqTy := mkApp3 (mkConst ``Eq [u]) type (mkConst lib ls) (mkConst tgt ls)
          let proof := mkApp2 (mkConst ``Eq.refl [u]) type (mkConst lib ls)
          match ← kernelTry (.thmDecl { name, levelParams := ps, type := eqTy, value := proof }) with
          | .ok _ => pure "LOCAL_RFL"
          | .error _ => pure "OPEN_NO_RFL"
        | _ => pure "OPEN_UNREADABLE"
      else pure s!"OPEN_{e.block.kind.toUpper}"
    catch _ => saved.restore; pure "OPEN_NOT_REBUILT"
    facts := facts.push s!"LIB\t{n}\t{e.block.kind}\t{status}"
  for n in libraryTarget do
    facts := facts.push s!"LIB\t{n}\t{(target[n]?).elim "?" (·.block.kind)}\tONLY_KERNEL_SIDE"
  IO.println s!"LIBRARY: {libraryWide.size} changed toolchain names in the Lean {other} wide closure of obs, {libraryTarget.size} only in the Lean {home} wide closure, all assumed"

  -- 7. Changed model or local names that only the wide closure of obs reaches. The rebuild does not
  -- cover them, so classify.py keeps their ledger entries OPEN.
  let sAll := sBase.fold (init := sTarget) fun acc n => acc.insert n
  let wAll := wBase.fold (init := wTarget) fun acc n => acc.insert n
  let modelAny (n : String) : Bool := (base[n]?).any (·.model) || (target[n]?).any (·.model) || isLocal n
  let wideOnly := (sorted wAll).filter fun n => modelAny n && differs n && !sAll.contains n
  for n in wideOnly do facts := facts.push s!"WIDE_ONLY\t{n}"
  IO.println s!"WIDE: the Dump.lean rule gives both dumps from the five roots; it reaches {wBase.size} names from obs in Lean {other} and {wTarget.size} in Lean {home}, {wideOnly.size} changed model or local names outside the narrow closure"

  -- 8. The domain guard of p0_sel. Both native statements quantify over states and words with the
  -- names that the statement uses besides obs and obsP0. If such a name changed, the two statements
  -- can mean different domains. Each changed name of their wide closure must be a LIBRARY row of this
  -- kernel or a model declaration that this kernel proved. Otherwise the guard fails and no BYPASSED
  -- entry gets credit.
  let domainRoots (d : Std.HashMap String Entry) : Array String :=
    ((d[stmt]?).elim #[] (·.block.uses)).filter fun u => u != obs && u != p0
  let dom := (wideOf base (domainRoots base)).fold (init := wideOf target (domainRoots target)) fun acc n => acc.insert n
  let listed : Std.HashSet String := .ofArray (libraryWide ++ libraryTarget)
  let mut nChanged := 0
  let mut nLibrary := 0
  let mut nProved := 0
  let mut uncovered : Array String := #[]
  for n in sorted dom do
    unless differs n do continue
    nChanged := nChanged + 1
    let (kind, cover) :=
      if modelAny n then ("model", if proved.contains n then "PROVED" else "UNCOVERED")
      else ("toolchain", if listed.contains n then "LIBRARY" else "UNCOVERED")
    if cover == "LIBRARY" then nLibrary := nLibrary + 1
    if cover == "PROVED" then nProved := nProved + 1
    if cover == "UNCOVERED" then uncovered := uncovered.push s!"{kind} {n}"
    facts := facts.push s!"DOMAIN\t{n}\t{kind}\t{cover}"
  IO.println s!"DOMAIN p0_sel: {dom.size} names, {nChanged} changed: {nLibrary} LIBRARY rows of this kernel, {nProved} proved model names, {uncovered.size} uncovered"
  for u in uncovered do IO.println s!"  UNCOVERED {u}"
  let guard := if uncovered.isEmpty then "OK" else "FAILED"
  IO.println s!"GUARD p0_sel domain: {guard}"
  facts := facts.push s!"GUARD\tp0_sel\t{guard}"
  IO.FS.writeFile (← required "P5ROOTS_FACTS") ("\n".intercalate facts.toList ++ "\n")
  IO.println "P5ROOTS CROSS FINISHED"

end SpinalLean.P5roots.Cross
