# Rocket ALU fixture for SpinalLean

This fixture gives SpinalLean the real ALU of Spinal BOOM. It elaborates `rocketchip.rocket.ALU` from `src/main` as the top level. It can run an external compiler phase in the same elaboration that writes the Verilog. It also replays ADD and ADDW on the emitted file in Verilator, for the production ALU and for a mutant with a zero-extended ADDW.

It serves the request `spinallean.rocket.results.v1` (`SpinalLean/contracts/rocket-v1.json` in risc-v-workstation), hardware revision `24c1ddd6887cbe7310a72ec9b8a6468bd069519b`.

| File | What |
|------|------|
| `../../src/test/scala/boom/spinallean/RocketAluFixture.scala` | Elaboration adapter and the `EmitRocketAlu` main class |
| `../../src/test/scala/boom/spinallean/RocketAluFixtureSpec.scala` | Tests of the adapter |
| `run.py` | Emits, replays and regenerates the evidence |
| `replay.cpp` | Verilator bench. It needs only an emitted `RocketALU.v`. |
| `addw-zero-extend.patch` | The one-line ADDW mutation |
| `evidence/` | Output of the last `run.py` |

## Run

Run from the repository root. `WS` is a risc-v-workstation checkout with `rvw/.venv`.

```sh
source env.sh
$WS/scripts/with-lock.sh boom sbt -batch "testOnly boom.spinallean.*"   # adapter tests
$WS/scripts/with-lock.sh boom formal/spinallean/run.py                  # regenerate evidence/
git diff --exit-code formal/spinallean/evidence                         # the result is reproducible
formal/spinallean/run.py replay path/to/RocketALU.v                     # replay any emitted file
```

`run.py` and `run.py emit` stop if production sources, other test sources, root sbt files, local libraries or project inputs differ from the pinned revision. The fixture test package and sbt build outputs are excluded. If the hardware moves, update the request first, then `PINNED` in `run.py`. Another JDK or Verilator version changes `provenance.json`. Another JDK or Scala compiler can also change `classFileSha256`.

Build output goes to `generated/spinallean/` (ignored by git). You can delete it at any time.

## Attach an external phase

A phase is any `spinal.core.internals.Phase`. It needs no BOOM types. Its public constructor takes a `java.io.File` (the output directory) or no arguments. Build it for Scala 2.13 and SpinalHDL 1.15.0.

```sh
$WS/scripts/with-lock.sh boom formal/spinallean/run.py emit OUT_DIR \
  --phase my.backend.PhaseLean --phase-classpath backend.jar
```

From Scala, choose the parameters explicitly:

```scala
val result = RocketAluFixture.elaborate(outDir, RocketAluFixture.boomGiga, Seq(new PhaseLean(outDir)))
// result.report.toplevel, result.rtl, result.rtlSha256, result.ports
```

- The phases run in order, immediately before Spinal's `PhaseVerilog`. Names and widths are final. `pc.topLevel` is the ALU.
- The design is elaborated once. A phase that throws stops the run before any RTL is written. Spinal does not retry.
- A phase must report `hasNetlistImpact == false`. The Python runner also rejects any change to the frozen RTL hash. The Scala API alone checks only the declaration.
- Scala source locations are recorded, so a phase can report them for unsupported constructs.

`elaboration.json` records the ALU class and its class file hash, the parameters that the ALU reads, the port mapping, the RTL hash and the phases that ran.

| Request port | RTL port | Width |
|---|---|---|
| `in1`, `in2` | `io_in1`, `io_in2` | 64 |
| `fn` | `io_fn` | 5 |
| `dw` | `io_dw` | 1 |
| `out` | `io_out` | 64 |

The ALU also has the outputs `io_adder_out` (64) and `io_cmp_out` (1). The request does not cover them.

A successful `run.py emit` writes `provenance.json` after checking the RTL. It records the request ID, source revision, class hashes, tool versions, Spinal JAR hashes, external class path contents and manifest hash. Use only trusted compiler phases. These build records do not replace independent certificate checks.

## Mutation

`run.py` copies `ALU.scala` to a disposable directory, applies the patch and compiles that file alone. It puts the result before the production classes on the class path. The same adapter then elaborates it. Production sources do not change. `evidence/rtl.diff` shows the single RTL line that differs.

To give the mutant to a phase or a checker, use `evidence/mutant/RocketALU.v`. After a run, the class path entry is `generated/spinallean/run/mutant-build/classes`.

## Limits

- The replay is a test, not a proof. It uses directed pairs and seeded random pairs, not all operands.
- The expected values come from C++ integer arithmetic, not from Sail.
- Only `fn = 0` is driven, with `dw` 0 and 1. Decode, operand selection and retirement are out of scope.
- Only the giga parameters are tested. They are the only core configuration that Spinal BOOM supports.
- The adapter turns off the repository hash comment in the RTL header. The hash then depends on the hardware and not on the commit.

## Direct model and RTL comparison

Use the reviewed backend and RTL projects. Set `BACKEND` to the absolute path of `SpinalLean/backend` and `RTL` to the absolute path of `SpinalLean/rtl`. They can be in different workstation checkouts. Use a fresh output directory.

```sh
source env.sh
"$WS/scripts/with-lock.sh" boom python3 -B formal/spinallean/correspondence.py \
  --backend "$BACKEND" --rtl "$RTL" --out generated/spinallean/combined
```

The command builds the optional Scala adapter separately. It attaches all backend phases to one production elaboration. It checks the Verilog against the frozen hash before the independent frontend lowers that same file. It needs the approved Lean toolchain, Yosys and sbt.

`RocketModel.lean` selects the generated result port. `RocketCorrespondence.lean` proves equality with the second model for all ADD and ADDW operands. The command audits the axioms of both theorems. The lowerer's own manifest still marks the separate certificate obligation as unknown.

The recorded [comparison](comparison.json) used backend commit `38a21a46` and RTL commit `3ef2ee68`. Both arithmetic results agree under the two-state semantics and the trusted Yosys frontend. These theorems do not check Sail, instruction decode or retirement. The script uses local, reviewed code. It is not the offline certificate checker.

## Compare with generated Sail

Use the same fresh output from the correspondence command above. First run
the Sail reference checks and the compatibility build with `--keep`.
Set `COMPAT` to the absolute path of the workstation SpinalLean/compat
directory. Use Lean 4.36.0 and set `RTL` to the SpinalLean/rtl directory.

```sh
python3 -B formal/spinallean/sail.py --rtl "$RTL" --compat "$COMPAT" --out generated/spinallean/combined
```

[RocketSail.lean](RocketSail.lean) proves that both Sail clauses return a
value, the direct model returns that value and the independently lowered RTL
returns it too. Each equality quantifies over both 64-bit operands.
[sail.json](sail.json) records the hashes and axiom lists. Lean checks the
export again without the project imports. This is a producer test. It trusts
the local build directories and does not authenticate them. A recipient
must reconstruct the required statements and check the input bindings.
No processor or instruction decode claim follows.
