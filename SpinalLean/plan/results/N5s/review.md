# N5s native output storage

Base `5cae7cfe6d732e6db96dfdc5c6492ce8a1007308`. The private
[storage helper](../../../../core/src/main/scala/spinal/core/internals/lean/NativeOutputs.scala)
must publish the manifest last. A change to only the second artifact must
stop invalidation before it removes the manifest or the first artifact.
The [tests](../../../backend/src/test/scala/spinallean/N5sSpec.scala)
use a small text protocol. They make no claim about JSON, generated models
or RTL semantics. The v1 path and public API are unchanged.

## Integration contract

- Construct `new NativeOutputs(directory, NativeOutputs.Names(top, rtl), reader)`.
  Supply the selected directory as a `Path`. Use `None` for standalone and
  `Some(actualBasename)` for paired output. Use separate directories for the
  two modes. The helper derives `lean`, `rtl` and `manifest` paths locally.
  It refuses symbolic links in the directory path and at output names.
  Use the physical path for a known temporary root such as macOS `/tmp`.
  Do not resolve a link at a target file to bypass this check.
- N5m supplies `Reader`. It takes the expected `Names` and manifest bytes.
  Check the full native schema, status, mode, top and exact artifact set
  including basenames. Throw on any mismatch. Return `Generated(leanHash,
  optionalRtlHash)` or `Diagnostic` for a valid refusal. The helper uses the
  reader for both prior manifests and staged manifest bytes.
- N5 and N6 call `invalidate()` after reflection naming. If allocation changes
  the name, construct the new target and call it again. A matching success
  requires every file and digest. A matching diagnostic requires vacant
  artifact names. Remove the manifest first after all checks pass.
- Call `publish(write)(encode)`. In `write`, write and close the Lean file
  and any requested Verilog file in the supplied private directory. Finish
  compiler checks there. Restore final config and report paths in the caller.
  In `encode`, return manifest bytes for the supplied SHA-256 values.
  For a refusal call `diagnostic(bytes)` and propagate the translation error.
  The caller owns fresh run IDs and successful report identity.
- Assume one writer per target, trusted callbacks and a filesystem with
  atomic rename. No protection against concurrent directory replacement
  or power loss is claimed. A failed cleanup adds suppressed exceptions
  to the original error. Inspect remaining files before a retry.

## Replay

Run in Bash at the fork root with JDK 21, sbt and Python 3.11 or later.
No seeds are required. The working checkout holds disposable sbt outputs
under the backend, project and compiler module target directories.

```sh
set -eu
base=5cae7cfe6d732e6db96dfdc5c6492ce8a1007308
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope N5s --base "$base"
git diff --check "$base"
scripts/with-lock.sh boom bash -ec '
root=$PWD
unset RVW_SPINAL_SOURCE
cd SpinalLean/backend
for axis in release source; do
  if [ "$axis" = source ]; then export RVW_SPINAL_SOURCE="$root"; fi
  suite="testOnly spinallean.N5sSpec"
  sbt -batch "++2.13.14!" "$suite" "++2.12.18!" "$suite"
done'
```

## Observed results

On macOS arm64 with Temurin 21.0.13, sbt 1.10.7 and Python 3.15.2,
all 14 focused tests passed in each of four runs. Both SpinalHDL 1.15.0
and this fork passed on Scala 2.13.14 and 2.12.18. The source build used
this checkout as `RVW_SPINAL_SOURCE`. Smoke, scope and whitespace passed.
Smoke did not replay a proof.

- An extra printer file stopped publication before the manifest rename.
  The helper removed this run's files and a retry succeeded. On POSIX
  filesystems the test compares manifest and Lean permissions. Creating
  both as normal files respects the caller's umask.
- The paired fixture wrote `abc` and `rtl`. Both independent digest
  constants matched. The reader saw both final files and no final manifest
  at the last check. A second run replaced the pair. Standalone recovered
  from a diagnostic and left existing RTL and a dangling RTL link alone.
- With only `custom.v` changed, invalidation reported a SHA-256 mismatch
  for that file. All three files remained. A missing file also blocked
  removal. A v1 schema, wrong mode, top or filename, malformed record,
  unexpected digest set and foreign diagnostic each failed before deletion.
- Symbolic links in prior files, a directory ancestor, staged data and the
  staging directory failed without deleting the referent. A late collision
  at `custom.v` kept the foreign file and removed the partial Lean file.
  Retry succeeded after the fixture owner removed the collision.
- Corrupt manifest bytes and a wrong hash left no new manifest or artifacts.
  A late foreign manifest remained intact. When the reader changed the
  published RTL and threw `manifest check failed`, that error remained primary.
  Cleanup removed Lean, kept the changed RTL and reported its SHA-256
  mismatch as the only suppressed error.

## Independent fault replay

On a POSIX file system with `umask 022`, change the temporary file in
`seal` to `Files.createTempFile(dir, ".spinallean-", ".tmp")` in a
disposable copy. Run `N5sSpec` on SpinalHDL 1.15.0 and Scala 2.13.14 as
above. The paired output test detected mode 0600 on the manifest and
0644 on the model. With ordinary file creation both modes matched.
All 14 tests passed on both build axes and both Scala versions.

See the [combined backend replay](../IR3/review.md#combined-replay).
