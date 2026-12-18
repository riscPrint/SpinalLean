# IR8 signed literal variable left shift

Base `c8e28f8f6199783a539ef868effc2a2721f364ae`, branch
`t3/implement-ready-ir8`. The change adds
[ShiftSpec.scala](../../../backend/src/test/scala/spinallean/ShiftSpec.scala)
and this record. It leaves the compiler and the backend unchanged.
`IR8Spec.scala` is not used.

## Claim and fault

The fixture is `q := S(-5, 8 bits) << i` with `i` a 3-bit `UInt` and `q`
a 15-bit `SInt`. The spec keeps three facts apart.

1. Compiler behavior. Plain `generateVerilog`, with no Lean backend,
   completes without an error and writes this line 13:
   `assign q = ({{7{8'hfb[7]}},8'hfb} <<< i);`. The source is
   `shiftLeftByUIntImplSigned` in
   `core/src/main/scala/spinal/core/internals/ComponentEmitterVerilog.scala`.
   It sign-extends the left operand with a bit select of the printed
   operand. For a literal this is a select of a number.
2. RTL validity. Three front ends that share no code with SpinalHDL or
   the backend check the file: Verilator `--lint-only -Wno-fatal`,
   Icarus `iverilog -g2005` and Yosys `read_verilog`. Each must exit
   with a nonzero status, say `syntax error`, and give only line 13.
3. Backend refusal. `generateLeanWithVerilog` must throw
   `UnsupportedDesignException` with exactly one problem: construct
   `illegal Verilog`, the detail text `SInt literal << UInt`, and a
   source frame at `ShiftSpec.scala:27`. The target directory must hold
   only the diagnostic manifest, with status `UNSUPPORTED` and the same
   single construct. The guard is the `o.left.isInstanceOf[Literal]` case
   for `Operator.SInt.ShiftLeftByUInt` in `Translator.scala`.

Positive checks:

- The documented workaround puts the literal in a named signal `held`.
  The plain RTL has no literal select and all three tools accept it.
  The paired run writes the same RTL bytes. Lean and Verilator both give
  the hand table for all eight values of `i`:
  `7ffb 7ff6 7fec 7fd8 7fb0 7f60 7ec0 7d80` (raw bits of -5 at 15 bits,
  shifted left by `i`).
- Boundary probe. Three non-literal expression operands, `(a + b)`,
  `-a` and `a.resize(5) ^ S(-3, 5 bits)`, each shifted by a 2-bit `i`.
  SpinalHDL moves each operand into a `_zz_` wire, for example
  `({{3{_zz_sum[3]}},_zz_sum} <<< i)`. All three tools accept the file
  and Lean matches Verilator on all 1024 input vectors.

Fault, accept malformed RTL: the spec takes the valid `held` RTL and
replaces only `({{7{held[7]}},held} <<< i)` with the printed literal
form. The validity check must reject the mutant. Each tool must fail with
a syntax error at the replaced line (line 15) and nowhere else. A check
that trusts a successful SpinalHDL run would accept these bytes, because
SpinalHDL wrote the original literal file without an error.

There is no random seed except `Equivalence.check(seed = 8)`. That
check is exhaustive for 10 input bits, so the seed is not used.

## Replay

Run from the fork root in Bash with the tools on PATH and the backend
Lean toolchain installed. The recorded host used macOS 27.2.1 arm64,
Temurin 21.0.13, sbt 1.10.7, Lean 4.36.0, Verilator 5.049 devel
`v5.048-26-g25d4827bd (mod)`, Icarus Verilog 14.0 devel
`s20251012-154-g50ca27fdf`, Yosys 0.64+174 `18b832247-dirty` and
Python 3.15.2. The tools came from `spinal-boom/env.sh` (oss-cad-suite).
`with-lock.sh` here is the workstation copy; the fork's
`scripts/with-lock.sh` serves the same purpose.

```bash
set -e
python3 -B scripts/spinallean_tasks.py show IR8
(
  unset RVW_SPINAL_SOURCE
  cd SpinalLean/backend
  ../../scripts/with-lock.sh boom sbt -J-Djava.net.preferIPv4Stack=true -batch \
    '++2.13.14!' 'testOnly spinallean.ShiftSpec' \
    '++2.12.18!' 'testOnly spinallean.ShiftSpec'
)
(
  export RVW_SPINAL_SOURCE="$PWD"
  cd SpinalLean/backend
  ../../scripts/with-lock.sh boom sbt -J-Djava.net.preferIPv4Stack=true -batch \
    '++2.13.14!' 'testOnly spinallean.ShiftSpec' \
    '++2.12.18!' 'testOnly spinallean.ShiftSpec'
)
base=c8e28f8f6199783a539ef868effc2a2721f364ae
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope IR8 --base "$base"
git diff --check "$base"
```

