# IR3 v1 generation options and stale output

Base `12d27203d5608b296b459badec61eb6070d04b8a`. The only test source is
[OptionsSpec.scala](../../../backend/src/test/scala/spinallean/OptionsSpec.scala).
Use the explicit compatibility API on both compiler builds.

## What the test checks

The five checks in [attach](../../../../core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala)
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

This covers fresh attachments and the five configuration checks. It does
not validate arbitrary file names, altered phase lists or an externally
supplied report after two successful runs. It makes no native v2 claim.

## Replay

The host was macOS 27.2.1 on arm64. The runs used Temurin 21.0.13, Lean 4.36.0 and Verilator 5.049 devel (v5.048-26-g25d4827bd, modified).
The build used Scala 2.13.14 with released SpinalHDL 1.15.0 and the fork.
Both ran eight passing checks in this suite. An independent diagnostic
probe on the base also reproduced a mismatch between two successful
attachments. That defect needs a separate change. The integrator checks
the combined suites.

```sh
set -e
base=12d27203d5608b296b459badec61eb6070d04b8a
root="$PWD"
(
  cd SpinalLean/backend
  for axis in release source; do
    unset RVW_SPINAL_SOURCE
    if [ "$axis" = source ]; then export RVW_SPINAL_SOURCE="$root"; fi
    "$root/scripts/with-lock.sh" boom sbt -batch '++2.13.14!' 'testOnly spinallean.OptionsSpec'
  done
)
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope IR3 --base "$base"
git diff --check "$base"
```
