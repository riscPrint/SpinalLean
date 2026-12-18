# IR9 masked switch overlap and arm order

Base `c8e28f8f6199783a539ef868effc2a2721f364ae`. The change adds
[SwitchSpec.scala](../../../backend/src/test/scala/spinallean/SwitchSpec.scala)
and this record. It does not change the compiler, the emitter or other tests.
`show IR9` declares `@tests/SwitchSpec.scala`, `@tests/IR9Spec.scala` and
`plan/results/IR9/`. The change uses only the first and the last.

## Goal and claim

A SpinalHDL `switch` takes the first arm whose key matches. SpinalHDL
does not check masked keys for overlap. Without a default, the SpinalHDL
1.15.0 Verilog printer omits the `casez` label of an arm that does not
assign the signal of that process
([ComponentEmitterVerilog.scala](../../../../core/src/main/scala/spinal/core/internals/ComponentEmitterVerilog.scala),
`if(hasStuff || switchStatement.defaultScope != null)`). If a later label
overlaps, a value that matches the omitted label then takes the later arm.
The emitter refuses this shape with `overlapping switch keys`
(`checkOmittedLabels` in
[Translator.scala](../../../../core/src/main/scala/spinal/core/internals/lean/Translator.scala)).

The test separates three outcomes.

| Outcome | Fixture | What SpinalHDL does | What the emitter does | Actual RTL |
|---|---|---|---|---|
| Invalid design | `RepeatedKey`: `is(B"110")` twice | Stops in `PhaseCompletSwitchCases` with `SpinalExit` and `UNREACHABLE IS STATEMENT`. The location line is `???` | Never runs. The output directory stays empty. There is no manifest | None |
| Unsupported, RTL differs from source | `OmittedLabel`: `is(M"1--") { other := 1 }; is(M"-1-") { q := b }`, no default | Accepts the design. The `q` process has only the `3'b?1?` label | Refuses at the switch line with `overlapping switch keys`. Only an `UNSUPPORTED` manifest exists | For op 110 and 111, `q = b`. The source gives `q = a` |
| Unsupported, RTL matches source | `SignalKey`: the same arms plus `is(k)` | Accepts the design. A non-literal key gives an `if` chain that keeps every arm, also the empty first arm | Refuses with the same diagnostic. The check does not look at the printer path | For all 64 `(op, k)`, `q` and `other` match the source |
| Supported | `Ordered`: overlapping keys where every arm assigns, and disjoint keys where each signal skips one arm | Accepts the design. The overlapping labels stay in source order. Each disjoint `casez` omits one label | Accepts. The Lean `if` chain tests the arms in source order and keeps every arm | Matches the hand table on all 64 `(op, sel)` |

The last row is the positive claim. For overlapping masked keys with no
default, the first matching arm wins in both the emitted Lean and the
emitted Verilog. For disjoint keys, the omitted labels cannot change the
result.

## Oracle

The oracles are hand tables in the test, indexed by the 3-bit key. They do
not use either printer. With `a = 1` and `b = 2`:

| Key | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 |
|---|---|---|---|---|---|---|---|---|
| `first` (`1--`, `-1-`, `--1`) | 0 | 3 | 2 | 2 | 1 | 1 | 1 | 1 |
| `r` (`1--`, -, `001`) | 0 | 3 | 0 | 0 | 1 | 1 | 1 | 1 |
| `t` (-, `01-`, `001`) | 0 | 3 | 2 | 2 | 0 | 0 | 0 | 0 |
| `q` by source order | 1 | 1 | 2 | 2 | 1 | 1 | 1 | 1 |

For `SignalKey`, `other` is 1 if op ≥ 4, else 0 if op bit 1 is set, else 2
if `k = op`, else 0.

## Fault: lose the first matching arm

Two forms of the fault are checked.

