# QA3 Verilator event driver

Base commit `5708f48746ac44e031bd59672ffc87888b96ef7f`. The test sources are
[EventEquivalence.scala](../../../backend/src/test/scala/spinallean/EventEquivalence.scala)
and [QA3Spec.scala](../../../backend/src/test/scala/spinallean/QA3Spec.scala).
The spec contains the complete Verilog fixture, stimulus and expected samples.
The test uses no random inputs or seeds.

## Claim and counterexample

The driver sets the absolute Verilator time for each event. It applies data
changes and calls `eval()` to settle the pre-edge outputs. It then sets all
specified clock levels before one call to `eval()` and reads the settled outputs.
Omitted signals hold their values. Both clocks start low.

In the fixture, `nextA` is `load ? data : b`. On a rising edge of A, register
`a` takes `nextA` and `lastA` takes Verilog `$time`. On a rising edge of B,
register `b` takes `a`. The table gives the expected values in the order
`(a, b, nextA, lastA)`.

| Tick | Change | Before edges | After settling |
|---:|---|---|---|
| 0 | Initialize, load = 1, data = 7 | 1, 2, 7, 0 | 1, 2, 7, 0 |
| 5 | Clear load, raise A and B | 1, 2, 2, 0 | 2, 1, 1, 5 |
| 8 | Lower A and B | 2, 1, 1, 5 | 2, 1, 1, 5 |
| 10 | Set load, data = 9 | 2, 1, 9, 5 | 2, 1, 9, 5 |
| 11 | Idle | 2, 1, 9, 5 | 2, 1, 9, 5 |
| 14 | Data = 6, raise A | 2, 1, 6, 5 | 6, 1, 6, 14 |
| 17 | Clear load, raise B | 6, 1, 1, 14 | 6, 6, 6, 14 |

The negative control runs the same binary from the same initial state.
It inserts `eval()` between the A and B writes without advancing time.
At tick 5, B then reads the new value of A. This must give `(2, 2, 2, 5)`.

## Reproduce

Run in Bash at the fork root with JDK 21, sbt, Verilator 5, a C++ compiler
and Python 3.11 or later on PATH. The test creates the fixture and its
Verilator build under `SpinalLean/backend/target/lean-tests/QA3/`.
The two sbt runs use separate class directories.

```sh
set -e
base=5708f48746ac44e031bd59672ffc87888b96ef7f
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope QA3 --base "$base"
git diff --check "$base"
unset RVW_SPINAL_SOURCE
export QA3_ROOT="$PWD"
(cd SpinalLean/backend && ../../scripts/with-lock.sh boom bash -ec '
sbt -batch "++2.13.14!" "testOnly spinallean.QA3Spec"
export RVW_SPINAL_SOURCE="$QA3_ROOT"
sbt -batch "++2.13.14!" "testOnly spinallean.QA3Spec"
')
```

## Observed results

On macOS arm64 the tools were Temurin 21.0.13, sbt 1.10.7, Scala 2.13.14,
Verilator 5.049 devel rev v5.048-26-g25d4827bd (mod), Apple clang 21.0.0
and Python 3.15.2.

| SpinalHDL test classpath | QA3Spec | First difference with serialized clocks |
|---|---|---|
| Released `spinalhdl-core_2.13-1.15.0.jar` | 1 passed, 0 skipped | Tick 5 after edges |
| Fork `core/target/scala-2.13/classes` at the base commit | 1 passed, 0 skipped | Tick 5 after edges |

Both normal runs matched all seven rows. Both serialized runs matched the
initial sample and the tick 5 pre-edge values. They then gave
`(2, 2, 2, 5)` instead of `(2, 1, 1, 5)`. The test checks this exact error.
Smoke, scope and whitespace checks passed.

Both builds warned about the outer reference in `RandomSpec`. The source
build also reported existing deprecations, feature warnings, incomplete
matches, unreachable code and obsolete Java options. No warning named a
QA3 source.

## Limits

Use small two-state fixtures without internal delays. Use one event per tick,
plain top-level port names and unsigned values up to 64 bits. The caller
supplies the port list and input widths. This test assumes the specified
initial values and Verilator scheduling. It adds no Lean emitter support
and establishes no RTL equivalence proof. An independent Opus review found
no blocking issue. The integrator added a check against reusing a
compiled stimulus directory. The test rejects the second schedule.
The combined QA1, QA3 and N3 suite passed all 120 tests on both axes
with Scala 2.13.14.
