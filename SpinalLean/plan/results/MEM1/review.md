# MEM1 memory shape and contents

Base `62f6edf00c244a213f2dc50ba99076093231d15e`.

[Memory.scala](../../../../core/src/main/scala/spinal/core/internals/lean/Memory.scala)
represents the exact depth and word width of one `Mem`, and any supplied
contents. [MEM1Spec.scala](../../../backend/src/test/scala/spinallean/MEM1Spec.scala)
checks it. The helper is `private[lean]` and no emitter code calls it.
`LeanModel.scala` is unchanged, although the row permits an edit.

## Claim and assumptions

- `MemoryDescriptor.of` copies `wordCount` and `width` from a `Mem` in the
  checked graph, just before `PhaseVerilog`. It never derives the depth from
  the address width.
- The Lean type is `_root_.Vector (BitVec width) depth`. Each value is one
  possible contents, so a contents argument is arbitrary.
- `MemoryContents` holds exactly one word per address, word 0 first. Each word
  is the unsigned value of its raw bits. It refuses a wrong word count, a word
  that does not fit, and a read outside the depth.
- `of` refuses an empty memory, declared initial contents and `randBoot`.
  The diagnostic names the construct, the path, the memory and the source
  line of the `Mem`. The second and third refusals prevent silent loss of a
  power-on value.
- `randBoot` leaves `initialContent` empty and adds only the `randomBoot`
  tag. The Verilog emitter then writes an `initial` block that sets every
  word to all ones. The refusal is `power-on value`, the construct name that
  `Clocking.scala` uses for a register with `randBoot`.

## Hand check

The fixture has a 2-bit address and three 8-bit words.

| Address | Word | Result |
|---:|---|---|
| 0 | `00` | Read back |
| 1 | `a5` | Read back |
| 2 | `ff` | Read back |
| 3 | none | `address 3 is outside a memory of 3 words` |

The emitted Verilog declares `reg [7:0] words [0:2]`. This checks the depth
against the SpinalHDL printer, not against the helper.

| Declared depth | Word width | Address values |
|---:|---:|---:|
| 1 | 1 | 1 |
| 2 | 32 | 2 |
| 4 | 64 | 4 |
| 5 | 65 | 8 |
| 1025 | 5 (bundle of 1 and 4 bits) | 2048 |

## Observed results

`MEM1Spec` (8 tests) and `StrictnessSpec` (33 tests) passed on SpinalHDL
1.15.0 and on this checkout. Each build ran on Scala 2.13.14 and 2.12.18.
The tools were Temurin 21.0.13, sbt 1.10.7 and Lean 4.36.0.

- Lean evaluated and returned all 64 contents of a 3 by 2-bit memory, the table
  above, a single bit, and five 65-bit words with boundary values.
- Lean proved `m = #v[m[0], m[1], m[2]]` and `m[3]? = none` for every `m` of
  the three-word type. The proofs use only `propext` and `Quot.sound`.
- A local variable named `Vector` does not capture the generated type.
- Memories remain refused by the emitter, as `StrictnessSpec` checks.
- `Mem(Bits(8 bits), 3).randBoot()` is refused with
  `power-on value in unnamed: memory words: an initial block in the RTL sets
  every word to all ones at MEM1Spec.scala:58`. The same test finds the
  `initial` loop over 3 words with `words[verilogIndex] = -1` in the RTL.

## Random boot replay

An independent review found that `of` accepted a `randBoot` memory and
returned its shape. The RTL of that memory has an `initial` block. The new
test was first run without the `hasTag(randomBoot)` check in a disposable
copy of `Memory.scala`. On SpinalHDL 1.15.0 and Scala 2.13.14 it failed with
`Expected exception ... UnsupportedDesignException to be thrown, but no
exception was thrown (MEM1Spec.scala:143)`. The other 7 tests passed. With
the check restored, all four runs in the reproduction below passed.

The smoke, scope and whitespace checks passed.

## Fault

The spec replaces the depth by `1 << addressWidth`. The table check then fails
with `a three-word memory has 4 accessible words`. Lean independently rejects
the three-word theorem for the rounded type, the read `m[3]` with the open goal
`3 < 3`, and a fourth word in a three-word literal.

For the replay, the same fault went into a disposable copy of `Memory.scala`.
`MemoryDescriptor(mem.wordCount, mem.width)` became
`MemoryDescriptor(1 << mem.addressWidth, mem.width)`. On SpinalHDL 1.15.0 and
Scala 2.13.14, two tests failed and five passed. The first failure was the
message above. The second showed depth 5 as 8 and depth 1025 as 2048.

