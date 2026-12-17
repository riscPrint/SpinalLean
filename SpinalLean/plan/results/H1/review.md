# H1 per-output dependencies

Base `af47fbe6967b28998c458e4884a48554392bd33c`.

[Dependencies.scala](../../../../core/src/main/scala/spinal/core/internals/lean/Dependencies.scala)
computes the local input ports that each output reads before the clock edge.
[H1Spec.scala](../../../backend/src/test/scala/spinallean/H1Spec.scala) checks
the result on the graph just before `PhaseVerilog`. The probe runs after
SpinalHDL checks and before the printer.

## Claim and assumptions

Use `Dependencies.perOutput` with a checked component, the design's
`Clocking` and its `Provenance`. Keys and values are the actual port objects
of this instance. Each input ends a path, even if its parent supplies a driver.
A register read uses the previous state. Its update, reset and enable add no
input reads to that path. The analysis caches completed wire results for this
call only.

The analysis uses SpinalHDL's driving expression visitor for the source,
write index and enclosing controls up to the declaration scope. It counts
both branches and all writes at whole-signal granularity. This can include
reads that have no effect on the final value. It relies on the checked graph
and the existing backend checks for complete assignments and value semantics.
Unknown drivers, expressions and controls must fail. A path into another
instance needs a separate summary and fails here.

## Hand check

The child uses four-bit words and two-bit indices. Both outputs use the wire
`shared = ~bias`. When `take` is true and `mode == 1`, the child replaces
bit `index` of `direct` with `data(0)`. The second output uses
`RegNext(data) ^ shared`.

| Output | Current input reads | Return to data |
|---|---|---|
| direct | bias, take, mode, index, data | Combinational loop |
| delayed | bias | Register breaks the loop |

The positive parent connects `delayed` to `data`. The fault removes only
`data` from the `direct` row. The feedback check must then fail. A separate
parent connects `direct` to `data` with all normal SpinalHDL checks enabled.

## Observed results

All six tests passed in each build. The release used SpinalHDL 1.15.0.
The source build used this checkout at the base above with the H1 changes.
Both ran on Scala 2.13.14 and 2.12.18 with Temurin 21.0.13 and sbt 1.10.7.

The child matched both rows. The generated Verilog used the same wire for
both outputs. Only the delayed path read `data_regNext`. Removing the direct
edge triggered `missed combinational feedback from direct to data`.
The test caught that failure. Independently, `PhaseCheckCombinationalLoops`
rejected the direct return with `COMBINATORIAL LOOP`.
A separate output drives itself through an inverter. The test suppresses
the compiler loop check with `noCombinatorialLoopCheck`. The H1 visitor
itself must still refuse the cycle with `combinational feedback`.

A register output and a literal each had an empty input set. The helper
rejected a parent read of a child output with `hierarchy violation`.
It rejected a conditional assignment tagged `noLatchCheck` and an
`Operator.UInt.Div` expression. The latter diagnostic identified the test
source. The helper conservatively rejects even a complete combinational
driver if it carries `noLatchCheck`.

The smoke check passed with Python 3.15.2. Scope and whitespace checks passed.

## Reproduction

Run from the fork root with JDK 21, sbt 1.10.7 and Python 3.11 or later.
The fixtures use no random inputs.

```bash
python3 -B scripts/spinallean-smoke.py
scripts/with-lock.sh boom bash -ec '
root="$PWD"
cd SpinalLean/backend
unset RVW_SPINAL_SOURCE
sbt -batch "++2.13.14!" "testOnly spinallean.H1Spec" "++2.12.18!" "testOnly spinallean.H1Spec"
export RVW_SPINAL_SOURCE="$root"
sbt -batch "++2.13.14!" "testOnly spinallean.H1Spec" "++2.12.18!" "testOnly spinallean.H1Spec"
'
base=af47fbe6967b28998c458e4884a48554392bd33c
python3 -B scripts/spinallean_tasks.py scope H1 --base "$base"
git diff --check "$base"
```

## Limits

H1 does not change emission or support. H1a and A3 own output evaluation,
state updates and scheduling. H2a and H2 own bit-level dependencies.
This unit check makes no RTL equivalence or proof claim.

## Independent fault replay

In a disposable copy of `Dependencies.scala`, replace the register cut
`else if (bt.isReg)` with `else if (bt.isReg || name == "direct")`.
Run `H1Spec` on SpinalHDL 1.15.0 and Scala 2.13.14 as above. The exact
map comparison failed. It reported an empty input set for `direct`
and kept `bias` for `delayed`. The unmodified visitor passed all six
tests on both axes and both Scala versions.

See the [combined backend replay](../IR3/review.md#combined-replay).
