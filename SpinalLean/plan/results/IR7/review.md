# IR7 last assignment wins

Base `c8e28f8f6199783a539ef868effc2a2721f364ae`. The change adds
[PrioritySpec.scala](../../../backend/src/test/scala/spinallean/PrioritySpec.scala)
and this record. It leaves the compiler unchanged.

## Claim and fault

For this combinational fixture, the emitted Lean and Verilog must give the
expected raw bits at both outputs for 16 input vectors. The vectors are all
eight values of the conditions `a`, `b` and `c`, each with data `x=0xa5`
and `x=0x3c`. The test checks port names, widths and result counts. It
uses a fixed hexadecimal table that is independent of the generated
expressions. There is no random seed.

`full` has only full writes. Each nesting level overwrites the previous
value. `part` mixes full writes and partial writes:

1. `part := x`.
2. If `a`: `part := 0x00`. If also `b`: `part(7 downto 2) := 0x2a`, then
   `part(5 downto 0) := 0x15`. Bits 5 to 2 overlap. If also `c`:
   `part(3) := True`.
3. If not `a`: if `b`, `part(7 downto 4) := 0x6`. Then if `c`,
   `part := 0xc3`. This is a full write after a partial write.
4. If `c`: `part(1 downto 0) := 0`. This is a partial write after a full
   write, at the outer level.

| a | b | c | `full` (x=a5) | `part` (x=a5) | `full` (x=3c) | `part` (x=3c) |
|---|---|---|---|---|---|---|
| 0 | 0 | 0 | `10` | `a5` | `10` | `3c` |
| 0 | 1 | 0 | `10` | `65` | `10` | `6c` |
| 0 | 0 | 1 | `40` | `c0` | `40` | `c0` |
| 0 | 1 | 1 | `40` | `c0` | `40` | `c0` |
| 1 | 0 | 0 | `20` | `0` | `20` | `0` |
| 1 | 1 | 0 | `a5` | `95` | `3c` | `95` |
| 1 | 0 | 1 | `20` | `0` | `20` | `0` |
| 1 | 1 | 1 | `30` | `9c` | `30` | `9c` |

With `a=b=1`, the writes give `0x00`, then `0xa8`, then `0x95`. The second
slice write wins on bits 5 to 2. With `c=1`, bit 3 gives `0x9d`, and the
outer write clears bits 1 and 0 to give `0x9c`.

`SpinalLean.generate` emits one v1 pair. The test compiles and runs the
original Lean and runs the emitted Verilog in Verilator. In a separate
Lean file, `SwappedSlices.lean`, it exchanges the two adjacent lines that
hold the overlapping writes:

```text
let v' : BitVec 8 := (0x2a#6 ++ v'.extractLsb' 0 2 : BitVec 8)
let v' : BitVec 8 := (v'.extractLsb' 6 2 ++ 0x15#6 : BitVec 8)
```

The test requires that each line occurs once, that the lines are adjacent
and that both lines start with `let v'`. It does not check that both
bindings are in the same scope. The changed model
must compile. It must change exactly the four rows with `a=b=1`, and only
`part`. There the first write wins on bits 5 to 2, which gives `0xa9`, or
`0xa8` when `c=1`. Each of these values must differ from the Verilator
result. A failure for another reason, for example a compile error or a
different set of changed rows, fails the test.

## Replay

Run from the fork root in Bash with the tools on PATH and the backend
Lean toolchain installed. The recorded host used macOS arm64, Temurin
21.0.13, sbt 1.10.7, Lean 4.36.0, Verilator 5.049 devel
`v5.048-26-g25d4827bd (mod)` and Python 3.15.2. Use the lock script of
your installation in place of `scripts/with-lock.sh`.

```bash
set -e
python3 -B scripts/spinallean_tasks.py show IR7
(
  unset RVW_SPINAL_SOURCE
  cd SpinalLean/backend
  ../../scripts/with-lock.sh boom sbt -J-Djava.net.preferIPv4Stack=true -batch \
    '++2.13.14!' 'testOnly spinallean.PrioritySpec' \
    '++2.12.18!' 'testOnly spinallean.PrioritySpec'
)
(
  export RVW_SPINAL_SOURCE="$PWD"
  cd SpinalLean/backend
  ../../scripts/with-lock.sh boom sbt -J-Djava.net.preferIPv4Stack=true -batch \
    '++2.13.14!' 'testOnly spinallean.PrioritySpec' \
    '++2.12.18!' 'testOnly spinallean.PrioritySpec'
)
base=c8e28f8f6199783a539ef868effc2a2721f364ae
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope IR7 --base "$base"
git diff --check "$base"
```

