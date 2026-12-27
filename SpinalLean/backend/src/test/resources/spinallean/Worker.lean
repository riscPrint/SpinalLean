module
import all Lean.Shell
import Lean

open Lean Elab

private def runOne (base : Environment) (mode modName file vec dest : String) : IO Unit := do
  let text ← IO.FS.readFile file
  let name := Name.mkSimple modName
  let opts : Options := {}
  let ctx := Parser.mkInputContext text file
  let (header, parser, messages) ← Parser.parseHeader ctx
  -- Reuse Init for generated models. Resolve each driver's imports in its own directory.
  let plain := (HeaderSyntax.imports header false).isEmpty && !(HeaderSyntax.isModule header)
  let (env, messages) ←
    if plain && !(HeaderSyntax.imports header).isEmpty then
      pure (base.setMainModule name, messages)
    else
      unsafe enableInitializersExecution
      processHeader header opts messages ctx (mainModule := name)
  let s ← Elab.IO.processCommands ctx parser (Command.mkState env messages opts)
  let env := s.commandState.env
  let mut errors := ""
  for m in s.commandState.messages.toList do
    errors := errors ++ (← m.toString) ++ "\n"
  if !errors.isEmpty then throw (IO.userError errors)
  match mode with
  | "compile" => Lean.writeModule env dest
  | "run" =>
    -- Use the CLI type checks and exit status for main.
    let code ← Lean.runMain env opts [vec, dest]
    if code != 0 then throw (IO.userError s!"main exited with status {code}")
  | _ => throw (IO.userError "unknown mode")

public def main (args : List String) : IO Unit := do
  let [root] := args | throw (IO.userError "missing sysroot")
  initSearchPath root
  unsafe enableInitializersExecution
  let base ← importModules #[{ module := `Init }] {} (loadExts := true)
  let control ← IO.getStdout
  let stdin ← IO.getStdin
  control.putStrLn "READY"
  control.flush
  while true do
    let line ← stdin.getLine
    if line.isEmpty then break
    let [id, mode, modName, file, vec, dest] := (line.dropEnd 1).toString.splitOn "\t"
      | throw (IO.userError "bad request")
    initSearchPath root [(System.FilePath.mk file).parent.getD "."]
    -- Only this loop holds the control stream. Isolate stdin as well as both outputs.
    let (output, result) ← IO.FS.withIsolatedStreams do
      try
        runOne base mode modName file vec dest
        pure ""
      catch e => pure s!"error: {e}"
    control.putStrLn (toJson [id, output ++ result]).compress
    control.flush
