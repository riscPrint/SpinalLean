# N5m standalone v2 manifests

Base `24aeb09abae7d5e1dc44c3e340486a85d72f0d9b` on `t3/implement-spinallean-n5m`.

## Claim

A standalone native manifest describes one checked [snapshot](../N5g/review.md).
The same reader checks it before [publication](../N5s/review.md) and before a
later run removes it. A manifest with a repeated ownership key, a paired
artifact, the wrong state schema or a v1 layout must fail. The failure must
leave the manifest, the model and any Verilog file unchanged.

This change adds no public generation call. The v1 writer, its bytes and
its permissive reading rules are unchanged.

## Interface for N5

[NativeManifest](../../../../core/src/main/scala/spinal/core/internals/lean/NativeManifest.scala)
is private to the core Lean package.

```scala
val out = new NativeOutputs(dir, NativeOutputs.Names(top, None), NativeManifest.read)
val run = NativeManifest.Run(UUID.randomUUID(), options, pc.config)
out.invalidate()
out.publish(stage => LeanPrinter.write(snapshot.design)(Files.write(stage.resolve(out.names.lean), _))) {
  hashes => NativeManifest.generated(run, out.names, snapshot, hashes)
}
// For UnsupportedDesignException e:
out.diagnostic(NativeManifest.unsupported(run, out.names, e.problems))
```

- Pass the effective config of the checked phases. Its mode must be
  `Verilog`. The writer does not correct a wrong flag. The reader then
  refuses the new manifest and N5s removes the staged files.
- N5 must supply a fresh UUID and check the options before elaboration.
  This code cannot detect a reused ID.
- `parameters` and `sourceRevision` are null unless the caller supplies
  them. Parameters are an object of strings.
- The reader refuses paired `Names`. N6 must add the paired layout.

[ManifestJson](../../../../core/src/main/scala/spinal/core/internals/lean/ManifestJson.scala)
now holds the shared layout and two entry points. `legacy` keeps the v1
rules: the last duplicate wins and unused values read as null. `strict`
keeps every value and refuses a repeated key in any object.

## Layout

