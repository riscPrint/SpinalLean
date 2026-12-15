import Lean

/-!
Check that the target still states and computes what the base terms say.

Usage: `lean --run Transport.lean <base dump directory> <difference list> <module to import>`

Every declaration of the base `model.txt` is rebuilt here and compared with the target declaration of that name.
The script finds the changes itself. The list from `compare.py` must agree with them. Each change must be shown:

* A changed definition. Prove `base term = target constant` and send the proof to the target kernel. The first
  attempt is `rfl`. The second uses the monad laws, if needed after splitting one argument into its constructors.
* A changed theorem statement. The target theorem must prove the base statement in the target kernel.
* A definition or proof that only one side has. A changed declaration of that side must use it, because then the
  checks above unfold it or depend on its statement. The base definition is rebuilt, and the base statement is
  proved again. No axiom is added.

Everything else is rejected: another kind, a changed inductive type, constructor, recursor, opaque constant or
axiom, and a definition that is not safe. The proofs may use only the Lean foundations.

Names inside the base term refer to the target constants. The dependency order has no cycles, so success for every
change covers the whole closure, as far as the model is concerned. Changed constants of the Lean toolchain itself
are not compared here.
-/

open Lean Meta

def toNat (s : String) : Except String Nat :=
  match s.toNat? with | some n => .ok n | none => .error s!"number {s}"

/-- Parse a level. `ps` gives the names of the universe parameters `u0`, `u1` and so on. -/
partial def parseLevel (ps : List Name) (s : String) : Except String Level := do
  let (l, rest) ← go s.toList
  unless rest.isEmpty do throw s!"level {s}"
  return l
where
  expect (c : Char) : List Char → Except String (List Char)
    | d :: cs => if c == d then .ok cs else .error s!"expected {c}"
    | [] => .error s!"expected {c}"
  pair (f : Level → Level → Level) (cs : List Char) : Except String (Level × List Char) := do
    let (a, cs) ← go cs
    let (b, cs) ← go (← expect ',' cs)
    return (f a b, ← expect ')' cs)
  go : List Char → Except String (Level × List Char)
    | '0' :: cs => .ok (.zero, cs)
    | 'S' :: '(' :: cs => do let (l, cs) ← go cs; return (.succ l, ← expect ')' cs)
    | 'm' :: 'a' :: 'x' :: '(' :: cs => pair .max cs
    | 'i' :: 'm' :: 'a' :: 'x' :: '(' :: cs => pair .imax cs
    | 'u' :: cs =>
      let ds := cs.takeWhile Char.isDigit
      match (String.ofList ds).toNat? >>= (ps[·]?) with
      | some p => .ok (.param p, cs.drop ds.length)
      | none => .error s!"level parameter u{String.ofList ds}"
    | cs => .error s!"level {String.ofList cs}"

structure Block where
  kind : String
  name : String
  /-- The first line up to the terms: kind, name, number of universe parameters and all kernel data without terms. -/
  header : String
  levels : Nat
  roots : List Nat
  nodes : Array String
  deriving Inhabited

def parseBlock (text : String) : Except String Block := do
  let head :: body := text.splitOn "\n" | throw "empty block"
  let [header, rest] := head.splitOn " terms=[" | throw s!"header {head}"
  let kind :: name :: levels :: _ := header.splitOn " " | throw s!"header {head}"
  let ["levels", levels] := levels.splitOn "=" | throw s!"header {head}"
  let [roots, ""] := rest.splitOn "]" | throw s!"header {head}"
  let nodes := body.filter (!·.isEmpty) |>.map fun l => ": ".intercalate ((l.splitOn ": ").drop 1)
  return { kind, name, header, levels := ← toNat levels
           roots := ← (roots.splitOn ", ").mapM toNat, nodes := nodes.toArray }

/-- Names of the constants in the terms of a block. -/
def Block.uses (b : Block) : Array String :=
  b.nodes.filterMap fun s => match s.splitOn " " with
    | ["proj", n, _, _] => some n
    | n :: l :: _ => if l.startsWith "[" then some n else none
    | _ => none

