# N3a v1 report identity

Base `8725370552390e59064121f49a67ffa06e5f7258`. The change affects the
[v1 attachment](../../../../core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala)
and [N3aSpec](../../../backend/src/test/scala/spinallean/N3aSpec.scala).

## Contract and fault

A successful v1 attachment may return a report only for its translated
top component. Compare object identity. The class, top name and artifact
names can agree across separate elaborations. Read the sealed design
first so an unused or failed attachment still reports
`SpinalLean: no design was generated`.

Generate two one-bit gates in separate directories. The first passes
the input through. The second inverts it. For each gate compare Lean and
Verilator for both input values with seed 3. Check that the first
attachment accepts its own report before and after the fault. It must
refuse the second report, a blank report and null with
`SpinalLean: report does not match the translated top`.

The IR3 review also found that the caller could change an attached
configuration. After naming, invalidate the earlier manifest and its
matching artifacts. Then check the effective configuration at translation.
Reject SystemVerilog, merged processes, disabled full component bindings,
`oneFilePerComponent` and RTL names ending in `.lean` or
`.spinallean.json`. Compare the last path component without regard to
case. These suffixes belong to the model and manifest. A conflicting
name can otherwise cause the emitter to overwrite its own RTL.
Each override test starts from a successful pair in the same directory.
It checks the reason, removal of the earlier success and the absence of a
new report. A changed RTL target can leave the original Verilog file.
The test allows only that file with its original contents. A separate
check covers mixed case and a trailing separator.

## Replay

Run in Bash at the fork root with JDK 21, sbt, Lean 4.36 and Verilator 5.
Leave `RVW_SPINAL_SOURCE` unset for SpinalHDL 1.15.0. Use this fork for
the source build. The historical comparison uses its own release builds.

```sh
set -eo pipefail
root="$PWD"
base=8725370552390e59064121f49a67ffa06e5f7258
(
  cd SpinalLean/backend
  for axis in release source; do
    unset RVW_SPINAL_SOURCE
    if [ "$axis" = source ]; then export RVW_SPINAL_SOURCE="$root"; fi
    for scala in 2.13.14 2.12.18; do
      "$root/scripts/with-lock.sh" boom sbt -batch "++$scala!" test
    done
  done
)
python3 -B SpinalLean/plan/results/N2/compare.py HEAD
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope N3a --base "$base"
git diff --check "$base"
```

## Observed results

The host used macOS arm64, Temurin 21.0.13, sbt 1.10.7, Lean 4.36.0
and Verilator 5.049 devel `v5.048-26-g25d4827bd (mod)`.

To reproduce the report fault, copy the new `N3aSpec.scala` into a
disposable checkout of the base. Use the release dependencies and run
this command from `SpinalLean/backend`.

```sh
../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' \
  'testOnly spinallean.N3aSpec -- -z "a v1 report must"'
```

Both gates matched their own Verilog outputs. The base failed the first
`reject(second.spinal)` check because it returned a report. With the
identity check, the wrong, empty and null reports all failed for the
intended reason.

A separate fault inserts `SpinalLean.checkConfig(pc.config)` as the
first statement in `InvalidatePrevious.impl` in a disposable copy of the
fixed code. Run `testOnly spinallean.N3aSpec` with the same release
command. All six override cases failed with `old success survived naming`.
The other two tests passed. With the check at translation, all eight
cases passed. Only the three changes that selected a different RTL path
left the earlier `Gate.v` in the test directory. Its contents were unchanged.

## Limits

The caller must pass the report returned by the compiler and check
that generation succeeded. This guard does not detect a caller that
forges the report fields, replaces files or edits phases. A failure
before naming can leave old v1 files. Their presence cannot establish
success for a new run. Use a fresh directory per run. Reusing the same
paths for a later success replaces the files referenced by the old report.
Native v2 publication is separate.

## Integration replay

The [combined tests](../IR3/review.md#combined-replay) ran on
`f1c9bf8464a148f2b5cd6e64e7dc316ec03c5e4b`. Each build passed all
178 tests. On Scala 2.13.14 and 2.12.18 the historical comparison
matched all 79 v1 manifests and checked 40 failed regenerations per
version. Use the command above with that revision in place of HEAD.

The [Rocket replay](../../../integration/README.md) used the explicit
v1 attachment and the previously rebuilt reference. The model, RTL and
manifest matched the baseline byte for byte. The offline checker proved
all seven obligations on the fixed ADD and ADDW cases. It rejected the
zero-extension fault. Both reports matched the repository evidence.
The proof SHA-256 was
`8a7f465473d5e2cf369e990ad6df6a0169364e8a9c010f099bd697b3a5c93e87`.
