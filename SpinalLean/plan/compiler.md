# Compiler work contracts

Read [the compiler map](../COMPILER.md) and [common acceptance rules](../WORK.md). Each row is one reviewable change. The [path table](../proposals/native/remap/README.md) maps the implementation to core and the tests to the compatibility project. Only the integrator owns @planner and @plannerTests for N4a. The compiler contract defines the migration order. An owner may add a test file named after the ID. Retain refusals outside each row's claim. For policy work, first add the smallest positive or rejection fixture that demonstrates the policy.

## Core integration and supported baseline

| ID | Needs | Write | Suite | Deliverable and positive check | Negative control |
|---|---|---|---|---|---|
| BASE | - | @tests/BaselineSpec.scala | emit | Archive per-class test hits on both compiler axes and compare the set with inventory.tsv | Remove one exercised operator from the hit report |
| QA1 | - | @tests/ConstructSpec.scala @tests/Coverage.scala | emit | Add an explicit fixture registry to ConstructSpec. Preserve existing hit counts. Let a new fixture contribute evidence only after its comparison passes | Remove a fixture or credit a failed run |
| QA2 | - | @tests/MemoryEquivalence.scala | emit | Load and observe all words of a small Verilator memory with arbitrary initial contents. Check a known trace against a table | Shift the state by one address |
| QA3 | - | @tests/EventEquivalence.scala | emit | Drive a Verilator fixture with timed input changes, simultaneous edges and settling. Check a hand-calculated trace | Serialize two simultaneous edges |
| QA4 | X1 | @tests/ChoiceEquivalence.scala | emit | Exhaust a small witness space and check a permitted-outcome relation including state over two cycles | Accept an impossible output or an empty choice set |
| IR1 | - | @tests/SuffixSpec.scala | emit | Trace SuffixExpression construction and show a reachable terminal example or document why it cannot reach the phase | Inject it at the boundary and check explicit refusal |
| IR2 | - | @tests/PhaseTraceSpec.scala | emit | Record before and after nodes for Vec indexing, Bundle flattening and one pruned wire in core | Detect a phase moved before width normalization |
| IR2a | N5 | lib/src/test/scala/spinal/lib/misc/lean/StreamTrace.scala | lib | Use the native emitter on a Stream with stalls. Match flattened ports to valid, ready and payload | Lose payload on stall |
| IR3 | - | @tests/OptionsSpec.scala | emit | Exercise each rejected generation option and a default successful run in fresh output directories | Reuse an old manifest after a failed elaboration |
| IR4 | - | @tests/ProvenanceSpec.scala | emit | Test two identical child modules with separate instance and source paths through deduplication | Resolve both ports to the first instance |
| IR5 | - | @tests/NamesSpec.scala | emit | Generate identifiers colliding after escaping and Lean reserved words. Compile twice and compare names | Capture an input in a generated let |
| IR6 | - | @tests/LiteralSpec.scala | emit | Check literal truncation, width one and sign extension at widths 31, 32, 64, 65 | Force logical extension of a negative literal |
| IR7 | - | @tests/PrioritySpec.scala | emit | Check last assignment wins for full and partial writes under nested conditions | Swap overlapping slice writes |
| IR8 | - | @tests/ShiftSpec.scala | emit | Reproduce the signed literal variable left shift refusal on release and source. Record actual RTL validity | Accept malformed RTL |
| IR9 | - | @tests/SwitchSpec.scala | emit | Reproduce masked overlap without default and verify ordered operation for disjoint keys | Lose the first matching arm |
| N1 | IR2 | proposals/native/ | spec | Freeze distinct standalone and paired signatures, deduplicated names without PhaseVerilog and result types in both builds | A second generator invocation or new ISA dependency fails design review |
| N2 | N1 | @src/ManifestWriter.scala @SpinalLean | emit | Isolate manifest serialization and old-manifest reads and remove external ujson from the proposed core code path. Preserve existing manifest bytes | Compare a changed port order and escaped names |
| N3 | N1 | @src/LeanPrinter.scala @SpinalLean | emit | Separate the translation and output writer from PhaseVerilog. Test an in-memory sink with no RTL file | Successful manifest despite failed sink |
| N3a | N3 N4a | @SpinalLean | emit | Bind the v1 attachment report to the exact translated top. Accept its own report and keep legacy bytes | Pair another successful run of the same component class with the first graph |
| N4 | N2 N3 | core/src/main/scala/spinal/core/internals/lean/ backend/ | native | Mechanical relocation of the generic emitter with a compatibility facade. Compile both paths. Preserve Rocket model bytes | Duplicate class or stale independent copy |
| N4a | N4 | proposals/native/remap/ @planner @plannerTests | spec | Integrator remaps the active write paths at relocation. Compare expanded paths for one helper and one translator task against the moved sources | Keep a second editable translator |
| N4b | N4a | core/src/main/scala/spinal/core/internals/Phase.scala | native | Extract the shared checked phase sequence. Compare the original and new phase order for Verilog and SystemVerilog | Drop clock crossing checks |
| N4c | N4a | backend/ core/src/main/scala/spinal/core/internals/lean/ | native | Introduce an explicit generateLeanWithVerilog facade and migrate paired test callers on both axes. Preserve old release behavior and pinned fixtures | A paired caller loses report.rtl |
| N5g | N4c | @src/NativeSnapshot.scala @Translator @LeanModel @src/LeanPrinter.scala | emit | Capture per-instance paths, ports and sources at the checked boundary before code sharing. Retain component and port identities for N6. Preserve v1 output | Give two identical children the first child's port sources or share state slots |
| N5s | N4c | @src/NativeOutputs.scala | unit | Stage native artifact bytes and publish the manifest last. Validate local paths and prior hashes before removal. Exercise retries and cleanup with a test manifest reader | Delete a modified or foreign file, follow a symlink or expose success after a failed publish |
| N5m | N5g N5s | @src/NativeManifest.scala @src/ManifestWriter.scala @src/ManifestJson.scala | emit | Write and read strict standalone v2 success and refusal manifests from actual snapshots. Connect them to the N5s storage checks. Preserve v1 bytes and reader behavior | Accept a duplicate ownership key, paired file, incorrect state schema or v1 result in place of standalone v2 |
| N5 | N4b N4c N5m | core/src/main/scala/spinal/core/Spinal.scala core/src/main/scala/spinal/core/internals/Phase.scala core/src/main/scala/spinal/core/internals/lean/ | native | Wire native SpinalConfig.generateLean to the shared phases. Emit Lean only without Lean installed | Require a Verilog file or run the generator twice |
| N6 | N5 | core/src/main/scala/spinal/core/internals/lean/ core/src/main/scala/spinal/core/Spinal.scala core/src/main/scala/spinal/core/internals/Phase.scala | native | Expose opt-in paired output and bind both artifact hashes after final naming | Pair artifacts from different elaborations |
| N7 | N6 | proposals/upstream/ | native | Record root sbt and Mill builds plus existing VHDL and Verilog regression results. Prepare upstream review diff | Change unrelated default output or add proof dependencies to core |

