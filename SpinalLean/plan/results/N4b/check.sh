#!/usr/bin/env bash
# From the fork root. Test the original, candidate and broken schedules in a private export.
set -eo pipefail
base=39a4c7572d77f050f36d285705abac9d0567ef4c
revision=$(git rev-parse --verify "${1:-HEAD}^{commit}")
path=core/src/main/scala/spinal/core/internals/Phase.scala
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
git archive "$revision" scripts core lib sim idslpayload idslplugin project build.sbt \
  SpinalLean/backend SpinalLean/plan/results/N4b | tar -x -C "$tmp"
git show "$base:$path" > "$tmp/before.scala"
cd "$tmp"
export GIT_CEILING_DIRECTORIES="$PWD"
export RVW_SPINAL_SOURCE="$PWD"
cd SpinalLean/backend
phase="../../$path"
mkdir -p target/n4b
cp "$phase" target/n4b/checked.scala
run_n4b() {
  ../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' 'testOnly spinallean.N4bSpec'
}
(
  trap 'cp target/n4b/checked.scala "$phase"' EXIT
  cp ../../before.scala "$phase"
  run_n4b >target/n4b/before.log 2>&1
  mkdir -p target/n4b/before
  cp -R target/lean-tests/n4b-* target/n4b/before/
)

suite='testOnly spinallean.N4bSpec spinallean.PhaseTraceSpec spinallean.N3Spec spinallean.N4Spec'
probe='set Test / unmanagedSources += baseDirectory.value.getParentFile / "plan/results/N4b/CheckedOnlySpec.scala"'
fork="$suite spinal.core.internals.CheckedOnlySpec"
../../scripts/with-lock.sh boom sbt -batch "$probe" '++2.13.14!' "$fork" \
  '++2.12.18!' "$fork" >target/n4b/source.log 2>&1
(unset RVW_SPINAL_SOURCE
 ../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' "$suite" \
   '++2.12.18!' "$suite" >target/n4b/release.log 2>&1)

(
  trap 'cp target/n4b/checked.scala "$phase"' EXIT
  sed '/^object SpinalVerilogBoot/,$ { /phases += new PhaseCheckCrossClock()/d; }' \
    target/n4b/checked.scala > "$phase"
  if run_n4b >target/n4b/fault.log 2>&1; then exit 1; fi
  grep 'Expected exception spinal.core.SpinalExit to be thrown, but no exception was thrown' target/n4b/fault.log
  grep -E 'posedge|source' target/lean-tests/n4b-crossing/Crossing.v
)
cmp target/n4b/checked.scala "$phase"
run_n4b >target/n4b/after.log 2>&1
grep 'Tests: succeeded' target/n4b/*.log
python3 -B - <<'PY'
from pathlib import Path
out = Path('target/n4b')
def trace(name):
    return [line.rstrip() for line in (out / (name + '.log')).read_text().splitlines()
            if ' first second generate ' in line]
before = trace('before')
assert len(before) == 4 and before == trace('after')
assert before * 2 == trace('source') == trace('release')
assert [line.replace(' PhaseCheckCrossClock', '') for line in before] == trace('fault')
rtl = [f for f in (out / 'before').rglob('*') if f.is_file()]
assert len(rtl) == 4
for f in rtl:
    assert f.read_bytes() == (Path('target/lean-tests') / f.relative_to(out / 'before')).read_bytes(), f
PY
