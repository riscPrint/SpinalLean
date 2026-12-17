/- Recipient side of IP1. Read a compiled relation as data and check its named proofs.

   `lean --run Inspect.lean VOCABULARY_DIR RELATION_DIR SPEC` loads two compiled modules.
   `importModules` does not run their initializers or extensions. Nothing here parses
   the supplied source or reads what its elaboration printed. This program does not run
   the kernel. The caller must also run `leanchecker --fresh` on the same file. That tool
   skips each unsafe or partial declaration. Thus this program must refuse them. -/
import Lean
open Lean

namespace SpinalLean.BlackBox.Inspect

def v1 (n : Name) : Name := `SpinalLean.BlackBox.V1 ++ n

def vocabulary : List Name := [`Contract, `Total, `Late, `Moore, `Guarantee, `Independent].map v1

def allowed : List Name := [``propext, ``Classical.choice, ``Quot.sound]

def refuse {α : Type} (kind detail : String) : IO α := throw <| .userError s!"{kind}: {detail}"

/-- With the whole of `Init` present, a relation cannot replace a core constant. -/
def load (module : Name) : IO Environment := do
  let env ← importModules #[{ module }] {}
  let names := env.header.moduleNames
  unless names.contains `Init && names.all (fun n => n == module || [`Init, `Std].contains n.getRoot) do
    refuse "modules" s!"{module} must import Init, and only Init and Std"
  return env

def get (env : Environment) (n : Name) : IO ConstantInfo :=
  match env.find? n with
  | some info => pure info
  | none => refuse "statement" s!"no constant {n}"

/-- Every constant that a declaration mentions. -/
def uses (info : ConstantInfo) : Array Name :=
  info.type.getUsedConstants ++ match info with
    | .defnInfo v => v.value.getUsedConstants
    | .thmInfo v => v.value.getUsedConstants
    | .opaqueInfo v => v.value.getUsedConstants
    | .inductInfo v => (v.all ++ v.ctors).toArray
    | .ctorInfo v => #[v.induct]
    | .recInfo v => v.all.toArray ++ v.rules.toArray.flatMap (·.rhs.getUsedConstants)
    | .axiomInfo _ | .quotInfo _ => #[]

/-- The names and all constants below them, from the compiled declarations. -/
def closure (env : Environment) (names : List Name) : IO (Array ConstantInfo) := do
  let mut seen : NameSet := {}
  let mut todo := names.toArray
  let mut result := #[]
  while h : todo.size > 0 do
    let n := todo[todo.size - 1]
    todo := todo.pop
    unless seen.contains n do
      seen := seen.insert n
      let info ← get env n
      result := result.push info
      todo := todo ++ uses info
  return result

