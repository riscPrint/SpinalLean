import Lean
import Invariants

namespace SpinalLean.Budget
open Lean Meta Invariants

def audit (claim : Name) : CoreM Unit := do
  for ax in ← collectAxioms claim do
    unless [``propext, ``Classical.choice, ``Quot.sound].contains ax do
      throwError "unapproved axiom {ax} in {claim}"

inductive Result where
  | proved
  | timeout

/-- Check in a fresh environment branch. Publish only after both checks pass.
The kernel takes raw heartbeats. Zero would turn off the limit. -/
def check (claim : Name) (goal proof : Expr) (limit : USize) : CoreM Result := do
  if limit == 0 then throwError "expected a positive heartbeat limit"
  let env ← getEnv
  if env.contains claim then throwError "claim already exists: {claim}"
  let decl := Declaration.thmDecl { name := claim, type := goal, value := proof, levelParams := [] }
  -- The kernel counter is thread-local. A new task resets it before
  -- checking this declaration. Wait for the result before publishing it.
  match (Task.spawn fun _ => env.addDeclCore limit 1000 decl none).get with
  | .error .deterministicTimeout => return .timeout
  | .error ex => throwKernelException ex
  | .ok checked =>
    withEnv checked (audit claim)
    setEnv checked
    return .proved

/-- Try all three obligations independently. The decision procedure constructs
a candidate. Reduction of the decision to true happens in the kernel. -/
def run (request ns : Name) (limits : Name → USize) : MetaM (List Name) := do
  let mut pending := []
  for kind in [``Request.Reset, ``Request.Preservation, ``Request.Consequence] do
    let goal ← mkAppM kind #[mkConst request]
    let proof ← mkDecideProof goal
    let claim := Name.str ns kind.getString!
    let limit := limits kind
    match ← check claim goal proof limit with
    | .proved => logInfo s!"{claim} PROVED ({limit.toNat} heartbeats)"
    | .timeout =>
      pending := pending ++ [kind]
      logInfo s!"{claim} UNKNOWN (kernel timeout, {limit.toNat} heartbeats)"
  let status := if pending.isEmpty then "PROVED" else "UNKNOWN"
  logInfo s!"{request} {status}"
  return pending

end SpinalLean.Budget
