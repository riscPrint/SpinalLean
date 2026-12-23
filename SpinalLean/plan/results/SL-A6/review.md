# SL-A6 compiler validation audit and fix

SL-A6 is an audit item, not a row in the task graph. It has two parts.

- Audit. Base `68520d5ba0c47ffca50bc002c6b24eb38822118d`. The audit changed no production code.
- Fix. The fix changes [`SpinalLean.scala`](../../../../core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala), [`Translator.scala`](../../../../core/src/main/scala/spinal/core/internals/lean/Translator.scala), the [backend README](../../../backend/README.md), the test [`SLA6Spec`](../../../backend/src/test/scala/spinallean/SLA6Spec.scala) and this record. It does not change the task graph, the completion registry, the v1 or v2 formats, any pin, or the upstream Verilog printer.

The five gap tests of the audit were `pendingUntilFixed`. The fix converts each of them to a plain positive or negative assertion. `SLA6Spec` has no pending test now.

## Commits

| Commit | Role | Needed for replay |
|---|---|---|
| `6f1329267827bac55478889d7b9d2bda31784fef` | Publication commit. It holds the net SL-A6 diff of the five files. See the [publication state](#publication-state). | yes |
| `e7eefc2df6c0a5fe9aca5298892940365a71b0ed` | Parent of the publication commit. It gives the fault base. | yes |
| `68520d5ba0c47ffca50bc002c6b24eb38822118d` | Audit base. An ancestor of `e7eefc2df` and of `1a01ae579`, the head of the fork's `spinallean` branch on 23 December 2026. | yes, for the ancestry check |
| `c6aa32f37`, `fd88b47c6`, `68a978bdc`, `2a07a0313` | Private work commits: audit test, first record, fix, fix record. The [original runs](#original-historical-runs) used `68a978bdc`. `2a07a0313` changes only this record. | no |

The replay needs no private commit. The [history step](#get-the-history) gets the three commits that it needs. These blob identities were checked with `git rev-parse <commit>:<path>` on 23 December 2026:

| File | `68520d5ba` and `e7eefc2df` | `6f1329267` |
|---|---|---|
| `core/src/main/scala/spinal/core/internals/lean/Translator.scala` | `f14bb265f1019e9a6b0b8dd3c9aac64b64c767f7` | `156a6b1ce7ca7a0b4dd78b15383b3e1b9b740411` |
| `core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala` | `c035480c3f49a212c14b70f7aa2217b6b84b0b4b` | `4688ba147f22eee2cfdbc4ee826ca4b482fb1537` |
| `SpinalLean/backend/README.md` | `ee7d271b96235dcd796412aefbebc7a114aff94d` | `231b7e3f03490e2577629ddebf151308c2022be4` |
| `SpinalLean/backend/src/test/scala/spinallean/SLA6Spec.scala` | absent | `7dc1525ccc06a6ca7ba66401ec1569e35c538c94` |
| `SpinalLean/plan/results/SL-A6/review.md` | absent | `356cfbe82be05639d92eeb2c2e0271bfe0f8234a` |

`git diff --name-status e7eefc2df 6f1329267` names exactly these five files.

The private commits are history only. Their values come from the private checkout, and the replay does not use them:

| File | private `68a978bdc` (fix) | private `2a07a0313` (fix record) |
|---|---|---|
| The first four files of the table above | the same blobs as `6f1329267` | the same blobs as `6f1329267` |
| `SpinalLean/plan/results/SL-A6/review.md` | `ae21d43646f41b46ec96ccbbc8f288d1ee3b92ce` | `356cfbe82be05639d92eeb2c2e0271bfe0f8234a`, the same as `6f1329267` |

- Thus the four code, README and test files of `6f1329267` match the fix commit `68a978bdc`. The record `review.md` of `6f1329267` matches `2a07a0313`, not `68a978bdc`.
- At `68a978bdc`, `2a07a0313` and `6f1329267`, `SLA6Spec.scala` has SHA-256 `f5ba7651683685340a1b808d90921493431bce41647281589d8f1b40440121f1`.
- The private fault base `fd88b47c6` has the same `Translator.scala` and `SpinalLean.scala` blobs as `68520d5ba` and `e7eefc2df`.
- Later documentation commits on this branch, after `6f1329267`, change only `review.md`. Thus the `review.md` blob of the branch head is not `356cfbe8`.
- The other files of the tree are not the same. `6f1329267` also contains the SL-A3, SL-A5, P5roots and P5tDecode work and upstream merges that `68a978bdc` does not contain. For example, SL-A5 changed the backend test harness `Equivalence.scala`. Thus the original runs are not runs of the publication tree.

## Summary

| Item | Audit result | Fix |
|---|---|---|
| SL-A6-1 tied child clock pins, v1 against v2 | v2 is correct. v1 names one pin per component, chosen by the register order. No false pass is known. | No change to v1. The backend README documents the v1 field and tells consumers to use v2 `clocks`. A test asserts the order dependence and the complete v2 list. |
| SL-A6-2 `dumpWave` | The paired backend sealed the wave block as GENERATED and recorded no setting. The RTL frontend refuses the block. The printer does not escape the wave path. | Every SpinalLean paired and attach path refuses `dumpWave` with a clear diagnostic and writes no new GENERATED output. **Compatibility change.** |
| SL-A6-3 `checkUnreadConditions` | False accept: an inline unread condition with a signed literal shift gave GENERATED for RTL that Verilator and Yosys refuse. | Unread conditions get the illegal Verilog check of the read path. Pruned empty bodies and unread out-of-range indexes stay supported. **Compatibility change.** |

## SL-A6-1 tied child clock pins

### Fixture

`PinRoot` has one top clock `clk`. It ties `clk` to the two clock pins `clkA` and `clkB` of one child, and to the one pin `clkA` of a second child. `ForwardPins` declares the `clkA` register first. `SwappedPins` declares the `clkB` register first. Both children have the same ports in the same order.

### Reference

The test reads the printed Verilog independently with two regular expressions. It finds the ordered input ports of each module, and the port connections of each instance of the top. For each child instance, the reference is the list of input pins that connect to `clk`, in port order. The test first checks the reference: `PinRoot/child` gives `clkA, clkB` and `PinRoot/single` gives `clkA`.

### Result

| Path | RTL reference | v2 `clocks` | v1 `clock`, forward | v1 `clock`, swapped |
|---|---|---|---|---|
| `PinRoot` | `clk` | `clk` | `clk` | `clk` |
| `PinRoot/child` | `clkA, clkB` | `clkA, clkB` | `clkB` | `clkA` |
| `PinRoot/single` | `clkA` | `clkA` | `clkA` | `clkA` |

- v2 ([`NativeManifest`](../../../../core/src/main/scala/spinal/core/internals/lean/NativeManifest.scala)) lists every clock pin in port order. This agrees with the reference for both orders.
- v1 ([`ManifestWriter`](../../../../core/src/main/scala/spinal/core/internals/lean/ManifestWriter.scala)) names one clock pin per component. `Clocking.register` writes `pins(p.component) = p` for each register, so the last register in the walk wins.
- Both versions name the root clock `clk`.
- The public paired facade writes the same v1 `sequential` block as the direct v1 writer. Its RTL is the same apart from comment lines.
- `SequentialEquivalence.check(paired, 61)` gave 0 mismatches for both orders. The harness drives only the top clock, so the v1 pin choice does not change the result.

### Disposition

v1 is pinned, so the fix does not change it. No consumer in this tree uses the per-component v1 `clock` to drive a pin. The [backend README](../../../backend/README.md#manifest) now has a row for `sequential.components[].clock`. It states that the field names one pin, that the choice depends on the register order, and that consumers must use the v2 `clocks` list for the complete list in port order.

The test `SL-A6-1 v1 names one clock pin by register order; v2 lists every pin` replaces the gap test. It asserts that v1 gives `clkB` for the forward child and `clkA` for the swapped child, that v2 gives `clkA, clkB` for both, and that the one-pin child gives `clkA` in both formats. A change to the v1 choice makes this test fail, so it needs a v1 pin review.

## SL-A6-2 `dumpWave`

### Audit

Before the fix, `spinallean.SpinalLean.generate` with `dumpWave(0, "sla6.vcd")` gave status GENERATED. The only RTL difference was the `initial begin $dumpfile(...); $dumpvars(0, Inverter); end` block. No manifest field recorded the setting. Only the RTL digest showed a difference. The independent RTL frontend (`python3 -m spinallean_rtl lower`) refused the wave RTL with exit 2: status UNSUPPORTED, code `source.keyword`, message ``keyword `initial` ``.

The upstream printer [`PhaseVerilog`](../../../../core/src/main/scala/spinal/core/internals/PhaseVerilog.scala) copies `vcdPath` into a Verilog string literal without escaping it (line 183). Thus a path that contains a quote character can add Verilog statements to the sealed RTL. The audit confirmed that such RTL changes the simulated outputs while the Lean model does not change. The fix makes this impossible in SpinalLean output, because it refuses every `dumpWave` value. The test and this record no longer contain an example path of that kind.

### Fix

[`SpinalLean.checkConfig`](../../../../core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala) refuses a configuration with `dumpWave` set:

```text
SpinalLean: dumpWave is not supported. The paired RTL must not contain a wave block. Dump waves from the simulator instead.
```

`checkConfig` runs in two places, so the refusal covers every SpinalLean path on this branch.

| Path | Where it refuses | Output |
|---|---|---|
| `spinallean.SpinalLean.generate` | `attach`, before elaboration | none |
| `generateLeanWithVerilog` (facade extension) | `attach`, before elaboration | none |
| `spinallean.SpinalLean.attach` | `attach` | none |
| `spinal.core.internals.lean.SpinalLean.attach` | `attach` | none |
| An attached configuration, then `.dumpWave(...)` or `.copy(dumpWave = ...)`, then `generateVerilog` | the `Translate` phase, after the `InvalidatePrevious` phase and before `PhaseVerilog` | The previous GENERATED manifest and its Lean file are removed. No new manifest, Lean or wave RTL is written. `report` refuses with `no design was generated`. |

The refusal is an `IllegalArgumentException`, like the other configuration refusals. It is not an `UnsupportedDesignException`, so no UNSUPPORTED manifest is written. Plain SpinalHDL generation is unchanged: `generateVerilog` with `dumpWave` still prints the wave block.

### Tests

1. `SL-A6-2 SpinalHDL alone still prints the wave block, which the independent frontend refuses`. The control. Plain paired output is GENERATED and passes `Equivalence.check`. Plain SpinalHDL with `dumpWave(0, "wave.vcd")` prints the wave block, and it is the only code difference. The frontend lowers the plain RTL and refuses the wave RTL at the `initial begin` line.
2. `SL-A6-2 the paired and attach entry points refuse dumpWave before elaboration`. Four entry points times two ways to set the value (`dumpWave()` and `copy(dumpWave = DumpWaveConfig(1, "wave.vcd"))`). Each requires the diagnostic and an empty output directory.
3. `SL-A6-2 an attached configuration refuses a later dumpWave and leaves no GENERATED output`. For both ways to set the value: a valid prior pair, a new attachment, then a changed copy of the attached configuration. It requires the diagnostic, removal of the prior manifest and Lean file, no other new file, and the refusal of `report`. This follows the existing [N3a](../N3a/review.md) pattern.

The tests use only the ordinary file name `wave.vcd`.

### Compatibility change

A caller that set `dumpWave` on a SpinalLean configuration got GENERATED output before. That call now fails. The previous output was not sound: its RTL had behavior that the Lean model and the manifest did not describe. To get waves, dump them from the simulator, or generate a separate RTL file with plain SpinalHDL.

## SL-A6-3 `checkUnreadConditions`

### Background

[`Translator.checkUnreadConditions`](../../../../core/src/main/scala/spinal/core/internals/lean/Translator.scala) walks the expressions of every `when` and `switch` statement. Before the fix it refused only an expression class that has no Lean meaning (`Support.constructs`). The value-level checks were on the read path only, in `Reader`. A condition is on the read path when a translated signal reads it.

Each fixture keeps its statement alive with a named local `Bool` that is declared and assigned inside the body. No output reads the condition. The used fixtures are the controls: an output reads the condition. Each case runs in both naming modes. `nameWhenByFile = true` (named) makes SpinalHDL name each `when` condition `when_<file>_l<line>`. `nameWhenByFile = false` (inline) does not. For each case the test generates the paired result and, in a second elaboration with the same configuration, plain SpinalHDL Verilog. It runs `verilator --lint-only` and `yosys` (`read_verilog; hierarchy -check; proc; check -assert`) on the plain Verilog. When the paired result exists, its RTL must be the same as the plain RTL.

### Fix

The signed literal shift check moves into one shared predicate, `Translator.illegalVerilog`. `Reader` uses it for every expression it reads, as before. `checkUnreadConditions` now also uses it for every expression of a surviving `when` condition or `switch` subject or key, after the class check. The diagnostic is the same: construct `illegal Verilog`, with the same detail. If a signal also reads the condition, both checks give the same problem, and the existing `distinct` keeps one.

Other value-level checks of `Reader` do not apply to unread conditions:

- Out-of-range index. An unread index can give an unspecified value, but no output observes it. The RTL is legal. This follows the [backend contract](../../../backend/README.md), which refuses unspecified values that can reach an output.
- Width, zero-width and poison checks. These concern the value of the model. An unread condition has no value in the model.

### Result

| Case | Named | Inline | Plain RTL, Verilator and Yosys |
|---|---|---|---|
| empty `when(a / b === 0) {}` | GENERATED | GENERATED | pass, statement removed |
| empty `when((S(-3) << u) === 0) {}` | GENERATED | GENERATED | pass, statement removed |
| empty `switch(S(-3) << u)` | GENERATED | GENERATED | pass, statement removed |
| empty `switch(a(i))` | GENERATED | GENERATED | pass, statement removed |
| local `when(a / b === 0)` | refused, `Operator.UInt.Div` | refused, `Operator.UInt.Div` | pass |
| local `when(a(i))` | refused, out-of-range index | GENERATED | pass |
| local `when((S(-3) << u) === 0)` | refused, illegal Verilog | **refused, illegal Verilog** (was GENERATED) | both fail |
| local `switch(a(i))` | refused, out-of-range index | GENERATED | pass |
| local `switch(S(-3) << u)` | refused, illegal Verilog | **refused, illegal Verilog** (was GENERATED) | both fail |
| used `when(a(i))` | refused, out-of-range index | refused, out-of-range index | pass |
| used `when((S(-3) << u) === 0)` | refused, illegal Verilog | refused, illegal Verilog | both fail |

Notes:

- Empty bodies. SpinalHDL removes the statement before translation in both modes. The RTL has no condition and no `when_` wire. GENERATED is correct.
- Named mode. The condition is a printed wire, and the translator reads it like any other signal. Local and used conditions refuse alike.
- Inline unread index. The condition reaches no output. The `when` is not printed. The `switch` subject is the unread temporary `assign _zz_1 = a[i];`. Verilator and Yosys pass, and `Equivalence.check` passes for both. GENERATED is correct. The named result differs because there the condition is a signal of the model.
- Inline unread shift. SpinalHDL prints the unread condition as a temporary with a bit select of a literal. Verilator and Yosys both give `syntax error, unexpected '['`. The paired backend now refuses it. It writes the UNSUPPORTED manifest with the one construct `illegal Verilog`, and no Lean or RTL file.

### Tests

- `SL-A6-3 inline unread local-shift is refused like the read path` and `SL-A6-3 inline unread switch-shift is refused like the read path` replace the two gap tests. Each first asserts that the printed temporary is present and that Verilator and Yosys refuse it. Then it requires exactly the refusal `illegal Verilog`, the same construct and detail as in named mode, an UNSUPPORTED manifest with that one construct, and no other file in the output directory.
- `SL-A6-3 inline unread conditions: class refusals hold and unread indexes do not reach outputs` now also requires that Verilator and Yosys accept the RTL of the two unread index cases.
- The tests for empty bodies, named conditions and used conditions are unchanged. They show that pruned conditions stay supported and that a read condition gives one refusal, not two.

### Compatibility change

A design with a surviving, unread `when` condition or `switch` subject that shifts a signed literal left by a `UInt` got GENERATED before. It is now refused. The previous RTL did not parse in Verilator or Yosys. Assign the literal to a signal first, as the diagnostic says.

## Interaction with N5

The native entry point N5 is not on this branch. The merge base of N5 and this branch is `f7d3d5414`, an ancestor of `68520d5ba`.

### Original observations at `e9331f812`

These points are from read-only inspection of the N5 branch head `e9331f812` (`t3/implement-spinallean-n5`) against the fix. They are true for `e9331f812` only. The [follow-up](#follow-up-on-23-december-2026-n5-at-32c7c996b) changes point 4.

1. Text conflict. N5 adds `require(!config.noAssert, ...)` to `SpinalLean.checkConfig` on the line after the `oneFilePerComponent` check. This fix adds the `dumpWave` check at the same place. Keep both checks.
2. Native Lean-only output (`SpinalConfig.generateLean`, `NativeStandalone`) has its own option checks. It does not call `checkConfig`, and it does not check `dumpWave`. It refuses any RTL printer in the phase list, so `dumpWave` cannot add a wave block to its output, and its v2 manifest does not record it. The combined review must decide whether to refuse `dumpWave` there too for consistency. No unsound output is known.
3. Native paired output (N6) does not exist yet. It prints RTL, so it must refuse `dumpWave`, for example by calling `checkConfig`, or record and escape the setting.
4. At `e9331f812`, N5 does not change `Translator.scala`, so the unread condition check applies to native output as well. A search of the Scala files that N5 changes at `e9331f812` found no shift of a signed literal and no use of `dumpWave`.

### Follow-up on 23 December 2026: N5 at `32c7c996b`

The N5 branch head moved to `32c7c996b06873a1335d8c093664895347b55c75` ("fix(N5): compare the full translation before and after late phases (audit A1)"). It is one commit after `e9331f812`. This follow-up used read-only inspection and a trial merge with `git merge-tree --write-tree 6f1329267 32c7c996b` in a scratch clone. The trial merge changed no branch and no checkout.

1. Naming change in `Translator.scala`. N5 now changes this file, so point 4 above no longer holds. The constructor gets a parameter `naming: Naming = Naming.Final`. Reads of `getName()` and `definitionName` become `naming(...)` and `naming.definition(...)`. The new file `Naming.scala` has `Naming.Final` (the SpinalHDL names) and `IdentityNaming` (a fixed label for each object). `Clocking.scala` and `LeanPrinter.scala` change for the same reason.
2. Translator merge. The trial merge merges `Translator.scala` with no conflict. The merged file has the shared predicate `Translator.illegalVerilog`, its call in `Reader`, its call in `checkUnreadConditions`, and no old inline shift refusal. The two detail texts of `checkUnreadConditions` contain no signal name, so the naming change does not change them. The path of each problem comes from the component path, which follows N5 naming like every other problem.
3. Config overlap. `SpinalLean.checkConfig` still has the one text conflict of point 1: N5 adds the `noAssert` check and SL-A6 adds the `dumpWave` check at the same line. A combined tree must keep both checks. If a configuration sets both options, the first check gives the diagnostic. No test of either branch sets both: `SLA6Spec` does not set `noAssert`, and `N5Spec` does not set `dumpWave`.
4. Native Lean-only output. At `32c7c996b`, `NativeStandalone` checks `noAssert` itself and still refuses an added RTL printer. It still does not check `dumpWave`. Points 2 and 3 above are unchanged.
5. Search. In the Scala files that N5 changes at `32c7c996b`, the only `dumpWave` lines are the upstream `SpinalConfig` definitions in `Spinal.scala`, which the N5 diff does not touch. The only signed literal shift refusal is the old inline case in `Translator.scala`, which the trial merge replaces with the shared predicate.

No combined tree was built or tested. This record makes no claim that the combined tree is accepted. The [combined replay](#combined-replay-with-n5) gives the steps for the combined review.

## Original historical runs

These runs are history. They were made on the private fix commit `68a978bdc` before publication. The [Commits](#commits) section shows which files of that tree are the same as in `6f1329267`. This record has no measured result on the publication tree.

The host was macOS on arm64. The runs used OpenJDK 21.0.13, sbt from the backend build, Verilator 5.049 devel (v5.048-26-g25d4827bd, modified), Yosys 0.64+174 (git sha1 18b832247-dirty) and Python 3.15.2. The release axis was SpinalHDL 1.15.0 with the emitter of that checkout. The source axis was that checkout. All runs were in one slot of the workspace `boom` lock (`risc-v-workstation/scripts/with-lock.sh`), from 17:58 to 18:12 London time on 23 December 2026. `SLA6Spec` had SHA-256 `f5ba7651683685340a1b808d90921493431bce41647281589d8f1b40440121f1`.

| Run | Axis | Scala | Suites | Result |
|---|---|---|---|---|
| fault: base `Translator.scala` and `SpinalLean.scala` | source | 2.13.14 | `SLA6Spec` | 8 passed, 4 failed (expected) |
| focused | release | 2.12.18 | `SLA6Spec`, `OptionsSpec`, `N3aSpec`, `StrictnessSpec`, `ShiftSpec`, `SwitchSpec` | 70 passed, 0 failed |
| full backend `test` | release | 2.13.14 | all 31 suites | 229 passed, 0 failed |
| focused | source | 2.12.18 | the same six suites | 70 passed, 0 failed |
| full backend `test` | source | 2.13.14 | all 31 suites | 229 passed, 0 failed |
| `python3 -B scripts/spinallean-smoke.py` | | | | passed |

The totals 70 and 229, and the 31 suites, are history only. They count the tests of the `68a978bdc` tree. They are not expected values for the publication tree. The backend test sources of the two trees are different:

- `6f1329267` has the new suite `ProcessLogSpec` (`SpinalLean/backend/src/test/scala/spinallean/ProcessLogSpec.scala`, from SL-A5). `68a978bdc` does not have it.
- SL-A5 also changed the test harness `Equivalence.scala`. All the other backend test sources are the same.
- `git grep -lE 'extends +AnyFunSuite' <commit> -- SpinalLean/backend/src/test/scala` finds 31 files at `68a978bdc` and 32 files at `6f1329267`. The added file is `ProcessLogSpec.scala`.
- The publication tree also changes `SpinalLean/automation/goals/HardwareEq.lean` and `Tests.lean`, in SL-A3 and two later commits.

This record has no measured suite count or test count for the publication tree.

`SLA6Spec` gave 12 passed, 0 failed and 0 pending in each of the four combinations. The `SL-A6 ` lines are the same for both Scala versions on one axis. Between the axes only the RTL digest in the frontend line of the plain control differs, because the RTL header names the SpinalHDL version.

The fault run gave these four failures, each for the intended reason:

- `the paired and attach entry points refuse dumpWave before elaboration` and `an attached configuration refuses a later dumpWave and leaves no GENERATED output`: no `IllegalArgumentException` was thrown.
- `inline unread local-shift is refused like the read path` and `inline unread switch-shift is refused like the read path`: the refusals were empty, not `illegal Verilog`.

The fault run used the two base files in that checkout, and a script restored them before the other runs. `git diff --stat` was empty before the other runs. The [fault replay](#fault-replay) below does not change the active checkout. The compile of the core emitter gave one deprecation warning with the base files and with the fix, so the fix does not add it.

`git diff --check` reported no whitespace error.

## Reproducible final tests

These steps test the publication tree. They need the history of the fork's `spinallean` branch that contains `6f1329267`, `e7eefc2df` and `68520d5ba`. They need no private commit. Each run uses a disposable worktree. The active checkout does not change.

All blocks of this section share one Bash session. Run them in order, from the top directory of a clone of the fork, with the remote `origin` set to the fork. Later blocks use the variables of earlier blocks. First start a new shell with `bash`, then run `set -e`. Then a failed check ends that shell and stops the steps. The replays also need the [backend tools](../../../backend/README.md).

### Publication state

On 23 December 2026, `git ls-remote origin spinallean` gave `1a01ae5792e704ce97247d8c4f33ef26021fa928`. That commit contains `68520d5ba`. It does not contain `e7eefc2df` or `6f1329267`. This record does not state that the publication commit is published. Until the `spinallean` branch of the fork contains `6f1329267`, the [history step](#get-the-history) fails: the fetched history does not contain `6f1329267`, and the first `cat-file` check stops the steps. Before that, only a checkout that already has the three commits can run the steps after it.

### Get the history

A shallow clone can lack any of the three commits. For example, `git clone --depth 1 --branch spinallean` has only the branch head. A deeper shallow clone can have `6f1329267` but not `e7eefc2df` or `68520d5ba`. A full clone that was made before publication lacks `6f1329267` and `e7eefc2df`. This block gets the complete history of the `spinallean` branch, then checks the commits and their ancestry.

```sh
repo="$PWD"
pub=6f1329267827bac55478889d7b9d2bda31784fef
parent=e7eefc2df6c0a5fe9aca5298892940365a71b0ed
base=68520d5ba0c47ffca50bc002c6b24eb38822118d
L=core/src/main/scala/spinal/core/internals/lean
ref=refs/remotes/origin/spinallean
if [ "$(git -C "$repo" rev-parse --is-shallow-repository)" = true ]; then
  git -C "$repo" fetch --unshallow origin "+refs/heads/spinallean:$ref"
else
  git -C "$repo" fetch origin "+refs/heads/spinallean:$ref"
fi
git -C "$repo" rev-parse --verify "$ref^{commit}"
for c in "$pub" "$parent" "$base"; do
  git -C "$repo" cat-file -e "$c^{commit}"
done
test "$(git -C "$repo" rev-parse "$pub^")" = "$parent"
git -C "$repo" merge-base --is-ancestor "$base" "$parent"
git -C "$repo" merge-base --is-ancestor "$pub" "$ref"
test "$(git -C "$repo" rev-parse --is-shallow-repository)" = false
```

- `--unshallow` is necessary in a shallow clone. In a full clone it is an error, so the block uses a plain fetch there.
- The full refspec updates `origin/spinallean` in every clone. A clone made with `--single-branch` or `--depth` for a different branch fetches only that branch by default. In such a clone, `git fetch origin spinallean` updates only `FETCH_HEAD`, not `origin/spinallean`.
- The block fetches the branch by name and checks the full commit identities. Do not fetch a commit by an abbreviated identity: Git reads it as a ref name, and the fetch fails.
- `rev-parse --verify` prints the head of the branch. All other commands print nothing when they pass.
- `--unshallow` makes the clone complete, also for the other branches of a shallow clone. The last check makes sure of this, so that the ancestry checks see the full history.

### Verify the commits and files

```sh
while read -r blob f; do
  test "$(git -C "$repo" rev-parse "$pub:$f")" = "$blob"
done <<'EOF'
156a6b1ce7ca7a0b4dd78b15383b3e1b9b740411 core/src/main/scala/spinal/core/internals/lean/Translator.scala
4688ba147f22eee2cfdbc4ee826ca4b482fb1537 core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala
231b7e3f03490e2577629ddebf151308c2022be4 SpinalLean/backend/README.md
7dc1525ccc06a6ca7ba66401ec1569e35c538c94 SpinalLean/backend/src/test/scala/spinallean/SLA6Spec.scala
356cfbe82be05639d92eeb2c2e0271bfe0f8234a SpinalLean/plan/results/SL-A6/review.md
EOF
for f in "$L/Translator.scala" "$L/SpinalLean.scala"; do
  test "$(git -C "$repo" rev-parse "$parent:$f")" = "$(git -C "$repo" rev-parse "$base:$f")"
done
test "$(git -C "$repo" rev-parse "$parent:$L/Translator.scala")" = f14bb265f1019e9a6b0b8dd3c9aac64b64c767f7
test "$(git -C "$repo" rev-parse "$parent:$L/SpinalLean.scala")" = c035480c3f49a212c14b70f7aa2217b6b84b0b4b
test "$(git -C "$repo" diff --name-only "$parent" "$pub" | wc -l | tr -d ' ')" = 5
test "$(git -C "$repo" show "$pub:SpinalLean/backend/src/test/scala/spinallean/SLA6Spec.scala" |
  shasum -a 256 | cut -d ' ' -f 1)" = f5ba7651683685340a1b808d90921493431bce41647281589d8f1b40440121f1
```

The block checks the five blobs of the [Commits](#commits) table at `6f1329267`, the two fault base files, the five changed files and the `SLA6Spec` digest. It prints nothing when it passes.

### Fix replay

```sh
work="$(mktemp -d)"
git -C "$repo" worktree add --detach "$work/fix" "$pub"
(
  cd "$work/fix/SpinalLean/backend"
  for axis in release source; do
    unset RVW_SPINAL_SOURCE
    if [ "$axis" = source ]; then export RVW_SPINAL_SOURCE="$work/fix"; fi
    "$work/fix/scripts/with-lock.sh" boom \
      sbt -batch '++2.13.14!' 'testOnly spinallean.SLA6Spec' '++2.12.18!' 'testOnly spinallean.SLA6Spec'
  done
)
```

Expect 12 passed, 0 failed and 0 pending for `SLA6Spec` on each axis and Scala version. Lines that start with `SL-A6 ` give the measured values: the pin lists, the frontend JSON, each `dumpWave` diagnostic, and the plain RTL and tool logs of each unread-condition case. For the wider check, run the six focused suites and the full backend `test` of the [original runs](#original-historical-runs) in the same worktree. Their totals of 70 and 229 are history of `68a978bdc`. They are not expected values here, because the publication tree also has `ProcessLogSpec`.

### Fault replay

A nonzero sbt exit is not evidence of detection. A compilation error, a build error or a tool error also gives a nonzero exit. Thus this block runs the same command on the fix tree as the positive control, then reads the test results in the sbt log of each run.

```sh
git -C "$repo" worktree add --detach "$work/fault" "$pub"
git -C "$work/fault" checkout "$parent" -- "$L/Translator.scala" "$L/SpinalLean.scala"
test "$(git -C "$work/fault" diff --name-only "$pub" | sort)" = \
  "$(printf '%s\n' "$L/SpinalLean.scala" "$L/Translator.scala")"
sla6() {
  ( cd "$1/SpinalLean/backend" &&
    RVW_SPINAL_SOURCE="$1" "$1/scripts/with-lock.sh" boom \
      sbt -batch '++2.13.14!' 'testOnly spinallean.SLA6Spec' ) > "$2" 2>&1
}
sla6 "$work/fix" "$work/fix.log"
grep -qxF '[info] Total number of tests run: 12' "$work/fix.log"
grep -qxF '[info] Tests: succeeded 12, failed 0, canceled 0, ignored 0, pending 0' "$work/fix.log"
grep -qxF '[info] All tests passed.' "$work/fix.log"
rc=0
sla6 "$work/fault" "$work/fault.log" || rc=$?
test "$rc" -ne 0
grep -qxF '[info] Total number of tests run: 12' "$work/fault.log"
grep -qxF '[info] Suites: completed 1, aborted 0' "$work/fault.log"
grep -qxF '[info] Tests: succeeded 8, failed 4, canceled 0, ignored 0, pending 0' "$work/fault.log"
awk '/ \*\*\* FAILED \*\*\*$/ { print; getline; print }' "$work/fault.log" > "$work/fault.failed"
diff "$work/fault.failed" - <<'EOF'
[info] - SL-A6-2 the paired and attach entry points refuse dumpWave before elaboration *** FAILED ***
[info]   Expected exception java.lang.IllegalArgumentException to be thrown, but no exception was thrown (SLA6Spec.scala:336)
[info] - SL-A6-2 an attached configuration refuses a later dumpWave and leaves no GENERATED output *** FAILED ***
[info]   Expected exception java.lang.IllegalArgumentException to be thrown, but no exception was thrown (SLA6Spec.scala:352)
[info] - SL-A6-3 inline unread local-shift is refused like the read path *** FAILED ***
[info]   List() did not equal List("illegal Verilog") local-shift-inline: List() (SLA6Spec.scala:476)
[info] - SL-A6-3 inline unread switch-shift is refused like the read path *** FAILED ***
[info]   List() did not equal List("illegal Verilog") switch-shift-inline: List() (SLA6Spec.scala:476)
EOF
```

- The first `test` makes sure that only `Translator.scala` and `SpinalLean.scala` differ from the publication tree.
- The fix run must exit 0 and pass all 12 tests.
- The fault run must exit nonzero. It must run 12 tests in one completed suite, with 8 passed and 4 failed. The `diff` requires exactly the four intended failed tests, each with its expected first failure line: no `IllegalArgumentException` for the two `dumpWave` refusal tests, and no `illegal Verilog` refusal for the two inline unread shift tests. The line numbers are of the `SLA6Spec` that the [file check](#verify-the-commits-and-files) verifies.
- Thus these results stop the steps: a pass of the fault run, a compilation or build error, a tool error in a test, an aborted suite, a missing test summary, a fifth failure, or a different failure reason.
- The checks read the plain sbt log. sbt writes no colour codes to a file. Do not force colour output, for example with `-Dsbt.color=always`.

### Clean up

```sh
git -C "$repo" worktree remove --force "$work/fault"
git -C "$repo" worktree remove --force "$work/fix"
rm -rf "$work"
```

If a check fails after the fix replay starts, the shell ends before this block. Then `git worktree list` shows the disposable worktrees. Remove them with `git worktree remove --force <path>`, then remove their temporary directory.

### Combined replay with N5

Use this for the combined review of SL-A6 and N5. It is not done here.

1. Create a disposable worktree at `6f1329267`. Merge the N5 head that is under review, for example `32c7c996b`.
2. In `SpinalLean.checkConfig`, keep both the `noAssert` check of N5 and the `dumpWave` check of SL-A6. Then `grep -c 'config.noAssert\|config.dumpWave' core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala` must give 2. The trial merge left a conflict here.
3. Check that `Translator.scala` has the `naming` parameter, `Translator.illegalVerilog` and its two calls. The text `ShiftLeftByUInt if o.left.isInstanceOf[Literal]` must occur once, in `illegalVerilog`. The trial merge gave this result.
4. On the source axis, run `SLA6Spec` and `N5Spec` for both Scala versions, then the full backend `test`. `N5Spec` runs on the source axis only.
5. Remove the worktree.

## Limits

- The clock pin check covers one child with two pins tied to one parent clock. Pins tied through more than one level of hierarchy are not tested.
- The RTL reference for clock pins uses regular expressions over the SpinalHDL Verilog layout. It is not a Verilog parser.
- The `dumpWave` checks use one design. The refusal does not depend on the design.
- The unread-condition fix covers the one illegal Verilog shape that the read path knows. Other printer shapes that tools refuse are not audited here.
- The unread-condition checks cover division, dynamic index and signed literal shift. Other value-level checks of the read path are not audited here.
- Verilator and Yosys are the oss-cad-suite builds named in the evidence. Other versions may parse differently.

## Integration

The clean publication branch `t3/publish-spinallean-final-delta` at
`6eb7da3d8` (publication commit `6f1329267`, base `e7eefc2df`) was merged with
`--no-ff` as `201faad16a53dfc4ef6e48f193902b7b8c19d9ca` on `7dbe593e7`. The
diff from `7dbe593e7` to the merge is byte-identical to the reviewed diff from
`e7eefc2df` to `6eb7da3d8`. The code, README and test diffs of that branch are
byte-identical to the independently accepted net diff of the private branch
at `2a07a0313`. The private commits `c6aa32f37`, `fd88b47c6`, `68a978bdc` and
`2a07a0313` are not ancestors of the merge, and no remote branch contains
them. Before the merge, a fetch showed that `origin/spinallean` was
`7dbe593e7` and contained `8f95b549c`. SL-A6 is an audit ID: no planner task
closes, and `completed.json` does not change. The outcome is accepted, per
the independent reviews and the merged replay below.

The integrator ran these checks on `git archive` trees of the merge (tree
`ef126698d`), each with `SpinalLean/rtl`, in one `scripts/with-lock.sh boom`
job with `spinal-boom/env.sh`:

| Check | Result |
|---|---|
| Full backend `test`, release and source axes, Scala 2.13.14 and 2.12.18 | 250 of 250 passed on each of the four builds. `SLA6Spec` is included |
| QA1 registry, the QA1 review command, both axes | 40 tests passed. SHA-256 `d009e289214b98053cfbf67e16de2104b9712af860ceca63130f8c3cadf5e481` on both axes, as in QA1 |
| [Fault replay](#fault-replay), source axis, 2.13.14 | Fix control 12 of 12. With the two compiler files of `e7eefc2df`: 12 tests in one completed suite, 8 passed, 4 failed. The four failures and their first lines are exactly the expected block |
| Mutation: remove the `illegalVerilog` check in `Reader` | 4 failed: `SL-A6-3 named conditions are signals and keep the read-path refusals` (no refusal for `local-shift-named`), the two inline shift tests (the inline refusal is no longer equal to the named result), and `ShiftSpec` `the backend refuses the literal shift and writes only the diagnostic manifest` |
| Mutation: remove the `illegalVerilog` check in `checkUnreadConditions` | 2 failed: the two inline unread shift tests, with `List()` in place of `illegal Verilog` |
| Mutation: remove `checkConfig` from the `Translate` phase | 7 failed: `SL-A6-2 an attached configuration refuses a later dumpWave and leaves no GENERATED output`, and the six N3a tests that refuse a changed copy of an attached configuration |
| Standalone `compare.py 201faad16` from the fork root, outside any lock | Exit 0. Scala 2.13.14 and 2.12.18 each matched all 79 manifests (23 combinational, 25 sequential, 31 refusals) and checked 40 failed regenerations |

The mutations ran `SLA6Spec`, `ShiftSpec`, `N3aSpec` and `OptionsSpec` on the
source axis with Scala 2.13.14, one mutation per archive. Each fails only for
its own reason. Smoke on Python 3.15.2 and 3.11.18, the planner check and
`git diff --check` passed. The v1 evidence and pins do not change. Logs are
in the workspace directory `.spinallean-paused-20261216/evidence/sla6-merged/`.
They are not in this fork.

### Correction of the index rule

The independent review corrected one statement. The fix, the
[Other value-level checks](#fix-1) list and the backend README said that an
index that can exceed the vector is refused only where an output can
observe it. That is not exact. The `Reader` check refuses the index where a
translated signal reads it, also when no output reads that signal. In named
mode (`nameWhenByFile = true`) a `when` condition is a printed signal, so the
local `when(a(i))` and `switch(a(i))` cases are refused, as the
[Result](#result-1) table shows. The index of an inline unread condition is
not checked. The record commit corrects the backend README sentence. It
changes no code and no test.
