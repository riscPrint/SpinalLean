# SpinalLean backend

This backend generates Lean and Verilog from one SpinalHDL elaboration. It covers packages A1 and A2 of the [verification plan](../../docs/FORMAL_VERIFICATION_PLAN.md). It translates combinational designs and designs with registers on one clock. It refuses everything else. It contains no core-specific names. [SEQUENTIAL.md](SEQUENTIAL.md) defines the meaning and the limits of registers.

A generated file is not a proof. The manifest status is `GENERATED` or `UNSUPPORTED`, never `PROVED`. No milestone is accepted by these tests alone. Packages B1, B2, C1, C2 and C3 supply the Sail reference, the theorems and the independent checks.

## Use it

```scala
import spinal.core._
import spinallean.{LeanOptions, SpinalLean}
import spinallean.SpinalLean._

val r = SpinalConfig(targetDirectory = "out").generateLeanWithVerilog(new Top)
// r.lean = out/Top.lean, r.rtl = out/Top.v, r.manifest = out/Top.spinallean.json
```

For a custom namespace, call `config.generateLeanWithVerilog(LeanOptions("Demo", 0))(new Top)`.
Both forms return a `LeanReport[Top]` with the Verilog file in `rtl`.
Keep the import on both builds. The old `generateLean` extensions still
produce a pair on release 1.15.0. A native member takes precedence over
an extension. Once the [standalone member](../proposals/native/README.md)
is available, `config.generateLean(new Top)` on source will emit only Lean.

Use `SpinalLean.generate(config)(new Top)` for a fixed v1 pair on either
build. If your flow calls SpinalHDL itself, attach the v1 phases.
Attach again for each design. Pass the report returned by that
attachment's `generateVerilog` call. The [identity check](../plan/results/N3a/review.md)
uses the top component object. Two designs can share a class and file names.

```scala
val a = SpinalLean.attach(config)              // after your own phase inserters
val r = a.report(a.config.generateVerilog(new Top))
```

### Build the facade

Use `ProjectRef(file("<fork>/SpinalLean/backend"), "spinallean")` in sbt.
Leave `RVW_SPINAL_SOURCE` unset for SpinalHDL 1.15.0. Set it to the absolute
path of a SpinalHDL checkout with the [relocated emitter](../../core/src/main/scala/spinal/core/internals/lean/)
to build against source. Restart sbt after changing the variable.

For a build that already supplies SpinalHDL core and its matching IDSL compiler
plugin, use these unmanaged sources instead of the project reference.

```scala
val fork = file("<fork>")
Compile / unmanagedSourceDirectories += fork / "SpinalLean/backend/src/main/scala"

// Add this line only for the released SpinalHDL 1.15.0 jars.
Compile / unmanagedSourceDirectories += fork / "core/src/main/scala/spinal/core/internals/lean"
```

On the source axis, depend on the checkout's `core` project. It already
compiles the emitter. Adding the second directory would duplicate those
classes. A checkout from before the move cannot supply them. Recompile
clients after the move. The `spinallean` aliases preserve Scala source use.
Only the backend tests need `ujson`.

Recompile clients for the sixth `LeanReport` field. The default
`runId = None` preserves five-argument construction for v1. Match with
`case LeanReport(spinal, design, lean, rtl, manifest, _)`. The planned
native pair uses `Some(id)` with a v2 manifest.

The generated Lean imports nothing. Generation does not need Lean. Compile with the toolchain in [lean-toolchain](lean-toolchain):

```sh
cd out && lean -o Top.olean Top.lean   # then set LEAN_PATH=out
```

## What you get

```lean
namespace SpinalLean.Generated.Top
structure Inputs where ...            -- one field per RTL input
structure Outputs where ...           -- one field per RTL output
def Node.sum (a b : BitVec 8) : BitVec 8 := (a + b)   -- one function per driven signal
def eval (i' : Inputs) : Outputs := let sum := Node.sum i'.a i'.b; ...
end SpinalLean.Generated.Top
```

- `Bool` becomes `Bool`. `Bits`, `UInt` and `SInt` become `BitVec w`. The operation selects the signedness.
- A proof unfolds `eval` and the nodes it needs. Other nodes stay opaque. Names such as `Node.when_ALU_l179` contain source lines, so a source edit can rename them.
- Each child component is a call to its own `eval`. Equal components share one namespace.
- Lean names can differ from RTL names. Read the mapping from the manifest. Do not guess it.

### Designs with registers

A component with registers, or with a child that has registers, has a state. Its `eval` takes that state. Combinational components keep the form above.

```lean
structure State where ...             -- one field per register, one per child with state
structure Step where next : State; out : Outputs
def Next.count (reset : Bool) (count : BitVec 4) ... : BitVec 4 := ...   -- one function per register
def step (s' : State) (i' : Inputs) : Step := ...                        -- one rising clock edge
def eval (s' : State) (i' : Inputs) : Outputs := (step s' i').out        -- outputs just before the edge
def next (s' : State) (i' : Inputs) : State := (step s' i').next         -- registers just after the edge
def stateAt (s' : State) (i' : Nat → Inputs) : Nat → State := ...        -- registers just before edge n
def observe (s' : State) (i' : Nat → Inputs) (n : Nat) : Outputs := ...  -- outputs just before edge n
```

