# IR4 provenance of two equal instances

Base `cad5ffe002c52d72c8caee1bce92a79139fd3ddf`. The only test source is
[ProvenanceSpec.scala](../../../backend/src/test/scala/spinallean/ProvenanceSpec.scala).
There is no compiler change. The test calls the explicit v1 facade on both
builds.

## Claim and fault

The fixture `Pair` creates `left` and `right` from one class, `Lane`. Each
lane contains one `Leaf` named `inner`. No parameter differs. Both lanes
share one Lean namespace and one Verilog module. So do both leaves. Each
declaration has the same innermost source line in both instances. Only the
construction lines in `Pair` separate the two source chains.

The public v1 manifest must still give each child port its own instance path
and its own chain. The test reads a child input from the parent's
`childInput` entry. The key is the parent path, `instance` and `rtl`. It reads
a child output from the child's own entry. For all eight child ports it
requires the exact constructor frames of the declaration and of the driving
assignment. It compares class names and lines, innermost first. It also
requires the exact path list and the exact list of child inputs.

The fault resolves each port to the first instance that uses the shared
namespace. The test requires four errors, one for each port of the right lane
and its leaf. Each wrong result must equal the left port's origin. The left
ports stay correct. The shared `LeanModule` has this property by design. Its
port sources belong to the left lane.

The last test checks the pins. Lean and Verilator must both give
`l = a + 1` and `r = b + 1` modulo 8 for all 64 inputs. A separate Lean model
passes the left pin to both lanes. It must give `r = a + 1` for every input.

[N5gSpec](../N5g/review.md) checks identities, state slots and frozen names in
the private snapshot. Its two cells use different declaration lines. This
suite checks the published v1 fields for declarations that share a line.
ArtifactSpec already checks the shared namespace and the child input names,
but not their source frames.

## Replay

Run in Bash at the fork root. Put JDK 21, sbt, Python 3.11 or later, a C++
compiler, Verilator 5 and the backend's pinned Lean on PATH.

```sh
set -eu
base=cad5ffe002c52d72c8caee1bce92a79139fd3ddf
root=$PWD
suite='testOnly spinallean.ProvenanceSpec spinallean.ArtifactSpec spinallean.N5gSpec'
python3 -B scripts/spinallean_tasks.py show IR4
python3 -B scripts/spinallean_tasks.py scope IR4 --base "$base"
git diff --check "$base"
python3 -B scripts/spinallean-smoke.py
(
  cd SpinalLean/backend
  for axis in release source; do
    unset RVW_SPINAL_SOURCE
    if [ "$axis" = source ]; then export RVW_SPINAL_SOURCE="$root"; fi
    ../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' "$suite"
  done
)
```

### Fault in the emitter

This replay puts the named fault into the compiler. Use a disposable copy of
the checkout and the release axis. In `Translator.scala` find the `Signal(...)`
call in `result()`. Replace its fourth argument, `provenance.of(n.target)`,
with this expression.

```scala
if (n.target.component eq c) provenance.of(n.target)
else components.get(n.target.component).module.inputs.find(_.rtl == n.target.getName()).get.source
```

Each child input then takes its declaration frames from the shared module.
Run the same suite in the copy with `RVW_SPINAL_SOURCE` unset.

## Observed results

The host used macOS arm64, Temurin 21.0.13, sbt 1.10.7, Lean 4.36.0 and
Verilator 5.049 devel. The vector generator used seed 4, but it enumerated
the full six-bit domain.

| Build, Scala 2.13.14 | Passed | Failed |
|---|---|---|
| SpinalHDL 1.15.0 | 16 | 0 |
| This fork | 16 | 0 |
| SpinalHDL 1.15.0 with the emitter fault | 15 | 1 |

Each run contains ProvenanceSpec (3), ArtifactSpec (7) and N5gSpec (6).
With the emitter fault, only the first ProvenanceSpec test failed. It
reported exactly two wrong pins, `Pair/right` `x` and `Pair/right/inner` `x`.
Both declaration chains ended at `Pair` line 34, where `left` is created.
The correct line is 35. The driving assignments were still correct. All
ArtifactSpec and N5gSpec tests passed with the fault, so neither suite
covers it.

An early run used the instance name `leaf`. SpinalHDL changed it to `leaf_2`
in the RTL and the manifest, because it matches the module name `Leaf`. The
exact path check failed. The fixture now uses `inner`.

## Limits

- A v1 expression record keeps only the innermost frame. It gives the same
  line for both instances. The suite checks this. Use the component path to
  tell the instances apart.
- With `provenanceDepth = 1` the declaration and assignment chains are equal
  too. The paths stay separate. Here a lane needs two frames and a leaf
  needs three. A deeper hierarchy needs more.
- v1 has no source field for a component and no port list for a child. The
  test uses the `childInput` and `signal` entries. Do not use the shared
  module's port sources for a child.
- Frames hold a file name and a class, not a file path.
- The fixture is combinational. N5gSpec
  covers state slots and clock pins.
- The full backend suite was not run on Scala 2.12.18.

## Combined replay with IR5

The input was `git archive` of `910c4eb84` with the IR4 and IR5 changes
applied. Its Git tree is `28f95feee1de4462cdf2946f8351352feac9aea5`. It
differs from `910c4eb84` only in ProvenanceSpec, NamesSpec, LeanModel and
the two review records. The focused set is ProvenanceSpec (3), NamesSpec
(6), ArtifactSpec (7) and N5gSpec (6).

| Build | Suites | Passed | Failed | Pending |
|---|---|---:|---:|---:|
| SpinalHDL 1.15.0, Scala 2.13.14 | focused | 22 | 0 | 0 |
| This fork, Scala 2.13.14 | focused | 22 | 0 | 0 |
| SpinalHDL 1.15.0, Scala 2.13.14 | full backend, 25 suites | 187 | 0 | 0 |
| This fork, Scala 2.13.14 | full backend, 25 suites | 187 | 0 | 0 |
| SpinalHDL 1.15.0, Scala 2.12.18 | focused | 22 | 0 | 0 |
| This fork, Scala 2.12.18 | focused | 22 | 0 | 0 |

The emitter fault above was replayed on the combined input with the
release build. It failed one of 22 tests, the first ProvenanceSpec test,
with the same two pins and `Pair` line 34 in place of 35.
