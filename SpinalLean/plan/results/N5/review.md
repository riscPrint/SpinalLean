# N5 native standalone generation

Base `f7d3d5414c8330f3be2320737c3d2f9810335cba` on `t3/implement-spinallean-n5`.
Implementation commit `31f3ebaf8ef2e626fa5e87e3db7c223cd8c35a56`. The first
record is `c87c5c21c`. Review tests and faults are in `b6c954540`. See
[Review follow-up](#review-follow-up). Keep the checkout unmerged until
independent review.

## Claim

`SpinalConfig.generateLean` evaluates the generator once. It runs the
[shared checked phases](../N4b/review.md) with no retry and no RTL printer.
It writes only `<top>.lean` and a strict v2 manifest. It needs no Verilog
file and no Lean installation. A second evaluation of the generator, a
Verilog printer or a required Verilog file must fail
[N5Spec](../../../backend/src/test/scala/spinallean/N5Spec.scala).

Paired native output (`generateLeanWithVerilog` as a member) stays reserved
for N6. The v1 facade, its extension methods, `SpinalLean.generate`,
`attach` and the v1 bytes did not change.

## Interface

Both members are in [Spinal.scala](../../../../core/src/main/scala/spinal/core/Spinal.scala).
The single argument form forwards by name with `LeanOptions()`. No overload
has a default parameter.

```scala
import spinal.core._
import spinal.core.internals.lean.{LeanOptions, LeanOnlyReport}
val a: LeanOnlyReport[Top] = SpinalConfig(targetDirectory = "model").generateLean(new Top)
val b: LeanOnlyReport[Top] = SpinalConfig(targetDirectory = "demo").generateLean(LeanOptions("Demo", 0))(new Top)
// a.rtl does not type check.
```

`LeanOnlyReport(spinal, design, lean, manifest, runId)` is in
[SpinalLean.scala](../../../../core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala).
`SpinalLeanBoot.standalone` in [Phase.scala](../../../../core/src/main/scala/spinal/core/internals/Phase.scala)
calls `SpinalVerilogBoot.runChecked` once. The rest is in
[NativeStandalone](../../../../core/src/main/scala/spinal/core/internals/lean/NativeStandalone.scala).
That class uses only classes that SpinalHDL 1.15.0 also has. Thus the
release axis still compiles the relocated package. `NativeManifest.isNamespace`
is now visible in the Lean package, so the options check and the reader use
one rule.

## Behavior against the N1 contract

| N1 rule | Implementation |
|---|---|
| Options before elaboration | `NativeStandalone.apply` throws `IllegalArgumentException` that names the option: null config or options, namespace, negative `provenanceDepth`, `mode` set, `netlistFileName` set, the five flags, null or empty `targetDirectory`. The generator does not run and no directory is made. |
| One elaboration | `runChecked` only. No `apply` retry, no second public generator. A failure keeps its original exception. |
| Config isolation | A copy with new `flags`, `debugComponents`, `phasesInserters`, `transformationPhases`, `memBlackBoxers` and `scopeProperties`. The lowering mode is `Verilog`. `blackboxOnlyIfRequested` is added to the copy only if the list is empty. |
| Provenance | `Install` is first and `RecordExpressions` follows `PhaseCreateComponent` directly. The report uses the `LocatedGlobalData` that provenance installed. The top component holds the same object. |
| Inserters | Applied once to the complete list, which already holds the native phases. The call refuses a printer (`PhaseVerilog`, `PhaseVhdl`), a second `PhaseCreateComponent`, a removed, duplicated or reordered required phase, a phase between elaboration and provenance recording, and any phase after `PhaseGetInfoRTL` other than the translation. |
| Names | Invalidate the prior native result after `PhaseNameNodesByReflection`. Again at translation if `PhaseAllocateNames` renamed the top. Files use the allocated top name. |
| Directory | Expand an initial `~` as `Spinal.apply` does. Resolve links in existing ancestors, such as `/tmp` and `/var` on macOS. Do not resolve the last named segment after trailing `.` segments. `NativeOutputs` refuses a link there. |
| Publication | After `runChecked` has returned with all pending error and global checks done. `NativeOutputs.publish` stages the model and seals the manifest last. A refusal writes only the diagnostic manifest and throws the original `UnsupportedDesignException`. A diagnostic write failure is a suppressed exception. |
| Report | `toplevel` is `design.top.component` by identity. `toplevelName` is the allocated top. Pruned, unused and register counts come from `runChecked`. Both RTL source sets are empty. `runId` is a fresh UUID v4 and equals the manifest. |

## Replay

Tools: JDK 21.0.13 from `spinal-boom/env.sh`, sbt 1.10.7 (backend) and 1.10.0
(root), Mill 1.1.0 native for aarch64, Python 3.15. Scala 2.13.14 and 2.12.18
for the backend, 2.12.18 and 2.13.12 for the root. No seeds are used.

Run these from the fork root in a clean checkout of the implementation commit.
[native.sh](native.sh) runs steps 1 to 5 of the native suite in sequence and
writes `summary.txt` and one log for each step into `EVIDENCE`.

```sh
source ../spinal-boom/env.sh     # or any JDK 21 with sbt on PATH
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope N5 --base f7d3d5414c8330f3be2320737c3d2f9810335cba
git diff --check f7d3d5414c8330f3be2320737c3d2f9810335cba HEAD
scripts/with-lock.sh boom bash SpinalLean/plan/results/N5/native.sh "$PWD" HEAD "$EVIDENCE"
scripts/with-lock.sh boom python3 -B SpinalLean/plan/results/N5/faults.py HEAD
```

`native.sh` does these steps:

1. The full backend suite on 2.13.14 and the focused native suites on 2.12.18,
   on the release axis and on the source axis (`RVW_SPINAL_SOURCE` set to the checkout).
2. N5Spec on the source axis with a PATH of only `/usr/bin`, `/bin`,
   `/usr/sbin`, `/sbin` and the directories of `java` and `sbt`. The script
   writes a note if `lean`, `lake`, `verilator`, `yosys` or `iverilog` is still found.
3. In disposable exports of the base and of the revision: `core/compile`,
   `lib/compile` and `core/package` on 2.12.18 and 2.13.12, and the
   [N4 printer regression](../N4/EmitterRegression.scala) program. In the
   revision only, an N1 client in `core/src/test` (the example in Interface)
   that uses core alone. Then it compares the printer outputs of the base and the revision.
4. Mill `core[2.12.18].jar` and `core[2.13.12].jar` from the checkout.
5. `faults.py` against the revision.

## Observed results

All on 2026-12-18, at implementation commit `31f3ebaf8`.

| Check | Result |
|---|---|
| Smoke | 11 tests OK. "Repository checks passed." |
| Scope | "All detected changes fall within declared paths." |
| Whitespace | `git diff --check` from the base: no output. |
| Backend, release axis, 2.13.14, full | 207 of 207 passed. N5Spec is not compiled on this axis. |
| Backend, release axis, 2.12.18, focused | 113 of 113 passed. |
| Backend, source axis, 2.13.14, full | 219 of 219 passed, N5Spec 12 of 12 included. |
| Backend, source axis, 2.12.18, focused | 125 of 125 passed, N5Spec included. |
| N5Spec, no Lean, Lake, Verilator, Yosys or iverilog on PATH | 12 of 12 passed. The script found none of the tools. |
| Root builds, base and revision, 2.12.18 and 2.13.12 | All four exit 0. |
| Printer outputs, base against revision | 12 files, `diff -r` empty. |
| N1 client on core alone, 2.12.18 and 2.13.12 | `model/` and `demo/` each hold only `Top.lean` and `Top.spinallean.json`. The client printed `Demo.Top` and an empty generated source set. |
| Mill jars, 2.12.18 and 2.13.12 | Each has 1433 classes, 116 in `spinal/core/internals/lean/`, 8 that match `NativeStandalone`, `LeanOnlyReport` or `SpinalLeanBoot`. |

The release axis compiles the relocated Lean package from this checkout,
`NativeStandalone.scala` included, against the SpinalHDL 1.15.0 jars. The
backend build already removes `N5Spec.scala` and `N6Spec.scala` on that axis,
because the 1.15.0 `SpinalConfig` has no `generateLean` member. This commit
did not change the build.

## Faults

[faults.py](faults.py) applies each fault to a disposable export of the
revision. The unchanged export must pass N5Spec. Each fault must fail
N5Spec with exit 1 and print the expected text.

Replayed on 2026-12-18 against `31f3ebaf8` with Scala 2.13.14 on the source
axis, when N5Spec had 12 tests. For the replay with 15 tests and 12 faults, see
[Review follow-up](#review-follow-up).

| Fault | N5Spec | Failure text |
|---|---|---|
| Baseline, no fault | 12 passed | |
| Retry after a failure: a second elaboration (required fault) | 2 failed | "2 did not equal 1 the generator ran again after a failure" |
| Invalidate a prior result only at translation, not after naming | 3 failed | "was not empty a failed check left or published files" |
| Run the Verilog printer before translation | 11 failed | "did not equal Set(\"Top.lean\", \"Top.spinallean.json\") standalone output wrote other files" (the set held `Top.v`) |
| Require a Verilog file in the output set (required fault) | 11 failed | "SpinalLean: expected regular file .../Top.v" |
| Keep the replaced global data in the report | 9 failed | "was not instance of ...LocatedGlobalData report kept the compiler state replaced by provenance" |
| Share the caller's memory policy list | 1 failed | "was not empty generation changed the caller's configuration" |
| Accept any inserter edit | 1 failed | "Expected exception java.lang.IllegalArgumentException to be thrown, but java.lang.NullPointerException was thrown" |
| Follow a link at the target directory | 1 failed | "did not contain \"symbolic link\"": the call wrote into the linked directory |

Each fault exits 1. Both required faults fail for the intended reason. The
second elaboration is counted, and the standalone publisher refuses to
publish when the Verilog file it now requires is missing.

## Limits

- N5Spec runs only on the source axis. The release axis proves only that the
  Lean package compiles against 1.15.0.
- The standalone Lean bytes equal the paired v1 Lean bytes for four
  designs and option sets. This change did not compile the emitted Lean with
  Lean or compare it with Verilator. The existing v1 evidence covers those bytes.
- A failure before `PhaseNameNodesByReflection`, such as an exception in the
  generator, leaves a prior result of the same top in place. The top name is
  not known before that phase. The [N1 contract](../../../proposals/native/README.md)
  permits this: "A failure before naming can leave old files." A reader must
  match the run ID of this call.
- The "accept any inserter edit" fault fails at its first case, the added
  printer. That printer has an empty `PhaseContext` and throws a
  `NullPointerException`. This shows that the edit was not refused. The fault
  does not show separately that each other edit (remove, duplicate, reorder,
  append, after the boundary, split provenance, second elaboration) is refused.
  N5Spec checks each of those edits for its own diagnostic.
- A top renamed by `PhaseAllocateNames` can keep a prior result under the
  allocated name. The early invalidation uses the name after reflection
  naming (`Cross`). If a check between naming and allocation fails, such as
  the clock crossing check, the prior `Cross_1.lean` and
  `Cross_1.spinallean.json` stay. The review probe showed the same two files
  before and after the failed call. A reader must match the run ID of this
  call. The N1 rule for failures before naming applies here too.
- The directory rule keeps only the last named segment. When the path ends in
  `..`, there is no named last segment, so every earlier link resolves.
  `link/sub/..` and `link/missing/..` reach the link target, here
  `elsewhere`. `link`, `link/`, `link/.`, `link/./.` and `missing/../link` are
  refused. `link/..` is the parent of the link target. This is lexical
  normalization after link resolution, not a followed link at the target
  directory. N5Spec does not pin these forms.
- Mill writes `out/` in the checkout. Native.sh does not remove it.

## Combined checks still needed

These need the combined tree after merge. Run them as the integrator.

- Smoke and `scope N5` against the merge base.
- `native.sh` and `faults.py` at the merge commit. The fault edits must still
  apply once each. A conflict in Phase.scala or NativeStandalone.scala can
  move the edit text.
- If H1a, E1, X1a, K2 or F1 merged first, the full backend suite on both axes
  and the printer comparison again. These rows edit the same paths.
- [contracts/compiler.md](../../../contracts/compiler.md) still says that
  `generateLean` is "currently an imported extension that also generates
  Verilog". N5 does not own that path. The integrator updates it.
- N6 must add `generateLeanWithVerilog` as a member. Then the release axis
  filter and the facade test in N5Spec ("loses generateLean to the native
  member") need a new check.

## Review follow-up

The independent review of `c87c5c21c` found four faults that N5Spec did not
detect. Its probes became three N5Spec tests in `b6c954540`. No production
file changed.

| Test | Fixture | Detects |
|---|---|---|
| An inserter that adds a null phase is refused before elaboration | An inserter adds `null` at index 0 | Removal of the null phase refusal. Without it, `runChecked` throws `NullPointerException` |
| A failure in the last global check after translation publishes nothing, and the next call works | `Holder` with a `Leaky` child. Its `getName` sets `DslScopeStack` once, only when called from `Translator`. Only the last `pc.checkGlobalData()` of `runChecked` can then fail | Publication before `runChecked` returns. The test also checks that the hook fired, that the call threw `SpinalExit` once, and that the next call publishes |
| A user phase that edits the private configuration leaves the caller's configuration alone | A transformation phase changes `flags`, `scopeProperties`, `debugComponents`, `phasesInserters`, `memBlackBoxers` and `transformationPhases` of `pc.config`. Two rounds | A shared `flags` set or a shared `scopeProperties` map. The second round also checks that the generator sees the caller's scope property |

The fixtures use one instance flag each, no global state and no seeds.
`ScopeProperty.sandbox` in `runChecked` restores the DSL scope stack after the
failed call.

[faults.py](faults.py) has four new faults: accept a null phase, publish at
translation (in `Translate`, before the last global check), share the
caller's flags, and share the caller's scope properties.

### Replay

On 2026-12-18 at `b6c954540`, JDK 21.0.13, sbt 1.10.7, under
`scripts/with-lock.sh boom`.

| Check | Result |
|---|---|
| Smoke | Exit 0. "Repository checks passed." |
| Scope | `scope N5 --base f7d3d5414`: "All detected changes fall within declared paths." |
| Whitespace | `git diff --check f7d3d5414 HEAD`: no output. |
| N5Spec, source axis, 2.13.14 | 15 of 15 passed. |
| N5Spec, source axis, 2.12.18 | 15 of 15 passed. |
| `faults.py HEAD`, baseline | 15 passed. Exit 0 for the script, all 12 faults detected. |

| Fault | N5Spec | Failure text |
|---|---|---|
| Retry after a failure (required fault) | 3 failed | "2 did not equal 1 the generator ran again after a failure" |
| Invalidate a prior result only at translation | 3 failed | "was not empty a failed check left or published files" |
| Run the Verilog printer before translation | 13 failed | "standalone output wrote other files" (the set held `Top.v`) |
| Require a Verilog file in the output set (required fault) | 13 failed | "SpinalLean: expected regular file .../Top.v" |
| Keep the replaced global data in the report | 11 failed | "report kept the compiler state replaced by provenance" |
| Share the caller's memory policy list | 1 failed | "was not empty generation changed the caller's configuration" |
| Accept any inserter edit | 2 failed | "Expected exception java.lang.IllegalArgumentException to be thrown, but java.lang.NullPointerException was thrown" |
| Follow a link at the target directory | 1 failed | "did not contain \"symbolic link\"" |
| Accept a null phase from an inserter (new) | 1 failed, the null phase test only | "a null phase was not refused before elaboration: java.lang.NullPointerException" |
| Publish at translation, before the last global check (new) | 1 failed, the last global check test only | "was not empty published before the last global check of runChecked" |
| Share the caller's flags (new) | 1 failed, the user phase test only | "Set(\"phase flag\", \"user flag\") did not equal Set(\"user flag\") a user phase changed the caller's flags" |
| Share the caller's scope properties (new) | 1 failed, the user phase test only | "LinkedHashMap() had size 0 instead of expected size 1 a user phase changed the caller's scope properties" |

Each new fault fails only its own test, with its own text. The retry fault
now also fails the last global check test, because the second elaboration
counts the generator twice there.

Limits of this follow-up:

- Only N5Spec and faults.py ran again. The full backend suites, the root
  builds, the printer comparison and the Mill jars were not run again. Only
  test and result files changed after `c87c5c21c`.
- The last global check fixture depends on `Translator` calling `getName` on
  the child. If the translator stops doing that, the test fails at "the
  translation did not leave the DSL scope stack set", not silently.
- The new faults do not cover `debugComponents`, `phasesInserters`,
  `memBlackBoxers` or `transformationPhases` sharing separately. The test
  checks them. The existing memory policy fault covers one of them.
