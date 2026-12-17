import Transport
import SpinalLeanRiscv.P5a

/-!
Compare the P5a model dumps in the target kernel. The model names in a
base term refer to target constants. A proof for one such term is local.
Full transport requires every change, including its dependencies.
-/
open Lean

set_option maxRecDepth 100000
set_option maxHeartbeats 0
set_option Elab.async false

namespace SpinalLean.Add.Transport

private def required (key : String) : IO String := do
  let some s ← IO.getEnv key | throw <| IO.userError s!"missing {key}"
  return s

private def resultName (entry : Change) : Name :=
  let ns := match entry.tag, entry.kind with
    | "different", "def" => `SpinalLeanCompat.Equal
    | "different", _ => `SpinalLeanCompat.Statement
    | _, "def" => `SpinalLeanCompat.Def
    | _, _ => `SpinalLeanCompat.Proof
  Name.mkStr ns entry.name

run_cmd Elab.Command.liftTermElabM do
  let dir ← required "P5T_BASE"
  let list ← required "P5T_CHANGES"
  let before ← getEnv
  let status ← _root_.run dir list
  let after ← getEnv
  let entries ← ofExcept <| parseList (← IO.FS.readFile list)
  for entry in entries do
    if entry.tag == "only-B" then
      -- Transport checks the kind and its use by a changed target.
      IO.println s!"TARGET {entry.kind} {entry.name}"
      continue
    let name := resultName entry
    if before.contains name then throwError "existing result for {entry.name}"
    let some info := after.find? name | do
      IO.println s!"OPEN {entry.kind} {entry.name}"
      continue
    match entry.tag, entry.kind, info with
    | "only-A", "def", .defnInfo _ | _, _, .thmInfo _ =>
      let axioms ← collectAxioms name
      let names := (axioms.map Name.toString).qsort (· < ·)
      let label := if entry.tag == "only-A" then "REBUILT" else "CHECKED"
      IO.println s!"{label} {entry.kind} {entry.name} {String.intercalate "," names.toList}"
    | _, _, _ => throwError "unexpected declaration for {entry.name}"
  IO.println s!"P5T FINISHED {status}"

end SpinalLean.Add.Transport
