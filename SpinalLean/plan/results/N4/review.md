# N4 relocation review

Base `ffbfcacbbaaeada4f185057854856b1c05a89893`. The [generic emitter](../../../../core/src/main/scala/spinal/core/internals/lean/)
has one Scala source directory. The [facade](../../../backend/src/main/scala/spinallean/)
retains paired v1 generation, the attachment, both extensions, schema names
and five-field report. Clients must recompile. There is no native mode here.

[N4Spec](../../../backend/src/test/scala/spinallean/N4Spec.scala) checks the
class locations, rejects stale and duplicate classes, and exercises port
provenance, aliases, sealing and the one-shot attachment. The [test helper](../../../backend/src/test/scala/spinal/core/internals/lean/LeanTestAccess.scala)
lets the existing tests reach the private implementation. Their design
declarations and generation calls stay on the same source lines.

## Reproduce

Use Bash from the fork root with JDK 21.0.13, sbt 1.10.7 and Python 3.15.2.
The fixtures are deterministic. Run each axis in a fresh sbt process.

```sh
set -eu
root=$PWD
base=ffbfcacbbaaeada4f185057854856b1c05a89893
python3 -B scripts/spinallean_tasks.py scope N4 --base "$base"
git diff --check "$base"
cd SpinalLean/backend
unset RVW_SPINAL_SOURCE
suite='testOnly spinallean.N2Spec spinallean.N3Spec spinallean.PhaseTraceSpec spinallean.N4Spec spinallean.ArtifactSpec spinallean.StrictnessSpec spinallean.InventorySpec'
for axis in release source; do
  if [ "$axis" = source ]; then export RVW_SPINAL_SOURCE="$root"; fi
  ../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' \
    'show Compile / unmanagedSources' 'show Compile / dependencyClasspath' \
    "$suite" '++2.12.18!' "$suite"
done
```

### Faults

Keep the source axis selected. Force sbt to compile the real emitter again
in the backend. A compile error alone does not satisfy the test. Require
the duplicate resource failure. Restart sbt without that setting to check
recovery. Then supply an empty source tree to exercise the pre-move diagnostic.

```sh
mkdir -p target/n4/no-emitter/core/src/main/scala/spinal/core/internals
if ../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' \
  'set Compile / unmanagedSourceDirectories += file(sys.env("RVW_SPINAL_SOURCE")) / "core/src/main/scala/spinal/core/internals/lean"' \
  'testOnly spinallean.N4Spec' >target/n4/duplicate.log 2>&1; then exit 1; fi
grep 'Expected one spinal/core/internals/lean/Translator.class' target/n4/duplicate.log
../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' 'testOnly spinallean.N4Spec'
if RVW_SPINAL_SOURCE="$PWD/target/n4/no-emitter" ../../scripts/with-lock.sh boom \
  sbt -batch compile >target/n4/no-emitter.log 2>&1; then exit 1; fi
grep -m1 'lacks the relocated Lean emitter' target/n4/no-emitter.log
```

### Byte comparison

Use a clean review checkout at the base. Keep HEAD fixed while applying
the N4 diff because Verilog records the Git hash. Set `revision` to the
local N4 commit. Run these commands from the fork root before other tests.

```sh
set -eu
unset RVW_SPINAL_SOURCE
base=ffbfcacbbaaeada4f185057854856b1c05a89893
test "$(git rev-parse HEAD)" = "$base"
cd SpinalLean/backend
mkdir -p target/n4
sample='testOnly spinallean.N2Spec spinallean.N3Spec spinallean.PhaseTraceSpec'
../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' "$sample"
cp -R target/lean-tests target/n4/base
(cd ../.. && git diff "$base" "${revision:?set the N4 commit}" | git apply)
../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' "$sample"
python3 -B - <<'PY'
from pathlib import Path
base = Path("target/n4/base")
files = [f for f in base.rglob("*") if f.is_file()]
assert len(files) == 20
for f in files:
    assert f.read_bytes() == (Path("target/lean-tests") / f.relative_to(base)).read_bytes(), f
PY
```

## Observations and limits

Scala 2.13.14 on release passed the 13 baseline tests before and after the
move. All 20 files matched byte for byte, including the escaped filename,
port and signal frames, sequential hierarchy, and refusal. The file count
includes eight Verilog files, six Lean files and six JSON files. Some are
partial outputs from deliberate failures.

All 55 focused tests passed on each combination of SpinalHDL 1.15.0
or local source and Scala 2.13.14 or 2.12.18. No tests were skipped.
The 2.13.14 compile classpaths contained no ujson jar. From the fork root,
`scripts/with-lock.sh boom sbt -batch core/compile lib/compile` passed on
Scala 2.12.18. N4 scope and whitespace checks passed.