Each run replaces the `ir8-*` directories under
`SpinalLean/backend/target/lean-tests/`. Inspect `LiteralShift.v`,
`HeldShift.v`, `Mutant.v` and the refusal manifest there before another
run.

## Observations

SpinalHDL 1.15.0 and the source checkout at the base revision each
passed all five tests on Scala 2.13.14 and 2.12.18. The four builds
printed the same lines:

```text
SpinalHDL wrote LiteralShift.v without an error. Line 13: assign q = ({{7{8'hfb[7]}},8'hfb} <<< i);
verilator exit 1: %Error: LiteralShift.v:13:24: syntax error, unexpected '[', expecting ',' or '}'
iverilog exit 2: LiteralShift.v:13: syntax error
yosys exit 1: LiteralShift.v:13: ERROR: syntax error, unexpected '['
refused at ShiftSpec.scala:27: SpinalHDL prints a bit select of a literal for SInt literal << UInt. Assign the literal to a signal first.
assign sum = ({{3{_zz_sum[3]}},_zz_sum} <<< i); | assign negated = ({{3{_zz_negated[3]}},_zz_negated} <<< i); | assign widened = ({{3{_zz_widened[4]}},_zz_widened} <<< i);
mutant line 15 rejected by verilator (1), iverilog (2), yosys (1)
```

The smoke, IR8 scope and whitespace checks passed.

## Limits

- The RTL verdict comes from three tool front ends, not from a reading
  of IEEE 1364. A select of a number is outside the Verilog-2005
  `primary` grammar, and all three tools agree, but no conformance claim
  is made. SystemVerilog and VHDL output are not checked; the backend
  rejects both at attachment time.
- Only one literal (8 bits, value -5) and one shift width are tested.
  Other literal widths and values print the same template, but they
  are not run.
- The boundary probe covers three operand expressions. It does not show
  that every non-literal left operand reaches a named wire. The backend
  guard matches only `Literal`.
- The refusal is a backend choice. It is not a SpinalHDL error: SpinalHDL
  itself writes the malformed file and reports success.
- The existing `StrictnessSpec` refusal case for the same construct was
  not rerun here. Only `ShiftSpec`, the smoke check, scope and
  `git diff --check` were run.
- Outstanding: a full backend emit run on the combined integration tree,
  on both axes and both Scala versions, after IR8 merges with the other
  open rows. This record does not include that run.

## Integration

An independent Claude Opus 5.5 adversarial review accepted
`e057219563f17daa6e32143b4079e7b6884ea175`. The reviewer ran ShiftSpec and
StrictnessSpec on both builds with Scala 2.13.14 and 2.12.18: 38 of 38
tests passed on each of the four builds. Verilator, Icarus Verilog and
Yosys rejected the signed literal shift. The held literal, which the
diagnostic names as the workaround, matched the hand table on all 8
vectors. The expression test matched on all 1024 vectors.

The integrator confirmed that the diff from `c8e28f8f6` stays inside the
paths of `show IR8`. Main changed no file of these paths after `c8e28f8f6`.
The integrator merged the commit with `--no-ff` as
`043a72bfda8aea77359ddf7c6dc7b9b9df199d28` on `b7610b3ae`, with no
conflict. Its Git tree is `5601f4847c59592187708ebfa88b1471f08b4c52`. The paths of `show IR8` in the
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

In these runs the literal shift is on line 12 of `LiteralShift.v` and the
mutant select is on line 14, not on lines 13 and 15 as in
[Observations](#observations). SpinalHDL writes a `Git hash` header line
only when it runs inside a Git checkout (`VhdlVerilogBase.getHeader`), and
the archive has no Git. The test finds the line in the file. The three
front ends rejected the file on both axes, and the refusal was reported at
`ShiftSpec.scala:27`. StrictnessSpec, which the IR8 record did not rerun,
passed in each run. These runs are the combined run that the
[limits](#limits) list as outstanding.

The fault test is part of ShiftSpec and passed in each run. The other
[limits](#limits) still apply. The refusal is a backend choice, and the RTL
verdict comes from three tool front ends.
