# Generic Lean backend contract

This is a design constraint for new work. See the [implemented subset](../backend/README.md). Proposed interfaces are marked below.

## Interface and ownership

The target is `SpinalConfig(...).generateLean(new Top)` in SpinalHDL core. Since N5 this is a native member. It elaborates once and emits Lean alone, with no Verilog. Paired output from the same final graph is `generateLeanWithVerilog`. Until N6 adds the native member, that is an extension of the v1 facade. Both modes use the same digital semantics. Reuse the checked lowering sequence. Keep changes to existing printers opt-in. Version the manifest when its meaning changes.

Translate only the graph that the checks accepted. A native call refuses an inserted phase from `PhaseCheckIoBundle` to the end of the checks, and an inserted netlist phase after `PhaseCheckIoBundle`. It refuses to translate a graph that changed after `PhaseCheckCrossClock`. Phases that do not change the graph stay allowed. Every Lean path refuses `noAssert` before elaboration, because SpinalHDL drops assertions when it builds them.

The target Scala implementation lives in `spinal.core.internals.lean`. It must build without SpinalHDL lib, a CPU, RVFI, a proof package, Yosys or an installed Lean toolchain. A Lean hardware runtime may depend on Lean primitives. Generic proof tactics consume the model separately. Only the optional library in `spinal.lib.misc.lean.riscv` knows about ISA profiles and RVFI. A component proof or a processor request never changes emitted hardware semantics.

## Observable meaning

- The input is a successfully checked elaboration with fixed parameters, options and defined digital behavior. Aim to handle every such design. A successful Scala type check is insufficient. Bind top, instance path, ports, directions, widths, bit ordering, source identities, clock and reset policies, compiler version, options and hashes to the output. Mark unavailable metadata explicitly. Pair RTL bytes only when actually emitted.
- For deterministic combinational logic preserve the output for **every** input. Preserve finite widths, signed interpretation, truncation, assignment priority, partial writes and combinational settling across hierarchy. Never introduce a cycle of delay to break a dependency.
- For state use [the existing sequential contract](../backend/SEQUENTIAL.md). Expose allowed initial states. Observe settled pre-edge outputs. Update all affected registers from one snapshot. Include memory output registers and external digital state as needed. Preserve non-triggered state. An asynchronous reset can be an event without a clock. Define simultaneous edges and settle rules before supporting them.
- For partially specified digital behavior describe allowed choices and their lifetimes. Keep an executable step for a supplied witness. Quantify over **all** permitted behavior for safety. Show there is a successor for every legal input. Match the allowed trace set for an exact model. Label any conservative abstraction separately and justify its inclusion direction. Reject unmodeled X/Z behavior, opaque IP without a reviewed relation, and unsupported electrical effects. Keep a contract and its assumptions visible on composition.
- Unknown semantics must produce a diagnostic with construct, path, location when available and policy. Never emit a successful manifest for an incomplete model. Require a fresh run identity and all requested artifacts before consuming results. Never silently force zero, guess a clock, ignore an assertion, invent a memory policy or accept an unbound device.

## Change protocol

N1 freezes signatures and schema examples. N2 and N3 isolate serialization and generation. N4 moves source once and preserves the legacy facade for pinned builds. N4a through N4c remap paths, share phases and migrate paired callers to generateLeanWithVerilog before a native member can shadow the old extension. N5 and N6 add the native paths. N7 tests upstream compatibility. At N4 the integrator must pause changes to the backend, remap outstanding paths and builds in N4a, and test both axes before resuming. The release axis can compile the relocated Scala sources as unmanaged sources against the pinned release. The source axis must use the native core classes. Keep the facade available on both axes. A port of the code must leave a single source of truth.

A passing model build, a Verilator comparison, an independently checked instance, and a proof of a compiler transformation establish different facts. Record each separately. Even complete inventory coverage would leave semantic preservation to demonstrate. A universal compiler theorem would need a formal source semantics, checked lowering and printing or an equivalent validated translation chain over the entire declared domain.