- SpinalHDL resets asynchronously by default. The backend refuses that. Set `defaultConfigForClockDomains = ClockDomainConfig(resetKind = SYNC)` if your core uses a synchronous reset. Do not change the reset of a core only to generate a model.
- The clock is not a field of `Inputs`. Reset and enable are ordinary inputs.
- The initial state is an argument. A proof must not choose a convenient one. State a reset as a hypothesis on the inputs.
- `Next.count` is the next value. `s'.count` is the present value.

This proof pattern gives an invariant for every initial state and input sequence after a reset at edge `k`. `SequentialProofSpec` contains the complete proof.

```lean
theorem bounded (s : State) (i : Nat → Inputs) (k : Nat) (h : (i k).reset = true) (n : Nat) :
    (stateAt s i (k + 1 + n)).count ≤ 9
```

### Adapter for a core

Keep the adapter with the core, in a separate Lean module. The [Rocket request](../contracts/rocket-v1.json) needs this shape. Take the field names from `ports` in the manifest.

```lean
import RocketALU
namespace SpinalLean
def rocketOut (fn : BitVec 5) (dw : BitVec 1) (a b : BitVec 64) : BitVec 64 :=
  (Generated.RocketALU.eval { io_fn := fn, io_dw := dw, io_in1 := a, io_in2 := b }).io_out
end SpinalLean
```

Generate it with the configuration of the core, for example `SpinalBoomConfig("out").generateLeanWithVerilog(new rocketchip.rocket.ALU)` with an implicit `Parameters`.

### Manifest

The v1 facade schema is `spinallean.generated.v1` for combinational designs and `spinallean.generated.sequential.v1` for designs with registers. A reader of the first schema must refuse the second.

| Field | Content |
|---|---|
| `status` | `GENERATED`, or `UNSUPPORTED` with the list `unsupported` |
| `lean`, `rtl` | File name and SHA-256 of the two artifacts, the `eval` name and the top RTL module |
| `ports` | RTL name, Lean field, direction, type, width and source of each top port, except the clock |
| `components` | For each instance path: RTL module, namespace, Scala class, signals and children |
| `components[].signals` | RTL name, kind, child instance where applicable, Lean node, and the source frames of the declaration, each assignment and each expression |
| `coverage` | Number of translations of each construct |
| `sequential` | Second schema only. The clock port and its edge, the rule for the initial state and the outputs, the priority of enable and reset, and the registers of each component with their reset, enable and polarity |
| `sequential.components[].clock` | One clock pin of the component. If the top clock reaches the component on more than one pin, v1 names only one of them, and the choice depends on the register order, not the port order. Do not use this field to find every clock pin. Use the v2 `clocks` list, which names each pin in port order. v1 is pinned and does not change. See [SL-A6](../plan/results/SL-A6/review.md) |
| `tool`, `config` | SpinalHDL version and revision, backend version, and settings that change the RTL |

Source frames start with the innermost user frame. They hold a file name and a class, not a path.

SpinalHDL puts the Git revision of the current directory in the RTL header. Set `headerWithRepoHash = false` if the RTL hash must not change with unrelated commits.

## How it works

The v1 attachment installs provenance first. It records source locations in one elaboration and disables retries. `InvalidatePrevious` runs immediately after reflection names the top. If a later inserter removes, moves or duplicates this phase, the naming phase invalidates the old result and rejects the schedule.

Register your phase inserters before attachment. The attachment saves the original Verilog printer before it calls your inserters. A replacement printer is refused. Three phases must run once each, in this order, with no phase between them.

1. `Translate` reads the netlist.
2. `PhaseVerilog` writes the RTL.
3. `Prepare` keeps the Lean bytes and the manifest in memory. The manifest includes the hashes of the model and the printed RTL.

Trailing phases can inspect the RTL. `Seal` runs last. It checks the schedule, compares the manifest with a fresh calculation and checks for pending errors and invalid compiler scopes. It then writes the Lean file and the success manifest, in that order. A failed trailing phase can leave the RTL on disk. Use the files only after a successful generation and a matching report. The hashes identify the files. They do not prove that the two models agree.

A test checks that the RTL is byte-identical to the output of SpinalHDL alone.

## Supported constructs

[Support.scala](../../core/src/main/scala/spinal/core/internals/lean/Support.scala) holds the exact list. The translator checks the exact compiler class, so an operator subclass is refused. A test fails if a listed construct was not compared with the RTL.

| M1 item | Support |
|---|---|
| Literals | All types. Not don't-care bits. |
| Boolean logic | All `Bool` operators, bitwise operators, reductions |
| Arithmetic | Signed and unsigned add, subtract, multiply. Signed negate. |
| Widths | Resize, casts, repeat, all shift forms |
| Comparisons | Signed and unsigned |
| Muxes | Two-way and indexed. An index past the last input selects the last input, as in the RTL. |
| Conditional assignments | `when`, `switch` with literal, masked and dynamic keys, partial and indexed assignment, last assignment wins |
| Slices, concatenation | Fixed and indexed |
| Hierarchy | Nested instances |