def node (names : Std.HashMap String Name) (ps : List Name) (es : Array Expr) (s : String) : Except String Expr := do
  let ref (k : String) : Except String Expr :=
    match k.toNat? >>= (es[·]?) with | some e => .ok e | none => .error s!"reference {k}"
  let const (k : String) : Except String Name :=
    match names[k]? with | some n => .ok n | none => .error s!"the target has no constant {k}"
  match s.splitOn " " with
  | ["sort", l] => return .sort (← parseLevel ps l)
  | ["app", f, a] => return .app (← ref f) (← ref a)
  | ["lam", t, b] => return .lam `x (← ref t) (← ref b) .default
  | ["pi", t, b] => return .forallE `x (← ref t) (← ref b) .default
  | ["let", t, v, b] => return .letE `x (← ref t) (← ref v) (← ref b) false
  | ["nat", n] => return mkRawNatLit (← toNat n)
  | ["proj", n, i, b] => return .proj (← const n) (← toNat i) (← ref b)
  | "str" :: rest =>
    match Syntax.decodeStrLit (" ".intercalate rest) with
    | some v => return .lit (.strVal v)
    | none => throw s!"string {s}"
  | [v] => match (v.drop 1).toNat? with | some i => return .bvar i | none => throw s!"node {s}"
  | n :: rest =>
    let ls := (((" ".intercalate rest).drop 1).dropEnd 1).toString
    return .const (← const n) (← if ls.isEmpty then pure [] else (ls.splitOn ", ").mapM (parseLevel ps))
  | [] => throw "empty node"

/-- The terms of a block: the type, then the value of a definition or the rules of a recursor. -/
def build (names : Std.HashMap String Name) (ps : List Name) (b : Block) : Except String (List Expr) := do
  let es ← b.nodes.foldlM (init := #[]) fun es s => return es.push (← node names ps es s)
  b.roots.mapM fun i => match es[i]? with | some e => .ok e | none => .error s!"root {i}"

/-- Kind, header and terms of a target constant, in the form that Dump.lean prints. -/
def describe (c : ConstantInfo) : String × String × List Expr :=
  let (kind, extra) := match c with
    | .axiomInfo _ => ("axiom", "")
    | .defnInfo v => ("def", s!" safety={if v.safety == DefinitionSafety.safe then "safe" else "other"}")
    | .thmInfo _ => ("theorem", "")
    | .opaqueInfo _ => ("opaque", "")
    | .quotInfo _ => ("quot", "")
    | .inductInfo v => ("inductive", s!" params={v.numParams} indices={v.numIndices} ctors={v.ctors}")
    | .ctorInfo v => ("constructor", s!" index={v.cidx} params={v.numParams} fields={v.numFields}")
    | .recInfo v => ("recursor", s!" params={v.numParams} motives={v.numMotives} minors={v.numMinors} rules={v.rules.map RecursorRule.ctor}")
  let exprs := match c with
    | .defnInfo v => [c.type, v.value]
    | .opaqueInfo v => [c.type, v.value]
    | .recInfo v => c.type :: v.rules.map RecursorRule.rhs
    | _ => [c.type]
  (kind, s!"{kind} {c.name} levels={c.levelParams.length}{extra}", exprs)

/-- Constants that a target constant uses. Proof terms are not followed. The rules are those of Dump.lean. -/
def usedBy : ConstantInfo → Array Name
  | .thmInfo v => v.type.getUsedConstants
  | .inductInfo v => v.type.getUsedConstants ++ v.ctors.toArray
  | .ctorInfo v => v.type.getUsedConstants.push v.induct
  | .recInfo v => v.type.getUsedConstants ++ v.rules.toArray.flatMap fun r => r.rhs.getUsedConstants
  | c => c.getUsedConstantsAsSet.toArray

/-- Everything that can be reached from `start`. Only elements that satisfy `follow` are expanded. -/
partial def reach [BEq α] [Hashable α] (start : Array α) (next : α → Array α) (follow : α → Bool) : Std.HashSet α := Id.run do
  let mut seen := {}
  let mut todo := start
  while h : todo.size > 0 do
    let n := todo[todo.size - 1]
    todo := todo.pop
    if seen.contains n then continue
    seen := seen.insert n
    if follow n then todo := todo ++ next n
  return seen

/-- The dump leaves out metadata and the `have` flag of a `let`. The kernel ignores both. -/
def dropMetadata (e : Expr) : CoreM Expr :=
  Core.transform e
    (pre := fun e => return match e with | .mdata _ b => .visit b | _ => .continue)
    (post := fun e => return .done <| match e with | .letE n t v b true => .letE n t v b false | _ => e)

/-- Add a declaration through the kernel, or explain the failure. -/
def add (d : Declaration) : MetaM Unit := do
  withOptions (Elab.async.set · false) do addDecl d

/--
Prove `∀ xs, base xs = target xs` with the monad laws, first directly and then by cases on one argument.
The laws are Lean's `bind_assoc` and `pure_bind`. They need the `LawfulMonad` instance that the support
library proves for the official Sail monad.
-/
def proveByLaws (name base target : Name) (type : Expr) : MetaM (Option String) := do
  let goal ← forallTelescope type fun xs _ => do
    mkForallFVars xs (← mkEq (mkAppN (mkConst base) xs) (mkAppN (mkConst target) xs))
  let arity ← forallTelescope type fun xs _ => pure xs.size
  let laws ← `(tactic| first | rfl | (delta $(mkIdent base) $(mkIdent target); simp only [bind_assoc, pure_bind]))
  for split? in none :: (List.range arity).reverse.map some do
    let saved ← saveState
    let found ← tryCatchRuntimeEx (do
      let m ← mkFreshExprMVar goal
      let (xs, g) ← m.mvarId!.introNP arity
      let goals ← match split? with
        | none => pure #[g]
        | some i => do pure <| (← g.cases xs[i]!).map (·.mvarId)
      for g in goals do
        let (rest, _) ← Elab.runTactic g laws
        unless rest.isEmpty do throwError "open goals"
      add (.thmDecl { name, levelParams := [], type := goal, value := ← instantiateMVars m })
      return true) (fun _ => do saved.restore; return false)
    if found then
      return some <| match split? with | none => "monad laws" | some i => s!"cases on argument {i + 1} and monad laws"
  return none