### Native implementation boundaries

[N1](../proposals/native/README.md) sets the API, metadata and failure rules.
N5g and N5s can run in parallel. N5m connects their private interfaces.
N5 owns the compiler entry point, options, phase checks and end-to-end tests.
Keep the public API unchanged until N5. Leave final Verilog identity checks
and paired v2 output to N6. Keep new helpers inside the core Lean package.
Release tests must still compile without native members.

- N5g captures each component's sources and allocated names during translation.
  The shared Lean body must not determine another instance's source locations.
  Use distinct parent paths even when the children share code.
- N5s owns files only. Derive paths from the selected directory, top and
  optional RTL basename. An internal reader checks previous manifest bytes
  for those inputs and returns the expected digests or a diagnostic status.
  Test that boundary with a local stub. A malformed or mismatched result
  must stop the operation before deletion. A standalone run ignores RTL.
- N5m supplies the reader and the standalone v2 writer. Reuse the JSON
  support where possible. Keep strict native rules separate from v1.
  Test with real combinational and registered designs. Compare the stored
  Lean files with a paired v1 run. Validate each digest against the file.

## Hierarchy, control and values

| ID | Needs | Write | Suite | Deliverable and positive check | Negative control |
|---|---|---|---|---|---|
| H1 | - | @src/Dependencies.scala | unit | Compute input dependence per output on a two-output child. Stop at register reads | Treat a direct feed-through as a registered edge |
| H1a | H1 | @Translator @LeanModel | emit | Separate output evaluation from state update on current hierarchies. Preserve existing traces and combinational outputs | Compute a next value from an already updated register |
| A3 | H1a | @Translator @LeanModel | emit | Schedule a registered child feedback loop using separate output and update evaluation. Compare arbitrary initial traces | Accept a purely combinational feedback loop |
| H2a | A3 | @src/Dependencies.scala | unit | Compute bit dependencies for fixed slices, concat and pass-through on an acyclic example | Lose the back edge of a true bit cycle |
| H2 | H2a | @src/Dependencies.scala @Translator | emit | Accept a slice-acyclic wire with whole-word feedback using bit dependencies | Accept a genuine one-bit cycle |
| H3 | A3 | @tests/HierarchySpec.scala | emit | Exercise two levels of ready/valid feedback with back pressure and a valid reset | Drop a held payload under stall |
| E1 | - | @src/EnumEncoding.scala @LeanModel | unit | Map final inferred enum encoding to width and numeric table. Check sequential, one-hot and sparse encodings | Collapse a sparse hole or reassign a value |
| E2 | E1 QA1 | @Translator @Support | emit | Translate literals and casts. Preserve raw bits on CastBitsToEnum. Match the first-element fallback on invalid CastEnumToEnum recoding | Apply the recoding fallback to a raw bit cast |
| E3 | E2 QA1 | @Translator @Support | emit | Add enum muxes and comparisons. Match literal bit tests and intersecting bits for one-hot comparisons | Use full-width equality for a multi-hot operand |
| E3a | E3 QA1 | @Translator @Support | emit | Match one-hot switch selection for literal and dynamic keys. Include multi-bit set and empty encodings | Treat a one-hot literal key as ordinary full-width equality |
| X1 | - | proposals/choices/ | spec | Freeze choice identity, lifetime, trace quantification and an executable witness format. Include unknown initial bits and fresh choices | Reselect an uninitialized held bit every cycle |
| X1a | X1 QA4 | @src/Choice.scala @LeanModel @Translator | unit | Implement explicit choice inputs and lifetime tracking on the two-cycle witness fixture | Correlate independent choices or refresh a held choice |
| X2 | X1a QA1 | @src/Choice.scala @Translator @Support | emit | Pass explicit choices for masked literals and BoolPoison. Check both permitted values per unconstrained bit | Silently resolve every choice to zero |
| X2a | X2 E2 QA1 | @src/Choice.scala @Translator @Support | emit | Lower EnumPoison using the selected width and allowed encodings | Invent a default element |
| X3 | X1 | @tests/SimValueSpec.scala | emit | Specify EqualSim and IsUnknown versus two-state equality. Refuse four-state-only uses with exact locations | Treat X as an ordinary arbitrary Boolean in a case comparison |
| X4 | X1a | @Translator | emit | Model out-of-range dynamic reads with choices under a reviewed policy. Check legal indices unchanged | Wrap an illegal index to zero |
| X5 | X1 | @tests/PartialWritesSpec.scala | emit | Characterize out-of-range dynamic writes, clipped slices and zero-width remnants separately on both axes | Permit an effect on an unrelated bit |
| X6 | X5 X1a | @Translator | emit | Lower the reviewed bounded out-of-range write case. Keep undefined combinations refused | Change an unrelated bit or wrap the index |
| D1 | X1a QA1 | @src/Divide.scala @Translator @Support | emit | Translate signed and unsigned division. Exhaust widths 2 to 5 including minimum divided by minus one. Preserve undefined zero divisor | Round negative results down or adopt an ISA-specific divide-by-zero value |
| D2 | D1 QA1 | @src/Divide.scala @Translator @Support | emit | Add signed and unsigned remainder with dividend sign. Check quotient identity where defined | Use Euclidean modulus for negative dividends |
| IO1 | - | proposals/resolution/ | spec | Classify all five AnalogDriver types and inout direction. Specify digital drive, float, resolution and limits | Treat conflicting active drivers as a fixed Boolean |
| IO2 | IO1 X1a QA1 | @src/Resolved.scala @Translator @Support | emit | Implement one digital tri-state bus with an explicit external driver and conflict policy | Hide external drive or unsupported electrical behavior |
| IP1 | - | proposals/blackbox/ | spec | Define an external component contract with port widths, reset, transition relation, latency and assumptions | Bind an IP by name alone or assume its required guarantee |
| IP2 | IP1 X1a | @src/External.scala @Translator | emit | Accept a combinational black box with reviewed relation and explicit witness. Refuse an unbound box | Substitute a different port or implementation contract |
| IP3 | IP2 K2 | @src/External.scala @LeanModel @Clocking @Translator | emit | Compose a one-cycle stateful IP contract with reset and a one-register caller | Treat its output as same-cycle input |