| M4 item | Support |
|---|---|
| Registers | All bit-vector types. Partial, indexed and conditional updates. One rising top-level clock. |
| Synchronous reset | Full or partial initial values, either polarity, any visible signal as reset |
| Clock enable | Either polarity, any visible signal. The enable has priority over the reset. |

Generation stops with `UnsupportedDesignException` for all other constructs. It reports every problem with its source line. It writes the diagnostic manifest and no Lean or RTL. Once Spinal names the top, the backend invalidates the earlier successful manifest and removes matching outputs. Use a fresh directory for each run. A failure before naming can leave old files in place. Examples:

- Memories, black boxes, tri-state signals, enumerations and assertions.
- Division and remainder. Verilog gives an unspecified result for a zero divisor.
- Don't-care literals, even if `dontCareGenAsZero` is set.
- An index that can exceed the vector, zero-width signals, and latches.
- More than one clock, a falling edge, a clock that logic drives or reads, and an asynchronous, boot or soft reset.
- Power-on values: `initial` assignments, `simInit` and `randBoot`. Also an initial value in a clock domain without a reset.
- A `switch` without a default whose masked keys overlap, if an earlier arm does not assign the signal. SpinalHDL 1.15.0 omits the label of that arm in Verilog, so the RTL differs from the source.
- Dependency cycles between whole signals or instances, even if each bit is acyclic. This includes a path from a registered output of a child back to an input of that child.
- A signed literal shifted left by a `UInt`. SpinalHDL prints illegal Verilog for it, such as `8'hfb[7]`. This applies also to a `when` condition or `switch` subject that no signal reads, because SpinalHDL still prints it. A statement with an empty body is removed before translation, so it is not refused. An index that can exceed the vector is refused where a translated signal reads it, also when no output reads that signal. Thus a design can be refused for an index in a named signal, for example a `when` condition that `nameWhenByFile` names. The index of an inline unread condition is not checked.

Use a single Verilog file. The backend rejects `oneFilePerComponent`,
SystemVerilog and VHDL at attachment time. It also rejects `dumpWave`:
the wave block is RTL behavior that the Lean model and the manifest do not
describe, and the RTL frontend cannot lower it. Dump waves from the
simulator instead. Keep
`emitFullComponentBindings = true` and `mergeAsyncProcess = false`.
Other values can change child connections or assignment order.
The emitter reserves the suffixes `.lean` and `.spinallean.json` for the
model and manifest. It checks `netlistFileName` without regard to case.
If you copy the attached configuration, the emitter checks the effective
Verilog settings again after invalidation and before it writes a new pair.
See [generation and failure tests](../plan/results/IR3/review.md).

For a signal with `kind = childInput`, use the parent path, `instance` and `rtl` together. The RTL name identifies a port on that child. Two children can have the same port name.

## What you must still trust

- The translator is Scala code without a proof. Package C2 must parse the RTL independently and prove that it matches the Lean model.
- The comparison tests use two-state inputs. X and Z inputs are outside the model.
- The backend does not parse the RTL. It relies on SpinalHDL to print legal Verilog that means the same as the netlist.

## Tests

Keep shared tests under `src/test/scala/spinallean/`. The backend build
reserves `N5Spec.scala` and `N6Spec.scala` there for native entry points.
It compiles these two files only when `RVW_SPINAL_SOURCE` selects source.
Omit the facade import in those files to test the members directly.

You need Lean through `elan` and Verilator. Run this from the backend directory.

```sh
../../scripts/with-lock.sh boom sbt -batch test
```

- `ConstructSpec` compares Lean and the emitted Verilog for each construct. It runs all inputs when they need at most 14 bits, and 400 seeded vectors otherwise.
- `RandomSpec` does the same for seeded random designs. It reduces a failure to the logic of one node. Set `SPINALLEAN_SEEDS=<first>:<count>` and `SPINALLEAN_SIZE=<nodes>` to run more.
- `ConstructSpec` and `RandomSpec` also compare designs with registers over time. Lean and the RTL start in the same arbitrary state. The tests compare all outputs before each edge and all registers after it.
- `SequentialProofSpec` proves reset, hold, enable priority, register exchange and an inductive invariant. It also checks that defective hardware and wrong models are detected.
- `StrictnessSpec` checks each refusal, its source line and the absence of artifacts.
- `ArtifactSpec` checks the single elaboration, the hashes, determinism and provenance.
- `ProofSpec` proves add and word add for all operands of an ALU fixture. It also checks that the proof fails for a zero-extension defect.

Set `RVW_SPINAL_SOURCE` to the absolute path of a checkout with the relocated Lean emitter to test against source. Add `'++2.12.18!'` or `'++2.13.14!'` to select the Scala version. Evidence for this revision is in [EVIDENCE.md](EVIDENCE.md).
