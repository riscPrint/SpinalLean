# K1 review record

Base `5708f48746ac44e031bd59672ffc87888b96ef7f` on branch
`t3/spinallean-event-semantics`. The independent review confirmed the decision table and requested an explicit rule for clock domain crossings.

[Register events v1](../../../proposals/events/README.md) specifies one
snapshot per edge set for checked, deterministic two-state register
designs. The proposal gives the source locations, input restrictions,
decision table and reduction to the existing single rising edge step.
The standalone example is [Events.lean](../../../proposals/events/Events.lean).
It imports no packages and uses fixed values with no random seed.

## Replay from the fork root

Python 3.15.2 and Lean 4.36.0 (`611c117bfaf7`, arm64 macOS).

```sh
python3 -B scripts/spinallean_tasks.py show K1
lean +"$(cat SpinalLean/plan/lean/lean-toolchain)" --version
lean +"$(cat SpinalLean/plan/lean/lean-toolchain)" SpinalLean/proposals/events/Events.lean
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope K1 --base 5708f48746ac44e031bd59672ffc87888b96ef7f
git diff --check 5708f48746ac44e031bd59672ffc87888b96ef7f
```

## Observations

* All 14 guards passed. The active-low reset trace matched the table.
  The mixed data and clock change and the release with a falling clock
  both returned `none`.
* From `(0,1)`, the observation stayed `(0,1)` and the simultaneous next
  state was `(1,0)`. Committing A first let B read the new A and gave
  `(1,1)`. Reversing the order gave `(0,0)`. Lean proved both differ
  from the simultaneous result. It reported no axioms for `singleRise`,
  `swap` or `rejectOrder`.
* Smoke passed 8 planner and 5 RVFI tests. The example returned
  `STRUCTURE_ONLY` with `accepted=false`. Scope and whitespace checks passed.

The first run was the spec suite. Lean checks the guard reduction for arbitrary
branch values and the two-bit example. The hierarchy and trace argument
is by source inspection. No generated model, compiler proof, RTL comparison
or physical timing check was run. QA3 owns the event driver. K2 onward
must check actual lowering, manifest bindings and refusals. No disposable
build output was needed.

## Integration checks

Review identified two limits of the compiler crossing check. It skips
tagged registers and does not visit all domain controls. The contract
now requires a common clock pin or a recorded synchronous relation for
this version. The simultaneous swap assumes synchronous clocks.

The integrator repeated the Lean run and compared the guard function
with generated Verilog in Verilator 5.049. To reproduce at this revision,
use the setup in the fork README. Run from the fork root.

```sh
unset RVW_SPINAL_SOURCE
scripts/with-lock.sh boom bash SpinalLean/plan/results/K1/check.sh
RVW_SPINAL_SOURCE="$PWD" scripts/with-lock.sh boom bash SpinalLean/plan/results/K1/check.sh
```

[EventProbe](EventProbe.scala) generates three registers. A loads data
on a falling edge with asynchronous clear. B loads it on a rising edge
with synchronous set. C samples A on the falling edge and has no init.
They share an active-low enable and a soft reset. The driver primes
both edges twice to give all three registers the same seed bit. It
changes ordinary controls separately and observes before and after the
trigger. [Compare.lean](Compare.lean) computes the same two observations
from the proposed rules. The output packs A, B and C from high to low.

The [driver](probe.cpp) enumerates 512 combinations of nine Boolean
inputs and skips the 64 cases with reset release and a clock change.
All 448 observations before and after the trigger matched on each build
with Scala 2.13.14. Row 293 asserts asynchronous reset on a falling
edge. The output must go from 7 to 3. Evaluating reset first made C read
the cleared A and produced 2 on both builds. These are finite tests of
one fixture. The compiler still refuses this design for Lean emission.