On source, the backend compiled two facade files. Core supplied the emitter.
The release build compiled the same two facade files plus
the eight shared files. The checked trace saw `ResizeUInt(5)`. The early
trace still exposed the raw 3-bit input. A first N4 fixture used the name
`Wire`, which SpinalHDL renamed to `Wire_1`. The final test uses `PassThrough`.

The duplicate run compiled ten files in the source backend and failed
one of two N4 tests. The loader found two copies of `Translator.class`,
one in the backend and one in core. Both tests passed again with the
normal build. The missing source fixture failed during sbt project load
with `lacks the relocated Lean emitter` and the required directory.

From the fork root, `python3 -B scripts/spinallean-smoke.py` failed on the
old Translator link in `SpinalLean/COMPILER.md`. A link scan found 21
broken references across that file, the native, choices and events
proposal READMEs and the N2 and N3 reviews. Those paths belong to the
integrator. The standalone `python3 -B scripts/spinallean_tasks.py check`
and `python3 -B scripts/test_spinallean_tasks.py` passed. The latter ran
eight tests. These checks do not replace smoke.

## Independent integration checks

The integrator repaired the source links in six documents after checking
the implementation scope. The combined smoke check passed. N4a owns the
planner change. These checks concern the relocation and paired v1 API.

- Both Scala 2.13.14 backend suites passed all 123 tests. On each Scala
  version the [legacy byte test](../N2/compare.py) matched 79 manifest
  cases and checked 40 failed regenerations on the release build.
- The new provenance test injects a facade frame into a test port because
  a worker thread can lack that frame. Removing `"spinallean.SpinalLean"`
  from the hidden prefixes in a disposable copy failed with
  `facade frame leaked`. The restored N4 tests passed on both axes with
  Scala 2.12.18 and 2.13.14.
- Mill packaged core for Scala 2.12.18 and 2.13.12. Each jar kept the
  original 1,315 classes and added 71 in the Lean package. The root sbt
  builds compiled core and lib and packaged core. All 12 printer outputs
  matched the baseline.
- [Rocket replay](../../../integration/README.md) with the relocated
  backend and the same pinned inputs produced identical Lean, manifest
  and RTL bytes. The offline recipient proved all seven obligations for
  the production ALU. It refused the ADDW mutant. Both reports matched
  the stored files. This tests only combinational ADD and ADDW.

Use Bash from the fork root on the integration revision. Use the backend
[setup instructions](../../../backend/README.md) for sbt and the test tools.

```sh
set -eo pipefail
root=$PWD
for axis in release source; do
  unset RVW_SPINAL_SOURCE
  if [ "$axis" = source ]; then export RVW_SPINAL_SOURCE="$root"; fi
  (cd SpinalLean/backend && "$root/scripts/with-lock.sh" boom sbt -batch \
    '++2.13.14!' test '++2.12.18!' 'testOnly spinallean.N4Spec')
done
unset RVW_SPINAL_SOURCE
python3 -B SpinalLean/plan/results/N2/compare.py HEAD
scripts/with-lock.sh boom mill --no-daemon 'core[2.12.18].jar' + 'core[2.13.12].jar'
```

Use this [printer fixture](EmitterRegression.scala) for both revisions.
The outputs use the default and synchronous resets for each of Verilog,
SystemVerilog and VHDL.

```sh
set -eo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
base=ffbfcacbbaaeada4f185057854856b1c05a89893
for rev in "$base" HEAD; do
  dest="$tmp/$rev"
  mkdir "$dest"
  git archive "$rev" | tar -x -C "$dest"
  mkdir -p "$dest/core/src/test/scala/printerregression"
  cp SpinalLean/plan/results/N4/EmitterRegression.scala "$dest/core/src/test/scala/printerregression/"
  for scala in 2.12.18 2.13.12; do
    (cd "$dest" && scripts/with-lock.sh boom sbt -batch "++$scala!" \
      core/compile lib/compile core/package \
      "core/Test/runMain printerregression.GeneratePrinters $tmp/out-$rev/$scala")
  done
done
diff -r "$tmp/out-$base" "$tmp/out-HEAD"
```

The temporary sbt targets held classes, fixtures and logs. I removed them
from the root, `core`, `lib`, `idslpayload`, `idslplugin`, `sim` and
`SpinalLean/backend`, including the root and backend `project` and
`project/project` targets after all jobs stopped. Keep the unmerged
N4 checkout for integration until the change has been merged.
