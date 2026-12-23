# QA2 Verilator memory load and observation

Base `5b5e5cf234b388ac70887d306e9c3e9671efed32`. The first version was commit
`894702895`. The [SL-A5 fixes](#sl-a5-fixes) follow it. The test sources are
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
2. It checks the ports and the memory through VPI. The clock must be a 1-bit
   input. Each input pin must be an input of the top module, and each output
   pin an output, with exactly the declared width. The memory must be an
   unpacked array (`vpiRegArray`) with `depth` words and a declared range
   `[0:depth-1]`. Each word must be a `vpiReg` or `vpiBitVar` of `width`
   bits. A `static_assert` per pin also checks the size of the C++ member
   that the driver writes or prints.
3. It writes word a at VPI index a, calls `eval()` and reads all words back.
4. For each cycle it sets the inputs, calls `eval()` and samples the outputs.
   It raises the clock, calls `eval()` and reads all words. Then it lowers
   the clock and calls `eval()`.

`firstDifference` compares an expected and an observed run in this order:
loaded words, then for each cycle the outputs and the words after the edge.
It returns the trace, the cycle (empty for the loaded state), the signal
(`q` or `word A`) and both values. Runs of different shape are a harness
error, not a difference. An observed output or word that does not fit its
width is also a harness error.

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
| Pin refusals | 3 runs, 1 failed build, all 4 by 2 | | `port readAddress has 2 bits, expected 8`, `port q has 2 bits, expected 1`, `port writeData is not an output (VPI direction 1)`, and a build that stops at `port writeData: storage does not match 65 bits` |
| Value fit | reuse | | `decode` accepts a fitting row and refuses `output q does not fit in 2 bits: 255`, `word 2 ... 4` and `loaded word 1 ... 7` |
| Array type | 3 hand-written | 1 | `reg [0:3] words` is refused with `has VPI type 48, expected an unpacked array (vpiRegArray 116)`. `[0:3][0:1]` is refused with `has 8 words, expected 4`. `[0:3][0:0]` is refused with `has a word of VPI type 116 at index 0`. Positive control: `reg words [0:3]` loads `1 0 1 1` and reads it through the port |
| Depth 5, addresses 5 to 7 | 5 by 8 | 1 | Equal to the Verilator observation table below. The reference model refuses reads of 5 and 7 and an enabled write to 6 |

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

The fault was also put into the ordinary path. This replay ran on the
seven-test QA2Spec of `894702895`, before the SL-A5 fixes. It was not
repeated on the current 11 tests. In a temporary edit, `run` called
`execute(traces, 1)`. On SpinalHDL 1.15.0 and Scala 2.13.14, 4 of the 7
tests failed and 3 passed:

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

## SL-A5 fixes

The QA2 review accepted the claims above. The A5 probes of that review then
found three gaps. Each gap now has a regression test in QA2Spec. The
original tests are unchanged and are the positive controls.

### Reproduction of the gaps on `894702895`

The reviewer's probe spec `QA2A5Spec` ran on Scala 2.13.14 with SpinalHDL
1.15.0. These are its recorded results:

- Pin widths were not checked. `Fixture(4, 2)` has 2-bit addresses,
  2-bit writeData and a 2-bit q. Pins of 8, 1, 8 and 8 bits and a 1-bit q
  were accepted. The first read gave `q = 3` for the 1-bit q. A write of
  0xff put the high bits into the C++ storage of word 0. The VPI readback
  masked word 0 to 3, but q, printed from its whole C++ member, gave 255.
  Address inputs 5 and 6, which do not fit 2 bits, also reached the model.
- A packed vector passed the shape check. `reg [0:3] words` has
  `vpiSize` 4, range `[0:3]` and 1-bit selects, so it passed as
  `Memory("words", 4, 1)`. The driver did not check the VPI type. The
  mutation table shows that only the new type check refuses it.
- Addresses 5 to 7 of the depth 5 fixture were not exercised. Verilator
  returned 0 for reads there and changed no word for writes there. The
  QA2 reference model then failed with
  `IndexOutOfBoundsException: 5 is out of bounds (min 0, max 4)`.

### Changes

- `MemoryEquivalence.compile` adds a `static_assert` for each pin. It
  checks that the C++ member has the storage of the declared width (1, 2,
  4 or 8 bytes, or 4 bytes per 32 bits above 64). A mismatch stops the
  build.
- For each new model the driver looks up `TOP.<top>.<pin>` through VPI. It
  refuses a missing port, an unpacked array, a wrong direction and a width
  other than the declared one. The clock must be a 1-bit input. The ports
  of the wrapper scope `TOP` were not found by `vpi_handle_by_name` on this
  Verilator. The top module scope holds the RTL declaration, with
  `VLVD_IN` or `VLVD_OUT` and the declared range.
- The memory must have VPI type `vpiRegArray`. Each word must have type
  `vpiReg` or `vpiBitVar`. The old size and range checks stay.
- `Simulation.decode` parses the driver output. It refuses an output or a
  word that does not fit its declared width. Verilator keeps outputs
  within their width, so this is a second line of defense.
- The QA2 reference model checks each address before it indexes. It
  refuses a read at or above the depth, and an enabled write there. A
  disabled write does not use its address, so the model accepts any
  address for it.

### Addresses outside the depth

`Fixture(5, 8)` has 3-bit addresses, so addresses 5, 6 and 7 can be driven.
The test drives them and records what Verilator does. The words start as
`11 22 33 44 55`. q is sampled before the edge.

| Cycle | Inputs | q | Words after the edge |
|---:|---|---|---|
| 0 | 5 1 5 a5 | 00 | 11 22 33 44 55 |
| 1 | 6 1 6 a6 | 00 | 11 22 33 44 55 |
| 2 | 7 1 7 a7 | 00 | 11 22 33 44 55 |
| 3 | 1 1 7 ee | 22 | 11 22 33 44 55 |
| 4 | 7 1 4 a4 | 00 | 11 22 33 44 a4 |
| 5 to 9 | a 0 0 00 for a = 0 to 4 | 11 22 33 44 a4 | 11 22 33 44 a4 |

Cycle 4 is the positive control: an in-range write in the same cycle as an
out-of-range read commits.

Observed behavior: Verilator 5.049, with the harness flags and no
`--x-assign` option, lowered the Spinal read `words[readAddress]` and the
write as follows (condensed from `obj-memory/VFixture_Fixture__0.cpp` of the
Scala 2.12.18 release run). The table records only this version. Another
Verilator version or other flags can lower these addresses differently:

```cpp
vlSelfRef.words_spinal_port0 = ((4U >= (IData)(vlSelfRef.readAddress))
                                 ? vlSelfRef.words[vlSelfRef.readAddress] : 0U);
...
if (VL_LIKELY(((4U >= (IData)(vlSelfRef.writeAddress))))) { /* schedule the write */ }
```

Policy: this table is not a policy. Other tools and hardware can differ:

- Verilog (IEEE 1364-2005, 4-state) gives `x` for a read of an address
  that does not exist. Two-state Verilator cannot show `x`. This review did
  not confirm what IEEE 1364-2005 requires for such a write.
- This review found no SpinalHDL rule for such an address.
- Synthesized hardware can alias the address, return any value or write
  another word.

Bounds for future claims (MEM2, MEM3, MEM4, MEM7 and later rows):

- Claim results only for addresses below the depth, or state and test an
  explicit policy for other addresses. Do not use this table as that
  policy.
- A reference model must check an address before it indexes, as the QA2
  model does. An `IndexOutOfBoundsException` is a harness defect, not a
  difference.
- For a depth that is not a power of two, include out-of-range addresses
  in the stimulus and require a specific refusal or the stated policy.

### Mutations

Each mutation changed one line of the fixed sources in place, ran only the
named test on the release axis and Scala 2.13.14, and then restored the
file from a copy. `cmp` confirmed each restore.

| Mutation (old text, new text) | Test | Observed failure |
|---|---|---|
| `ports(); m = memory();` to `m = memory();` | Pin refusals | No exception at the first refusal: the 8-bit pins on 2-bit ports ran |
| `if (vpi_get(vpiType, m) != vpiRegArray) fail(` to `if (false) fail(` | Array type | No exception for `reg [0:3] words`: it passes the size, range and word checks |
| `out.zip(outputs).foreach` to `out.zip(outputs).take(0).foreach` | Value fit | No exception for `C ff 0 1 2 3` with a 2-bit q |
| Delete the `require` line in the model's `index` | Depth 5 | `IndexOutOfBoundsException` instead of `IllegalArgumentException` for read address 5 |

Each failure is in the test that the mutation targets. No other test ran.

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
2.13.14 only, and restore the file. The recorded 4 failed and 3 passed are
for the seven tests of `894702895`.

To replay an SL-A5 mutation, make one edit from the
[mutation table](#mutations), run the matching line below from
`SpinalLean/backend` under the lock, and restore the file.

```sh
unset RVW_SPINAL_SOURCE
sbt -batch "++2.13.14!" 'testOnly spinallean.QA2Spec -- -z "width or direction"'
sbt -batch "++2.13.14!" 'testOnly spinallean.QA2Spec -- -z "packed vector"'
sbt -batch "++2.13.14!" 'testOnly spinallean.QA2Spec -- -z "does not fit its width"'
sbt -batch "++2.13.14!" 'testOnly spinallean.QA2Spec -- -z "depth 5"'
```

## Observed results

The host was macOS 27.2.1 on arm64. The tools were Temurin 21.0.13,
sbt 1.10.7, Verilator 5.049 devel rev v5.048-26-g25d4827bd (mod), Apple
clang 21.0.0 and Python 3.15.2.

| SpinalHDL | Scala | QA2Spec on `894702895` | QA2Spec with the SL-A5 fixes |
|---|---|---|---|
| Release 1.15.0 | 2.13.14 | 7 passed, 0 failed | 11 passed, 0 failed |
| Release 1.15.0 | 2.12.18 | 7 passed, 0 failed | 11 passed, 0 failed |
| This fork (`RVW_SPINAL_SOURCE`) | 2.13.14 | 7 passed, 0 failed | 11 passed, 0 failed |
| This fork (`RVW_SPINAL_SOURCE`) | 2.12.18 | 7 passed, 0 failed | 11 passed, 0 failed |

The SL-A5 source runs reported `SpinalHDL dev`, git head `894702895`, with
the fixes as uncommitted test changes. Smoke, scope (base `5b5e5cf`) and
whitespace checks passed. No compiler warning named a QA2 source.

Two drafts of the SL-A5 fixes failed and were corrected before these runs.
The first looked up ports as `TOP.<pin>`, and every test failed with
`port clk is missing`. The wrapper scope is not found by that name on this
Verilator, so the driver now uses `TOP.<top>.<pin>`. The second listed
writeData both as an input and as an output in the direction test, which
`compile` refuses as duplicate ports.

The full backend suite was not run. Run it on the combined tree at
integration.

Two problems in drafts of the first version, `894702895`, were found and
fixed before its runs. They are not SL-A5 drafts:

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
  that starts low. Inputs and outputs must be ports of the top module. The
  driver checks their direction and width through VPI. Outputs are sampled
  only before the edge.
- Verilator checks input widths itself (`overWidthError`) only in a
  `VL_DEBUG` build. The harness does not use one, so it relies on its own
  checks: values that fit the pins, and pins that match the ports.
- The VPI type checks name Verilator's types. Another simulator can report
  `vpiMemory` and `vpiMemoryWord` for the same declaration. Such a port of
  the harness must change these checks and test them again.
- The harness relies on `--vpi --public-flat-rw`. A VPI write after the
  first `eval()` was seen by the next `eval()` on this Verilator version.
  The tests check this through the port reads, not in general.
- Address a is the declared index a. Only `[0:depth-1]` is accepted, which
  is the range SpinalHDL emits.
- Not every input of the top module must be listed. `compile` checks and
  the driver sets only the listed pins. The driver never sets or records an
  input that is not listed. This review has no evidence of the values such
  inputs have during a run. Do not assume a value for them, such as 0. A
  claim must list every input that can change its result.
- The harness does not know which inputs are addresses. It passes any input
  that fits its port. For addresses at or above the depth, only the
  Verilator observation in [Addresses outside the depth](#addresses-outside-the-depth)
  is recorded. It is not a policy. The QA2 reference model refuses such
  addresses.
- The harness does not compare with Lean. MEM2 to MEM4 must add the Lean
  side and their own memory semantics. The read-before-write row in cycle 3
  shows what Verilator did for this fixture. It does not fix a policy for
  `readUnderWrite`.
- Masks, several ports, several clocks, technology attributes and
  power-on values other than a plain initial block were not tested.
- The QA2 review measured that `Equivalence.run` can garble lines when a
  command writes much text to both streams. The driver writes only to
  stdout. The storage refusal test looks for its message in the build log,
  which has both streams. A garbled log can make that test fail, but it
  cannot make a refusal pass. `Equivalence.run` is not in the QA2 paths and
  is unchanged here.

## Temporary outputs

The builds are under `SpinalLean/backend/target/lean-tests/QA2-*`, which
git ignores. The SL-A5 run script removed them after the last mutation.
Logs were in the session scratch directory and are not in the fork.

## Integration

The reviewed commit `02a2cc360` (base `5b5e5cf23`) was merged with `--no-ff`
as `6e28c490b629d47ec2ef373285e65a47e8da7f5b` on `2a6e002cb`. The diff from
`2a6e002cb` to the merge is byte-identical to the reviewed diff from
`5b5e5cf23` to `02a2cc360`. The scope check of the reviewed checkout against
`5b5e5cf23` passed; its planner tool and graph files are those of the base.
Before the merge, a fetch showed that `origin/spinallean` was `2a6e002cb` and
contained `8f95b549c`, so the merge is a fast-forward of `origin`.

An independent review accepted the change, including the final wording. It
saw 11 of 11 on each of the four builds and ran its own probes.

The merged tree contains both SL-A5 log fixes: `e7eefc2df` for
`Equivalence.run` and `cdfe88b66` for four more specs. The last item of
[Limits](#limits) and the second draft problem in
[Observed results](#observed-results) are therefore historical:
`Equivalence.run` now appends each line to a `StringBuffer` in one call. The
driver still writes its diagnostics to stdout only.

The integrator ran these checks on a `git archive` of the merge (tree
`23938eefe`), in one `scripts/with-lock.sh boom` job with
`spinal-boom/env.sh`:

| Run | Result |
|---|---|
| Full backend suite, release 1.15.0, Scala 2.13.14 | 238 of 238 passed. QA2Spec 11 of 11 |
| Full backend suite, release 1.15.0, Scala 2.12.18 | 238 of 238 passed. QA2Spec 11 of 11 |
| Full backend suite, source axis (SpinalHDL built from the merge tree), Scala 2.13.14 | 238 of 238 passed. QA2Spec 11 of 11 |
| Full backend suite, source axis, Scala 2.12.18 | 238 of 238 passed. QA2Spec 11 of 11 |

The named fault and its rotated control are tests in QA2Spec, so these runs
include them. No log of these runs has an exception in a logger thread.

The integrator then made each edit of the [mutation table](#mutations) in a
second copy of the merge, ran only the named test on the release axis with
Scala 2.13.14, and restored the file from the merge (`cmp`). Each mutation
failed in its own test, for the reason in the table:

| Mutation | Observed failure |
|---|---|
| `ports(); m = memory();` to `m = memory();` | Pin refusals: no exception was thrown |
| VPI type check to `if (false) fail(` | Array type: no exception was thrown |
| `.take(0)` on the output fit check | Value fit: no exception was thrown |
| Delete the `require` line in the model's `index` | Depth 5: `IndexOutOfBoundsException` instead of `IllegalArgumentException` |

The source mutation `execute(traces, 1)` in `Simulation.run` also ran, on
all 11 tests of the merge. 6 failed and 5 passed. The known trace, all
small states, seeded wide states and initial block tests failed with the
same values as in [Source mutation replay](#source-mutation-replay). The
array type test failed, because the refusal of `[0:3][0:0]` named the word
at index 1, not at index 0. The depth 5 test failed, because the observed
run differed from its table. The two shift tests, the shape refusals, the pin refusals and the
value fit test passed. The recorded 4 failed and 3 passed belong to the
seven tests of `894702895` only. After the mutations, the sources of the
second copy were equal to the merge.

Smoke on Python 3.15.2 and 3.11.18 and `git diff --check` passed on the
merge. Logs and test reports are in the workspace directory
`.spinallean-paused-20261216/evidence/qa2-merged/`. They are not in this fork.

The registration records accepted work, not RTL equivalence. QA2 gives no
emitter support, counts no construct and runs no Lean model. The rows for
addresses 5 to 7 of the depth 5 fixture are an observation of this
Verilator version with the harness flags only. They are not a policy for
other tools, flags or hardware. The harness still sets and records only the
listed inputs. A claim must list every input that can change its result.
The other [limits](#limits) still apply.