/-- Prove that a rebuilt base definition equals the target constant. Return the method if it is not `rfl`. -/
def prove (n : String) (base target : Name) (ps : List Name) (type : Expr) : MetaM (Option String) := do
  let equal := Name.mkStr `SpinalLeanCompat.Equal n
  let ls := ps.map Level.param
  let env ← getEnv
  let .ok (.sort u) := Kernel.check env {} type >>= Kernel.whnf env {} | throwError "no universe"
  let x := mkConst base ls
  let saved ← saveState
  try
    add (.thmDecl { name := equal, levelParams := ps
                    type := mkApp3 (mkConst ``Eq [u]) type x (mkConst target ls)
                    value := mkApp2 (mkConst ``Eq.refl [u]) type x })
    return none
  catch _ =>
    saved.restore
    unless ps.isEmpty do throwError "not equal by rfl"
    let some how ← proveByLaws equal base target type | throwError "no proof by rfl or by the monad laws"
    return some how

/-- Prove a base statement again. The proof term of the base is not in the dump. -/
def proveAgain (name : Name) (ps : List Name) (type : Expr) : MetaM Unit := do
  let m ← mkFreshExprMVar type
  let (rest, _) ← Elab.runTactic m.mvarId! (← `(tactic| (intros; first | rfl | omega)))
  unless rest.isEmpty do throwError "open goals"
  add (.thmDecl { name, levelParams := ps, type, value := ← instantiateMVars m })

structure Change where
  tag : String
  kind : String
  name : String

def parseList (text : String) : Except String (Array Change) :=
  (text.splitOn "\n").toArray.filter (!·.isEmpty) |>.mapM fun l =>
    match l.splitOn " " with
    | [tag, kind, name] =>
      if ["different", "only-A", "only-B"].contains tag then .ok { tag, kind, name } else .error s!"list entry {l}"
    | _ => .error s!"list entry {l}"