## Reproduction

Run from the fork root with JDK 21, sbt, elan and Python 3.11 or later. The
fixtures use no random inputs.

```bash
python3 -B scripts/spinallean-smoke.py
scripts/with-lock.sh boom bash -ec '
root="$PWD"
cd SpinalLean/backend
tests="testOnly spinallean.MEM1Spec spinallean.StrictnessSpec"
unset RVW_SPINAL_SOURCE
sbt -batch "++2.13.14!" "$tests" "++2.12.18!" "$tests"
export RVW_SPINAL_SOURCE="$root"
sbt -batch "++2.13.14!" "$tests" "++2.12.18!" "$tests"
'
base=62f6edf00c244a213f2dc50ba99076093231d15e
python3 -B scripts/spinallean_tasks.py scope MEM1 --base "$base"
git diff --check "$base"
```

## Limits and notes for later rows

- This is a unit check. It enables no translation, counts no construct and
  claims no RTL equivalence. The full backend suites were not run here.
- The helper gives address 3 no meaning. It does not say what the RTL returns
  for it. MEM2 must decide that before it accepts such a read.
- It models no port, write, mask, collision, clock or technology attribute.
- It checks only the `randomBoot` tag and `initialContent`. Other tags that
  change the power-on value of a memory are not known here. With
  `SpinalConfig.noRandBoot`, `randBoot` adds no tag and the RTL has no
  `initial` block, so `of` accepts the memory.
- SpinalHDL changes some memories before the translation point. By default
  `PhaseMemBlackboxing` turns a one-word memory into a register. The fixtures
  for zero and one word call `preventAsBlackBox()` to keep the `Mem`.
  Simplification removes every zero-width memory, so `of` has no such refusal.
  The descriptor constructor still rejects width zero.
- MEMA can build a `MemoryDescriptor` directly for a ROM. It must then bind
  the declared contents itself.
- A contents literal has one term per word. Its cost for large memories was
  not measured.
- `Vector` is not in the reserved names of `LeanModel.scala`. The `_root_`
  prefix makes that unnecessary for the type.

## Integration

An independent Claude Opus 5.5 reviewer accepted commit
`88500bcbd6ed50ff4eee37bf066c4be82255da1c`. The reviewer ran the 41
focused tests, MEM1Spec (8) and StrictnessSpec (33), on both builds with
Scala 2.13.14 and 2.12.18. All passed. Without the `randBoot` check, the
new test failed exactly as above on both builds with Scala 2.13.14. The
reviewer confirmed the `noRandBoot` exception. An earlier full run of
185 tests on each build predates the `randBoot` fix and the IR4 and IR5
merges, so it does not count for this revision. MEM1 changes no emitter
support.

The integrator verified that the diff from `62f6edf00` stays inside the
paths of `show MEM1`. `LeanModel.scala` is unchanged. The integrator
merged it as `b9ebbc8cbf1c6d4865b9d13a291c82b99cd9530b` on `eb25c054e`.
`Memory.scala`, MEM1Spec and this record in the merge are byte-identical
to the reviewed commit.

The integrator ran the full backend suite on a `git archive` of main at
`b9ebbc8cb`, Git tree `66a70f61f4f621200df543e1116a20ded878afa3`. This
tree contains the IR4 and IR5 merges and the 21 reserved names. Later
commits change no Scala, build or backend file.

| Build | Scala | Passed | Failed |
|---|---|---:|---:|
| SpinalHDL 1.15.0 | 2.13.14 | 195 | 0 |
| This fork | 2.13.14 | 195 | 0 |

Each run had MEM1Spec 8, StrictnessSpec 33, NamesSpec 6 and
ProvenanceSpec 3 tests, with no failure. Both runs reported 768 and 2048
differing vectors for the two capture mutants. The 195 tests are the 187
tests of the IR4 and IR5 review plus the 8 MEM1 tests. The fork build ran
from a local commit of the archive with the same files on disk. Logs and
XML reports are in the workspace directory
`.spinallean-paused-20261216/evidence/p5j-v8-mem1-merged/`. They are not
in this fork.

These are the first full-suite results on a tree that contains the final
IR4 and IR5 code. They replace the older stored patch, which held a
NamesSpec from before the split. Nobody ran the full backend suite on
Scala 2.12.18 for this revision. The integrator did not repeat the
`randBoot` or depth faults.
