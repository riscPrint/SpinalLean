# Roadmap for SpinalLean

The product is a general SpinalHDL compiler backend. A developer should be able to generate an executable Lean model of a FIFO, DSP block or processor without installing any ISA package. The first optional proof library checks RISC-V processors. [The overview](README.md) separates existing evidence from goals.

## Release decisions

| Track | Current boundary | Work and exit check |
|---|---|---|
| Compiler inventory | Concrete node scan and supported-construct tests | BASE and IR tasks explain how user examples reach the phase. Flag new classes on every source change. Keep policy matrices alongside the tests. |
| Native compiler | [Emitter in core](plan/results/N4/review.md) and [shared checked phases](plan/results/N4b/review.md). The paired API still requires Verilog. | N4c through N7 separate the two calls and add native entry points. A plain design emits Lean without Verilog or proof dependencies. Existing output modes still pass. |
| Digital semantics | Two-state combinational logic and a single rising clock subset. [Formal sampling](proposals/formal/README.md) is specified with bounded tests. Emission of properties is pending. | [Compiler work](plan/compiler.md) covers value rules, hierarchy, memory, event timing, properties and external interfaces. Each feature needs a scoped claim, positive case and fault. |
| Generic proofs | [Exact two-input goals](automation/goals/HardwareEq.lean), [ADD and ADDW fixture proofs](plan/results/T1/review.md), [mux slicing on generated Rocket code](plan/results/T2/review.md) and combinational RTL checking | T tasks generate checked proofs on reusable fixtures. C tasks validate a sequential instance independently. Neither is required to generate a model. |
| Optional processor library | [Explicit RV64 bindings and trace proofs](rvfi/README.md), [RV32 structural checks](proposals/rv32/README.md), [ADD startup witness](plan/results/V1/review.md), [progress for repeated requests](plan/results/V3a/review.md), [Sail decode](plan/results/P5b/review.md) and [dispatch](plan/results/P5c/review.md) | [Verification work](plan/verification.md) starts with explicit Scala binding, one ADD retirement, independent state, progress, recipient replay and a callable slice. S tasks extend the separate component pilot. |
| Profiles and portability | No processor certificate | Expand by requirement and configuration. Close a named integer profile on an existing core, then a matching unseen core. Extend to RV64G and supervisor profiles with separate evidence. |

The tracks can advance together. Use [work contracts](WORK.md) for actual dependencies. The [verification plan](../docs/FORMAL_VERIFICATION_PLAN.md) retains historical M0 to M11 and stronger evidence goals. Those milestones are not compiler prerequisites. Preserve the two [processor assumptions](contracts/processor.md). Keep independent translation validation available. Netlist equivalence and timing with appropriate ASIC inputs are later, separate checks. FPGA support is optional. No analog or physical signoff is implied.

## Where to start

Use `python3 -B scripts/spinallean_tasks.py ready` for the current queue. Follow the [native plan](proposals/native/README.md) in dependency order. The [native implementation tasks](plan/compiler.md#native-implementation-boundaries) separate per-instance names, file publication and manifest checks before N5 wires the public API. The [comparison registry](plan/results/QA1/review.md) counts only fixtures that pass. For unspecified values, see the [choice rules](proposals/choices/README.md). For clock work, start with the [event rules](proposals/events/README.md) and the [RTL probe](plan/results/K1/review.md). Use the [simultaneous clock driver](plan/results/QA3/review.md) for event tests. Prioritize K2 and K3 after their prerequisites because default SpinalHDL resets are asynchronous. The optional library can progress independently.

Use the [V0 interface](rvfi/refinement/interface/AddInterface.lean) and [ADD retirement contract](profiles/add/README.md). Preserve all four NTL hints and the independent instruction image. The [parameter experiment](plan/results/P5u/review.md) checks ADD dispatch for all values of the 73 external operations. The original dispatch theorem still lists those dependencies. The reference team must connect the decoder, dispatcher and interpreter, then check a separate export before V2. The fixture team needs the native paired path before binding actual generated ports. RV3 proves the fixed example. V5 checks its exact statement. V5a to V5e test reusable automation on two distinct implementations before V6 exposes that scope to the caller. Neither fixture substitutes for the later blind processor test.

## What remains after this queue

Finishing the listed work does not establish complete compiler support, a verified compiler or RVA23S64 compliance. At each integration checkpoint re-run the inventory, revisit refusals, and elaborate representative designs including memory-heavy and multi-clock examples. Register uncovered combinations with small reproductions before expanding the claim. A tested refusal documents a gap. It does not implement the feature.

For the compiler goal, every in-scope digital behavior must have a defined and supported translation. Track unknown semantics separately. For a claim of correctness, state the precise source and output semantics and supply preservation evidence at the claimed scope. See the [compiler contract](contracts/compiler.md).

For a processor goal, distinguish proving observed events from proving progress and profile completeness. Use Borb as a source of faults and Spinal BOOM for integration. Keep an eligible VexRiscv, VexiiRiscv or NaxRiscv configuration unseen for the blind test. Select the actual supported XLEN and extensions. A pass must be possible using the documented public interface alone. See the [processor contract](contracts/processor.md).