1. RTL. The `OmittedLabel` Verilog from plain `generateVerilog` is the
   fault as SpinalHDL makes it. The test checks the `q` process labels
   (`3'b?1?` only) and runs it in Verilator. It must differ from the source
   table exactly at op 6 and 7, with `q = 2`. The emitter must refuse the
   same design.
2. Lean. The test copies the emitted `Ordered.lean` to `DropFirstArm.lean`
   and replaces the single line `if ((op &&& 0x4#3) == 0x4#3) then` with
   `if false then`. The copy must compile without messages. Its `first`
   must change from 1 to 0, 3, 2, 2 at op 4 to 7: the next matching arm,
   or the value before the switch at op 4. All other outputs and vectors
   must stay equal to the oracle and to Verilator, so exactly 32 of the 64
   vectors differ, all in `first`.

The emitter, the paired artifacts and the original manifest stay unchanged.

## Replay

Run from the fork root in Bash, with the tools on PATH and the backend
Lean toolchain installed. The recorded host used macOS arm64, Temurin
21.0.13, sbt 1.10.7, Lean 4.36.0, Verilator 5.049 devel
`v5.048-26-g25d4827bd (mod)` and Python 3.15.2. The workstation sets up the
tools with `source spinal-boom/env.sh`. The runs used the workstation lock
`risc-v-workstation/scripts/with-lock.sh boom`. The fork's own
`scripts/with-lock.sh boom` serves the same purpose.

```bash
set -e
python3 -B scripts/spinallean_tasks.py show IR9
(
  unset RVW_SPINAL_SOURCE
  cd SpinalLean/backend
  ../../scripts/with-lock.sh boom sbt -J-Djava.net.preferIPv4Stack=true -batch \
    '++2.13.14!' 'testOnly spinallean.SwitchSpec' \
    '++2.12.18!' 'testOnly spinallean.SwitchSpec'
)
(
  export RVW_SPINAL_SOURCE="$PWD"
  cd SpinalLean/backend
  ../../scripts/with-lock.sh boom sbt -J-Djava.net.preferIPv4Stack=true -batch \
    '++2.13.14!' 'testOnly spinallean.SwitchSpec' \
    '++2.12.18!' 'testOnly spinallean.SwitchSpec'
)
base=c8e28f8f6199783a539ef868effc2a2721f364ae
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope IR9 --base "$base"
git diff --check "$base"
```

Each run replaces these directories under `SpinalLean/backend/target/lean-tests/`:
`ir9-omitted-rtl`, `ir9-omitted-lean`, `ir9-signal-rtl`, `ir9-signal-lean`,
`ir9-repeated` and `ir9-ordered`. Inspect `OmittedLabel.v`, `SignalKey.v`,
`Ordered.lean`, `Ordered.v` and `DropFirstArm.lean` there before another run.

## Observations

SpinalHDL 1.15.0 and the fork source at the base revision each passed
all four tests on Scala 2.13.14 and 2.12.18. The four builds reported the
same lines:

```text
RTL q for op = 1,1,2,2,1,1,2,2; source q = 1,1,2,2,1,1,1,1
refusal: overlapping switch keys in OmittedLabel: SpinalHDL omits a label that q needs. Add a default. at SwitchSpec.scala:22
refusal although the RTL matches the source: overlapping switch keys in SignalKey: SpinalHDL omits a label that q needs. Add a default. at SwitchSpec.scala:32
spinal.core.SpinalExit: UNREACHABLE IS STATEMENT in the switch statement at ???
first for op = 4..7: Lean and RTL 1,1,1,1, mutant 0,3,2,2
```

The only difference between `Ordered.lean` and `DropFirstArm.lean` is
line 25, `if ((op &&& 0x4#3) == 0x4#3) then` against `if false then`.
The emitted `Ordered.v` keeps `3'b1??`, `3'b?1?`, `3'b??1` for `first`.
It keeps `3'b1??`, `3'b001` for `r` and `3'b01?`, `3'b001` for `t`.
The emitted Lean keeps all three arms for `r` and `t`.

