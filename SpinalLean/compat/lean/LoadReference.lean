import SpinalLeanChecker.Check

/-!
Give a reference export to the SpinalLean checker's own reference loader, with the production contract.
Usage: `lean --run LoadReference.lean <sysroot> <contract.json> <reference.ndjson> <sha256 of the reference>`
The caller computes the digest, because the interpreter is slow on a large file. It is compared with the
production profile. The steps are the reference steps of `SpinalLeanChecker.prepare`.
This tests the toolchain boundary only. It is not a run of the checker and it closes no claim.
-/

open Lean SpinalLeanChecker

def load (sysroot contract file : System.FilePath) (digest : String) : CheckM Nat := do
  let contract ← IO.FS.readBinFile contract
  let some p := profiles.find? fun p => p.contractSha == sha256 contract && !p.fixture
    | reject "CONTRACT_UNAPPROVED" "no production profile for this contract"
  unless p.referenceSha == some digest do
    reject "REFERENCE_UNAPPROVED" s!"the reviewed profile has another reference digest than {digest}"
  let c ← liftParse "CONTRACT_INVALID" <| parseContract (← parseJson "CONTRACT_INVALID" contract)
  let env ← baseEnvironment sysroot (withRtl := true)
  let (env, decls) ← addProtected "reference" "REFERENCE_INVALID" .unknown env (fun _ => false)
    (← IO.FS.readBinFile file) ((← IO.monoMsNow) + 600000)
  let fnType (result : Expr) := Expr.forallE `a (Rtl.bv c.in1) (.forallE `b (Rtl.bv c.in2) result .default) .default
  for r in c.requirements do
    requireFunction "REFERENCE_INVALID" .unknown env r.reference (fnType (Rtl.bv c.out))
    let some s := p.semantics.lookup r.id | reject "REFERENCE_INVALID" s!"{r.id} has no pinned semantics"
    requireFunction "REFERENCE_INVALID" .unknown env s (fnType (resultType p c))
  return decls.size

def main (args : List String) : IO UInt32 := do
  let [sysroot, contract, file, digest] := args
    | throw (IO.userError "usage: <sysroot> <contract.json> <reference.ndjson> <sha256>")
  match ← (load sysroot contract file digest).run with
  | .ok n => IO.println s!"LOADED: {n} declarations replayed by the kernel of Lean {Lean.versionString}"; return 0
  | .error r => IO.println s!"REFUSED {r.code}: {r.detail}"; return 1
