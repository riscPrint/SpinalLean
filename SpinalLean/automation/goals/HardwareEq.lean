import Lean

/-! Exact combinational goals for trusted, single-output adapters. -/
namespace SpinalLean.HardwareEq
open Lean

structure Port where
  name : String
  width : Nat

/-- The adapter takes the controls in order, then the two operands. Its result
is the named output. The recipient supplies this binding and the request. -/
structure Binding where
  model : Name
  controls : List Port
  left : Port
  right : Port
  output : Port

structure Request where
  left : String
  right : String
  output : String
  controls : List (String × Nat)
  reference : Name
  restrictions : List String := []

private def bv (w : Nat) := mkApp (mkConst ``BitVec) (mkNatLit w)

/-- Ignore source metadata and binder names. Require explicit arguments.
Do not reduce definitions, even when two different outputs compute the same value. -/
private def matchesType : Expr → Expr → Bool
  | .mdata _ e, t => matchesType e t
  | .forallE _ d b bi, .forallE _ d' b' bi' =>
    bi == bi' && matchesType d d' && matchesType b b'
  | .app f a, .app g b => matchesType f g && matchesType a b
  | e, t => e == t

private def requireAdapter (env : Kernel.Environment) (name : Name)
    (args : List Port) (output : Port) : CoreM Unit := do
  let some (.defnInfo d) := env.find? name
    | throwError "expected a definition for {name}"
  let type := args.foldr (fun p t => .forallE .anonymous (bv p.width) t .default) (bv output.width)
  unless d.safety == .safe && d.levelParams.isEmpty && matchesType d.type type do
    throwError "expected a safe definition {name} with the bound port types"

/-- Construct the goal without reading a candidate theorem. -/
def reconstruct (binding : Binding) (request : Request) : CoreM Expr := do
  unless request.restrictions.isEmpty do
    throwError "operand restrictions are not permitted"
  if binding.model == request.reference then
    throwError "the hardware output and the reference must be distinct definitions"
  let operands := [binding.left, binding.right]
  let inputs := binding.controls ++ operands
  let names := (binding.output :: inputs).map Port.name
  unless names.all (fun n => !n.isEmpty) && names.eraseDups.length == names.length do
    throwError "port names must be nonempty and distinct"
  unless (binding.output :: inputs).all (·.width > 0) do
    throwError "port widths must be positive"
  unless [request.left, request.right] == operands.map Port.name && request.output == binding.output.name do
    throwError "operand or output name mismatch"
  unless request.controls.map Prod.fst == binding.controls.map Port.name do
    throwError "expected every control exactly once in binding order"
  let mut model := mkConst binding.model
  for port in binding.controls, (_, value) in request.controls do
    unless value < 2 ^ port.width do
      throwError "control {port.name} does not fit its width"
    model := mkApp model (mkApp2 (mkConst ``BitVec.ofNat) (mkNatLit port.width) (mkNatLit value))
  let env := (← getEnv).checked.get
  requireAdapter env binding.model inputs binding.output
  requireAdapter env request.reference operands binding.output
  let applyBoth (f : Expr) := mkApp2 f (.bvar 1) (.bvar 0)
  let eq := mkApp3 (mkConst ``Eq [1]) (bv binding.output.width)
    (applyBoth model) (applyBoth (mkConst request.reference))
  return .forallE `a (bv binding.left.width) (.forallE `b (bv binding.right.width) eq .default) .default

/-- Compare a kernel-checked theorem against the recipient's goal. This local
check assumes trusted imports. It does not load or replay proof packages. -/
def check (binding : Binding) (request : Request) (claim : Name) : CoreM Unit := do
  let expected ← reconstruct binding request
  let some (.thmInfo t) := (← getEnv).checked.get.find? claim
    | throwError "expected a theorem for {claim}"
  unless t.levelParams.isEmpty && matchesType t.type expected do
    throwError "claim type mismatch for {claim}"
  for ax in ← collectAxioms claim do
    unless [``propext, ``Classical.choice, ``Quot.sound].contains ax do
      throwError "unapproved axiom {ax} in {claim}"

end SpinalLean.HardwareEq
