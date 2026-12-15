import Lean

/-!
Print the exact kernel declarations that a set of roots depends on.

Usage: `lean --run Dump.lean <output directory> <module to import> <root>...`

The output names every constant and spells out its type and value as a numbered term graph. Binder names,
binder kinds, metadata and universe parameter names are left out, because the kernel ignores them.
Two toolchains that print the same text for a constant elaborated the same term for it.
Model files go to `model.txt`. Constants from the Lean toolchain go to `core.txt`.
Theorem values are left out: proofs may differ, and their statements are compared.
-/

open Lean

structure Ser where
  ids : Std.HashMap Expr Nat := {}
  out : Array String := #[]

partial def level (ps : List Name) : Level → String
  | .zero => "0"
  | .succ l => s!"S({level ps l})"
  | .max a b => s!"max({level ps a},{level ps b})"
  | .imax a b => s!"imax({level ps a},{level ps b})"
  | .param n => s!"u{ps.idxOf n}"
  | .mvar _ => "?"

partial def ser (ps : List Name) (e : Expr) : StateM Ser Nat := do
  if let .mdata _ b := e then return ← ser ps b
  if let some i := (← get).ids[e]? then return i
  let s ← match e with
    | .bvar i => pure s!"v{i}"
    | .sort l => pure s!"sort {level ps l}"
    | .const n ls => pure s!"{n} {ls.map (level ps)}"
    | .app f a => do pure s!"app {← ser ps f} {← ser ps a}"
    | .lam _ t b _ => do pure s!"lam {← ser ps t} {← ser ps b}"
    | .forallE _ t b _ => do pure s!"pi {← ser ps t} {← ser ps b}"
    | .letE _ t v b _ => do pure s!"let {← ser ps t} {← ser ps v} {← ser ps b}"
    | .lit (.natVal n) => pure s!"nat {n}"
    | .lit (.strVal s) => pure s!"str {repr s}"
    | .proj n i b => do pure s!"proj {n} {i} {← ser ps b}"
    | .fvar _ | .mvar _ | .mdata .. => pure "unexpected"
  let i := (← get).out.size
  modify fun st => { ids := st.ids.insert e i, out := st.out.push s!"  {i}: {s}" }
  return i

def describe (c : ConstantInfo) : String := Id.run do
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
  let (roots, st) := (exprs.mapM (ser c.levelParams)).run {}
  s!"{kind} {c.name} levels={c.levelParams.length}{extra} terms={roots}\n{"\n".intercalate st.out.toList}\n"

/-- Constants reachable through types and values. Proof terms are not followed. -/
partial def closure (env : Environment) (roots : Array Name) : NameSet := Id.run do
  let mut seen : NameSet := {}
  let mut todo := roots
  while h : todo.size > 0 do
    let n := todo[todo.size - 1]
    todo := todo.pop
    if seen.contains n then continue
    seen := seen.insert n
    let some c := env.find? n | continue
    let used := match c with
      | .thmInfo v => v.type.getUsedConstants
      | .inductInfo v => c.type.getUsedConstants ++ v.ctors.toArray
      | .ctorInfo v => c.type.getUsedConstants.push v.induct
      | .recInfo v => c.type.getUsedConstants ++ v.rules.toArray.flatMap fun r => r.rhs.getUsedConstants
      | _ => c.getUsedConstantsAsSet.toArray
    todo := todo ++ used
  return seen

unsafe def main (args : List String) : IO UInt32 := do
  let dir :: mod :: roots := args | throw (IO.userError "usage: <output directory> <module> <root>...")
  initSearchPath (← findSysroot)
  let env ← importModules #[{ module := mod.toName }] {}
  let roots := roots.toArray.map String.toName
  for r in roots do
    unless env.contains r do throw (IO.userError s!"unknown root {r}")
  let names := (closure env roots).toArray.map (fun n => (n.toString, n)) |>.qsort (·.1 < ·.1)
  let mut model := #[]
  let mut core := #[]
  for (_, n) in names do
    let some c := env.find? n | continue
    let m := env.header.moduleNames[(env.getModuleIdxFor? n).get!.toNat]!
    if [`Sail, `LeanRV64D, `SpinalLeanRiscv].contains m.getRoot then model := model.push (describe c)
    else core := core.push (describe c)
  IO.FS.writeFile (dir ++ "/model.txt") ("\n".intercalate model.toList)
  IO.FS.writeFile (dir ++ "/core.txt") ("\n".intercalate core.toList)
  IO.println s!"Lean {Lean.versionString}: {model.size} model constants, {core.size} toolchain constants"
  return 0