def run (dir list : String) : MetaM UInt32 := do
  let env ← getEnv
  let mut names : Std.HashMap String Name := {}
  let mut ambiguous : Std.HashSet String := {}
  for (n, _) in env.constants.map₁.toList do
    if names.contains n.toString then ambiguous := ambiguous.insert n.toString
    names := names.insert n.toString n
  for n in ambiguous do names := names.erase n
  let blocks ← ofExcept <| (((← IO.FS.readFile (dir ++ "/model.txt")).splitOn "\n\n").filter (!·.isEmpty)).toArray.mapM parseBlock
  if blocks.isEmpty then throwError "the base dump is empty"
  let byName : Std.HashMap String Block := blocks.foldl (fun m b => m.insert b.name b) {}
  unless byName.size == blocks.size do throwError "the base dump names a declaration twice"
  let listed ← ofExcept <| parseList (← IO.FS.readFile list)
  let tagged (tag : String) := listed.filter (·.tag == tag)
  let isModel (n : Name) : Bool := match env.getModuleIdxFor? n with
    | some i => [`Sail, `LeanRV64D, `SpinalLeanRiscv].contains env.header.moduleNames[i.toNat]!.getRoot
    | none => false
  let mut notShown := #[]

  -- 1. Compare each base declaration with the target. Do not trust the list.
  let params (b : Block) : List Name := match names[b.name]? >>= (env.find? ·) with
    | some c => if c.levelParams.length == b.levels then c.levelParams else (List.range b.levels).map fun i => Name.mkSimple s!"u{i}"
    | none => (List.range b.levels).map fun i => Name.mkSimple s!"u{i}"
  let mut changed : Array Block := #[]
  let mut onlyBase : Array Block := #[]
  let onlyA : Std.HashSet String := .ofArray ((tagged "only-A").map (·.name))
  for b in blocks do
    for n in b.uses do
      if let some t := names[n]? then
        if isModel t && !byName.contains n then notShown := notShown.push s!"{b.kind} {b.name}: the base dump has no declaration {n}"
    let some c := names[b.name]? >>= (env.find? ·) | onlyBase := onlyBase.push b
    let (_, header, terms) := describe c
    let mut same := header == b.header
    if same then
      match build names (params b) b with
      | .ok es => same := es == (← terms.mapM fun e => dropMetadata e)
      | .error _ => same := false
    unless same do
      if onlyA.contains b.name then onlyBase := onlyBase.push b else changed := changed.push b

  -- 2. Find what only the target has, and compare all three groups with the list.
  let common := blocks.filter (!onlyA.contains ·.name) |>.filterMap (names[·.name]?)
  let used (n : Name) : Array Name := (env.find? n).elim #[] usedBy
  let closure := reach common used fun _ => true
  let onlyTarget := closure.toArray.filter (fun n => isModel n && !byName.contains n.toString) |>.qsort (·.toString < ·.toString)
  let kindOf (n : Name) : String := (env.find? n).elim "?" (describe · |>.1)
  for b in blocks do
    if onlyA.contains b.name && (names[b.name]?.any closure.contains) then
      notShown := notShown.push s!"{b.kind} {b.name}: listed as only-A, but the target uses it"
  let agree (tag : String) (found : Array (String × String)) : MetaM (Array String) := do
    let found : Std.HashSet (String × String) := .ofArray found
    let want : Std.HashSet (String × String) := .ofArray ((tagged tag).map fun c => (c.kind, c.name))
    let missing := found.toArray.filter (!want.contains ·) |>.map fun (k, n) => s!"{k} {n}: {tag}, but the difference list does not say so"
    let extra := want.toArray.filter (!found.contains ·) |>.map fun (k, n) => s!"{k} {n}: listed as {tag}, but the dump and the target do not agree with that"
    return (missing ++ extra).qsort (· < ·)
  notShown := notShown ++ (← agree "different" (changed.map fun b =>
    let kind := kindOf names[b.name]!
    (if kind == b.kind then kind else s!"{b.kind}->{kind}", b.name)))
  notShown := notShown ++ (← agree "only-B" (onlyTarget.map fun n => (kindOf n, n.toString)))
  -- An only-A declaration can still exist in the target, unused there and even identical.
  notShown := notShown ++ (← agree "only-A" ((blocks.filter fun b => onlyA.contains b.name || !names.contains b.name).map fun b => (b.kind, b.name)))

  -- 3. Reject every change that the checks below do not cover.
  let supported (kind header : String) : Bool := kind == "theorem" || (kind == "def" && header.endsWith " safety=safe")
  let mut check : Array Block := #[]
  for b in changed do
    let (kind, header, _) := describe (env.find? names[b.name]!).get!
    if kind != b.kind then notShown := notShown.push s!"{b.kind} {b.name}: the target has the kind {kind}"
    else if supported b.kind b.header && supported kind header then check := check.push b
    else notShown := notShown.push s!"{b.kind} {b.name}: changed, and this kind cannot be checked"
  let byBase := reach (check.flatMap Block.uses) (fun n => (byName[n]?).elim #[] Block.uses) fun n => onlyBase.any (·.name == n)
  let byTarget := reach (check.flatMap fun b => used names[b.name]!) used fun n => onlyTarget.contains n
  let mut waiting : Array Block := #[]
  for b in onlyBase do
    if !supported b.kind b.header then notShown := notShown.push s!"{b.kind} {b.name}: only in the base, and this kind cannot be checked"
    else if !byBase.contains b.name then notShown := notShown.push s!"{b.kind} {b.name}: only in the base, and no checked change uses it"
    else waiting := waiting.push b
  for n in onlyTarget do
    let (kind, header, _) := describe (env.find? n).get!
    if !supported kind header then notShown := notShown.push s!"{kind} {n}: only in the target, and this kind cannot be checked"
    else if !byTarget.contains n then notShown := notShown.push s!"{kind} {n}: only in the target, and no checked change uses it"

  -- 4. Rebuild what only the base has. These declarations may use each other, so repeat until nothing changes.
  let mut added : Array (Block × Name) := #[]
  let define (names : Std.HashMap String Name) (space : Name) (b : Block) : MetaM (Name × Expr) := do
    let [type, value] ← ofExcept (build names (params b) b) | throwError "not a definition"
    let name := Name.mkStr space b.name
    add (.defnDecl { name, levelParams := params b, type, value, hints := .abbrev, safety := .safe })
    return (name, type)
  for b in waiting do names := names.erase b.name
  for _ in [0:waiting.size] do
    for b in waiting do
      let saved ← saveState
      try
        let fresh ← if b.kind == "def" then (·.1) <$> define names `SpinalLeanCompat.Def b else do
          let [type] ← ofExcept (build names (params b) b) | throwError "not a theorem"
          let fresh := Name.mkStr `SpinalLeanCompat.Proof b.name
          proveAgain fresh (params b) type
          pure fresh
        names := names.insert b.name fresh
        added := added.push (b, fresh)
      catch _ => saved.restore
    waiting := waiting.filter (!names.contains ·.name)
  for b in waiting do
    notShown := notShown.push s!"{b.kind} {b.name}: only in the base, and it cannot be {if b.kind == "def" then "rebuilt" else "proved again"}"
  let helpers := added.size

  -- 5. Check the changes.
  let mut byRfl := 0
  let mut statements := 0
  let mut byLaws := #[]
  for b in check do
    try
      if b.kind == "def" then
        let (base, type) ← define names `SpinalLeanCompat.Base b
        match ← prove b.name base names[b.name]! (params b) type with
        | none => byRfl := byRfl + 1
        | some how => byLaws := byLaws.push s!"{b.name} by {how}"
        added := added.push (b, Name.mkStr `SpinalLeanCompat.Equal b.name)
      else
        let [type] ← ofExcept (build names (params b) b) | throwError "not a theorem"
        let name := Name.mkStr `SpinalLeanCompat.Statement b.name
        add (.thmDecl { name, levelParams := params b, type, value := mkConst names[b.name]! ((params b).map .param) })
        statements := statements + 1
        added := added.push (b, name)
    catch e => notShown := notShown.push s!"{b.kind} {b.name}: {← e.toMessageData.toString}"

  -- 6. The proofs may use the foundations, and axioms of the model that both sides have with one statement.
  let allowed := [``propext, ``Classical.choice, ``Quot.sound] ++
    (blocks.filter fun b => b.kind == "axiom" && !changed.any (·.name == b.name)).toList.filterMap (names[·.name]?)
  for (b, n) in added do
    let bad := (← collectAxioms n).filter (!allowed.contains ·)
    unless bad.isEmpty do notShown := notShown.push s!"{b.kind} {b.name}: the check uses the axioms {bad.toList}"

  let total := (check.filter (·.kind == "def")).size
  IO.println s!"  {blocks.size} base declarations compared: {blocks.size - changed.size - onlyBase.size} identical, {changed.size} changed, {onlyBase.size} only in the base, {onlyTarget.size} only in the target"
  IO.println s!"  {total} changed definitions: {byRfl} equal by rfl, {byLaws.size} equal by the monad laws, {total - byRfl - byLaws.size} not shown"
  for c in byLaws do IO.println s!"  {c}"
  if statements > 0 then IO.println s!"  {statements} changed theorem statements: the target theorem proves the base statement"
  if helpers > 0 then IO.println s!"  {helpers} declarations that only the base has were rebuilt: {", ".intercalate (added[:helpers].toArray.map (·.1.name)).toList}"
  if !onlyTarget.isEmpty then IO.println s!"  only in the target: {", ".intercalate (onlyTarget.map fun n => s!"{kindOf n} {n}").toList}"
  for f in notShown do IO.println s!"  NOT SHOWN {f}"
  return if notShown.isEmpty then 0 else 1

unsafe def main (args : List String) : IO UInt32 := do
  let [dir, list, mod] := args | throw (IO.userError "usage: <base dump directory> <difference list> <module>")
  initSearchPath (← findSysroot)
  enableInitializersExecution
  let env ← importModules #[{ module := mod.toName }] {} (loadExts := true)
  let ctx : Core.Context := { fileName := "<transport>", fileMap := default, maxHeartbeats := 0, maxRecDepth := 100000 }
  let (r, _) ← ((run dir list).run').toIO ctx { env }
  return r