/-- Read the fields of a pin structure. Each field function must be the true projection. -/
def fields (env : Environment) (type : Expr) (expected : List String) : IO (List (String × Expr × Expr)) := do
  let .const s [] := type | refuse "statement" s!"{type} is not a plain structure"
  let .inductInfo { ctors := [ctor], numParams := 0, numIndices := 0, .. } ← get env s
    | refuse "statement" s!"{s} is not a plain structure"
  let mut result := []
  let mut rest := (← get env ctor).type
  let mut index := 0
  while true do
    let .forallE field fieldType body _ := rest | break
    let some (.defnInfo { value := .lam _ (.const s' []) (.proj s'' i (.bvar 0)) _, .. }) := env.find? (s ++ field)
      | refuse "statement" s!"{s ++ field} is not a projection"
    unless s' == s && s'' == s && i == index && !fieldType.hasLooseBVars do
      refuse "statement" s!"{s ++ field} is not a projection"
    result := result ++ [(field.toString, fieldType, .const (s ++ field) [])]
    rest := body
    index := index + 1
  unless result.map (·.1) |>.isPerm expected do
    refuse "statement" s!"{s} has other fields than the contract record"
  return result

def conjunction : List Expr → Expr
  | [] => .const ``True []
  | [p] => p
  | p :: ps => mkApp2 (.const ``And []) p (conjunction ps)

/-- One latency 1 output and the inputs that it may read at the same edge. -/
structure Term where
  same : List String
  output : String
  deriving FromJson

structure Spec where
  contract : String
  total : String
  late : Option String
  /-- Empty if all entries are 1. -/
  terms : List Term
  inputs : List String
  outputs : List String
  deriving FromJson

/-- Build the statements from the contract record and the type of the contract value. -/
def expected (env : Environment) (spec : Spec) : IO (List (Name × Expr)) := do
  let name := spec.contract.toName
  let type := (← get env name).type
  let args := type.getAppArgs
  unless type.getAppFn == .const (v1 `Contract) [] && args.size == 4 do
    refuse "statement" s!"{name} is not a contract"
  let inputs ← fields env args[1]! spec.inputs
  let outputs ← fields env args[2]! spec.outputs
  let about (p : Name) (more : Array Expr := #[]) := mkAppN (.const (v1 p) []) (args ++ more)
  let field (all : List (String × Expr × Expr)) (n : String) : IO (Expr × Expr) :=
    match all.lookup n with
    | some f => pure f
    | none => refuse "statement" s!"no field {n}"
  let late (t : Term) : IO Expr := do
    let same ← t.same.mapM fun n => do
      let (α, proj) ← field inputs n
      return mkApp3 (.const ``Eq [.one]) α (.app proj (.bvar 1)) (.app proj (.bvar 0))
    let (α, proj) ← field outputs t.output
    return about `Late #[α, .const name [],
      .lam `i args[1]! (.lam `j args[1]! (conjunction same) .default) .default,
      .lam `o args[2]! (.app proj (.bvar 0)) .default]
  let total := (spec.total.toName, about `Total #[.const name []])
  let some proof := spec.late | return [total]
  if spec.terms.isEmpty then return [total, (proof.toName, about `Moore #[.const name []])]
  return [total, (proof.toName, conjunction (← spec.terms.mapM late))]

def check (vocabularyDir relationDir specFile : String) : IO Unit := do
  initSearchPath (← findSysroot) [vocabularyDir, relationDir]
  let spec : Spec ← IO.ofExcept (Json.parse (← IO.FS.readFile specFile) >>= fromJson?)
  let own ← load `Vocabulary
  let env ← load `Relation
  for info in ← closure own (vocabulary ++ allowed ++ [``True, ``And, ``Eq]) do
    unless env.find? info.name == some info do
      refuse "vocabulary" s!"{info.name} differs from the recipient's copy"
  let statements ← expected env spec
  -- `leanchecker` does not check an unsafe or partial declaration. It gives no message.
  let checked (user : String) (names : List Name) : IO Unit := do
    for info in ← closure env names do
      if info.isUnsafe || info.isPartial then
        refuse "unchecked" s!"{user} uses the unsafe or partial declaration {info.name}"
      if info matches .axiomInfo _ && !allowed.contains info.name then
        refuse "axioms" s!"{user} uses {info.name}"
  checked s!"the contract {spec.contract}" [spec.contract.toName]
  for (name, type) in statements do
    let proof ← get env name
    unless proof.type == type do
      refuse "statement" s!"{name} does not have the type {type}"
    -- An unsafe definition can have this type and call itself. Only a theorem is a proof.
    unless proof matches .thmInfo _ do
      refuse "proof" s!"{name} is not a theorem"
    checked name.toString [name]

end SpinalLean.BlackBox.Inspect

def main : List String → IO UInt32
  | [vocabulary, relation, spec] => do
    try SpinalLean.BlackBox.Inspect.check vocabulary relation spec; return 0
    catch e => IO.eprintln e; return 1
  | _ => do IO.eprintln "usage: Inspect.lean VOCABULARY_DIR RELATION_DIR SPEC"; return 2
