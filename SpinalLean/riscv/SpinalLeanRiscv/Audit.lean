import Lean

/-!
Dependency audit commands. They read the checked environment and fail on a bad dependency.
-/

namespace SpinalLean.Audit

open Lean Elab Command

/-- Lean foundations that a result theorem may use. -/
def foundations : List Name := [``propext, ``Classical.choice, ``Quot.sound]

/-- Every constant reachable from `root` through types and values. -/
partial def closure (env : Environment) (root : Name) : NameSet := Id.run do
  let mut seen : NameSet := {}
  let mut todo := #[root]
  while h : todo.size > 0 do
    let n := todo[todo.size - 1]
    todo := todo.pop
    if seen.contains n then continue
    seen := seen.insert n
    if let some c := env.find? n then
      for m in c.getUsedConstantsAsSet do
        unless seen.contains m do todo := todo.push m
  return seen

private def moduleOf (env : Environment) (n : Name) : Name :=
  (env.getModuleIdxFor? n).elim `this fun i => env.header.moduleNames[i.toNat]!

private def sorted (ns : List Name) : List String := (ns.map toString).mergeSort

private def report (n : Name) (extern : Bool) : CommandElabM Unit := do
  let env ← getEnv
  let axs ← liftCoreM (collectAxioms n)
  let ok a := foundations.contains a || (extern && moduleOf env a == `LeanRV64D.RiscvExtras)
  let bad := axs.toList.filter (!ok ·)
  unless bad.isEmpty do throwError "REJECTED {n}: unapproved dependencies {sorted bad}"
  let ext := axs.toList.filter (!foundations.contains ·)
  let base := axs.toList.filter foundations.contains
  logInfo m!"{n}\n  foundations: {sorted base}\n  sail-riscv external axioms: {sorted ext}"

/-- Accept a theorem that uses only Lean foundations. -/
elab "#audit " ids:ident+ : command => do
  for id in ids do report (← liftCoreM (realizeGlobalConstNoOverload id)) false

/-- Also accept axioms that the official `RiscvExtras.lean` declares, and list them. -/
elab "#audit_extern " ids:ident+ : command => do
  for id in ids do report (← liftCoreM (realizeGlobalConstNoOverload id)) true

/-- Require that `root` depends on each listed constant. Then list all generated model functions that it uses. -/
elab "#audit_uses " root:ident " => " ids:ident+ : command => do
  let env ← getEnv
  let r ← liftCoreM (realizeGlobalConstNoOverload root)
  let used := closure env r
  for id in ids do
    let n ← liftCoreM (realizeGlobalConstNoOverload id)
    unless used.contains n do throwError "REJECTED {r}: it does not depend on {n}"
  let model := used.toList.filter fun n =>
    (`LeanRV64D.Functions).isPrefixOf n && !n.isInternalDetail && (env.find? n matches some (.defnInfo _))
  logInfo m!"{r} uses generated functions:\n  {"\n  ".intercalate (sorted model)}"

end SpinalLean.Audit
