# N3 review

Base `92f3cf2ba3dcb7d419180febeb1ca0dd201273fd`. The parent owns integration.

[LeanPrinter.scala](../../../backend/src/main/scala/spinallean/LeanPrinter.scala)
captures provenance, translates a checked component and writes UTF-8 bytes
to a caller-supplied sink. [SpinalLean.scala](../../../backend/src/main/scala/spinallean/SpinalLean.scala)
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
Smoke, N3 scope and whitespace checks passed. The parent runs the full
suites and historical byte comparison. No Rocket proof was replayed.

Disposable sbt targets held classes, tests and logs under `core`, `sim`,
`idslpayload`, `idslplugin`, `SpinalLean/backend` and the root and backend
`project` and `project/project` directories. I removed them after the jobs stopped.
Keep the unmerged checkout for independent review and integration.