## Time, memory and formal nodes

| ID | Needs | Write | Suite | Deliverable and positive check | Negative control |
|---|---|---|---|---|---|
| K1 | - | proposals/events/ | spec | Specify edge sets, pre-edge sampling, simultaneous updates and settling. Recover the current one-clock step as a special case | Order simultaneous updates by Scala construction order |
| K2 | K1 QA3 N2 | @src/Events.scala @Clocking @src/ManifestWriter.scala @LeanModel @Translator | emit | Lower falling edges and label edge polarity in a new manifest. Test a falling-only counter | Update on rising edges |
| K3 | K2 | @Clocking @Translator @src/ManifestWriter.scala @LeanModel @src/Events.scala | emit | Handle asynchronous assertion between edges with both polarities. Check deassertion and enable priority from emitted RTL | Delay reset until the next edge |
| K4 | K3 | @Clocking @Translator @src/ManifestWriter.scala @LeanModel @src/Events.scala | emit | Add soft reset with main reset and clock enable. Test all priority combinations | Exchange two active controls |
| K5 | K2 K3 | @src/Events.scala @Clocking @LeanModel @src/ManifestWriter.scala @Translator | emit | Step two top-level clocks with an explicit event set and simultaneous state exchange | Sample a post-edge value at the same instant |
| K6 | K5 | @tests/DerivedClockSpec.scala | emit | Classify one gated clock and one divided clock. Record stable-event restrictions and refuse unsupported glitches | Treat a gated clock as always enabled |
| K6a | K6 | @src/Events.scala @Clocking @Translator | emit | Support one glitch-free gated clock under the reviewed stability condition | Lose an edge while the gate is open |
| K6b | K6 | @src/Events.scala @Clocking @Translator | emit | Support one registered clock divider with explicit settle phases | Sample downstream state before the derived edge |
| K7 | K5 X1a | @src/Crossing.scala @LeanModel @Translator | emit | Model one synchronizer with a documented digital sampling relation. Keep cross-domain checks active | Assume perfect capture at an unconstrained crossing |
| I1 | X1a N2 QA1 | @Clocking @Translator @Support @src/ManifestWriter.scala @LeanModel | emit | Distinguish BOOT and InitialAssignmentStatement from synchronous init and express allowed power-up states | Apply a power-on value again on reset |
| I2 | I1 | @Clocking @LeanModel @src/ManifestWriter.scala @Translator | emit | Record simInit and randBoot as simulation-only with a separate hardware initial relation | Infer a physical constant from simulation |
| MEM1 | - | @src/Memory.scala @LeanModel | unit | Represent Mem depth, word width and arbitrary initial array. Round-trip a three-word descriptor | Round a three-word memory up to four accessible words |
| MEM2 | MEM1 QA2 QA1 | @src/Memory.scala @Translator @Support @LeanModel | emit | Read an in-range address asynchronously from a supplied initial state with no writes | Insert a one-cycle delay |
| MEM3 | MEM1 QA2 QA1 | @src/Memory.scala @Translator @Support @Clocking @LeanModel | emit | Sample a synchronous read into its output state with enable and hold | Return current address data while disabled |
| MEM4 | MEM2 QA2 QA1 | @src/Memory.scala @Translator @Support @Clocking @LeanModel | emit | Commit one enabled full-word write to an observable memory. Compare addressed and unaffected words for all small states | Change a second address |
| MEM5 | MEM4 | @src/Memory.scala @Translator | emit | Preserve disabled symbols for a two-lane write mask including all-zero mask | Reverse lane order |
| MEM6 | MEM3 MEM4 QA1 | @src/Memory.scala @Translator @Support @Clocking @LeanModel | emit | Model one MemReadWrite port with doRead and readFirst. Reject unimplemented combinations | Return new data on a read-first case |
| MEM6a | MEM6 | @src/Memory.scala @Translator @Clocking | emit | Add doRead with writeFirst and check the new word on the write edge | Return old data |
| MEM6b | MEM6 | @src/Memory.scala @Translator @Clocking | emit | Add dontRead with the required dontCare setting. Check hold during writes | Update the output during a write |
| MEM6c | MEM6 X1a | @src/Memory.scala @Translator @Clocking | emit | Cover unspecified during-write combinations under the reviewed choice policy. Refuse invalid pairs | Treat a simulator choice as the only allowed value |
| MEM7 | MEM2 MEM4 QA1 | @src/Memory.scala @Translator @Support @Clocking @LeanModel | emit | Model MemReadAsyncWrite for equal-width write-first Verilog semantics | Allow a mixed-width port with no matching RTL |
| MEM8 | MEM3 MEM5 X1a | @src/Memory.scala @Translator | emit | Define two-port same-address read/write collisions by supported readUnderWrite policies | Pick a single simulator result for dontCare |
| MEM9 | MEM5 X1a | @src/Memory.scala @Translator | emit | Separate disjoint and conflicting simultaneous writes. Preserve hardware restrictions | Give a Scala iteration order priority without a contract |
| MEMA | MEM2 N2 | @src/MemoryInit.scala @Translator @src/ManifestWriter.scala | emit | Map explicit ROM contents to word and bit order. Hash initialization files | Accept truncated data or a changed ROM |
| MEMB | MEM6 IP2 | @tests/MixedWidthSpec.scala | emit | Classify mixed-width ports before and after configured memory replacement. Require matching macro semantics | Treat an opaque RAM as a Mem of identical widths |
| MEMC | MEM8 K5 | @src/Memory.scala @src/Events.scala @Clocking @LeanModel @Translator | emit | Exercise a dual-clock read and write with independent edge schedules and collision policy | Ignore a coincident edge |
| A4 | MEM6a MEM6b MEM6c MEM7 MEM8 MEM9 MEMA | @tests/MemoryMatrixSpec.scala | emit | Integrate the supported single-clock memory matrix and enumerate all refused policy combinations | Disable one port check without updating the matrix |
| F0 | - | proposals/formal/ | spec | Define observation, trigger, sampling and temporal history for assert, assume, cover, initstate and formal choices. Specify the reference for each | Use a simulation default as a formal guarantee |
| F1 | F0 QA1 | @src/Properties.scala @Translator @Support | emit | Preserve clocked AssertStatement kind, guard and source on one edge | Convert an assumption to an assertion or drop a required property |
| F1a | F1 | @src/Properties.scala @Translator | emit | Preserve initial triggers and inclusion flags. Check emitted and intentionally excluded properties | Treat an initial trigger as recurring |
| F1b | F1a QA1 | @src/Properties.scala @Translator @Support | emit | Model InitState over a two-step trace with reset | Treat every reset as the initial state |
| F2 | F1b X1a E2 QA1 | @src/Properties.scala @Support @LeanModel @Translator | emit | Implement typed Past with delay and explicit unavailable history for all five types | Supply zero before sufficient samples |
| F3 | F2 QA1 | @src/Properties.scala @Support @LeanModel @Translator | emit | Derive Rose, Fell, Stable and Changed from sampled history | Sample on a change between edges |
| F4 | F1b X1a E2 QA1 | @src/Properties.scala @Support @LeanModel @Translator | emit | Encode formal random expression kinds with correct quantifier and lifetime | Exchange a constant choice and a per-step choice |
