# N5 native standalone generation

Base `f7d3d5414c8330f3be2320737c3d2f9810335cba` on `t3/implement-spinallean-n5`.
Implementation commit `31f3ebaf8ef2e626fa5e87e3db7c223cd8c35a56`. The first
record is `c87c5c21c`. Review tests and faults are in `b6c954540`. See
[Review follow-up](#review-follow-up). Audit fixes A1 and A2 are in
`fd3ff9c0e`. See [Audit A1 and A2](#audit-a1-and-a2). The independent
review accepted A2 and blocked A1. The A1 revision is in `32c7c996b`. See
[Audit A1 revision](#audit-a1-revision). The independent review of
`e38ca576f` accepted A1 and A2. See
[Review of the A1 revision](#review-of-the-a1-revision). It corrects two
statements of the revision record. The merge and its replay on the real
merge commit are still to do.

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

## Audit A1 and A2

Base `75ba688a5`. Fix commit `fd3ff9c0e56a0eba46e442aa48115b291d5f292c`.
Owner: the N5 implementer, Claude Opus 5.5. An independent review and a
combined replay still follow. Keep the checkout unmerged.

### Findings at the base

A temporary probe spec ran N5 at `75ba688a5` on the source axis with Scala
2.13.14 under the build lock. It is not committed.

| ID | Probe | Result at the base |
|---|---|---|
| A1 | `Top` (`y := !x`). An inserter adds a phase before `PhaseGetInfoRTL`, after `PhaseCheckCrossClock`. The phase sets the source of `y` to `x`. Once as `PhaseNetlist`, once as `PhaseMisc`. | Both calls published `GENERATED`. The Lean model had `y := x`. No check saw the edit. `checkEdits` refused only phases after `PhaseGetInfoRTL`. |
| A1 | `t := !x; y := t`. The same late phase sets the source of `t` to `y`, a combinational loop. | The translator refused it ("combinational feedback"), because the translator also checks loops. The same edit before the checks fails in `PhaseCheckCombinationalLoops` with `SpinalExit`. Thus the translator caught this edit, but the checks did not see it. |
| A2 | A design with `assert(x, ...)`, native `generateLean`. | `noAssert = false`: `UNSUPPORTED`, construct `AssertStatement`. `noAssert = true`: `GENERATED`. `AssertStatementHelper` in `Statement.scala` does not append the statement, so the translator never sees the assertion. The manifest only records `"noAssert": true` in `config`. |
| A2 | The same design, legacy paired `SpinalLean.generate`. | `noAssert = false`: refused. `noAssert = true`: v1 `GENERATED` with `Asserting.v`. |

Both findings are confirmed. Each contradicts the
[compiler contract](../../../contracts/compiler.md). A1 translates a graph that
the checks did not see. A2 ignores an assertion and publishes a successful
manifest.

### Policy

A1, native path only:

1. Refuse an inserted phase anywhere from `PhaseCheckIoBundle` through
   `PhaseCheckCrossClock`. Diagnostic: "SpinalLean: phasesInserters added a
   phase between PhaseCheckIoBundle and the end of the checks".
2. Refuse an inserted phase with `hasNetlistImpact` anywhere after
   `PhaseCheckIoBundle`. Diagnostic: "SpinalLean: phasesInserters added a
   netlist phase after PhaseCheckIoBundle". Rules 1 and 2 apply before
   elaboration, so the generator does not run.
3. Superseded by the [A1 revision](#audit-a1-revision), which compares two
   translations instead of a graph record. Original text: record the graph in
   a native phase directly after `PhaseCheckCrossClock`.
   At translation, compare it with the graph again. If they differ, throw
   `IllegalStateException` "SpinalLean: a phase changed the graph after
   PhaseCheckCrossClock. ...". The prior result is already invalid, and the
   call publishes nothing. This catches phases that do not declare a netlist
   impact. SpinalHDL's own `PhaseInferWidth` is a `PhaseMisc` that edits the
   graph, so the flag alone is not trusted.

The record holds, in walk order: each component with its parent and children;
each statement with its parent scope; for a signal, its direction, register
and analog flags, clock domain and width; each expression with its width,
arity and, for a literal, its value and poison flag. Nodes compare by
identity. Names and tags are not recorded, because `PhasePropagateNames`,
`PhaseObfuscate`, `PhaseAllocateNames` and `PhaseDevice` change them after the
checks.

Still allowed: any phase before `PhaseCheckIoBundle`, netlist or not, and
transformation phases. Every check sees those edits. Also allowed: a
`PhaseMisc` or `PhaseCheck` after the checks that does not change the graph,
such as progress output, statistics or a user lint.

A2, both paths: refuse `noAssert = true`. The timing below is corrected in
the [A1 revision](#a2-timing-correction): a copy of an attached configuration
is refused only after the generator has run.
`NativeStandalone.apply` throws "SpinalLean: noAssert must be false for
generateLean". The legacy `SpinalLean.checkConfig`, which `attach`, `generate`
and the facade's `generateLeanWithVerilog` call, throws "SpinalLean: noAssert
must be false. It drops assertions before translation." No assertion is ever
modeled. A design with an assertion stays `UNSUPPORTED` with construct
`AssertStatement`, as before. `noAssertAtTimeZero` affects only printed
Verilog. It is unchanged.

The contract now states both rules. It also replaces the stale sentence that
called `generateLean` "an imported extension that also generates Verilog".

### Tests and faults

[N5Spec](../../../backend/src/test/scala/spinallean/N5Spec.scala) has 19
tests, 4 of them new. Two existing tests were extended.

| Test | Positive | Negative |
|---|---|---|
| Inserter edits (extended) | | A `PhaseDummy` after `PhaseInferWidth`, after `PhaseCheckIoBundle` and directly after `PhaseCheckCrossClock`. A no-op `PhaseNetlist` before `PhaseGetInfoRTL` and before `PhaseCheckCrossClock`. Each is refused before the generator runs, with its own diagnostic. |
| Phase list (extended) | The list holds the native record phase directly after `PhaseCheckCrossClock`. A `PhaseDummy` before `PhaseGetInfoRTL` still publishes. | |
| A phase after the checks that edits the graph without declaring it | | An undeclared `PhaseMisc` before `PhaseGetInfoRTL` changes a source (`Top`), makes a loop (`Ring`), removes a statement, makes a register combinational or changes a clock domain (`Acc`). Each call throws the graph diagnostic, runs the generator once and leaves the directory empty, after a prior good result. The loop edit before the checks fails with `SpinalExit`. |
| Instrumentation after the checks and edits before them | A reading `PhaseMisc`, a user `PhaseCheck` and a progress `PhaseDummy` after the checks: same Lean bytes as without them. A `PhaseNetlist` before `PhaseCheckIoBundle` that sets `y := x` in `Top`: the Lean equals that of a `Top` written as `y := x`. `obfuscateNames = true`: `GENERATED`. | |
| The graph record accepts unchanged designs | `Conditional`, `Muxes`, `Slices`, `Literals`, `Hierarchy`, `Sharing`, `AluShapes`, `Domains`, `StatefulHierarchy` and a switch fixture: `GENERATED`, Lean bytes equal the paired v1 bytes. | A memory and an enumeration are refused by the translation (`UnsupportedDesignException`), not by the record. |
| Assertions and `noAssert` | Without an assertion, `noAssert = false` publishes. | Native: an assertion is `UNSUPPORTED` with construct `AssertStatement` and a strict diagnostic manifest. `noAssert = true` is refused before the generator runs, and no directory is made. Legacy: the assertion is refused. `noAssert` is refused by `generate`, `attach` and `generateLeanWithVerilog` before elaboration. The preflight table also has `noAssert = true` and `withoutAssert`. |

[faults.py](faults.py) has 6 new faults, 18 in total. The legacy file is a new
fault target.

### Replay

On 2026-12-23 under `scripts/with-lock.sh boom`. JDK 21.0.13 from
`spinal-boom/env.sh`, sbt 1.10.7 (backend) and 1.10.0 (root). The backend
runs used the working tree that became `fd3ff9c0e`. Faults and root builds
used exports of `fd3ff9c0e`.

```sh
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope N5 --base 75ba688a5
git diff --check 75ba688a5 fd3ff9c0e
cd SpinalLean/backend
RVW_SPINAL_SOURCE="$ROOT" sbt -batch '++2.13.14!' 'testOnly spinallean.N5Spec'
RVW_SPINAL_SOURCE="$ROOT" sbt -batch '++2.13.14!' test
RVW_SPINAL_SOURCE="$ROOT" sbt -batch '++2.12.18!' "$FOCUSED"   # the focused list in native.sh
sbt -batch '++2.13.14!' test                                    # release axis
sbt -batch '++2.12.18!' "$FOCUSED"                              # release axis
cd ../..
python3 -B SpinalLean/plan/results/N5/faults.py fd3ff9c0e
# In an export of fd3ff9c0e:
sbt -batch '++2.12.18!' core/compile lib/compile
sbt -batch '++2.13.12!' core/compile lib/compile
```

N5Spec also ran with a PATH of only `/usr/bin`, `/bin`, `/usr/sbin`, `/sbin` and
the directories of `java` and `sbt`, as in step 2 of [native.sh](native.sh).

| Check | Result |
|---|---|
| Smoke | "Repository checks passed." |
| Scope | One path outside N5: `SpinalLean/contracts/compiler.md`. See [Scope and compatibility](#scope-and-compatibility). |
| Whitespace | No output. |
| N5Spec, source axis, 2.13.14 | 19 of 19 passed. |
| N5Spec, bare PATH | 19 of 19 passed. None of `lean`, `lake`, `verilator`, `yosys` or `iverilog` was found. |
| Backend, source axis, 2.13.14, full | 226 of 226 passed. |
| Backend, source axis, 2.12.18, focused | 132 of 132 passed. |
| Backend, release axis, 2.13.14, full | 207 of 207 passed. This axis compiles the legacy `checkConfig` and `NativeStandalone` against SpinalHDL 1.15.0. |
| Backend, release axis, 2.12.18, focused | 113 of 113 passed. |
| Root `core/compile lib/compile`, 2.12.18 and 2.13.12 | Both exit 0. |
| `faults.py fd3ff9c0e` | Baseline 19 passed. All 18 faults detected, exit 0. |

The first release 2.12.18 run was stopped by a job time limit during a
Verilator build in N3aSpec ("Terminated: 15"). This was not a test result.
The rerun above passed.

| New fault | N5Spec | Failure text |
|---|---|---|
| Accept an inserted phase inside the checks | 1 failed | "inside the checks: Expected exception java.lang.IllegalArgumentException to be thrown, but no exception was thrown" |
| Accept a declared netlist phase after the checks | 1 failed | "netlist phase after the checks: Expected exception java.lang.IllegalArgumentException to be thrown, but no exception was thrown" |
| Translate a graph changed after the checks (no comparison) | 1 failed | "source: Expected exception java.lang.IllegalStateException to be thrown, but no exception was thrown" |
| Record signals without kind, direction, clock domain or width | 1 failed | "register kind: Expected exception java.lang.IllegalStateException to be thrown, but spinal.core.internals.lean.UnsupportedDesignException was thrown" |
| Accept `noAssert` on the native path | 2 failed | "noAssert was accepted on the native path" |
| Accept `noAssert` on the legacy paired path | 1 failed | "noAssert was accepted on the legacy paired path by generate" |

The 12 earlier faults are still detected, each for its earlier reason. The
retry fault now also fails the late edit test, because the second elaboration
counts the generator twice there. The printer and the global data faults fail
more tests than before, because N5Spec has more tests that publish.

### Limits

- The record covers the attributes listed in [Policy](#policy). An in-place
  edit of anything else after the checks is not detected. Examples are tags,
  memory attributes such as word count or read-under-write policy, and
  black box generics. The translator refuses memories and black boxes today.
- In the fault "record signals without kind ...", the register kind edit made
  `r := r + a` combinational. The translator refused that loop, so the test
  failed with the wrong exception, not silently. The clock domain case comes
  after it in the same loop. This replay does not show separately whether the
  translator alone would refuse a falling edge.
- Rules 1 and 2 use the declared phase list. A phase that a later phase
  constructs and runs inside its own `impl` is seen only by rule 3.
- The legacy paired v1 path keeps its inserter behavior. An inserter there can
  still change the graph between the checks and `PhaseVerilog`. Lean and
  Verilog then come from that same graph, because `Translate` runs directly
  before the printer. Only `noAssert` is new there. N6 must apply A1 to the
  native paired member.
- The legacy `noAssert` refusal has a test only on the source axis. N5Spec is
  not compiled on the release axis. The release axis compiles the change.
- `NativeManifest.read` still accepts a `GENERATED` v2 manifest with
  `"noAssert": true`. N5mSpec writes one on purpose to test the layout. No
  writer path can now produce one. Changing the reader belongs to N5m.
- The N1 text "change the graph after the checked boundary" is not changed.
  This fix reads "the checks" as starting at `PhaseCheckIoBundle`. N1 is
  closed, so this reading is recorded here and in the contract.
- The printer comparison, the Mill jars and the N1 client were not run again.
  `Phase.scala` and the printers did not change.

### Scope and compatibility

Flag these for the reviewer and integrator.

- Scope extension: `SpinalLean/contracts/compiler.md` is outside the N5 write
  paths. The task asked for the relevant contract edits. The edit replaces
  the stale extension wording and adds the two rules. `scope N5` reports this
  file.
- Compatibility, legacy paired v1: `SpinalLean.generate`, `attach` and the
  facade's `generateLeanWithVerilog` now refuse a configuration with
  `noAssert = true`, including `withoutAssert`. Before this change, such a call
  published v1 `GENERATED`. The v1 bytes for accepted configurations did not
  change. The full backend suites on both axes pass.
- Compatibility, native: an inserter that adds a phase inside the checks, or
  a netlist phase after them, is now refused. A custom `devicePhaseHandler`
  that edits the graph in `PhaseDevice` now fails at translation. Neither
  case was released.

### Temporary paths

Logs and the probe spec were in this session's scratchpad, `n5audit/`. They
were removed after this record. `faults.py` and the root build removed their
exports. The checkout stays unmerged for the independent review.

## Audit A1 revision

Base `e9331f812`. Fix commit `32c7c996b`. Owner: the N5 implementer, Claude
Opus 5.5. A2 is unchanged. A fresh independent review follows. Keep the
checkout unmerged.

### Findings at the base

The independent review accepted A2 and blocked A1. Its probe ran on
`e9331f812`. Each edit runs in an undeclared `PhaseMisc` directly before
`PhaseGetInfoRTL`, after all checks.

| Edit after the checks | Result at the base |
|---|---|
| `y := x(0)` on `Bits(4)`, `bitId` 0 to 3 | `GENERATED`, Lean `getLsbD 3` |
| The same, `bitId` 0 to 9 | `GENERATED`, Lean `getLsbD 9`. The same edit before `PhaseCheckIoBundle` fails with `SpinalExit`. |
| `x(3 downto 0)` to `x(7 downto 4)` (`hi`, `lo`) | `GENERATED` |
| `BitAssignmentFixed` ids 0 and 1 swapped | `GENERATED` |
| `SwitchStatementKeyBool.key` from `M"1-"` to `M"0-"` | `GENERATED` |
| `randomBoot` tag removed from a register | `GENERATED`. Without the edit the design is refused ("power-on value"). |
| `RangedAssignmentFixed` `hi`/`lo` moved | refused by the translator as a latch, not by the record |

The record of `fd3ff9c0e` held widths, arities and literal values, but not
these fields. The review's faults on the record also showed that N5Spec did
not need four of its parts: literal values (R1), expression width and arity
(R2), component hierarchy (R3) and statement scope (R5). Only R4 (identity
only) was detected.

This revision reproduced the finding first. The new N5Spec ran against the
core of `e9331f812` (source axis, Scala 2.13.14): "an in-place edit after the
checks ..." failed at its first case, "bit index: Expected exception
java.lang.IllegalStateException to be thrown, but no exception was thrown".

### Policy

Rules 1 and 2 (inserted phases) are unchanged. Rule 3 is replaced.

3. Directly after `PhaseCheckCrossClock`, the native phase `Checked`
   translates the checked graph with an `IdentityNaming`: a fixed label for
   each object (`n<k>`, `d<k>` for a definition) in place of its name. At the
   checked boundary, `Translate` first runs the real translation, then
   translates the final graph again with the same labels. If the two results
   differ, it throws `IllegalStateException` "SpinalLean: a phase changed the
   graph after PhaseCheckCrossClock. ..." and publishes nothing, also not a
   refusal manifest. The prior result is already invalid. Correction from the
   review: if both translations refuse the design with equal problem lists,
   the results are equal. The call then writes the `UNSUPPORTED` diagnostic
   manifest and no model. See
   [Corrections](#corrections-to-the-revision-record).

The comparison holds every field of the snapshot: for each module its
namespace, Lean text, ports, registers, stateful children and clock; the
coverage counts; for each component its label, path, definition, class,
source frames, ports and clock pins with their labels, registers, stateful
children, namespace, signals and instances. A refused translation compares
by its full problem list. Another exception compares by class and message.

The translator and `Clocking` read every name through a `Naming` parameter.
`Naming.Final` (`getName()`, `definitionName`) is the default, so the
published translation and all v1 output are unchanged. Both comparison
translations use the same labels, so a name change after the checks cannot
make them differ. A changed value, a different signal or component, a moved
statement or a changed hierarchy does. Correction from the review: only
signals, ports, clock pins and components get labels. A new expression
object with equal fields, such as an equal literal, gives an equal result.

### Why the comparison is complete

The published model and manifest come only from the snapshot of the real
translation, the names and the run options. The real translation and the
comparison translations run the same code and read the same fields. Only the
`Naming` differs. Thus, if the two labelled results are equal, the checked
graph and the final graph give the same model apart from names. There is no
list of fields to keep in step with the translator.

The fields that the translation reads, from an audit of `Translator.scala`,
`Clocking.scala` and `Provenance.scala`:

- Components: `children` and their order, `parent`, the statements of
  `dslBody`, the ports in `getOrdredNodeIo`, `pulledDataCache`, the class.
- Signals: direction, `isReg`, `isAnalog`, `isInOut`, type and width,
  `hasInit`, the `randomBoot` and `SimInitTag` tags, the component, the
  statement list (`hasOnlyOneStatement`, `head`) and the root scope.
- Clock domains: `clock`, `reset`, `softReset`, `clockEnable`, and from the
  configuration `clockEdge`, `resetKind`, `resetActiveLevel` and
  `clockEnableActiveLevel`.
- Statements: `target`, `source` and `finalTarget` of assignments, the scope
  links (`parentScope`, `head`, `last`, next and previous), `when` conditions
  and branches, switch `value`, `elements`, `keys`, `defaultScope`, and
  `SwitchStatementKeyBool.key` and `cond`.
- Expressions: literal `value`, `bitCount`, poison mask and `BoolLiteral`
  value; operands; `Resize.size`; shift amounts; `Repeat.count`; multiplexer
  `select` and `inputs`; `bitId`, `hi`, `lo`, `offset`, `size` and `bitCount`
  of fixed and floating accesses and assignments; every width.
- Provenance: the instance number and the traces and origins recorded at
  elaboration.

`MemoryDescriptor` also reads memory fields. It is not on the native
translation path: the translator refuses memories.

### Tests and faults

[N5Spec](../../../backend/src/test/scala/spinallean/N5Spec.scala) has 21
tests, 2 of them new. Two existing tests were extended.

| Test | Positive | Negative |
|---|---|---|
| An in-place edit after the checks of any field that the translation reads (new) | | Each case runs after a prior result (or a prior refusal) and must throw the graph diagnostic, run the generator once and leave the directory empty. Cases: bit index 0 to 3 and 0 to 9; fixed range `hi`/`lo`; ranged assignment `hi`/`lo`; bit assignment ids swapped; masked switch key; literal value 3 to 5 and literal width 4 to 3; one multiplexer input removed (arity); an assignment moved out of its `when` (scope); a child's source, a child's bit index, the child order (hierarchy); reset level; `randomBoot` removed from a refused design; `randomBoot` removed from a design that stays refused for an assertion. The bit index 9 edit before the checks fails with `SpinalExit`. |
| Changes after the checks that the translation does not read (new) | An equal clock domain copy; an attribute, `crossClockDomain` and a user tag: Lean bytes equal a run without the edit. `overrideLocalName("renamed")` on the register: `GENERATED`, and the Lean equals the plain Lean with `renamed` for `r`. A Xilinx device handler that adds an attribute in `PhaseDevice`: called once, same Lean bytes. | |
| A phase after the checks that edits the graph (extended) | | The five earlier cases now use the shared helper. |
| Assertions and `noAssert` (extended) | | A copy of an attached configuration with `noAssert = true`: `IllegalArgumentException` "SpinalLean: noAssert must be false", after the generator ran once, with no file. |

The review's record faults R1 to R5 changed code that no longer exists. Each
category has a regression and a fault on the comparison:

| Review fault | Regressions | Fault on the comparison |
|---|---|---|
| R1 literal values | literal value | "compare the translations without their Lean text" |
| R2 width and arity | literal width, range, multiplexer arity | "compare the translations without their Lean text" |
| R3 hierarchy | child source, child bit index, child order | "compare only the top component" |
| R4 identity only | source, loop, removed statement | "label objects by their names" (the inverse: names must not decide) |
| R5 statement scope | scope | "compare the translations without their Lean text" |

[faults.py](faults.py) now has 22 faults. The two record faults are
replaced by five comparison faults, and one A2 fault is new:

| New fault | Expected failure |
|---|---|
| Translate a graph changed after the checks (no comparison) | "source: Expected exception java.lang.IllegalStateException" |
| Compare the translations without their Lean text | "bit index: Expected exception java.lang.IllegalStateException" |
| Compare only the top component | "child bit index: Expected exception java.lang.IllegalStateException" |
| Compare refusals without their problems | "refused design: Expected exception java.lang.IllegalStateException" |
| Label objects by their names | a publishing test throws "java.lang.IllegalStateException: SpinalLean: a phase changed the graph after PhaseCheckCrossClock" |
| Check `noAssert` only when attaching | "noAssert was accepted in a copy of an attached configuration" |

### A2 timing correction

A2 is unchanged. The earlier record and contract said that every Lean path
refuses `noAssert` before elaboration. That is true for the native call,
`generate`, `generateLeanWithVerilog` and `attach` itself. It is not true
for a copy of an attached configuration. The review probe called
`attach(config)`, then `attached.config.copy(noAssert = true).generateVerilog`.
`attach` accepted the configuration. The attached `Translate` phase then
refused the copy with `IllegalArgumentException`, after the generator had
run and before `PhaseVerilog`. No file was written. The contract and N5Spec
now state this timing.

### Replay

On 2026-12-23 under `scripts/with-lock.sh boom`. JDK 21.0.13 from
`spinal-boom/env.sh`. The checkout was clean at `32c7c996b`.

```sh
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope N5 --base e9331f812
git diff --check e9331f812 32c7c996b
# Red: the new N5Spec on an export of e9331f812 (source axis, 2.13.14).
bash SpinalLean/plan/results/N5/native.sh "$PWD" 32c7c996b "$EVIDENCE"
```

`native.sh` runs the backend suites on both axes, N5Spec with a bare PATH,
root `core/compile lib/compile core/package` with the printer comparison and
the N1 client in exports of `f7d3d5414` and `32c7c996b` on Scala 2.12.18 and
2.13.12, the Mill jars, and `faults.py 32c7c996b`.

| Check | Result |
|---|---|
| Smoke | "Repository checks passed." |
| Scope | One path outside N5: `SpinalLean/contracts/compiler.md`. |
| Whitespace | No output. |
| Red: new N5Spec on `e9331f812` core | 19 passed, 2 failed: the in-place edit test ("bit index: Expected exception java.lang.IllegalStateException to be thrown, but no exception was thrown") and the unread-changes test (a control fixed after the red run; see below). |
| N5Spec, source axis, 2.13.14 | 21 of 21 passed. |
| N5Spec, bare PATH | 21 of 21 passed. None of `lean`, `lake`, `verilator`, `yosys` or `iverilog` was found. |
| Backend, source axis, 2.13.14, full | 228 of 228 passed. |
| Backend, source axis, 2.12.18, focused | 134 of 134 passed. |
| Backend, release axis, 2.13.14, full | 207 of 207 passed. |
| Backend, release axis, 2.12.18, focused | 113 of 113 passed. |
| Root builds, base and revision, 2.12.18 and 2.13.12 | All four exit 0. The printer output of the base and the revision is identical (12 files, empty diff). |
| Mill `core[2.12.18].jar` and `core[2.13.12].jar` | Exit 0. 1438 classes each, 121 in `spinal.core.internals.lean`. |
| `faults.py 32c7c996b` | Baseline 21 passed. All 22 faults detected, exit 0. Each new fault failed with its expected text. |

In the red run, the unread-changes test failed at its rename control: at
the base and at the fix, `setName` after name allocation has no effect,
because the reflection name has a higher priority. The control now uses
`overrideLocalName`. A first green run also showed that a Xilinx device
renames a top named `Tagged`, a SystemVerilog keyword, so the fixture is
`Marked`. Neither was a defect of the fix.

The 16 earlier faults are still detected for their earlier reasons. The
review probe itself was not run again. Its cases are in N5Spec.

### Limits

- Cost: a native call now translates three times: once at `Checked` and
  twice at the boundary. Each translation is linear in the graph.
- Names, attributes, tags that the translation does not read, and other
  unread state may still change after the checks. They do not reach the
  standalone artifacts. N6 prints Verilog, which reads more of this state
  (attributes, names, memories). N6 must extend the comparison to what the
  printer reads, or apply the same idea to the printed RTL.
- The comparison runs after the real translation. A user `getName` override
  that edits the graph while the real translation runs and restores it
  before the comparison is not detected. That is deliberate in-process
  interference, outside the threat model of this audit.
- Corrected by the review. The original text said that a new but equal
  literal object is refused. That is false. Only signals, ports, clock pins
  and components get labels, so an equal literal replacement publishes
  `GENERATED`. A new signal or component in place of an old one is refused.
  See [Corrections](#corrections-to-the-revision-record).
- Name allocation runs after the checks, so no check sees the final names.
  This was already so before N5.
- Rules 1 and 2 are unchanged. The limits recorded for them above still
  apply.

### Scope and compatibility

- Scope: the code changes are in `core/src/main/scala/spinal/core/internals/lean/`
  (`NativeStandalone`, `Translator`, `Clocking`, `LeanPrinter`, new
  `Naming`), N5Spec and `plan/results/N5/`. `SpinalLean/contracts/compiler.md`
  is again the one path outside N5, as recorded above.
- Compatibility: `Translator`, `Clocking` and `LeanTranslation.snapshot` take
  an optional `Naming`. The default keeps every call and all bytes. A native
  inserter phase or device handler that changes what the translation reads
  after the checks is now refused, as the contract requires. Before this
  revision some such edits published.

### Temporary paths

Logs, the red export and the evidence of this revision were in this
session's scratchpad, `n5fix/`. They are removed after this record.
`faults.py` and `native.sh` removed their own exports. The Mill `out/`
directory in the checkout is ignored by Git.

## Review of the A1 revision

Reviewed revision `e38ca576f`, which holds the code of `32c7c996b`. The
independent review accepted A1 and A2. In its probes, each late edit of a
field that the translation reads was refused or gave an equal model. It
corrected two statements of the revision record and
recorded the limits below. No code changed after `32c7c996b`.

The reviewer's evidence is in its session scratchpad,
`689dcfe7-1ebc-45a8-ad02-118351a62d4c/scratchpad/n5rev/ev/`. It is not in
the repository. It stays in place.

### Evidence

All runs on 2026-12-23 under `scripts/with-lock.sh boom`, JDK 21.0.13 from
`spinal-boom/env.sh`, sbt 1.10.7.

Clean replay of `e38ca576f` with the commands in [Replay](#replay-3) and
`native.sh`:

| Check | Result |
|---|---|
| Smoke | Exit 0. "Repository checks passed." |
| `scope N5 --base f7d3d5414` | Exit 1. One path outside N5: `SpinalLean/contracts/compiler.md`. See [Scope exception](#scope-exception). |
| `git diff --check f7d3d5414 HEAD` | No output. |
| Backend, source axis, 2.13.14, full | 228 of 228 passed. |
| Backend, source axis, 2.12.18, focused | 134 of 134 passed. |
| Backend, release axis, 2.13.14, full | 207 of 207 passed. |
| Backend, release axis, 2.12.18, focused | 113 of 113 passed. |
| N5Spec, bare PATH | 21 of 21 passed. |
| Root builds, `f7d3d5414` and `e38ca576f`, 2.12.18 and 2.13.12 | All four exit 0. Printer outputs: 12 files, empty diff. |
| Mill jars, 2.12.18 and 2.13.12 | Exit 0. 1438 classes each, 121 in the Lean package. |
| `faults.py e38ca576f` | Baseline 21 passed. All 22 faults detected. |

A probe spec ran each late edit in an undeclared phase after the checks, on
the revision and on a red copy with the core before the revision:

| Probe | Revision | Red copy |
|---|---|---|
| Bit index 0 to 9 and 0 to 3, also directly after `Checked` and as a `PhaseCheck` | graph diagnostic, no files | `GENERATED` |
| `randomBoot` added to a register | graph diagnostic | `UNSUPPORTED` ("power-on value") |
| Resize width, signal width, child removed, branch scope, statement order, device handler edit | graph diagnostic | graph diagnostic |
| Floating access size, on a refused design | graph diagnostic | graph diagnostic |
| Floating access offset, on a refused design | `UNSUPPORTED`, diagnostic manifest only | graph diagnostic |
| Floating access offset, on an accepted design (second probe) | graph diagnostic | not run |
| Switch key value (second probe) | graph diagnostic | not run |
| Edit, then restore before the boundary; port rename; child definition rename | `GENERATED` | `GENERATED` |
| An equal new literal in place of the old one | `GENERATED` | graph diagnostic |
| A port renamed to the name of another port | `IllegalArgumentException` "invalid v2 manifest, components[0]: duplicate name a", no files | same |
| Byte comparisons of three fixtures (`anon`, `tree`, `acc`) | equal | equal |
| `attach`, then a copy with `noAssert = true` | `IllegalArgumentException` after one generator call, no files | same |
| Native `noAssert = true` | `IllegalArgumentException`, generator not called | same |
| Native `dumpWave` set | `GENERATED`, only `Two.lean` and `Two.spinallean.json` | same |

The first switch key probe failed with `SpinalExit` on both copies. That
was a defect of the probe edit. The second probe changed the key value and
got the graph diagnostic.

### Corrections to the revision record

1. Equal literal replacement is accepted. The record said that a new but
   equal literal object is refused, because the labels differ. That is
   false. `IdentityNaming` labels only the objects that the translation
   names: signals (ports and clock pins included), components and their
   definitions. An expression such as a literal has no label. Its fields
   appear in the result. Thus an equal new literal gives an equal result,
   and the call publishes `GENERATED`. This is correct: the model is the
   same. A new signal or component in place of an old one gets a new label
   and is refused. The text in [Policy](#policy-1),
   [Why the comparison is complete](#why-the-comparison-is-complete) and
   [Limits](#limits-2) is corrected.
2. A refused design can still write a refusal manifest after a late edit.
   A refusal compares by its problem list. A late edit to a design that
   both translations refuse with equal problem lists passes the comparison.
   The call then writes the `UNSUPPORTED` diagnostic manifest and throws
   `UnsupportedDesignException`. It writes no model. Example: a late change
   of the offset of a floating access in a design refused for
   "out-of-range index". The problem text holds the index and target
   widths, not the offset. The diagnostic manifest describes the refusal,
   so this is not a false acceptance. The sentence "publishes nothing, also
   not a refusal manifest" applies only when the results differ.

### Mutation that survives

The reviewer removed `e.signals` from the compared result of each
component. N5Spec still passed, 21 of 21. Each entry holds the signal
label, its Lean name, its type and its provenance. Most of these values
also appear in the module text, ports and registers, which are compared.
Thus the mutation can be equivalent for the current translator. No test
shows that. Two other reviewer faults were detected:

| Reviewer fault | N5Spec |
|---|---|
| Record `Checked` directly before `PhaseGetInfoRTL`, not after `PhaseCheckCrossClock` | 1 failed: the phase list test only. No edit test detects the move. |
| Skip the comparison when the real translation refuses | 2 failed: the late edit tests. |
| Remove `e.signals` from the compared result | 0 failed. 21 passed. |

### Scope of current assurance

- The argument that the comparison is complete is by construction: the real
  translation and the comparison translations run the same code, and only
  the `Naming` differs. N5Spec and the faults test the listed regressions.
  They do not test each compared field. The `e.signals` mutation shows that
  some compared fields have no test of their own.
- The assurance covers the standalone artifacts, `<top>.lean` and the v2
  manifest. It covers edits after `PhaseCheckCrossClock` of fields that the
  translation reads, in inserted phases and in `PhaseDevice`.
- Names are not compared. A late rename reaches the artifacts. The strict
  v2 writer refuses a duplicate name.
- Phases that an inserter adds before `PhaseCheckIoBundle` are allowed. The
  manifest does not record them. The call trusts them. The checks see their
  edits, but no check compares the graph with what the generator built.
  Such a phase can remove an `AssertStatement` from a body. The design then
  publishes `GENERATED`, as with `noAssert`. No test or fault covers this.
  `checkEdits` limits only the phases from `PhaseCheckIoBundle` on.
- `dumpWave` has no effect on the standalone call. It only adds a wave block
  to printed Verilog, and the standalone call prints no RTL. The native call
  does not refuse it. The probe published the two usual files and nothing
  else.

### Scope exception

`SpinalLean/contracts/compiler.md` is outside the N5 write paths. Audit A1
and A2 edited it, and `scope N5` reports it. It is the one scope exception
of N5. The integrator decides on it at merge.

- The bullet in [Combined checks still needed](#combined-checks-still-needed)
  about the stale "imported extension" sentence is superseded. Audit A1 and
  A2 replaced that sentence.
- The contract says "a fixed label for each object" and "If they differ,
  the call publishes nothing". With the corrections above, labels apply to
  signals and components, and a refusal with an equal problem list still
  writes its diagnostic manifest. This review changed only this file, not
  the contract.

### Combined trial, not a merge

The reviewer made a trial tree in a private clone. These commits are not in
this repository and are not a merge:

| Trial commit | Parents | Content |
|---|---|---|
| `9ead1da02` "trial: N5" | `19dc5c337` (`origin/spinallean`), `e38ca576f` | N5 on the integration branch |
| `cb497da25` "trial: SL-A6 (keep noAssert and dumpWave)" | `9ead1da02`, `6f1329267` (SL-A6) | `SpinalLean.checkConfig` keeps both the `noAssert` and the `dumpWave` refusals |

| Check on `cb497da25` | Result |
|---|---|
| Smoke | Exit 0. |
| `spinallean_tasks.py check` | Exit 0. 190 tasks. |
| `git diff --check 19dc5c337 HEAD` | No output. |
| Backend, source axis, 2.13.14, full | 255 of 255 passed. |
| Backend, source axis, 2.12.18, focused (SLA6Spec included) | 146 of 146 passed. |
| Backend, release axis, 2.13.14, full | 234 of 234 passed. |
| Backend, release axis, 2.12.18, focused | 125 of 125 passed. |
| Root `core/compile lib/compile`, 2.12.18 and 2.13.12 | Both exit 0. |
| `faults.py HEAD` | Baseline 21 passed. All 22 faults detected. |

The trial shows that N5 and SL-A6 can merge and pass together. It does
not replace the replay. The checks in
[Combined checks still needed](#combined-checks-still-needed) stay
required at the real merge commit: smoke, `scope N5` against the merge
base, `git diff --check`, `native.sh` and `faults.py`. The fault edits must
still apply once each.

### N6 obligations

N5 does not print RTL. Thus none of these is checked here. N6 must:

- Translate and print from the same final graph, with no phase between the
  translation and the printer. Otherwise extend the comparison to what the
  printer reads.
- Cover the state that the printer reads and the standalone comparison
  ignores: attributes, names, memories and `noAssertAtTimeZero`.
- Refuse `noAssert` and `dumpWave` on the native paired member, also in a
  copy of an attached configuration (see
  [A2 timing correction](#a2-timing-correction)).
- Bind the hashes of both artifacts, the Lean model and the RTL, in the
  manifest.
- Check that the printed RTL names equal the names in the manifest. Names
  are not compared after the checks.
- Change the release axis filter, which removes `N5Spec.scala` and
  `N6Spec.scala` on SpinalHDL 1.15.0, and the facade test "loses
  generateLean to the native member", when `generateLeanWithVerilog` becomes
  a member.

### Temporary paths

This record added no files. The reviewer's evidence stays in its scratchpad
for the integrator. It can be removed after the merge replay.

## Integration

The reviewed head `85ee4f057` (base `f7d3d5414`; A1 and A2 independently
accepted at `e38ca576f`, which holds the code of `32c7c996b`; the later
commits change only this record) was merged with `--no-ff` as
`a62ce56046143997ebe8b6e63308b37c58b48f0b` on `4f0ccd28d`. Before the merge, a
fetch showed that `origin/spinallean` was `4f0ccd28d` and contained
`8f95b549c`. Between `f7d3d5414` and `4f0ccd28d`, only SL-A6 changed a file
of N5: `SpinalLean.scala` and `Translator.scala`.

* Conflict. `SpinalLean.checkConfig` had the one expected conflict. The
  merge keeps both checks: the SL-A6 `dumpWave` check, then the N5 `noAssert`
  check. If a configuration sets both, the `dumpWave` diagnostic comes first.
* Identity. Every N5 file other than `SpinalLean.scala` and `Translator.scala`
  has the same blob as `85ee4f057`. For those two files, the added and removed
  lines from `85ee4f057` to the merge are exactly the SL-A6 lines from
  `f7d3d5414` to `4f0ccd28d`. The merge changes no other file.
* `Translator.scala` has the `naming` parameter, `Translator.illegalVerilog`
  and its two calls, in `Reader` and in `checkUnreadConditions`. The text
  `ShiftLeftByUInt if o.left.isInstanceOf[Literal]` occurs once, in
  `illegalVerilog`.
* Scope exception. `scope N5 --base f7d3d5414` on the reviewed head reports one
  path outside N5, `SpinalLean/contracts/compiler.md`. The integrator accepts
  it. The change only replaces the stale "imported extension" sentence and
  states the A1 rule (translate only the checked graph and compare) and the A2
  rule (no Lean path accepts `noAssert`, with the timing for an attached
  copy). It states nothing else. The contract keeps two imprecisions that the
  [review](#corrections-to-the-revision-record) found: labels apply only to
  signals and components, and a refusal with an equal problem list still
  writes its diagnostic manifest. The contract text is not changed here.

The integrator ran these checks in one `scripts/with-lock.sh boom` job with
`spinal-boom/env.sh`. `native.sh` ran in a clean worktree of the merge. The
other runs used `git archive` trees of the merge (tree `2b3063c06`).

| Check | Result |
|---|---|
| Backend, release axis, 2.13.14, full | 250 of 250 passed. N5Spec is not compiled on this axis |
| Backend, release axis, 2.12.18, focused | 113 of 113 passed |
| Backend, source axis, 2.13.14, full | 271 of 271 passed. N5Spec, SLA6Spec, QA1Spec and ConstructSpec are included |
| Backend, source axis, 2.12.18, focused | 134 of 134 passed. N5Spec, N5gSpec, N5mSpec, N5sSpec, OptionsSpec and N3aSpec are included |
| N5Spec with a bare PATH | 21 of 21 passed. None of `lean`, `lake`, `verilator`, `yosys` or `iverilog` was found |
| Root `core/compile lib/compile core/package`, `f7d3d5414` and the merge, 2.12.18 and 2.13.12 | All four exit 0. The printer outputs are identical (12 files, empty diff). The N1 client wrote only `Top.lean` and `Top.spinallean.json` in each directory |
| Mill `core[2.12.18].jar` and `core[2.13.12].jar` | Exit 0. 1438 classes each, 121 in `spinal.core.internals.lean` |
| `faults.py a62ce5604` | Baseline exit 0. All 22 faults detected. Each fault edit applied once |
| `SLA6Spec`, `QA1Spec` and `ConstructSpec`, 2.12.18, both axes | 52 of 52 passed on each axis |
| QA1 registry, the QA1 review command, both axes | 40 tests passed. SHA-256 `d009e289214b98053cfbf67e16de2104b9712af860ceca63130f8c3cadf5e481` on both axes |
| Native probe (not committed), source axis, 2.13.14 and 2.12.18 | 4 of 4 passed on each. See below |
| Standalone `compare.py a62ce5604` from the fork root, outside any lock | Exit 0. Scala 2.13.14 and 2.12.18 each matched all 79 manifests and checked 40 failed regenerations |

The native probe called `SpinalConfig.generateLean` on the SL-A6 fixtures:

* Empty `when` and `switch` bodies over division, signed literal shift and
  index, in both naming modes: GENERATED, only `<top>.lean` and
  `<top>.spinallean.json`. The pruned conditions stay supported.
* Inline unread `when` and `switch` conditions with a signed literal shift:
  `UnsupportedDesignException` with the one construct `illegal Verilog` and
  the read-path detail. Only the diagnostic manifest is written.
* Inline unread index in a `when` and a `switch`: GENERATED.
* `dumpWave(0, "wave.vcd")` set: GENERATED, only the two usual files. The
  standalone call prints no RTL, so `dumpWave` has no effect on its output.
  The native call does not refuse it, as the review recorded.

Smoke on Python 3.15.2 and 3.11.18, the planner check and `git diff --check`
passed on the merge. Logs are in the workspace directory
`.spinallean-paused-20261216/evidence/n5-merged/`. They are not in this
fork.

Open after this merge:

* Metadata test gap. The reviewer mutation that removes `e.signals` from the
  compared result still passes N5Spec. Some compared fields have no test of
  their own. Names are not compared after the checks.
* N6. The native paired member must enforce both the `noAssert` and the
  `dumpWave` checks, also in a copy of an attached configuration. It must
  extend the comparison to the printer state that the standalone comparison
  ignores (attributes, names, memories and `noAssertAtTimeZero`), and meet
  the other [N6 obligations](#n6-obligations).
