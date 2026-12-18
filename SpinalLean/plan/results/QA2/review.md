# QA2 Verilator memory load and observation

Base `5b5e5cf234b388ac70887d306e9c3e9671efed32`. The test sources are
[MemoryEquivalence.scala](../../../backend/src/test/scala/spinallean/MemoryEquivalence.scala)
and [QA2Spec.scala](../../../backend/src/test/scala/spinallean/QA2Spec.scala).
This is test harness work. No emitter file changes. The emitter still refuses
memories. No Lean model is run, no construct is counted and no RTL
equivalence is claimed.

## Claim

For one memory of a Verilator model, `MemoryEquivalence` loads any supplied
contents and reports every word. For each trace the driver does these steps:

1. It makes a new model, sets the clock low and calls `eval()` once. Initial
   blocks run in this call.
2. It finds the memory through VPI. It refuses the memory if it does not
   have `depth` words, a declared range `[0:depth-1]` and `width`-bit words.
3. It writes word a at VPI index a, calls `eval()` and reads all words back.
4. For each cycle it sets the inputs, calls `eval()` and samples the outputs.
   It raises the clock, calls `eval()` and reads all words. Then it lowers
   the clock and calls `eval()`.

`firstDifference` compares an expected and an observed run in this order:
loaded words, then for each cycle the outputs and the words after the edge.
It returns the trace, the cycle (empty for the loaded state), the signal
(`q` or `word A`) and both values. Runs of different shape are a harness
error, not a difference.

The fault knob `runShifted(traces, 1)` maps address a to index
(a + 1) mod depth. It shifts the load and the observation together. It is
`private[spinallean]`, and only QA2Spec uses it.

## Fixture and hand table

`QA2Fixtures.Fixture(depth, width)` is a SpinalHDL component with
`Mem(Bits(width bits), depth)`, one `readAsync` port and one `write` port.
The write port is on `ClockDomain(clk)`, which has no reset. The spec checks
that the emitted Verilog declares `reg [7:0] words [0:3]` for the 4 by 8-bit
case, `[1:0]` words for 4 by 2 bits and `[64:0] words [0:4]` for 5 by 65 bits.

The known trace starts from words `0a 1b 2c 3d`. The inputs are
readAddress, writeEnable, writeAddress and writeData. The output `q` is
sampled before the edge. The words are read after the edge. All values are
hexadecimal.

| Cycle | Inputs | Purpose | q | Words after the edge |
|---:|---|---|---|---|
| load | | | | 0a 1b 2c 3d |
| 0 | 0 0 0 00 | Read word 0 | 0a | 0a 1b 2c 3d |
| 1 | 3 1 1 f0 | Read word 3, write word 1 | 3d | 0a f0 2c 3d |
| 2 | 1 0 2 77 | Read the new word 1, disabled write | f0 | 0a f0 2c 3d |
| 3 | 2 1 2 55 | Read word 2 while it is written | 2c | 0a f0 55 3d |
| 4 | 2 1 0 ff | Read the new word 2, write word 0 | 55 | ff f0 55 3d |
| 5 | 0 0 3 99 | Read the new word 0, disabled write | ff | ff f0 55 3d |

The spec holds this table as literals. A five-line Scala model (read, then
commit an enabled write) gives the expected runs for the other states. The
spec first checks that this model gives the hand table.

## Tests

| Test | Builds | States | Expected result |
|---|---|---|---|
| Known trace | 4 by 8 | 1 | Equal to the hand table |
| All small states | 4 by 2 | 256 (all) | Loaded words equal to the supplied words, and runs equal to the model. Each trace reads every address, then writes `w0 xor 3` to word 3 while it reads word 3 |
| Seeded wide states | 5 by 65 | 32 | As above. 4 boundary states (all zero, all one, one-hot bits 64 to 60, alternating all one and zero) and 28 states from seed `0x0a2` with `Equivalence.value`. Each trace reads every address, writes one word and reads it again |
| Shift, known trace | reuse | 1 | See Fault |
| Shift, all small states | reuse | 256 | See Fault |
| Shape refusals | 2 SpinalHDL, 1 hand-written | | `memory words has 4 words, expected 5`, `memory words has 8-bit words, expected 9` and `memory words has left bound 3, expected 0` for `reg [7:0] words [3:0]` |
| Initial block | 1 hand-written | 1 | An initial block sets every word to `99`. The loaded words `0a 1b 2c 3d` replace them, both in the readback and through the read port |

## Fault

The named fault shifts the state by one address. With `runShifted(..., 1)`
the RTL holds `3d 0a 1b 2c` for the known trace. The readback shifts in the
same way, so it returns `0a 1b 2c 3d` and the loaded state matches. The
first difference is `Difference(0, Some(0), "q", 0x0a, 0x3d)`: the first
port read returns the word meant for address 3. The test requires this exact
value.

