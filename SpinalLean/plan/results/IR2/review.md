# IR2 phase trace

Base `57a7450be26f6c70c2f64de7d3221d7df35f21ee` on the fork. The change adds
`SpinalLean/backend/src/test/scala/spinallean/PhaseTraceSpec.scala` and this record.

## Claim and fault

For the core-only `Sample` fixture, the checked Verilog graph at
`LeanPhases.Translate` must implement a four-way dynamic Vec read and a
5-bit unsigned add. The Bundle has four 5-bit lanes, a 2-bit index, a 3-bit
bias and a 5-bit sum. All four index values select a lane. The expected sum
is `(lanes(index) + bias) mod 32`. The unused wire copies lane 0.
The fixture sets `removePruned = true` so pruning removes named dead logic.
It uses no random inputs or seeds.

The test uses `SpinalLean.attach` and checks that the installed translator
follows `PhaseGetInfoRTL` and immediately precedes `PhaseVerilog`.
It inspects the graph just after `PhaseCreateComponent` and at entry to
that translator. It checks the actual port declarations, Bundle leaves,
mux selector and lane order against the fixture objects. It follows the
sum driver through intermediate wires. It uses the elaborated port names
to match the Lean report, with no fixed generated names.

The fault moves the installed translator immediately before
`PhaseNormalizeNodeInputs`. The same entry check must fail with
`Translate saw the raw 3-bit bias before width normalization`. The test
requires this exact ScalaTest failure. The probe stops the faulty run
before the translator body executes.

## Observations

Both builds gave the same trace. The Vec read was already a
`MultiplexerUInt` at elaboration. The Bundle already had seven scalar
`UInt` ports. Both properties held at each later observation.

| Observation | Right input of Operator.UInt.Add | Unused declaration | Unused assignment |
|---|---|---|---|
| After component creation | Original 3-bit bias | Present | Present |
| Normal translator entry | ResizeUInt to 5 bits from that bias | Absent | Absent |
| Early translator entry | Original 3-bit bias | Absent | Absent |

Each build passed both tests, including the expected failure above.
The normal report matched all seven ports and covered `MultiplexerUInt`,
`Operator.UInt.Add` and `ResizeUInt`. Lean accepted the generated file on
both builds. Smoke and IR2 scope checks passed.

## Reproduction

Run from the fork root in Bash. The local environment script selects
Temurin 21.0.13. The runs used sbt 1.10.7, Scala 2.13.14, Lean 4.36.0 and
Python 3.15.2. The release reported SpinalHDL 1.15.0 at
`05a01af3d3345aa0afcaad8e0186dde13a359db2`. The source build reported
the base commit above.

```sh
source /Users/mahir/fun/saviour/spinal-boom/env.sh
unset RVW_SPINAL_SOURCE
(cd SpinalLean/backend && ../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' 'testOnly spinallean.PhaseTraceSpec')
(cd SpinalLean/backend && ../../scripts/with-lock.sh boom lean target/lean-tests/phase-checked/Sample.lean)
export RVW_SPINAL_SOURCE="$PWD"
(cd SpinalLean/backend && ../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' 'testOnly spinallean.PhaseTraceSpec')
(cd SpinalLean/backend && ../../scripts/with-lock.sh boom lean target/lean-tests/phase-checked/Sample.lean)
unset RVW_SPINAL_SOURCE
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope IR2 --base 57a7450be26f6c70c2f64de7d3221d7df35f21ee
```

Each test run refreshes the same fixture directories. Check the Lean file
before switching builds. The disposable sbt output directories were
`SpinalLean/backend/target`, `SpinalLean/backend/project/target`,
`SpinalLean/backend/project/project/target`, `project/target`,
`project/project/target`, `idslpayload/target`, `idslplugin/target`,
`sim/target` and `core/target`. They hold compiled classes, build metadata
and generated fixtures. Remove them after the jobs stop. Keep the isolated
checkout on `t3/spinallean-ir2-regression` until integration.

## Limits

This regression checks graph structure for one combinational fixture.
It does not execute the model, compare it with Verilator, or prove
equivalence. It adds no translation behavior or refusal. Full backend
suites and independent review remain with the integrator.
