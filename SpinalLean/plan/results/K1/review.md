# K1 review record

Base `5708f48746ac44e031bd59672ffc87888b96ef7f` on branch
`t3/spinallean-event-semantics`. Keep the checkout until integration.
The parent owns the claim. Independent replay and approval are pending.

[Register events v1](../../../proposals/events/README.md) specifies one
snapshot per edge set for checked, deterministic two-state register
designs. The proposal gives the source locations, input restrictions,
decision table and reduction to the existing single rising edge step.
The only other input added is [Events.lean](../../../proposals/events/Events.lean).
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

This is the spec suite. Lean checks the guard reduction for arbitrary
branch values and the two-bit example. The hierarchy and trace argument
is by source inspection. No generated model, compiler proof, RTL comparison
or physical timing check was run. QA3 owns the event driver. K2 onward
must check actual lowering, manifest bindings and refusals. No disposable
build output was needed.
