import SpinalLeanChecker.Check

open Lean SpinalLeanChecker

/-- The toolchain that built this checker. -/
elab "built_sysroot%" : term => return mkStrLit (← findSysroot).toString

def usage := "usage: spinallean-check --contract FILE --binding FILE --rtl FILE --model FILE
  [--reference FILE] --package DIR [--timeout SECONDS] [--sysroot DIR] [--fixture]
  [--lower-rtl] [--yosys FILE]
Exit status: 0 accepted, 1 not accepted, 2 the check could not run."

def parseArgs : List String → List (String × String) → Except String (List (String × String))
  | [], out => .ok out
  | "--fixture" :: rest, out => parseArgs rest (("--fixture", "") :: out)
  | "--lower-rtl" :: rest, out => parseArgs rest (("--lower-rtl", "") :: out)
  | k :: v :: rest, out =>
    if ["--contract", "--binding", "--rtl", "--model", "--reference", "--package", "--timeout",
        "--sysroot", "--yosys"].contains k && (out.lookup k).isNone then parseArgs rest ((k, v) :: out)
    else .error s!"unexpected argument {k}"
  | k :: _, _ => .error s!"unexpected argument {k}"

def main (args : List String) : IO UInt32 := do
  let input := do
    let m ← parseArgs args []
    let path (k : String) : Except String System.FilePath :=
      match m.lookup k with | some v => .ok v | none => .error s!"{k} is required"
    let some seconds := ((m.lookup "--timeout").getD "600").toNat? | throw "bad --timeout"
    return { contract := ← path "--contract", binding := ← path "--binding", rtl := ← path "--rtl"
             model := ← path "--model", reference := (m.lookup "--reference").map System.FilePath.mk
             package := ← path "--package", sysroot := (m.lookup "--sysroot").getD built_sysroot%
             fixture := (m.lookup "--fixture").isSome, lowerRtl := (m.lookup "--lower-rtl").isSome
             yosys := (m.lookup "--yosys").getD "yosys", timeoutMs := seconds * 1000 : Input }
  match input with
  | .error e => IO.eprintln s!"{e}\n{usage}"; return 2
  | .ok input =>
    let code ← try
        let report ← check input
        IO.println report.toJson.pretty
        pure (if report.accepted then 0 else 1)
      catch e =>
        IO.eprintln s!"the check could not run: {e}"
        pure 2
    (← IO.getStdout).flush
    -- Do not wait for a kernel task that passed its deadline.
    IO.Process.forceExit code