Over all 256 small states, every state is rejected. The loaded words always
match. For the 252 states with at least two different words, the first
difference is `q` in cycles 0 to 3. A rotation does not change the 4
constant states. For them the first difference is in cycle 4: the port write
lands at address 3, and the shifted observation reports it at address 2. The
test requires `Difference(0, Some(4), "word 2", v, v xor 3)` for v = 0 to 3.
Thus the round trip alone cannot detect a symmetric shift. The port reads and
the port write detect it.

A second control loads the rotated words `3d 0a 1b 2c` with no fault. The
first difference is then `Difference(0, None, "word 0", 0x0a, 0x3d)`, in the
loaded state.

### Source mutation replay

The fault was also put into the ordinary path. In a temporary edit,
`run` called `execute(traces, 1)`. On SpinalHDL 1.15.0 and Scala 2.13.14,
4 tests failed and 3 passed:

- Known trace: `Some(Difference(0, Some(0), "q", 10, 61))` (0x0a and 0x3d).
- All small states: `Some(Difference(0, Some(4), "word 2", 0, 3))`, the
  all-zero state at trace 0.
- Seeded wide states: `Some(Difference(0, Some(5), "word 0", 13140976806148984315, 0))`,
  a moved write in the all-zero state.
- Initial block: the port reads gave `3d 0a 1b 2c` instead of `0a 1b 2c 3d`.

The two shift tests passed. `runShifted` sets the shift itself, and the
rotated control still fails first at loaded word 0. The shape refusals
passed because the driver checks the shape before it uses an address. The file was
then restored from a copy and compared with `cmp`.

## Reproduction

Run from the fork root in Bash with JDK 21, sbt, Verilator 5, a C++
compiler and Python 3.11 or later. Each build goes to its own directory under
`SpinalLean/backend/target/lean-tests/QA2-*/`. The driver refuses a
directory that already has `obj-memory`, and `TestRun.config` empties the
directory first.

```sh
set -e
base=5b5e5cf234b388ac70887d306e9c3e9671efed32
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope QA2 --base "$base"
git diff --check "$base"
scripts/with-lock.sh boom bash -ec '
root="$PWD"
cd SpinalLean/backend
tests="testOnly spinallean.QA2Spec"
unset RVW_SPINAL_SOURCE
sbt -batch "++2.13.14!" "$tests" "++2.12.18!" "$tests"
export RVW_SPINAL_SOURCE="$root"
sbt -batch "++2.13.14!" "$tests" "++2.12.18!" "$tests"
'
```

To replay the source mutation, change `execute(traces, 0)` to
`execute(traces, 1)` in `Simulation.run`, run the release line for Scala
2.13.14 only, and restore the file.

## Observed results

The host was macOS 27.2.1 on arm64. The tools were Temurin 21.0.13,
sbt 1.10.7, Verilator 5.049 devel rev v5.048-26-g25d4827bd (mod), Apple
clang 21.0.0 and Python 3.15.2.

| SpinalHDL | Scala | QA2Spec |
|---|---|---|
| Release 1.15.0 | 2.13.14 | 7 passed, 0 failed |
| Release 1.15.0 | 2.12.18 | 7 passed, 0 failed |
| This fork (`RVW_SPINAL_SOURCE`) | 2.13.14 | 7 passed, 0 failed |
| This fork (`RVW_SPINAL_SOURCE`) | 2.12.18 | 7 passed, 0 failed |

Smoke, scope and whitespace checks passed. No compiler warning named a QA2
source. The full backend suite was not run. Run it on the combined tree at
integration.

Two problems in drafts were found and fixed before these runs:

- On Scala 2.12 the name `Port` resolved to the package alias
  `spinallean.Port`, not to the wildcard import. The harness type is now
  `MemoryEquivalence.Pin`.
- The driver first wrote its diagnostic to stdout and stderr. The
  `Equivalence.run` logger appends both streams to one `StringBuilder` from
  two threads, and one run lost the message with an
  `ArrayIndexOutOfBoundsException` in the reader thread. The driver now
  writes diagnostics to stdout only. The shared `Equivalence.run` is not in
  the QA2 paths and is unchanged.

## Limits

- Verilator only, two-state, one memory per build, one rising-edge clock
  that starts low. Inputs and outputs must be top-level ports. Outputs are
  sampled only before the edge.
- The harness relies on `--vpi --public-flat-rw`. A VPI write after the
  first `eval()` was seen by the next `eval()` on this Verilator version.
  The tests check this through the port reads, not in general.
- Address a is the declared index a. Only `[0:depth-1]` is accepted, which
  is the range SpinalHDL emits.
- The traces never read or write outside the depth. The 5-word fixture has
  3 address bits, and addresses 5 to 7 were not driven.
- The harness does not compare with Lean. MEM2 to MEM4 must add the Lean
  side and their own memory semantics. The read-before-write row in cycle 3
  shows what Verilator did for this fixture. It does not fix a policy for
  `readUnderWrite`.
- Masks, several ports, several clocks, technology attributes and
  power-on values other than a plain initial block were not tested.

## Temporary outputs

The builds are under `SpinalLean/backend/target/lean-tests/QA2-*`, which
git ignores. Logs were in the session scratch directory and are not in the
fork.
