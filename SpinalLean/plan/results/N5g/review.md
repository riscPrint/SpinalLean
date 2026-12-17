# N5g checked graph snapshot

Base `e2fafb7709486b9db2d3a64e5295c31e122b04ff` on
`t3/capture-graph-instance-identities`.

## Claim and interface

Two equal children can share a Lean namespace. Each child must keep its own
path, graph identities, source lines and state slot. Copying the first child's
port sources to the second child or using the same slot twice must fail the
same checks that accept the original snapshot.

Use [LeanTranslation](../../../../core/src/main/scala/spinal/core/internals/lean/LeanPrinter.scala)
inside the core Lean package. Install provenance before elaboration. Call
`translation.snapshot(top)` once on the checked graph. Give `snapshot.design`
to `LeanPrinter.write`. The existing `translation(top)` returns only that
design for v1. Do not call both methods in one run.

[NativeSnapshot](../../../../core/src/main/scala/spinal/core/internals/lean/NativeSnapshot.scala)
lists entries in child order, with each parent after its children and the
top last. Use `entry.path`, `definition`, `className`, `source`, `signals`,
`instances`, `registers` and `stateful` for local metadata. Each stateful
child occupies its own Lean field under its parent. Follow these fields
from the root to locate nested registers. Use `entry.module.namespace` for
the shared code. The module's port sources describe the first instance only.

`entry.ports` follows flattened allocation order. For manifest order use
`entry.inputs ++ entry.outputs`. Each pin has a frozen `port` and its original
`node`. The ordered `entry.clocks` list is separate. Names in `rtl` fields are allocated
graph names. N6 can join the printer's results by reference identity using
`entry.component`, each `pin.node` and every `clock.node`. Never read back mutable
names to reconstruct the checked graph.

[Translator](../../../../core/src/main/scala/spinal/core/internals/lean/Translator.scala)
compares the ordered ports without source frames, clock name, register
descriptors, stateful child names and all body lines except marked provenance
comments. The first equal body supplies the namespace and text.
A single clock can reach a child on more than one input pin. The shared
body and v1 still use one representative clock. The snapshot keeps every
pin for the paired printer. In `OneRoot` the test checks both `clkA` and
`clkB` by identity. A snapshot with only one clock slot fails the check
that every port occurs exactly once.

## Replay

Run in Bash at the fork root with JDK 21, sbt, Python 3.11 or later,
a C++ compiler, Verilator 5, shasum and the backend's pinned Lean on PATH.
Use a clean checkout. The tests use fixed inputs and no random seeds.

```sh
set -eu
base=e2fafb7709486b9db2d3a64e5295c31e122b04ff
python3 -B scripts/spinallean_tasks.py show N5g
python3 -B scripts/spinallean_tasks.py scope N5g --base "$base"
git diff --check "$base"
python3 -B scripts/spinallean-smoke.py
root=$PWD
unset RVW_SPINAL_SOURCE
cd SpinalLean/backend
suite='testOnly spinallean.N5gSpec spinallean.N3Spec spinallean.ArtifactSpec spinallean.StrictnessSpec'
for axis in release source; do
  if [ "$axis" = source ]; then export RVW_SPINAL_SOURCE="$root"; fi
  ../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' "$suite" '++2.12.18!' "$suite"
done
```

The backend uses `SpinalLean/backend/target/` for compiled classes, test
outputs and local logs. Both sbt projects can create `project/target/` and
`project/project/`. The source build can also create `target/`,
`core/target/`, `sim/target/`, `idslpayload/target/` and `idslplugin/target/`
at the fork root. I removed the disposable outputs after the jobs stopped.

## Evidence and limits

[N5gSpec](../../../backend/src/test/scala/spinallean/N5gSpec.scala) uses
the real checked prefix on each axis. It replaces the Verilog printer with
a test phase. A separate v1 run supplies RTL for simulation.

The host ran macOS arm64, Temurin 21.0.13, sbt 1.10.7, Python 3.15.2,
Lean 4.36.0 and Verilator 5.049 devel at `25d4827bd`. The release reported
SpinalHDL 1.15.0 at `05a01af3d3345aa0afcaad8e0186dde13a359db2`.
The source run compiled core from this checkout. Each build passed 49 tests
on Scala 2.13.14 and 49 on Scala 2.12.18. No tests were skipped.
Smoke, whitespace and scope checks passed. Smoke replayed no proofs.

* Five components emitted three namespaces. The two cells used different
  input and output declaration lines. The test rejected a copy of the left
  cell's port origins on the right cell. It also rejected two copies of
  the first state field. The actual fields were `step_1.cellUnit.stateAt_1`
  and `step_1_1.cellUnit.stateAt_1`.
* Late changes to the live definition, child name and pin name left the
  recorded names intact. A duplicate child name before translation raised
  `ambiguous component path` at `Twins/step`. Width and reset polarity
  changes prevented sharing. Depth zero suppressed source frames.
* The printer-free translation produced the same Lean bytes as paired v1.
  Starting from state `(0, 3)`, Lean and Verilator each matched this table.

| Inputs (a, b, reset) | Outputs before edge (l, r) | State after edge |
|---|---|---|
| 1, 2, 0 | 0, 3 | 2, 1 |
| 3, 0, 0 | 2, 1 | 0, 3 |
| 2, 1, 1 | 0, 3 | 0, 0 |

Early test runs exposed fixture assumptions. The checked prefix has a
dummy phase before the printer. The clock domain adds a reset input.
A forced rename must clear the allocated name first. The final runs used
the corrected fixture and checked that the duplicate name took effect.

These checks do not implement standalone generation, publication, v2 manifests or final
RTL identity validation.

## Independent fault replay

In a disposable copy of `Translator.scala`, replace
`c.getOrdredNodeIo.filter(clocking.isClock).toList` in the clock snapshot
with `clocking.clockOf(c).toList`. Run `N5gSpec` with SpinalHDL 1.15.0 and
Scala 2.13.14 as above. This reproduces the one-pin loss without changing
the sharing key. The tied-clock test failed with
`snapshot lost a port identity`. With the complete list both child pins
and the top pin occurred exactly once. All six N5g tests passed on both
Scala versions and both build axes.

The [integration replay](../N3a/review.md#integration-replay) covers the complete clock list, both historical comparisons and the Rocket fixture.
