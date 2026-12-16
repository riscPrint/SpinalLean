# QA1 fixture registry

Base `5708f48746ac44e031bd59672ffc87888b96ef7f`. Only the backend tests
`ConstructSpec.scala`, `Coverage.scala`, `QA1Spec.scala` and this record changed.

Each fixture must pass once before the suite can report totals. To add a
fixture, add its name to `ConstructSpec.fixtures` and its `same` or `traces`
call before the final test. The comparison uses the same report as the hits
and keeps the seed `name.hashCode`. The registry trusts the checker to
return an empty mismatch list only on success.

## Hand check

`QA1Spec` uses synthetic checker results. The first fixture supplies two
`BoolLiteral` hits and one `WhenStatement` hit. A second registered fixture
adds three `BoolLiteral` hits and one `Register` hit. The expected counts
are 5, 1 and 1. Duplicate and unknown names cannot add hits.

- Omit the second comparison while covering all three IDs in the first.
  The registry must report `missing successful comparisons for extra`.
- Return one mismatch for output `q` with Lean 0 and RTL 1. The registry
  must report `extra mismatch count 1` without reading the hits.
  The same missing comparison must still block totals.

## Reproduction

Run in Bash at the fork root with JDK 21, sbt, Verilator and the pinned Lean
toolchain on PATH. The local runs used Temurin 21.0.13, sbt 1.10.7,
Verilator 5.049 devel (v5.048-26-g25d4827bd, modified), Lean 4.36.0
and Python 3.15.2 on macOS arm64.

```sh
set -eo pipefail
base=5708f48746ac44e031bd59672ffc87888b96ef7f
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope QA1 --base "$base"
git diff --check "$base"
unset RVW_SPINAL_SOURCE
for axis in release source; do
  if [ "$axis" = source ]; then export RVW_SPINAL_SOURCE="$PWD"; fi
  (cd SpinalLean/backend && ../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' \
    'testOnly spinallean.QA1Spec spinallean.ConstructSpec') |
    grep -o 'BinaryMultiplexerBits=.*' | awk '{$1=$1; printf "%s",$0}' | shasum -a 256
done
```

## Results

Before editing, the release command with `testOnly spinallean.ConstructSpec`
passed 36 tests. SpinalHDL 1.15.0 (`05a01af3`) then passed all 39 tests,
including both controls. SHA-256 matched before and after for all 105
model, RTL and manifest files in the 35 fixture directories under
`SpinalLean/backend/target/lean-tests`.

The source build at the base revision passed all 39 tests. The baseline
and both updated builds had the same 112 IDs and 2,491 hits.
The command above hashes the sorted space-separated `ID=count` pairs
without a trailing newline. The expected SHA-256 is
`d009e289214b98053cfbf67e16de2104b9712af860ceca63130f8c3cadf5e481`.

Only `AluShapes.lean` differed among the 35 Lean models across builds.
The source build balanced two 64-bit concatenations with the same bit order.
Repeating the release test with `testOnly spinallean.ConstructSpec -- -z AluShapes`
reproduced the original release hash. Each build passed its own RTL comparison.

Smoke, scope and whitespace checks passed. An independent Opus review found
no blocking issue. The combined QA1, QA3 and N3 suite passed all 120
tests on both axes with Scala 2.13.14. The integrator checked the hash
above in both logs against both N2 baselines. These tests establish no
compiler proof.

## Additional comparison check

The integrator reproduced a silent pass on the release build by removing
the last value from every Lean output row. To reproduce in a disposable
copy, change `runLean(report, vs)` in `Equivalence.check` to
`runLean(report, vs).map(_.dropRight(1))`. Run
`sbt -batch '++2.13.14!' 'testOnly spinallean.ConstructSpec -- -z AluShapes'`
under the build lock. Before the fix, `zip` ignored the missing column.
The new check rejects it with `a vector has missing or extra output values`.
The unmodified comparison passes. A separate regression checks short
and long rows from either runner and from both at once. With that test,
all 121 tests passed on the release and source builds with Scala 2.13.14
at `0c65e2e283d42cb5bb0ce7e2a8b847e181019d92`.
