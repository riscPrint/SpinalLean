# N4c paired facade review

Base `c43a12408754041aa4754316ad17f73894677eb7`. The [facade](../../../backend/src/main/scala/spinallean/SpinalLean.scala)
must evaluate each generator once. Both `generateLeanWithVerilog`
overloads must return the Lean model, the manifest and the same Verilog file
as the Spinal report. Redirecting `report.rtl` to a missing file must fail
[N4cSpec](../../../backend/src/test/scala/spinallean/N4cSpec.scala) after compilation.

All 18 paired calls in six suites and both [examples](../../../backend/README.md)
now request Verilog explicitly. The old extensions, explicit generation
and attachment still use v1. The [paired report](../../../../core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala)
accepts five constructor arguments. Its sixth field defaults to `None`.
Recompile clients and update patterns to match six fields.

[ArtifactSpec](../../../backend/src/test/scala/spinallean/ArtifactSpec.scala)
checks both file names and both SHA-256 digests. It checks combinational
and sequential schemas separately. The v1 comparison includes the full
manifest. For a future native pair the test checks the mode, UUID version,
variant and report identity. It permits only the two distinct run IDs to
differ between repeated manifests. The clock, register, reset and signal
checks use graph names for v2. Paired ports still require RTL names.

## Replay

Run in Bash from the fork root in a clean checkout. Use JDK 21, sbt,
Python 3.11 or later, `shasum`, a C++ compiler, Verilator and the backend's
pinned Lean toolchain. The local run used macOS arm64, Temurin 21.0.13,
sbt 1.10.7, Python 3.15.2, Verilator 5.049 devel at `25d4827bd` and
Lean 4.36.0. Set up the tools on PATH before starting.

```sh
set -eu
base=c43a12408754041aa4754316ad17f73894677eb7
python3 -B scripts/spinallean_tasks.py scope N4c --base "$base"
git diff --check "$base"
python3 -B scripts/spinallean-smoke.py
mkdir -p SpinalLean/backend/target/n4c
cat > SpinalLean/backend/target/n4c/replay.sh <<'SCRIPT'
set -eu
root=$PWD
unset RVW_SPINAL_SOURCE
export SPINALLEAN_SEEDS=1:1 SPINALLEAN_SIZE=40
cd SpinalLean/backend
mkdir -p target/n4c/probes
for spec in N5Spec N6Spec; do
  echo "object $spec" >"target/n4c/probes/$spec.scala"
done
probes='set Test / unmanagedSourceDirectories += file("target/n4c/probes")'
suite='testOnly spinallean.N2Spec spinallean.N3Spec spinallean.N4Spec spinallean.N4cSpec spinallean.ArtifactSpec spinallean.StrictnessSpec spinallean.ProofSpec'
sample='testOnly spinallean.ConstructSpec spinallean.RandomSpec spinallean.SequentialProofSpec -- -z BoolOps -z "over time: Exchange" -z "seed 1," -z "registers exchange"'
for axis in release source; do
  if [ "$axis" = source ]; then export RVW_SPINAL_SOURCE="$root"; fi
  sbt -batch '++2.13.14!' "$probes" 'show Test / unmanagedSources' "$suite" "$sample" \
    '++2.12.18!' 'show Test / unmanagedSources' "$suite" "$sample" >"target/n4c/$axis.log" 2>&1 || {
      tail -90 "target/n4c/$axis.log"
      exit 1
    }
  grep -E 'Total number of tests run|All tests passed|/probes/N[56]Spec' "target/n4c/$axis.log"
  for spec in N5Spec N6Spec; do
    count=$(grep -c "/probes/$spec.scala" "target/n4c/$axis.log" || true)
    if [ "$axis" = source ]; then test "$count" = 2; else test "$count" = 0; fi
  done
done
unset RVW_SPINAL_SOURCE
facade=src/main/scala/spinallean/SpinalLean.scala
sed '/def generateLeanWithVerilog.*(gen: => T).*generate(config)(gen)$/s/$/.copy(rtl = new java.io.File(config.targetDirectory, "missing.v"))/' \
  "$facade" > target/n4c/SpinalLean.scala
mutant='set Compile / unmanagedSources ~= (_.map(f => if (f.getCanonicalFile == file("src/main/scala/spinallean/SpinalLean.scala").getCanonicalFile) file("target/n4c/SpinalLean.scala").getCanonicalFile else f))'
if sbt -batch '++2.13.14!' "$mutant" 'testOnly spinallean.N4cSpec' >target/n4c/fault.log 2>&1; then exit 1; fi
grep 'paired report lost its RTL file' target/n4c/fault.log
sbt -batch '++2.13.14!' 'testOnly spinallean.N4cSpec' >target/n4c/recovery.log 2>&1
grep -E 'Total number of tests run|All tests passed' target/n4c/recovery.log
SCRIPT
scripts/with-lock.sh boom bash SpinalLean/backend/target/n4c/replay.sh
```

