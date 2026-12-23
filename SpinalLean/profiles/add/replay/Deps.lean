import P5j
import Walk

/-! Source-side dependency lists for the P5e replay. Elaborated in the P5j
environment with the same walk as the replay. `P5E_OUT` names the output
directory. The replay of each export must list the same closures. -/

open Lean SpinalLean.P5e

def write (env : Environment) (roots : List Name) (path : System.FilePath) : IO Unit := do
  let recs := recursorMap (env.constants.fold (fun acc _ ci => ci :: acc) [])
  let mut text := ""
  for root in roots do
    let (seen, missing) := closure env.find? recs [root]
    unless missing.isEmpty do throw (IO.userError s!"{root} needs missing {sorted missing}")
    text := text ++ s!"== {root} {seen.size}\n" ++ String.join ((sorted seen).toList.map (s!"{·}\n"))
  IO.FS.writeFile path text

#eval show CoreM Unit from do
  let some dir ← IO.getEnv "P5E_OUT" | throwError "set P5E_OUT"
  let env ← getEnv
  let o (n : Name) := `SpinalLean.Add.Open ++ n
  let l (n : Name) := `SpinalLean.Add.Specialize ++ n
  let f := `LeanRV64D.Functions
  write env [o (f ++ `ext_decode), o (f ++ `execute), `SpinalLean.P5j.selected,
    `SpinalLean.P5j.Composes, `SpinalLean.P5j.open_word] (dir / "open-source.txt")
  write env [l (f ++ `ext_decode), l (f ++ `execute), `SpinalLean.P5j.original_word,
    f ++ `execute, f ++ `ext_decode] (dir / "link-source.txt")
