# SL-A6 compiler validation audit and fix

SL-A6 is an audit item, not a row in the task graph. It has two parts.

- Audit. Base `68520d5ba0c47ffca50bc002c6b24eb38822118d`. Commit `c6aa32f37` added the test and `fd88b47c6` the first record. The audit changed no production code.
- Fix. Base `fd88b47c61767440efe80b672060215618f37395`. The fix changes [`SpinalLean.scala`](../../../../core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala), [`Translator.scala`](../../../../core/src/main/scala/spinal/core/internals/lean/Translator.scala), the [backend README](../../../backend/README.md), the test [`SLA6Spec`](../../../backend/src/test/scala/spinallean/SLA6Spec.scala) and this record. It does not change the task graph, the completion registry, the v1 or v2 formats, any pin, or the upstream Verilog printer.

The five gap tests of the audit were `pendingUntilFixed`. The fix converts each of them to a plain positive or negative assertion. `SLA6Spec` has no pending test now.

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

The native entry point N5 is not on this branch. Read-only inspection of the N5 branch head `e9331f812` (`t3/implement-spinallean-n5`) against this fix found these points for the combined review.

1. Text conflict. N5 adds `require(!config.noAssert, ...)` to `SpinalLean.checkConfig` on the line after the `oneFilePerComponent` check. This fix adds the `dumpWave` check at the same place. Keep both checks.
2. Native Lean-only output (`SpinalConfig.generateLean`, `NativeStandalone`) has its own option checks. It does not call `checkConfig`, and it does not check `dumpWave`. It refuses any RTL printer in the phase list, so `dumpWave` cannot add a wave block to its output, and its v2 manifest does not record it. The combined review must decide whether to refuse `dumpWave` there too for consistency. No unsound output is known.
3. Native paired output (N6) does not exist yet. It prints RTL, so it must refuse `dumpWave`, for example by calling `checkConfig`, or record and escape the setting.
4. N5 does not change `Translator.scala`, so the unread condition check applies to native output as well. A search of the Scala files that N5 changes found no shift of a signed literal and no use of `dumpWave`.

## Evidence

The host was macOS on arm64. The runs used OpenJDK 21.0.13, sbt from the backend build, Verilator 5.049 devel (v5.048-26-g25d4827bd, modified), Yosys 0.64+174 (git sha1 18b832247-dirty) and Python 3.15.2. The release axis was SpinalHDL 1.15.0 with the emitter of this checkout. The source axis was this checkout. All runs were on commit `68a978bdc` (the fix commit), in one slot of the workspace `boom` lock (`risc-v-workstation/scripts/with-lock.sh`), from 17:58 to 18:12 London time on 23 December 2026. `SLA6Spec` had SHA-256 `f5ba7651683685340a1b808d90921493431bce41647281589d8f1b40440121f1`.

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

The script restored the two files after the fault run, and `git diff --stat` was empty before the other runs. The compile of the core emitter gives one deprecation warning with the base files and with the fix, so the fix does not add it.

`git diff --check` reports no whitespace error.

## Replay

Use Bash at the fork root with the [backend tools](../../../backend/README.md). Expect 12 passed and 0 pending for `SLA6Spec` on each combination.

```sh
root="$PWD"
(
  cd SpinalLean/backend
  for axis in release source; do
    unset RVW_SPINAL_SOURCE
    if [ "$axis" = source ]; then export RVW_SPINAL_SOURCE="$root"; fi
    "$root/scripts/with-lock.sh" boom \
      sbt -batch '++2.13.14!' 'testOnly spinallean.SLA6Spec' '++2.12.18!' 'testOnly spinallean.SLA6Spec'
  done
)
```

Lines that start with `SL-A6 ` give the measured values: the pin lists, the frontend JSON, each `dumpWave` diagnostic, and the plain RTL and tool logs of each unread-condition case.

To reproduce the fault, check out the two production files of the base and run the source axis:

```sh
git checkout fd88b47c6 -- core/src/main/scala/spinal/core/internals/lean/Translator.scala \
  core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala
(cd SpinalLean/backend && RVW_SPINAL_SOURCE="$PWD/../.." ../../scripts/with-lock.sh boom \
  sbt -batch '++2.13.14!' 'testOnly spinallean.SLA6Spec')
git checkout HEAD -- core/src/main/scala/spinal/core/internals/lean/Translator.scala \
  core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala
```

Expect exactly four failures: the two `dumpWave` refusal tests and the two inline unread shift tests.

## Limits

- The clock pin check covers one child with two pins tied to one parent clock. Pins tied through more than one level of hierarchy are not tested.
- The RTL reference for clock pins uses regular expressions over the SpinalHDL Verilog layout. It is not a Verilog parser.
- The `dumpWave` checks use one design. The refusal does not depend on the design.
- The unread-condition fix covers the one illegal Verilog shape that the read path knows. Other printer shapes that tools refuse are not audited here.
- The unread-condition checks cover division, dynamic index and signed literal shift. Other value-level checks of the read path are not audited here.
- Verilator and Yosys are the oss-cad-suite builds named in the evidence. Other versions may parse differently.
