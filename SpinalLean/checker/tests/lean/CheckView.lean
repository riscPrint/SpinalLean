import SpinalLeanChecker.Check

/-!
Test driver: give `addView` a view that a faulty frontend could produce. `spinallean-check` has no
such input, because it always makes the view itself.
-/
open Lean SpinalLeanChecker

def main : List String → IO UInt32
  | [contract, portMap, view, netlist, sysroot] => do
    let act : CheckM Nat := do
      let bytes ← IO.FS.readBinFile contract
      let some p := profiles.find? (·.contractSha == sha256 bytes) | reject "TEST" "unknown contract"
      let c ← liftParse "TEST" (parseContract (← parseJson "TEST" bytes))
      let m ← liftParse "TEST" (RtlView.parsePortMap (← parseJson "TEST" (← IO.FS.readBinFile portMap)))
      let .yosys module .. := p.frontend | reject "TEST" "the contract does not use the Yosys route"
      let env ← baseEnvironment sysroot true
      let deadline := (← IO.monoMsNow) + 600000
      return (← addView p c module m env (fun _ => false) (← IO.FS.readBinFile view)
        (← IO.FS.readBinFile netlist) deadline).2
    match ← act.run with
    | .ok cells => IO.println s!"OK {cells}"
    | .error r => IO.println s!"{r.code} {r.detail}"
    return 0
  | _ => return 2
