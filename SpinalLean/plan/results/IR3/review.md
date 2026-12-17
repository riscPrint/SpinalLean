# IR3 v1 generation options and stale output

Base `12d27203d5608b296b459badec61eb6070d04b8a`. The only test source is
[OptionsSpec.scala](../../../backend/src/test/scala/spinallean/OptionsSpec.scala).
Use the explicit compatibility API on both compiler builds.

## What the test checks

At attachment time the five checks in [attach](../../../../core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala)
reject the following inputs before the generator runs. Each test starts
in its own empty directory. It requires the specific diagnostic, a call
count of zero and an empty output directory.

| Setting | Cases |
|---|---|
| Backend mode | VHDL and SystemVerilog |
| Full component bindings | Disabled |
| Merge asynchronous processes | Enabled |
| One file per component | Enabled |
| Netlist file | `Gate.lean` |

With defaults, the generator runs once. The reported top is the translated
component. The manifest names the generated Lean and Verilog files. Lean
and Verilator agree on all four Boolean inputs to `a && !b`. The vector
seed is 3. Enumeration covers the full domain.

The fault case first generates a valid v1 pair with an explicit Verilog
mode and the filename `custom.v`. A new attachment targets the same
directory. Its generator throws a known exception before naming. The test
requires this cause, one attempt and byte equality of the three old files.
The previous manifest still says `GENERATED`. Giving the old Spinal report
to the failed attachment must give `SpinalLean: no design was generated`.
A caller must check the result of the current generation. The v1 files have
no run identifier. An early exception can precede all invalidation phases.

This suite covers the options supplied to a fresh attachment. N3a checks
later configuration changes and mismatched reports after two successful
runs. Neither suite checks arbitrary phase edits or the native v2 API.

## Replay

The host was macOS 27.2.1 on arm64. The runs used Temurin 21.0.13, Lean 4.36.0 and Verilator 5.049 devel (v5.048-26-g25d4827bd, modified).
Run this suite on SpinalHDL 1.15.0 and on the fork. Check all eight test
names in the full run as well as the suite totals.

```sh
set -e
base=12d27203d5608b296b459badec61eb6070d04b8a
root="$PWD"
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
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope IR3 --base "$base"
git diff --check "$base"
```

## Independent checks

All eight OptionsSpec cases passed in the focused run on each of the four
builds. Inspection of the generated files confirmed six empty refusal
directories. Both default artifacts had the recorded SHA-256 digests.
The early failure left the previous `custom.v`, model and manifest
unchanged. The attachment refused the old report.

## Combined replay

At `f1c9bf8464a148f2b5cd6e64e7dc316ec03c5e4b`, all 178 tests in 23
suites passed on all four builds. The runs used Scala 2.13.14 and
2.12.18 with both SpinalHDL 1.15.0 and the fork.
The XML reports for each build include all eight OptionsSpec cases
listed above. The reports also include SuffixSpec (1), LiteralSpec (1),
QA4Spec (3), H1Spec (6), N5sSpec (14), N5gSpec (6) and N3aSpec (8).
The focused suite passed 81 tests per build on both Scala versions
and both SpinalHDL builds. The combined replay used the commands above.
