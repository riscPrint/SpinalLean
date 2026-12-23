# SL-A6 compiler validation audit and fix

SL-A6 is an audit item, not a row in the task graph. It has two parts.

- Audit. Base `68520d5ba0c47ffca50bc002c6b24eb38822118d`. The audit changed no production code.
- Fix. The fix changes [`SpinalLean.scala`](../../../../core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala), [`Translator.scala`](../../../../core/src/main/scala/spinal/core/internals/lean/Translator.scala), the [backend README](../../../backend/README.md), the test [`SLA6Spec`](../../../backend/src/test/scala/spinallean/SLA6Spec.scala) and this record. It does not change the task graph, the completion registry, the v1 or v2 formats, any pin, or the upstream Verilog printer.

The five gap tests of the audit were `pendingUntilFixed`. The fix converts each of them to a plain positive or negative assertion. `SLA6Spec` has no pending test now.

## Commits

| Commit | Role | Needed for replay |
|---|---|---|
| `6f1329267827bac55478889d7b9d2bda31784fef` | Publication commit. It holds the net SL-A6 diff of the five files. | yes |
| `e7eefc2df6c0a5fe9aca5298892940365a71b0ed` | Parent of the publication commit. It gives the fault base. | yes, or `68520d5ba` |
| `68520d5ba0c47ffca50bc002c6b24eb38822118d` | Audit base. Public, on the `spinallean` branch of the fork. An ancestor of the publication commit. | only as an alternative fault base |
| `c6aa32f37`, `fd88b47c6`, `68a978bdc` | Private work commits: audit test, first record, fix. The [original runs](#original-historical-runs) used `68a978bdc`. | no |

The replay needs no private commit. These blob identities were checked with `git rev-parse <commit>:<path>` on 23 December 2026:

| File | `68520d5ba` and `e7eefc2df` | `6f1329267` |
|---|---|---|
| `core/src/main/scala/spinal/core/internals/lean/Translator.scala` | `f14bb265f1019e9a6b0b8dd3c9aac64b64c767f7` | `156a6b1ce7ca7a0b4dd78b15383b3e1b9b740411` |
| `core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala` | `c035480c3f49a212c14b70f7aa2217b6b84b0b4b` | `4688ba147f22eee2cfdbc4ee826ca4b482fb1537` |
| `SpinalLean/backend/README.md` | `ee7d271b96235dcd796412aefbebc7a114aff94d` | `231b7e3f03490e2577629ddebf151308c2022be4` |
| `SpinalLean/backend/src/test/scala/spinallean/SLA6Spec.scala` | absent | `7dc1525ccc06a6ca7ba66401ec1569e35c538c94` |

- The private fault base `fd88b47c6` has the same `Translator.scala` and `SpinalLean.scala` blobs as `68520d5ba` and `e7eefc2df`.
- The private fix commit `68a978bdc` has the same blobs as `6f1329267` for the four files of the table. At both commits, `SLA6Spec.scala` has SHA-256 `f5ba7651683685340a1b808d90921493431bce41647281589d8f1b40440121f1`.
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

`SLA6Spec` gave 12 passed, 0 failed and 0 pending in each of the four combinations. The `SL-A6 ` lines are the same for both Scala versions on one axis. Between the axes only the RTL digest in the frontend line of the plain control differs, because the RTL header names the SpinalHDL version.

The fault run gave these four failures, each for the intended reason:

- `the paired and attach entry points refuse dumpWave before elaboration` and `an attached configuration refuses a later dumpWave and leaves no GENERATED output`: no `IllegalArgumentException` was thrown.
- `inline unread local-shift is refused like the read path` and `inline unread switch-shift is refused like the read path`: the refusals were empty, not `illegal Verilog`.

The fault run used the two base files in that checkout, and a script restored them before the other runs. `git diff --stat` was empty before the other runs. The [fault replay](#fault-replay) below does not change the active checkout. The compile of the core emitter gave one deprecation warning with the base files and with the fix, so the fix does not add it.

`git diff --check` reported no whitespace error.

## Reproducible final tests

Run these steps to test the publication tree. They need only `6f1329267` and its parent `e7eefc2df`, or the public `68520d5ba` in place of the parent. Each run uses a disposable worktree. The active checkout does not change. Use Bash in any checkout of this repository, with the [backend tools](../../../backend/README.md).

### Verify the commits and files

```sh
repo="$PWD"
pub=6f1329267827bac55478889d7b9d2bda31784fef
parent=e7eefc2df6c0a5fe9aca5298892940365a71b0ed
base=68520d5ba0c47ffca50bc002c6b24eb38822118d
L=core/src/main/scala/spinal/core/internals/lean
test "$(git -C "$repo" rev-parse "$pub^")" = "$parent"
git -C "$repo" merge-base --is-ancestor "$base" "$pub"
for f in "$L/Translator.scala" "$L/SpinalLean.scala"; do
  test "$(git -C "$repo" rev-parse "$parent:$f")" = "$(git -C "$repo" rev-parse "$base:$f")"
done
git -C "$repo" rev-parse "$pub:$L/Translator.scala" "$pub:$L/SpinalLean.scala" \
  "$parent:$L/Translator.scala" "$parent:$L/SpinalLean.scala"
git -C "$repo" show "$pub:SpinalLean/backend/src/test/scala/spinallean/SLA6Spec.scala" | shasum -a 256
```

Compare the printed blob identities with the [Commits](#commits) table. The `SLA6Spec` digest must be `f5ba7651683685340a1b808d90921493431bce41647281589d8f1b40440121f1`. A clone that has `6f1329267` also has its parent. In a shallow clone without the parent, set `parent` to `$base` and skip the first test.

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

Expect 12 passed, 0 failed and 0 pending for `SLA6Spec` on each axis and Scala version. Lines that start with `SL-A6 ` give the measured values: the pin lists, the frontend JSON, each `dumpWave` diagnostic, and the plain RTL and tool logs of each unread-condition case. For the wider check, run the six focused suites and the full backend `test` of the [original runs](#original-historical-runs) in the same worktree.

### Fault replay

```sh
git -C "$repo" worktree add --detach "$work/fault" "$pub"
git -C "$work/fault" checkout "$parent" -- "$L/Translator.scala" "$L/SpinalLean.scala"
git -C "$work/fault" diff --stat "$pub"
(
  cd "$work/fault/SpinalLean/backend"
  RVW_SPINAL_SOURCE="$work/fault" "$work/fault/scripts/with-lock.sh" boom \
    sbt -batch '++2.13.14!' 'testOnly spinallean.SLA6Spec'
)
```

The `diff --stat` must name only `Translator.scala` and `SpinalLean.scala`. Expect 8 passed and exactly four failures: the two `dumpWave` refusal tests and the two inline unread shift tests, for the reasons of the original fault run.

### Clean up

```sh
git -C "$repo" worktree remove --force "$work/fault"
git -C "$repo" worktree remove --force "$work/fix"
rm -rf "$work"
```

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