[N1](../../../proposals/native/README.md#native-output-and-failures) fixes the
fields. The [first test](../../../backend/src/test/scala/spinallean/N5mSpec.scala)
shows one complete document. These points need N1 detail or extend it.

| Field | Rule |
|---|---|
| `components[].source` | Origin of this instance. N1 requires per-instance source records. |
| `components[].ports`, `ports` | Inputs then outputs. The top lists must be equal, including sources. No clock is present. |
| `sequential.components[].clocks` | Replaces the single v1 `clock` string. It lists each pin of the instance with `name` and `source`. |
| `sequential.clock` | The one top clock, with `name` and `edge`. Each pin in `clocks` carries it. |
| State slot of a child | `instances[].lean` in the parent, if the child path is in `sequential.components`. |
| `config` | The v1 fields, the five N1 flags, `globalPrefix`, `privateNamespace`, `keepAll`, `removePruned`, phase classes and `device`. |
| `tool.spinalhdlRevision` | Null if the Spinal build had no Git revision. The reader refuses `???` and the empty string. |

Two pins of a child can carry one clock. Children with one and two clock
pins can also share Lean code. The reader thus compares ports, registers
and child bindings of shared code, but not clock pins or sources.

The reader requires exact field sets in any order and checks:

- schema, status, mode, top, basename, digest format, UUID v4 and flags
- a null or nonempty Spinal revision other than `???`
- a namespace, legal Lean names, widths, bit ranges and Lean types
- one component per instance path, children first, with matching bindings
- one signal per output and per child input
- registers, controls and stateful parents against the signals
- at most `provenanceDepth` frames, with bare file names
- a nonempty problem list and no artifact entry in a refusal

It reports the first failed location. It returns only the digest.

## Replay

Run in Bash at the fork root with JDK 21, sbt, Python 3.11 or later, a C++
compiler, Verilator 5, shasum and the pinned Lean on PATH. Random designs
use seeds 1 and 2. Comparisons with Verilator use seed 5.

```sh
set -eu
base=24aeb09abae7d5e1dc44c3e340486a85d72f0d9b
python3 -B scripts/spinallean_tasks.py show N5m
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope N5m --base "$base"
git diff --check "$base"
scripts/with-lock.sh boom bash -ec '
root=$PWD
unset RVW_SPINAL_SOURCE
cd SpinalLean/backend
suite="testOnly spinallean.N5mSpec spinallean.N5sSpec spinallean.N5gSpec spinallean.N2Spec spinallean.N3Spec spinallean.N3aSpec spinallean.N4Spec spinallean.ArtifactSpec spinallean.StrictnessSpec"
for axis in release source; do
  if [ "$axis" = source ]; then export RVW_SPINAL_SOURCE="$root"; fi
  sbt -batch "++2.13.14!" "$suite" "++2.12.18!" "$suite"
done'
```

The sbt builds write to `target/` at the fork root and in `core/`, `sim/`,
`idslpayload/`, `idslplugin/`, `project/`, `SpinalLean/backend/` and its
`project/` directory. They also write two `project/project/` directories.
I removed all of them after the jobs stopped.

## Observed results

The host ran macOS 27.2.1 on arm64, Temurin 21.0.13, sbt 1.10.7, Lean 4.36.0
and Verilator 5.049 devel at `25d4827bd` (modified). Each of the four builds
passed 92 tests in the nine suites, with none skipped. Eleven of these are in
N5mSpec. Smoke, scope and whitespace checks passed. Smoke replayed no proof.

* Real checked phases supplied every snapshot. A test phase replaced the
  Verilog printer. The stored Lean bytes of `Hierarchy`, `Twins`, `OneRoot`
  and `MixedPins` matched separate paired v1 runs. Lean and Verilator
  agreed on each pair. `shasum` gave the recorded digests.
* The v1 writer described the same graphs. After the field renames, all
  shared v2 fields matched for 28 designs. The test ran 24 of them with
  provenance depths 0 and 8.
* `OneRoot/child` recorded `clkA` and `clkB` with sources. The top recorded
  `clk`. In `MixedPins`, two children shared one namespace but recorded
  `clkA, clkB` and `clkB`.
* The reader refused each altered manifest for the expected reason. This
  includes escaped duplicate keys, v1 text, v1 text with a v2 schema,
  paired modes and entries, and changed state data. All files in the
  directory stayed equal, including an unrelated `.v` file. The original
  manifest then permitted removal of the model and manifest only.
* A 4-bit division gave a strict refusal with its source line and no model.
  A foreign model beside it blocked the retry. After its removal the retry
  path was clear.
* Wrong options, flags, digests, parameters, UUIDs and text encoding each
  stopped publication and left an empty directory. A correct retry passed.

## Independent fault replay

Make each change in a disposable copy. Run `N5mSpec` with SpinalHDL 1.15.0
and Scala 2.13.14. I compiled these copies with scalac and the release
jars, not sbt. Each change failed the listed test.

| Change | Observed failure |
|---|---|
| Write `e.clocks.take(1)` | `lost a clock pin`, with `List("clkA")` in place of both pins |
| Take ports from `entry.module` | The second sibling had the source lines of the first |
| Remove the repeated key check in `strict` | The named fault test expected an exception and got none |
| Accept `lean+verilog` in `read` | The named fault test expected an exception and got none |
| Remove the register check for the base schema | The `lean` field check still refused the file, but for a different reason |
| Accept the v1 schemas in `read` | The exact field check still refused the file with `missing field mode` |

The last two faults have a second barrier. The tests fail because they
require the specific reason.

## Limits

- The reader checks the manifest against itself and N5s checks the digest.
  Neither reads the Lean text. A consistent false statement about the model
  is outside this check. For example, the reader cannot detect a missing
  clock pin if another pin remains. The writer tests cover that case.
- The reader accepts only constructs in the current `Support` list. A newer
  backend must keep old names, or it will refuse older manifests.
- The tests do not cover public generation, option checks before elaboration,
  paired v2 output or final RTL names. N5 and N6 own these.
- The second replay below did not run the full suites on Scala 2.12.18 or a
  build without Git on that version.
- N1 must still describe the fields in the layout table.
- The reader refuses only the exact `???` marker as a revision. It does
  not check that another string is a real Git hash.

## Second replay

A separate agent ran these checks on `a79ace04cb67554cd8e00c924652857aeb9cce7e`
with the same host and tool versions. The static review was separate.

That commit corrects two assertions in N5mSpec and one comment. A source
archive has no Git revision, so the root build sets `Info.gitHash` to `???`.
The v2 writer records null and the v1 writer records `???`. The complete
layout test and the comparison with v1 data both expected `???` in v2.
At `efe2572395df6d4d9e99555fc155cfc8d38315f1` six of the eleven tests failed
for this reason in an archive build. The tests now expect null in that case
only. In all other builds they require the exact hash. v1 must always
contain `Info.gitHash`. Production behavior did not change.

| Source and SpinalHDL | Scala | Tests | Passed | `spinalhdlRevision` in v2 |
|---|---|---|---|---|
| Clone, 1.15.0 | 2.13.14 | all 24 suites | 189 of 189 | `05a01af3d3345aa0afcaad8e0186dde13a359db2` |
| Clone, this fork | 2.13.14 | all 24 suites | 189 of 189 | the commit above |
| Clone, 1.15.0 | 2.12.18 | N5mSpec | 11 of 11 | `05a01af3d3345aa0afcaad8e0186dde13a359db2` |
| Clone, this fork | 2.12.18 | N5mSpec | 11 of 11 | the commit above |
| Archive, this fork | 2.13.14 | N5mSpec and N2Spec | 19 of 19 | null |

No test was skipped. The historical comparison matched all 79 v1
manifests on Scala 2.13.14 and 2.12.18. It compares with its own fixed
`BASE` in `compare.py`, `5708f48746ac44e031bd59672ffc87888b96ef7f`, the last
v1 implementation. That is not the task base `24aeb09` above. It also checked 40
failed regenerations. Smoke, scope and whitespace checks passed on this
commit.

Three faults ran with sbt in separate archives with SpinalHDL 1.15.0 and
Scala 2.13.14. Each copy differed from the commit in one line.

| Fault | Failed N5mSpec tests | Reason |
|---|---|---|
| Write `e.clocks.take(1)` | 2 of 11, tied and mixed clock pins | `List("clkA") did not equal List("clkA", "clkB") lost a clock pin` |
| Remove the repeated key check in `strict` | 4 of 11, named faults, refusal, publication and v1 reading | The required exception was not thrown |
| Accept `lean+verilog` in `read` | 2 of 11, named faults and refusal | The required exception was not thrown |

To repeat the build without Git, extract the commit into a directory that is
not below a Git checkout. Set `out` to a new directory. Run this command in
Bash at the fork root. Make each fault in another such copy and leave
`RVW_SPINAL_SOURCE` unset.

```sh
rev=a79ace04cb67554cd8e00c924652857aeb9cce7e
git archive "$rev" | tar -xf - -C "$out"
(cd "$out/SpinalLean/backend" && RVW_SPINAL_SOURCE="$out" ../../scripts/with-lock.sh boom \
  sbt -batch "++2.13.14!" "testOnly spinallean.N5mSpec spinallean.N2Spec")
```

Run the historical comparison at the fork root. It takes the lock itself.

```sh
python3 -B SpinalLean/plan/results/N2/compare.py "$rev"
```

## Unknown revision in the reader

[N1](../../../proposals/native/README.md#native-output-and-failures) records
an unknown revision as JSON null. The writer did this, but the strict reader
also accepted the literal `???`. The reader now refuses `???` in
`tool.spinalhdlRevision` with `expected null for an unknown revision`. It
still accepts null and any other nonempty string. The empty string was
already refused as `expected a nonempty string`. The writer never writes it,
because `Info.gitHash` is a hash or `???`. If a build gave an empty hash, the
reader would refuse the new manifest and N5s would remove the staged files.
The v1 writer and reader did not change. `sourceRevision` did not change.

A new N5mSpec test refuses `???`, the empty string and a number. Each
refusal leaves all files unchanged. Null, a 40-digit hash and `???-dirty`
each permit the deletion of the model and manifest.

These are new runs on the working tree of the commit that adds this
section, on the same host. Only this file differed. The results of the
second replay above apply to `a79ace04cb67554cd8e00c924652857aeb9cce7e` only.
They were not run again.

| Source and SpinalHDL | Scala | Tests | Passed | `spinalhdlRevision` in v2 |
|---|---|---|---|---|
| Clone, 1.15.0 | 2.13.14 and 2.12.18 | N5mSpec and N2Spec | 20 of 20 on each | `05a01af3d3345aa0afcaad8e0186dde13a359db2` |
| Clone, this fork | 2.13.14 and 2.12.18 | N5mSpec and N2Spec | 20 of 20 on each | `73823df7c8d136aca6431646df37edb4ec86ef0c`, the parent |
| Archive, this fork | 2.13.14 | N5mSpec and N2Spec | 20 of 20 | null |

N5mSpec now has 12 tests. No test was skipped. In an archive copy with the
old line `tool("spinalhdlRevision").option(_.name)`, SpinalHDL 1.15.0 and
Scala 2.13.14, only the new test failed. The `???` refusal did not throw.
The other 11 tests passed. Smoke, scope and whitespace checks passed. The
historical comparison was not run again, because the v1 code did not change.

## Integration

Independent Claude Opus 5.5 adversarial reviews accepted the implementation,
the tests without Git and the final strict `???` refusal at
`dfcedbe79706184f6d865e78773d1e4d3c312784`. On Scala 2.13.14 the reviewers
ran N5mSpec and N2Spec with SpinalHDL 1.15.0, with this fork and with this
fork from an archive without Git. Each run passed 20 of 20. Both faults
that the reviewers applied made the tests fail.

The integrator confirmed that the diff from `24aeb09` stays inside the
paths of `show N5m`. Main changed no file of these paths after `24aeb09`.
The integrator merged the commit as
`21b94c2678919aed7df62e4833466bfe30f7173d` on `c8e28f8f6`, with no
conflict. Its Git tree is `41c75a7c9508e406282e24be4baaff77e10e8ccd`.

The runs below used a `git archive` of a trial merge with the same tree,
in a directory that is not below a Git checkout. The tree contains the IR4,
IR5, P5j, V8 and MEM1 merges.

| Build | Scala | Tests | Passed | Failed |
|---|---|---|---:|---:|
| SpinalHDL 1.15.0 | 2.13.14 | all suites | 207 | 0 |
| This fork, no Git | 2.13.14 | all suites | 207 | 0 |
| SpinalHDL 1.15.0 | 2.12.18 | N5mSpec and N2Spec | 20 | 0 |
| This fork, no Git | 2.12.18 | N5mSpec and N2Spec | 20 | 0 |

No test was skipped. N5mSpec had 12 tests in each full run. Both full runs
reported 768 and 2048 differing vectors for the two capture mutants. The
207 tests are the 195 tests of the MEM1 integration plus the 12 N5mSpec
tests.

The historical comparison ran after the IR5 merge, at the fork root, with
`python3 -B SpinalLean/plan/results/N2/compare.py` on the trial merge. It
matched all 79 v1 manifests on Scala 2.13.14 and 2.12.18 and checked 40
failed regenerations on each. Smoke, the planner check and `git diff
--check` passed. Logs and XML reports are in the workspace directory
`.spinallean-paused-20261216/evidence/n5m-final/`. They are not in this
fork.

The [N1 output section](../../../proposals/native/README.md#native-output-and-failures)
now describes the fields of the layout table above. The integrator did
not repeat the faults. Nobody ran the full backend suite on Scala 2.12.18
for this revision. The limits above still apply.
