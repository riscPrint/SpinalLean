import SpinalLeanChecker.Rtl

/-! Worker-side helper. It gives a proof author the definition that the checker will build. -/
open Lean Elab Command SpinalLeanChecker

elab "lower_rtl" name:ident contract:str rtl:str : command => do
  let text ← IO.FS.readFile rtl.getString
  let request ← IO.FS.readFile contract.getString
  let ports := [("in1", "io_in1"), ("in2", "io_in2"), ("fn", "io_fn"), ("dw", "io_dw"), ("out", "io_out")]
  let result := do
    let c ← parseContract (← Json.parse request)
    Rtl.lowerRtl c name.getId "FixtureAlu" ports text
  match result with
  | .ok d => liftCoreM (addDecl d)
  | .error e => throwError e
