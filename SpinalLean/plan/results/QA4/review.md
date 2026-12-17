# QA4 two-edge choices

Base `af47fbe6967b28998c458e4884a48554392bd33c`. For each of four write schedules the [fixture](../../../backend/src/test/scala/spinallean/QA4Spec.scala) must produce all 64 traces in the [X1 table](../../../proposals/choices/README.md#two-edge-fixture-for-qa4). A held bit cannot take a new value at the second edge. An empty set cannot certify a result.

## Experiment

Two identical child components each store one bit. They have the same write enable. The driver uses independent input pins to represent the two fresh bits. It initializes both registers once per trace. The [existing driver](../../../backend/src/test/scala/spinallean/SequentialEquivalence.scala) runs the generated Lean model and loads the same starting state through Verilator VPI.

The four schedules are 00, 01, 10 and 11. For each, enumerate left and right initial bits, edge 0 data and edge 1 data. No seed or random generator is used. The expected state pairs come directly from the four rows of the X1 table. Each sample lists both registers, an alias of the left register, both inputs, an alias of the left input and both next registers. The first six fields are settled before the edge. The last two are sampled after the edge. The test fixes the port and register order before applying vectors.

[ChoiceEquivalence](../../../backend/src/test/scala/spinallean/ChoiceEquivalence.scala) compares complete traces for one schedule at a time. Both trace sets must be nonempty and equal. The trace for each concrete witness must also match. Swapping two valid witnesses would preserve the set and violate the latter condition.

For the hold-then-write schedule, take initial bits 01 and fresh pairs 10 and 11. Require these two rows.

```text
01 0 10 1 01
01 0 11 1 11
```

Replace the second row with `11 1 11 1 11`. Each row occurs in some allowed trace. The pair is impossible because the pre-edge value disagrees with the preceding next state. Additional controls remove the witness domain, remove the observed results, hold both fresh inputs across the two edges, duplicate a run or reverse the order of witnesses.

## Replay

Use Bash in a fresh fork checkout with the [backend tools](../../../backend/README.md). Set the current checkout as the source axis. The commands below run the focused fixture.

```sh
set -e
root="$PWD"
(
  cd SpinalLean/backend
  for axis in release source; do
    unset RVW_SPINAL_SOURCE
    if [ "$axis" = source ]; then export RVW_SPINAL_SOURCE="$root"; fi
    "$root/scripts/with-lock.sh" boom sbt -batch '++2.13.14!' 'testOnly spinallean.QA4Spec' '++2.12.18!' 'testOnly spinallean.QA4Spec'
  done
)
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope QA4 --base af47fbe6967b28998c458e4884a48554392bd33c
git diff --check af47fbe6967b28998c458e4884a48554392bd33c
```

The host was macOS 27.2.1 on arm64. The runs used Temurin 21.0.13, Lean 4.36.0 and Verilator 5.049 devel (v5.048-26-g25d4827bd, modified).

The three tests passed on each of the four combinations. The release
was SpinalHDL 1.15.0. Each of the two runners produced 512 eight-bit
rows, with 64 distinct traces for each schedule. The held-bit fault was
rejected as impossible. Reusing edge 0 data on edge 1 reduced the set to
16 traces and failed the coverage check. Empty domains, duplicate runs
and permuted witnesses were rejected for their respective reasons.

The first draft used the default clock domain. It had an extra reset
input and failed the pin check. The tested fixture uses an explicit
rising clock with no reset, as X1 requires. Smoke, scope and whitespace
checks passed.

This checks the finite fixture. The fresh bits are test inputs. The test does not show that the backend can allocate choices, translate poison or model four-state data. It establishes no general RTL correspondence or safety theorem. Temporary outputs go to the sbt target directories.

See the [combined backend replay](../IR3/review.md#combined-replay).
