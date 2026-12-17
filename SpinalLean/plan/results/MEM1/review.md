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