The two empty Scala objects test the source selection for the future N5
and N6 entry point specs. The fault uses a temporary copy of the facade
in one sbt session. The next session restores normal source selection.
The commands leave logs and probes under `SpinalLean/backend/target/n4c/`.
The backend uses `SpinalLean/backend/target/` for tests and generated
designs. The source build uses `core/target/`, `sim/target/`,
`idslpayload/target/` and `idslplugin/target/`. Both the root and backend
use `project/target/` and `project/project/` for sbt. I removed these
temporary directories after the jobs stopped.

## Results and limits

SpinalHDL 1.15.0 and this checkout as `RVW_SPINAL_SOURCE` each passed
57 tests plus five selected cases on Scala 2.13.14 and 2.12.18.
All four runs had zero failed, canceled, ignored or pending tests.
Release compiled 22 test sources. Source compiled 24, including both
probes. The sampled Lean and Verilator comparisons covered BoolOps and
Exchange with the fixture name hash as seed, plus combinational and
sequential random designs with seed 1 and 40 nodes. The fifth case
checked the Exchange proofs. The 57 tests include the ALU proof and
its zero-extension rejection, all StrictnessSpec refusals and the v1
serializer, attachment and artifact checks.

On release with Scala 2.13.14 the fault compiled and failed one of two
N4c tests with `rtl.isFile() was false paired report lost its RTL file`.
The legacy test still passed. Both passed on recovery. Root smoke, N4c
scope and whitespace checks passed.

This change adds no native method or v2 emitter. Both builds returned
v1 pairs. Native shadowing and the v2 branches still need N5 and N6
execution. The probes check file selection only. The integrator owns
the full suites, packaging and printer matrix, historical byte comparison,
Rocket replay, independent review and registry. Retain this checkout
until integration. Remove it after merge.

## Integration replay

The independent review found no blocker. On the combined source tree,
131 backend tests passed on each of the four builds. These used Scala
2.12.18 and 2.13.14 with SpinalHDL 1.15.0 and the fork. The paired
fault failed because the RTL path did not name a file. Restoring the
file made both overload tests pass again.

The root core and lib builds, the twelve Verilog and VHDL file
comparisons and the two Mill core jars passed on Scala 2.12.18 and
2.13.12. Each jar contained 71 classes in the Lean package.

The initial comparison included two new fixtures and four changed call
sites. With the [original callers](../N2/compare.py) held fixed, all 79 v1
manifests and 40 failed regenerations matched on both release builds.
The [Rocket replay](../../../integration/README.md) used the explicit v1
path. The model, RTL and manifest matched byte for byte. The offline
checker reproduced both reports, proved all seven obligations and
rejected the zero-extension mutant. The proof digest was
`8a7f465473d5e2cf369e990ad6df6a0169364e8a9c010f099bd697b3a5c93e87`.
