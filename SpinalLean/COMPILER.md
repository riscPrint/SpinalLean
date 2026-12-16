# SpinalHDL compiler map

Use this map with the [compiler contract](contracts/compiler.md) and [implementation tasks](plan/compiler.md). The local source is authoritative for this fork. The [upstream developer guide](https://spinalhdl.github.io/SpinalDoc-RTD/master/SpinalHDL/Developers%20area/spinalhdl_datamodel.html) explains early transformations and late phase insertion. Check phase names again on each upstream update.

## Follow a design to the printer

1. Scala runs the generator during elaboration. Loops, parameters and conditional Scala code construct a selected circuit. Compiling Scala alone does not check the circuit. See [SpinalConfig and Spinal.apply](../core/src/main/scala/spinal/core/Spinal.scala). Mode selects the boot sequence. By default memory replacement uses blackboxOnlyIfRequested when no policy is configured.
2. In [Phase.scala](../core/src/main/scala/spinal/core/internals/Phase.scala), find SpinalVerilogBoot and PhaseCreateComponent. `SpinalVerilogBoot.runChecked` builds the sequence through `PhaseGetInfoRTL`. The callback in `singleShot` adds the printer and runs the inserters before elaboration. The [phase regression](plan/results/N4b/review.md) checks order and shows what breaks if a crossing check is removed. User transformation phases and memory policies act early. Inspect the resulting RAM or black box. An earlier Mem is insufficient evidence of its final behavior.
3. Follow naming, hierarchy checks, analog handling, register preparation, pruning, clock pulling, enum inference, width inference, normalization, simplification and switch handling. Use the final widths and encodings. The Verilog path defaults native enums to binary sequential encoding. The VHDL path can retain native enums. Backend choice matters.
4. Follow latch, assignment, combinational loop and clock crossing checks. Preserve the configured checks. After name allocation and device handling, the SystemVerilog path may run PhaseInterface. The Verilog sequence reaches PhaseGetInfoRTL then PhaseVerilog. Only plain Verilog is paired today.
5. Inspect [SpinalLean.scala](../core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala). The [compatibility API](backend/src/main/scala/spinallean/SpinalLean.scala) calls the core emitter through generateVerilog once with a copied config. The phase list records provenance early and invalidates prior artifacts after naming. Translate checks the effective configuration and reads the graph immediately before PhaseVerilog. Seal records the printed artifact after emission. The [attachment report](plan/results/N3a/review.md) requires the same top object. Check the thrown error even if old files exist.
6. Read [Translator](../core/src/main/scala/spinal/core/internals/lean/Translator.scala), [Clocking](../core/src/main/scala/spinal/core/internals/lean/Clocking.scala) and [LeanModel](../core/src/main/scala/spinal/core/internals/lean/LeanModel.scala). The translator lowers statements and expression dependencies. It orders combinational values and separates current registers from updates. The [per-output analysis](plan/results/H1/review.md) stops at register reads. It is a local helper. Whole-instance scheduling still rejects some valid feedback. A3 addresses this.
7. Compare with [ComponentEmitterVerilog](../core/src/main/scala/spinal/core/internals/ComponentEmitterVerilog.scala). Inspect process merging, port rebinding and memory policy branches. A late snapshot alone cannot establish what the printer emits. Keep emitFullComponentBindings enabled, mergeAsyncProcess disabled and oneFilePerComponent disabled in the current path. Test the [remaining restrictions](backend/README.md) explicitly.

### Printer details that change an implementation

- [PhaseVerilog.emitFunctions](../core/src/main/scala/spinal/core/internals/PhaseVerilog.scala) maps an invalid enum recoding to the first destination element. CastBitsToEnum passes the bits through. For binaryOneHot, inspect the literal bit test and the intersection test in ComponentEmitterVerilog. Test empty and multi-bit values.
- Inspect the separate MemReadSync and combined MemReadWrite paths. A separate synchronous port can reject writeFirst even when a combined port supports it. A disabled read can hold old output state. Use the actual port class and both policies.
- Today [the manifest writer](../core/src/main/scala/spinal/core/internals/lean/ManifestWriter.scala) assumes rising edges. [Clocking](../core/src/main/scala/spinal/core/internals/lean/Clocking.scala) discovers state from registers. A memory-only design can require state and clocks without an explicit register. Change the metadata, state model and test driver together.

## Checked graph and native files

Use [the snapshot](plan/results/N5g/review.md) to join the printer's results
to checked components. Use the instance's own data and clock pins. Two pins
can carry the same clock. Code sharing can also give two instances one Lean
namespace while each instance retains its own source frames and state.

[NativeOutputs](plan/results/N5s/review.md) stages files and publishes the
manifest last. Its tests use a stub reader. N5m must provide a strict v2
reader before the native API can use this helper. The paired v1 emitter
keeps its existing publication order.

## What to count

[Expression](../core/src/main/scala/spinal/core/internals/Expression.scala) and [Statement](../core/src/main/scala/spinal/core/internals/Statement.scala) provide the main visitor interfaces. Visit nested scopes and expression operands, including conditions, assignment targets and partial writes. A Scala Bundle, Vec or Stream need not survive as a distinct node. A single class can also represent many behaviors.

[InventorySpec](backend/src/test/scala/spinallean/InventorySpec.scala) reads class files from the core jar or class directory. It compares concrete Expression and Statement implementors under spinal.core to the [inventory](backend/inventory.tsv). E and S mark those interfaces. ES implements both. The third column checks membership in [Support.constructs](../core/src/main/scala/spinal/core/internals/lean/Support.scala). The last columns record the review disposition and owning task. The initial snapshot contains 107 gated entries, four ordinary signal classes, 49 gaps and one reachability investigation. A gate entry can still have refused cases. A gap can disappear before translation.

Run the [backend tests](README.md#setup) on source and release. For a quick comparison replace `test` with `'testOnly spinallean.InventorySpec spinallean.ConstructSpec'`. Investigate additions, removals and gate changes. Update the inventory in the same reviewed change as a support change. A version-specific difference needs a reviewed axis-specific record. Never take the union to make a mismatch disappear.

The scan cannot see user classes outside the core artifact. It cannot check semantic variants, reachability, printer behavior or completeness of tests. Use these additional dimensions.

| Dimension | Source and test boundary | Work |
|---|---|---|
| Values and control | Width, signedness, cast, encoding holes, invalid index, overlapping writes, masked switch, pruning and hierarchy | IR1 to IR9, E, H, D, A3 |
| Time | [ClockDomain](../core/src/main/scala/spinal/core/ClockDomain.scala) and [clock guide](https://spinalhdl.github.io/SpinalDoc-RTD/master/SpinalHDL/Structuring/clock_domain.html). Default asynchronous reset lies outside the current synchronous slice | I, K |
| Memory | [Mem](../core/src/main/scala/spinal/core/Mem.scala) and [memory guide](https://spinalhdl.github.io/SpinalDoc-RTD/master/SpinalHDL/Sequential%20logic/memory.html). Cross port kind with size, latency, enable, masks, read-under-write, during-write, clocks and replacement | MEM, A4, IP |
| Unknowns and boundaries | Choice lifetime, four-state simulation, digital bus resolution, IP relations and formal sampling | X, IO, IP, F |
| Assembly | [sbt](../build.sbt) and [Mill](../build.mill) both build lib on core. Check source packaging, dependency direction, mode dispatch, retries and existing printers | N1 to N7 |

For every dimension maintain a matrix of tested values, explicit refusals and unexamined cases with each change. Test interactions at the boundary, for example simultaneous reset and enable on a synchronous RAM output. Never infer a cross product from individual tests.
