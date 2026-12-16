# N4b checked phase sequence

Base `39a4c7572d77f050f36d285705abac9d0567ef4c`. The change to
[Phase.scala](../../../../core/src/main/scala/spinal/core/internals/Phase.scala)
keeps the Verilog and SystemVerilog phase order. An unmarked crossing must
still fail in `PhaseCheckCrossClock` before any RTL is written.

`SpinalVerilogBoot.runChecked` builds the list through `PhaseGetInfoRTL`.
The callback gets that list, the context and the same report that the
runner will return. It runs before elaboration. The caller adds output
phases and applies inserters. This lets a future caller validate edits
before execution. The runner owns the sandbox, phase execution, global
checks and report accounting. `singleShot` adds the progress message and
printer before the user inserters. `apply` still owns retries.
`Spinal.apply` still sets the default memory policy. VHDL did not change.

## Observations

[N4bSpec](../../../backend/src/test/scala/spinallean/N4bSpec.scala) passed
all five tests on the original source with Scala 2.13.14. The same tests
passed after extraction. The two inserters see the actual phase objects.
The second inserts a marker after each built-in phase. User phases and the
generator record their own calls. The traces include both inserters.

| Output | svInterface | Memory phase | Events before and after | PhaseInterface |
|---|---|---|---|---|
| Verilog | false | Default | 38 | Absent |
| Verilog | true | User | 38 | Absent |
| SystemVerilog | false | Default | 38 | Absent |
| SystemVerilog | true | User | 39 | Between PhaseDevice and PhaseGetInfoRTL |

All four ordered traces matched exactly across the baseline, the two fork
runs and the two release runs. Each of the four 442-byte pipeline files
matched its baseline byte for byte on Scala 2.13.14 with HEAD fixed.
The tests also check scope restoration, signal prefixes, top and global
data identity, register count, names and output paths.

The negative control removed only the Verilog boot's crossing check.
The fork compiled. All four traces lost that stage. The fifth test failed
with `Expected exception spinal.core.SpinalExit to be thrown, but no exception was thrown`.
The printer wrote `Crossing.v`. It assigned `source <= x` on `posedge clk`
and `source_regNext <= source` on `posedge other_clk`. After restoration,
the five tests passed again. The crossing produced two elaborations with
distinct global data, a final `CLOCK CROSSING VIOLATION` in
`PhaseCheckCrossClock` and no RTL.

The focused suite passed 12 tests on 1.15.0 and 13 on the fork for each
Scala version. No tests were skipped. Only the fork can compile
[CheckedOnlySpec](CheckedOnlySpec.scala). It calls the private runner
without a printer, observes the same top and report after one elaboration
and checks the register count and empty output. Smoke, scope and whitespace
checks passed.

## Reproduce

Use Bash from the fork root. The run used macOS arm64, Temurin 21.0.13,
sbt 1.10.7 and Python 3.15.2. The fixtures use no random seed. See the
[backend setup](../../../backend/README.md) for dependencies.

```sh
python3 -B scripts/spinallean-smoke.py
bash SpinalLean/plan/results/N4b/check.sh
```

The [test script](check.sh) exports a disposable source tree. It runs
the original, extracted and deliberately broken versions of Phase.scala
in that tree. It compares traces and generated files on the fork and
the release without changing any file in the checkout. To repeat the
comparison on these exact sources, pass `5652a2fab` to the script.
For the implementation scope check, use the contribution at that
revision and the base at the start of this record.

## Limits

The comparison covers these fixtures and settings. It does not establish
general RTL equivalence. No native API, validation of native inserters or
publication policy was added. A future standalone caller must set the
lowering mode, defaults and report name and handle any RTL paths.
If a phase replaces the global data, the native caller must use the
final context in its report. This test of the shared runner uses no
provenance replacement.

## Independent integration checks

The integrator repeated the focused checks in a disposable export.
All four traces and RTL files matched before and after the extraction.
Removing the crossing check made all five tests fail for the intended
reasons. Restoring it returned all five to passing.

The full backend suite passed all 128 tests on each of release 1.15.0
and fork source with Scala 2.13.14. Both Scala 2.12.18 and 2.13.12 passed
root core and lib compilation. The [N4 printer fixtures](../N4/EmitterRegression.scala)
gave 12 byte-identical files against the original baseline.
Mill packaged both core JARs with 71 Lean classes each. Mill reads the
Git revision, so a source archive alone is insufficient. Run the Mill
commands in the [N4 record](../N4/review.md#independent-integration-checks)
from a Git checkout.

The pinned Rocket fixture regenerated identical Lean, Verilog and v1
manifest bytes. This check compares the artifacts. The [N4 replay](../N4/review.md)
records the separate certificate result.
