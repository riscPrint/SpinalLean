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

Use Bash in a clean N4b checkout. The run used macOS arm64, Temurin
21.0.13, sbt 1.10.7 and Python 3.15.2. The fixtures use no random seed.
Keep HEAD fixed because the RTL headers include the Git revision.
The two subshells temporarily replace only Phase.scala and restore it on exit.

```sh
set -e
source /Users/mahir/fun/saviour/spinal-boom/env.sh
base=39a4c7572d77f050f36d285705abac9d0567ef4c
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope N4b --base "$base"
git diff --check "$base"
export RVW_SPINAL_SOURCE="$PWD"
path=core/src/main/scala/spinal/core/internals/Phase.scala
cd SpinalLean/backend
phase="../../$path"
mkdir -p target/n4b
cp "$phase" target/n4b/checked.scala
run_n4b() {
  ../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' 'testOnly spinallean.N4bSpec'
}
(
  trap 'cp target/n4b/checked.scala "$phase"' EXIT
  git -C ../.. show "$base:$path" > "$phase"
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
```

## Limits

The comparison covers these fixtures and settings. It does not establish
general RTL equivalence. No native API, validation of native inserters or
publication policy was added. A future standalone caller must set the
lowering mode, defaults and report name and handle any RTL paths.
Full suites, Mill, the regular printer matrix, Rocket and independent
review remain with the integrator.
