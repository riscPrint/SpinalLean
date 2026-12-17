# IR6 literal widths

Base `4bd1b4c1dcc514f080264b2636fc7b31b489bc3b`. The change adds
[LiteralSpec.scala](../../../backend/src/test/scala/spinallean/LiteralSpec.scala)
and this record. It leaves the compiler unchanged.

## Claim and fault

For this combinational fixture, the emitted Lean and Verilog must give the
expected raw bits at all 25 outputs for both values of the only input,
`negative`. The test checks port names, widths and result counts. It uses
a fixed hexadecimal table independent of the generated expressions.
There is no random seed.

| Literal width | Extended width | Negative SInt after extension | UInt after extension |
|---:|---:|---|---|
| 1 | 31 | `7fffffff` | `1` |
| 31 | 32 | `c0000001` | `40000001` |
| 32 | 64 | `ffffffff80000001` | `80000001` |
| 64 | 65 | `18000000000000001` | `8000000000000001` |
| 65 | 66 | `30000000000000001` | `10000000000000001` |

With `negative=0`, each signed output uses the largest nonnegative
value of the literal width. At width one this is zero. The three
truncation outputs per width keep the low bits of 68-bit literals.
Bits and UInt use `0xb89abcdefc1234567`. SInt uses
`-0x5123456789abcdef0`, with raw bits `0xaedcba98765432110`.

`SpinalLean.generate` emits one v1 pair. The test compiles and runs the
original Lean and runs the emitted Verilog in Verilator. In a separate
Lean file it changes the single occurrence of
`(0x80000001#32).signExtend 64` to `(0x80000001#32).setWidth 64`.
Bit 31 is one. The RTL replicates that bit 32 times. Logical extension
instead clears bits 63 through 32. The modified file must compile and
change exactly one of the 50 results.

## Replay

Run from the fork root in Bash with the tools on PATH and the backend
Lean toolchain installed. The recorded host used macOS arm64, Temurin
21.0.13, sbt 1.10.7, Lean 4.36.0, Verilator 5.049 devel
`v5.048-26-g25d4827bd (mod)` and Python 3.15.2.

```bash
set -e
python3 -B scripts/spinallean_tasks.py show IR6
(
  unset RVW_SPINAL_SOURCE
  cd SpinalLean/backend
  ../../scripts/with-lock.sh boom sbt -J-Djava.net.preferIPv4Stack=true -batch \
    '++2.13.14!' 'testOnly spinallean.LiteralSpec' \
    '++2.12.18!' 'testOnly spinallean.LiteralSpec'
)
(
  export RVW_SPINAL_SOURCE="$PWD"
  cd SpinalLean/backend
  ../../scripts/with-lock.sh boom sbt -J-Djava.net.preferIPv4Stack=true -batch \
    '++2.13.14!' 'testOnly spinallean.LiteralSpec' \
    '++2.12.18!' 'testOnly spinallean.LiteralSpec'
)
base=4bd1b4c1dcc514f080264b2636fc7b31b489bc3b
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope IR6 --base "$base"
git diff --check "$base"
```

Each run replaces `SpinalLean/backend/target/lean-tests/ir6-literals/`.
Inspect `LiteralWidths.lean`, `LiteralWidths.v` and `ZeroExtended.lean`
there before another run.

## Observations

SpinalHDL 1.15.0 and the source checkout at the base revision each
passed on Scala 2.13.14 and 2.12.18. Each run executed one test.
Lean and Verilator each matched all 50 expected values. The modified
Lean output agreed with the original on the other 49 values.
The test reported

```text
signed32 with negative=1: Lean and RTL 0xffffffff80000001, mutant 0x80000001
```

The smoke, IR6 scope and whitespace checks passed.

This tests the listed literals under two-state simulation. It does not
prove general compiler correctness.

See the [combined backend replay](../IR3/review.md#combined-replay).