The smoke, IR9 scope and whitespace checks passed.

An earlier draft of the invalid-design test required the source line in
the SpinalHDL error. It failed on release because the location is `???`.
The final test records that text and does not require a location.

## Limits

- The test covers 3-bit Bits selectors, two-state simulation and the
  listed fixtures. It does not prove general compiler correctness.
- The `SignalKey` row pins a conservative refusal: the RTL is correct
  there, but the emitter refuses. A later change that accepts it must
  update this test and show Lean and RTL agreement.
- `RepeatedKey` records SpinalHDL behavior only. Its error has no source
  location (`???`). That is outside the emitter.
- No register switch, enum selector, one-hot `parallel_case` path or
  UInt or SInt selector is tested here. StrictnessSpec already refuses
  the register form of the omitted label.
- This is a focused replay. The combined full matrix belongs to integration.

## Integration

An independent Claude Opus 5.5 adversarial review accepted
`21f1f587d260d53235a25e0e3a0c0b0803155075`. The reviewer ran SwitchSpec on
both builds with Scala 2.13.14 and 2.12.18: 4 of 4 tests passed on each of
the four builds. The reviewer confirmed that the `casez` omits the label
that `q` needs for `op` 6 and 7. A compiled Lean mutant changed exactly 32
of 64 vectors. Removal of the emitter guard and a reversed arm priority
were each detected.

The integrator confirmed that the diff from `c8e28f8f6` stays inside the
paths of `show IR9`. Main changed no file of these paths after `c8e28f8f6`.
The integrator merged the commit with `--no-ff` as
`7b6ac4eebe8b9fb2f6976a1e2acddd3bf4d42779` on `043a72bfd`, with no
conflict. Its Git tree is `2fb528929e99d0b6563e920d5610d5a0ef442bcf`. The paths of `show IR9` in the
merge are byte-identical to the reviewed commit. The merge changes no
other file.

The runs below used a `git archive` of main at
`86c050a62c039f15330ff2322f1761bb3372536d`, in a directory that is not
below a Git checkout. That tree contains the IR8, IR9 and P5tEnable merges
on `b7610b3ae`.

| Build | Scala | Tests | Passed | Failed |
|---|---|---|---:|---:|
| SpinalHDL 1.15.0 | 2.13.14 | all suites | 217 | 0 |
| This fork, no Git | 2.13.14 | all suites | 217 | 0 |
| SpinalHDL 1.15.0 | 2.12.18 | all suites | 217 | 0 |
| This fork, no Git | 2.12.18 | all suites | 217 | 0 |

Each run completed 30 suites and skipped no test. The 217 tests are the
208 tests of the previous integration at `b7610b3ae`, the 5 ShiftSpec tests
of IR8 and the 4 SwitchSpec tests of IR9. Each run printed the IR8 line
`mutant line 14 rejected by verilator (1), iverilog (2), yosys (1)` and the
IR9 line `first for op = 4..7: Lean and RTL 1,1,1,1, mutant 0,3,2,2`. Each
run also printed the IR7 mutant lines and reported 768 and 2048 differing
vectors for the two N5m capture mutants.

Smoke on Python 3.15.2 and 3.11.18, the planner check and `git diff
--check` passed on the merged tree. Logs and XML reports are in the
workspace directory
`.spinallean-paused-20261216/evidence/ir8-ir9-p5tenable-merged/`. They are
not in this fork.

Each run printed the IR9 lines `RTL q for op = 1,1,2,2,1,1,2,2; source q =
1,1,2,2,1,1,1,1`, both refusals at `SwitchSpec.scala:22` and `:32`, and the
SpinalHDL error for the repeated key, as in
[Observations](#observations).

The fault test is part of SwitchSpec and passed in each run. The
[limits](#limits) still apply. The row covers 3-bit `Bits` selectors and
the listed fixtures under two-state simulation.