For the emit suite, replace `'testOnly spinallean.PrioritySpec'` with
`test` in both commands.

Each run replaces `SpinalLean/backend/target/lean-tests/ir7-priority/`.
Inspect `NestedWrites.lean`, `NestedWrites.v` and `SwappedSlices.lean`
there before another run.

## Observations

SpinalHDL 1.15.0 and the source checkout at the base revision each
passed on Scala 2.13.14 and 2.12.18. Each focused run executed one test.
Lean and Verilator each matched all 32 expected values. The changed Lean
output agreed with the original on the other 12 rows. The test reported

```text
part with a=1 b=1 c=0: Lean and RTL 0x95, mutant 0xa9
part with a=1 b=1 c=1: Lean and RTL 0x9c, mutant 0xa8
```

The emit suite (`test`) ran on the same four builds at the base revision
plus this change. Each build completed 27 suites and 196 tests with no
failure, including PrioritySpec. A full run took about five minutes per
build after it got the lock. These runs are not a combined replay. The
integrator must run the suite again on the combined tree.

The smoke, IR7 scope and whitespace checks passed.

## Limits

- The test covers one fixture under two-state simulation. It does not
  prove general compiler correctness.
- All targets are `Bits`. Fixed slices and a fixed bit are written.
  Floating (dynamic index) writes, `switch` scopes, registers and
  `UInt` or `SInt` targets are not covered by this row.
- The fault changes the emitted Lean text, not the translator. A
  translator that reorders writes in another way can need another
  fixture.
- The RTL side is the Verilog that SpinalHDL emits for the same
  elaboration. It is not an independent model. The table is the
  independent oracle.

## Integration

An independent Claude Opus 5.5 adversarial review accepted
`ab4180c428bcae23850391c3919fb868eeb1b6e8`. The reviewer ran PrioritySpec
on both builds with Scala 2.13.14 and 2.12.18. Lean and Verilator matched
all 16 vectors on each run, and the fault changed 4 rows.

The integrator confirmed that the diff from `c8e28f8f6` stays inside the
paths of `show IR7`. Main changed no file of these paths after `c8e28f8f6`.
The integrator merged the commit as
`ad8fc3b101d337f0fea4d6bdeab010696765ba5c` on `0eb9a59d9`, with no
conflict. Its Git tree is `bb95c9e6dabc827553f982a8316b2469c8783b7e`. The paths of `show IR7` in the
merge are byte-identical to the reviewed commit. The merge changes no
other file.

The text correction at `c76ad189e` states that the test checks adjacency of
the swapped writes, not their scope.

The runs below used a `git archive` of main at
`5b5e5cf234b388ac70887d306e9c3e9671efed32`, in a directory that is not
below a Git checkout. That tree contains the B0, IP1, V10, IR7 and P5tConfig
merges and the text corrections at `c76ad189e`.

| Build | Scala | Tests | Passed | Failed |
|---|---|---|---:|---:|
| SpinalHDL 1.15.0 | 2.13.14 | all suites | 208 | 0 |
| This fork, no Git | 2.13.14 | all suites | 208 | 0 |
| SpinalHDL 1.15.0 | 2.12.18 | all suites | 208 | 0 |
| This fork, no Git | 2.12.18 | all suites | 208 | 0 |

Each run completed 28 suites and skipped no test. The 208 tests are the
207 tests of the N5m integration plus the IR7 PrioritySpec test. Each run
printed the IR7 mutant lines `part with a=1 b=1 c=0: Lean and RTL 0x95,
mutant 0xa9` and `part with a=1 b=1 c=1: Lean and RTL 0x9c, mutant 0xa8`.
Each run reported 768 and 2048 differing vectors for the two N5m capture
mutants. The B0 unit tests ran on the same archive with `B0_BORB` set to a
bare fetch of the pin: 36 of 36 passed on Python 3.15.2 and on Python
3.11.18.

Smoke, the planner check and `git diff --check` passed on the merged tree.
Logs and XML reports are in the workspace directory
`.spinallean-paused-20261216/evidence/b0-ip1-v10-ir7-p5tconfig-merged/`. They are not in this fork.

The integrator did not repeat the fault. The [limits](#limits) still
apply. The row covers one `Bits` fixture under two-state simulation.
