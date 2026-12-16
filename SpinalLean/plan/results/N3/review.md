# N3 review

Base `92f3cf2ba3dcb7d419180febeb1ca0dd201273fd`.

[LeanPrinter.scala](../../../../core/src/main/scala/spinal/core/internals/lean/LeanPrinter.scala)
captures provenance, translates a checked component and writes UTF-8 bytes
to a caller-supplied sink. [SpinalLean.scala](../../../../core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala)
keeps the paired v1 paths and phase order. The attachment exposes its design
only after both the Lean file and the manifest have been written.

[N3Spec.scala](../../../backend/src/test/scala/spinallean/N3Spec.scala)
uses a 5-bit sum with a 3-bit operand. The test replaces the Verilog printer
before execution. It checks one elaboration, the inserted `ResizeUInt`,
top identity, provenance, no files, no generated RTL paths and exact Lean
byte equality with a separate paired run. The boot sequence still constructs
the printer. This test adds no native generation mode.

The memory sink must propagate the same `IOException`. For paired output,
the test creates a directory at `Sum.lean` after RTL emission. It requires
a file error at that path, no manifest and no attachment report. It repeats
the fault after a successful config-only attachment as used by Rocket.
On the base, both file faults left no manifest but allowed a report.
The RTL file can remain after a failed v1 write.

## Reproduce

Use Bash at the fork root with Temurin 21.0.13, sbt 1.10.7 and Python 3.15.2.
All fixtures are deterministic.

```sh
set -e
base=92f3cf2ba3dcb7d419180febeb1ca0dd201273fd
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope N3 --base "$base"
git diff --check "$base"
root="$PWD"
unset RVW_SPINAL_SOURCE
cd SpinalLean/backend
mkdir -p target/n3
for axis in release source; do
  if [ "$axis" = source ]; then export RVW_SPINAL_SOURCE="$root"; fi
  log=target/n3/"$axis".log
  ../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' \
    'testOnly spinallean.N3Spec spinallean.PhaseTraceSpec spinallean.ArtifactSpec spinallean.StrictnessSpec spinallean.N2Spec' \
    '++2.12.18!' 'testOnly spinallean.N3Spec' >"$log" 2>&1 || { tail -60 "$log"; exit 1; }
  grep -E 'Total number of tests|Tests:|All tests passed|\[success\]' "$log"
done
../../scripts/with-lock.sh boom lean target/lean-tests/n3-paired/Sum.lean
```

## Results and limits

On both SpinalHDL 1.15.0 and this fork at the base revision, 52 tests
passed on Scala 2.13.14 and all three N3 tests passed on 2.12.18.
None failed or were skipped. The checked phase trace retained the 5-bit
resize. Lean 4.36.0 checked the final source build's paired model.
Smoke, N3 scope and whitespace checks passed. An independent Opus review found no
blocking issue. The combined N3, QA1 and QA3 suite passed all 120 tests
on both axes with Scala 2.13.14. The integrator also ran
`python3 -B SpinalLean/plan/results/N2/compare.py 555dfe2a4f2b2c79043c984fe888663d8f81d58d`.
On each Scala version, 79 manifest files matched and 40 regeneration
failure checks passed. The release build reproduced the pinned Rocket
Lean, Verilog and manifest bytes. This check did not rerun the proof.

Disposable sbt targets held classes, tests and logs under `core`, `sim`,
`idslpayload`, `idslplugin`, `SpinalLean/backend` and the root and backend
`project` and `project/project` directories. I removed them after the jobs stopped.
