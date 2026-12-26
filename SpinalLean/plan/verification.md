# Optional proof and RISC-V work contracts

Use [the work rules](../WORK.md) and [processor contract](../contracts/processor.md). Each row is a small experiment or a specific implementation. A dependency means reviewed completion. These tasks never gate plain Lean emission. A proposal cannot change a trusted profile. An integrator must approve new identities separately before any dependent work.

## Generic proofs and stronger evidence

| ID | Needs | Write | Suite | Deliverable and positive check | Negative control |
|---|---|---|---|---|---|
| T0 | - | automation/goals/ | lean | Define a hardware equality goal over one named output, two symbolic inputs and fixed controls. Reconstruct the exact type | Accept a restricted input range |
| T1 | T0 | automation/arithmetic/ | lean | Automate the existing ADD fixture with checked bit-vector lemmas. Replay ADDW with the same strategy and check axiom closure | Accept the zero-extension mutant |
| T2 | T0 | automation/slice/ | lean | Slice an output cone at a mux. Prove its equality to the original term under fixed controls | Drop a live selector |
| T3 | T0 | automation/invariants/ | lean | Generate reset, preservation and consequence goals for the counter fixture. Prove the original bound | Skip the base case or remove reset |
| T4 | T3 | automation/unknown/ | lean | Test a resource budget on a deliberately hard invariant. Preserve open obligations and report UNKNOWN | Count a timeout as success |
| T5 | T3 MEM5 | automation/arrays/ | lean | Derive read-after-write and frame lemmas for one masked write | Ignore a disabled byte |
| C0 | - | rtl/sequential/semantics/ | lean | Define a separate one-clock DFF transition and pre-edge observation from a tiny Yosys fixture | Use post-edge output in the current step |
| C1s | C0 | rtl/sequential/lower/ | rtl | Independently lower the emitted counter and its synchronous reset and enable. Check the exact source, ports, hashes and allowed cells. Reject initial values and unknown bits | Swap the enable polarity or allow an unrecognized cell |
| C4 | C1s | rtl/sequential/counter/ | rtl | Prove the backend and RTL counter agree for every state and input. Check initial relation and step | Swap reset and enable priority |
| S1 | - | proposals/sub-v2/ | spec | Freeze separate SUB and SUBW claims, controls, pins and reviewed theorem types. Keep v1 intact | Accept swapped operands or zero extension |
| S1r | S1 | integration/sub-v2/reference/ | lean | Rebuild the two total and two partial subtraction roots from the pinned sources. Compare terms, audit dependencies, reproduce the target export and record its candidate digest separately | Supply the ADD export or omit SUBW |
| S1a | S1r | integration/sub-v2/model/ | lean | Prove the four S1 semantics and model goals against the regenerated subtraction sources and the pinned ALU | Swap inputs in the adapter |
| S1b | S1 S1f | integration/sub-v2/rtl/ | rtl | Verify the S1 physical map digest before lowering. Prove both independently lowered outputs match the pinned model. Show that losing the borrow into bit 32 breaks SUB and preserves SUBW | Swap equal-width ports or accept the faulty SUB |
| S1f | S1 | integration/sub-v2/faults/ | rtl | Generate a separate input-swap RTL fault. Reproduce both negative source and netlist pairs from the stored inputs. Give each its own v2 provenance and concrete distinguishing operands | Label a production netlist as the swapped target |
| S1p | S1r S1f S1b | integration/sub-v2/recipient/ | rtl | Prepare and test a separate recipient profile in an isolated checker build. Bind the request, S1 map digest, definitions, export and each RTL and netlist pair. Require separate review before use. Keep v1 and approved pins unchanged | Take a digest from the producer, reuse v1 provenance or substitute the binding |
| S2 | S1a S1b S1p | integration/sub-v2/replay/ | rtl | Use the independently reviewed profile. Reconstruct all six types and both compositions in an offline recipient replay with fresh v2 provenance. Check both RTL faults and preserve Rocket v1 replay | Reuse a v1 package as subtraction evidence |

## Library front end and profile

| ID | Needs | Write | Suite | Deliverable and positive check | Negative control |
|---|---|---|---|---|---|
| RV1 | - | @lib/binding/ | lib | Serialize the explicit RV64 map with Scala standard library only. Use a synthetic two-channel manifest. Round-trip two lanes through the Python validator | Omit one field or infer a missing channel |
| RV1v2 | RV1 N6 | rvfi/check.py rvfi/v2/ | bind | Check explicit maps against a native paired sequential v2 manifest. Check run identity and both artifacts separately from legacy v1. Keep STRUCTURE_ONLY | Accept a standalone run, stale identity, renamed port or mismatched artifact |
| RV1a | RV1 RV1v2 N6 | @lib/binding/ | lib | Bind a real two-lane Bundle to final names and widths from the same elaboration and validate the paired v2 result | Change one direction or reuse another top |
| RV1b | RV1 | proposals/rv32/ | spec | Specify an RV32 schema with explicit XLEN and a 64-bit order counter. Check fixture widths | Truncate order or reuse RV64 register data |
| API1 | RV1a | @lib/api/ | lib | Compile the proposed explicit call against a demo Bundle. Return unsupported until proof replay exists | Accept missing RVFI, wrong width or a success on generation |
| P0 | - | profiles/add/ | spec | Freeze a one-ADD retirement slice. Name reset, independent instruction memory, environment, allowed inputs, progress and excluded traps | Constrain the observed retirement or skip x0 |
| P1 | - | profiles/rva23/index/ | spec | Index each mandatory and optional group by ratified section and privilege. Give each an ID and open status | Remove a mandatory group or inherit a pass from RV64G |
| P2 | P1 | profiles/rva23/requirements/ | spec | Expand one supervisor requirement into configuration, Sail source, observations, extra platform obligations and evidence links | Mark an unobserved property proved |
| P3 | P2 | profiles/rva23/check/ | bind | Validate profile closure on a miniature manifest. Reject incomplete coverage, contradictory options and unsupported parameters | Delete a required extension or promote a test result |
| P4 | P0 | profiles/rv64i/ | spec | Inventory RV64I instruction families, exceptions and environment limits with versioned instruction IDs | Treat every reserved encoding as a mandatory trap |
| P5a | P0 | profiles/add/import/ | lean | Rebuild pinned reference imports for the selected ADD decode and dispatch roots. List dependency differences and trusted effects on both toolchains | Treat the existing clause-only digest as dispatch evidence |
| P5b | P5a | profiles/add/decode/ | lean | Prove the exact ADD encoding, indices and operand order reach the expected generated instruction for the chosen configuration | Decode SUB as ADD |
| P5c | P5a | profiles/add/dispatch/ | lean | Prove the selected generated dispatch branch equals the ADD clause under the slice preconditions. Audit its actual axioms | Invoke a different clause or add an exception assumption |
| P5u | P5a | profiles/add/parameters/ | lean | Rebuild the two generated roots with explicit function parameters for external operations. Check specialization to each original in the kernel on both Lean versions. Audit both dependency lists separately | Retain a hidden external or exchange two parameters of the same type |
| P5t | P5a | profiles/add/transport/ | lean | Check the P5a model changes in Lean. Account for every declaration. Record proofs, unsupported families and toolchain dependencies separately | Count a recursion limit as a pass or omit a changed definition |
| P5d | P5b P5u | profiles/add/openDecode/ | lean | Prove P5b for the P5u decoder for every setting of its external function. Cover the whole word mask and all four hints on both Lean versions | Fix an experimental flag or restrict the source registers |
| P5j | P5d P5c | profiles/add/composition/ | lean | Compose the open decoder and dispatcher with one consistent parameter assignment and the pinned interpreter. Include ADD and all four hints. Prove the original specialization separately | Use different settings in decode and dispatch or drop a hint |
| P5e | P5j | profiles/add/replay/ | lean | Replay the open reference terms independently from a clean export. Check all dependencies and exact statements. Validate the separate links to the originals without adding them to the open export | Hide an external axiom or a changed link under the correct name |
| P5 | P5b P5c P5u P5t P5roots P5e | profiles/add/export/ | lean | Rebuild and replay a separate approved export connecting decode to dispatch. Check reference identity and all retained dependencies independently. Keep unresolved dependencies open | Substitute a handwritten addition or change the interpreter |

The [import audit](results/P5a/review.md) found 73 external declarations
in the generated dispatcher. P5u tests whether they can be passed as
arbitrary functions. It cannot approve an export. A result about a different
decoder is insufficient. The recipient must reconstruct the reference from
pinned inputs. The original specialization check still names the original
external functions. Never erase them from an axiom report. If the exact
reference cannot be justified under the approved rules, P5 stays open.

P5t runs independently of the theorem construction. The P5a inventory
contains 704 changed definitions, six changed theorem statements and
17 declarations that occur on only one side. A text comparison alone
gives no semantic result. Separate verified changes from unresolved
changes. Use the follow-up tasks below for the remaining families.
Keep the toolchain assumptions visible.

For P5d and P5j, the starting state contains machine privilege and a
defined `mseccfg` of arbitrary value. V2 must establish and preserve
these entries. Keep the P0 instruction image independent of the DUT.
Use the same `sys_enable_experimental_extensions` input in both roots.
P5j can expose the selected Sail clauses as computations without
proving all their state effects. V2 owns the continuing PC and GPR
relation. P5e must report the open terms and the specialization
dependencies separately. An independent check of a candidate export
does not approve a new reference pin or change the Rocket v1 checker.

### Follow-up work on the Lean versions

The [P5t ledger](results/P5t/review.md) records local results. The
[assignment table](../profiles/add/transport/work.tsv) lists each
outstanding model declaration by full name. Each family below owns
only its own comparison and its tests. Use the P5a dumps without
patching them. Replay terms in a fresh environment. Check a complete
statement and both dependency lists for each member. Keep an entry
open if a helper, library change or timeout prevents a proof. Split a
family again after the first independent blocker. Work on an operation
outside the ADD slice does not expand the processor claim.

Start with P5tConfig, P5tEnable and P5tDecode for the four open
syntactic dependencies of the decoder. Check whether a helper is
needed on the whole P0 input set before expanding a new family.

| ID | Needs | Write | Suite | Goal | Fault |
|---|---|---|---|---|---|
| P5tDecode | P5t | profiles/add/transportCases/Decode/ | lean | Relate both encdec_backwards functions on every P0 word. Preserve every field and all hint cases. Report the unrestricted comparison separately | Ignore a changed operand index in a decoder branch |
| P5tConfig | P5t | profiles/add/transportCases/Config/ | lean | Check architecture and read_senvcfg for all privileges. Keep the sequence of CSR reads and all missing-register errors | Read a hypervisor field unconditionally |
| P5tEnable | P5t | profiles/add/transportCases/Enable/ | lean | Compare the mutually recursive state-enable helper including the privilege-dependent masks and failure paths | Omit the hypervisor mask for a guest user |
| P5tState | P5t | profiles/add/transportCases/State/ | lean | Compare return, landing-pad state and trigger setup on shared inputs | Discard a failing privilege test |
| P5tCsrs | P5t | profiles/add/transportCases/Csrs/ | lean | Check CSR dispatch and field legalization on all register values | Assume mseccfg is zero |
| P5tScalar | P5t | profiles/add/transportCases/Scalar/ | lean | Compare the generated integer steps, immediate extension and register effects | Read a source after a destination write |
| P5tHelpers | P5t | profiles/add/transportCases/Helpers/ | lean | Relate the character equality instance and the bit and fuel helpers. Cover exhausted fuel | Assume a positive fuel count |
| P5tExcept | P5t | profiles/add/transportCases/Except/ | lean | Relate the exception matchers through constructor or value equality. Preserve unmatched encodings | Exchange two exception constructors |
| P5tAccess | P5t | profiles/add/transportCases/Access/ | lean | Compare access checks, atomic actions and failure paths on shared inputs | Replace an access failure with a successful no-op |
| P5tMemory | P5t | profiles/add/transportCases/Memory/ | lean | Check memory requests, byte widths and write-address effects in order | Reverse the address and data effects |
| P5tWalk | P5t | profiles/add/transportCases/Walk/ | lean | Relate the address walk helpers. Keep stage, permission, fault and cache update fields | Swap the two translation stages |
| P5tInterrupt | P5t | profiles/add/transportCases/Interrupt/ | lean | Relate interrupt masks and delegation helpers including pending-bit writes | Mask a pending interrupt |
| P5tStatus | P5t | profiles/add/transportCases/Status/ | lean | Compare status and counter field legalization including reserved fields | Treat a retained bit as zero |
| P5tFloat | P5t | profiles/add/transportCases/Float/ | lean | Check execute_FCVT_S_BF16 and get_scalar_fp, including the missing Option equality instance | Use one rounding mode only |
| P5tFloatVec | P5t | profiles/add/transportCases/FloatVec/ | lean | Compare lane operations and same-width or widening results with identical external inputs | Select one fixed external operation |
| P5tWide | P5t | profiles/add/transportCases/Wide/ | lean | Check vector widening, masks and accumulator use | Truncate a widened operand |
| P5tUnary | P5t | profiles/add/transportCases/Unary/ | lean | Check unary vector operations after aligning the generated matchers | Conflate elements of different widths |
| P5tNarrow | P5t | profiles/add/transportCases/Narrow/ | lean | Check narrow integer vector operations and source form selection | Treat a scalar source as a vector |
| P5tVector | P5t | profiles/add/transportCases/Vector/ | lean | Check vector integer and mask helpers under the same lane policy | Change a masked-off lane |
| P5tOther | P5t | profiles/add/transportCases/Other/ | lean | Compare crypto and fault-only-first actions separately, including memory faults | Drop the first load fault |
| P5roots | P5t P5j | profiles/add/transportCases/roots/ | lean | For the selected P0 computation, classify which changes affect its observable result. Require proof at both pins or keep the entry open. Include the library assumptions and specialization links | Treat an unused instruction in a sample as unreachable for all inputs |

P5 must review the P5roots results. A definition outside the slice
may remain open only with evidence that the claim does not rely on
its equivalence. An exact proof of the same slice on both versions
still needs a reviewed connection between the statements. It supplies
no general model or standard library equivalence. List any unsupported
dependency in the result and refuse the affected claim.

## Event semantics and the first conditional proof

| ID | Needs | Write | Suite | Deliverable and positive check | Negative control |
|---|---|---|---|---|---|
| RV2 | - | rvfi/trace/basic/ | lean | Define one ordered lane with valid, stall, reset epochs and trap events. Prove append on valid | Consume invalid data or drop a trap |
| RV2a | RV2 | rvfi/trace/lanes/ | lean | Merge simultaneous retirements by order. Check a two-lane same-cycle register dependency | Sort by lane number or accept duplicate order |
| RV2b | RV2a | rvfi/trace/buffer/ | lean | Reorder a bounded out-of-order fixture across cycles. Prove no loss and expose unresolved gaps | Ignore an order hole forever or silently discard overflow |
| RV2c | RV2 | rvfi/trace/reset/ | lean | Specify reset and order initialization, wrap limits and a second reset mid-run | Reuse an event from an earlier epoch |
| V0 | P0 RV2 | rvfi/refinement/interface/ | lean | Freeze a parametric transition, schedule, observation, initial and state relation for the ADD slice. Check a mock step against the shared types | Admit a step that consults a future output |
| V1 | V0 | rvfi/refinement/state/ | lean | Relate initial PC, GPRs, x0 and fetch to independent reference state. Prove a reachable start | Seed the state from observed results |
| V2 | V1 P5 | rvfi/refinement/step/ | lean | Prove one Sail ADD event updates PC and rd with source checks and preserved other registers | Corrupt next PC while keeping arithmetic correct |
| V3 | V1 | rvfi/refinement/progress/ | lean | Prove an accepted request eventually retires under the slice fairness rule. Exhibit an admissible request | Accept a lost pending request |
| V3a | V3 | rvfi/refinement/recurrent/ | lean | Derive recurrent progress from each reachable nonterminal state under continued demand and fair responses. Include readiness before acceptance | Retire once then stall forever |
| V4 | RV1a V0 | examples/add/ | lib | Emit a minimal one-clock ADD fixture, its exact manifest and explicit binding. Produce a reachable positive trace | Suppress valid on one operand pair |
| V4a | V1 V4 | rvfi/refinement/fixture/ | lean | Bind the emitted fixture to V0. Establish reset and observation correspondence to the explicit adapter | Map a post-edge value to the previous event |
| RV3 | V2 V3a V4a RV2c | rvfi/refinement/add/ | lean | Instantiate the step and progress proofs on the ADD fixture. Compose finite prefixes by induction. State both assumptions | Pass permanent stall or a reachable wrong result |
| V5 | RV3 | rvfi/recipient/ | lean | Independently reconstruct the slice theorem and check dependency closure, pins, reachability, progress and bound inputs | Smuggle in an operand assumption or omit progress |
| V5a | V4a T0 | automation/retirement/goals/ | lean | Generate reset, stutter, event and progress goals from a bound ADD request. Compare types with the hand-written obligations | Drop a stutter premise or progress goal |
| V5b | V5a RV3 T1 T3 | automation/retirement/search/ | lean | Automate the ADD step and stutter cases on the first fixture without a saved result | Reuse the proof after changing the data path |
| V5e | V5b V3a | automation/retirement/progress/ | lean | Generate and close readiness and pending-request progress goals on the first fixture using a checked rank | Ignore a reachable non-decreasing stall |
| V5c | V4 | examples/add-buffered/ | lib | Emit a second ADD fixture with a one-entry elastic buffer and a distinct explicit mapping | Overwrite a blocked request |
| V5d | V5e V5c V5 | automation/retirement/reuse/ | lean | Run unchanged strategy and recipient on both fixtures with empty caches. No per-fixture lemmas | Accept a buffered stall or a corrupt result |
| V6 | V5d API1 | @lib/replay/ @lib/api/ | lib | Run the slice end to end from Scala. Report conditional ADD scope with the exact approved ID | Promote ADD to RV64G or accept stale proof output |
| V7 | V2 RV2a | rvfi/refinement/pair/ | lean | Compose two ADD events including a dependent read and a write to x0 | Read the old register after an earlier lane writes it |
| V8 | V1 | rvfi/refinement/trap/ | lean | Model a single synchronous trap with explicit privilege and CSR observations under a new slice | Treat a fault as a normal write |
| V9 | V1 | rvfi/refinement/memory/ | lean | Relate a single aligned load to independent bytes, masks and address under a new slice | Let observed load data define memory |
| V10 | V9 | rvfi/refinement/store/ | lean | Relate a masked store to an external RAM effect and prove a frame condition | Hide a second write between retirements |
| V11 | V8 | rvfi/refinement/interrupt/ | lean | Check one interrupt boundary with a fixed environment and an explicit observation extension | Choose interrupt timing from a bad PC |

## Adoption tests

| ID | Needs | Write | Suite | Deliverable and positive check | Negative control |
|---|---|---|---|---|---|
| B0 | - | examples/borb/pin/ | spec | Resolve Borb e9ebe4c to an accessible immutable source and configuration. List explicit field availability and any gaps | Use a dirty working copy or unverified signal defaults |
| B1-core | B0 | examples/borb/traces/ | sim | Replay compressed next PC, trap destination and stalls with explicit probes in Verilator. Preserve a mismatch or record unknown | Hide failure by patching the program |
| BO1 | - | examples/boom/ | spec | Pin one Spinal BOOM configuration. List first refusal, clocks, memories and explicit retirement ports | Present standalone Rocket evidence as processor coverage |
| PORT | API1 RV3 | tests/portability/ | spec | Prepare blind onboarding instructions and a mock failure. Keep a reserved implementation unseen | Need source inspection or hand-written Lean to run the mock |

## Research experiments from the literature

These rows test methods from recent processor proofs. The [research notes](research/README.md) give the verified sources and rules. The [experiment cards](research/cards.md) give the owner role, question, evidence, scale limit, exit criterion and decision for each row. Tool rows give no proof credit and need no research row. Research rows end in a decision record. Only a reviewed row whose exit criterion passed enters the completion registry. For a research row, that is a positive decision. A failure or UNKNOWN keeps the row open and the rows that need it blocked, until a separate maintainer change to this graph. Gated build rows start only after their research rows close. Rows under `automation/` are the generic engine and must not import the Sail or RVFI adapter. A tool may run the pinned command of a closed task as a subprocess. No row here gates plain Lean emission or a row of the ADD path. Start with LB0, LG1, LC1 and LW1.

### Tools

| ID | Needs | Write | Suite | Deliverable and positive check | Negative control |
|---|---|---|---|---|---|
| LB0 | T1 T3 T4 C4 V3a S1b | automation/baseline/ | bind | Run the pinned commands of T1, T3, T4, C4, V3a and S1b as subprocesses from clean inputs. Record search and replay wall time separately, CPU, peak memory, queue wait, assumptions and manual inputs | Count a warm cache run as a replay, count a timeout as a pass or import the adapter |
| LF1 | - | automation/faults/ | bind | Replay recorded negative controls of closed tasks as subprocesses and classify each as rejected as stated, rejected otherwise, accepted or not reproducible | Classify a build failure or missing file as rejected as stated |
| LP1 | LB0 T3 C4 | automation/discovery/ | lean | Map untrusted PDR invariants of the lowered counter and one more fixture to Lean predicates. Prove initiation, consecution and consequence. Give no credit to another row | Accept an invariant that needs an unchecked strengthening or credit the solver verdict |

### Research questions

| ID | Needs | Write | Suite | Deliverable and positive check | Negative control |
|---|---|---|---|---|---|
| LG1 | T0 T3 | automation/graph/ | lean | Check assume-guarantee proof graphs with same-cycle and delayed cross-cycle edges. Prove soundness and report open leaves as CONDITIONAL on a two-register fixture | Accept a same-cycle cycle or assume a cross-cycle child lemma at the reset cycle |
| LC1 | T3 T4 C4 | automation/cex/ | lean | Prove with standard axioms only that an accepted trace gives a violation of the unabstracted model under the environment predicate. Derive from it with T3 and C4 that the correct counter has no accepted trace. Measure the longest trace within the budget | Accept a trace of an abstraction with a free module output or one that breaks the environment, or use native_decide or ofReduceBool |
| LW1 | V3a | proposals/progress-ooo/ | spec | Compare WEB refinement, bounded response and the V3a recurrent form for a reordering core. Select one with its environment assumptions and a fair reachable witness with actual demand | Count a bounded failure counter or a trace inclusion as progress, or accept fairness that assumes oldest retirement |
| LI1 | V0 | proposals/intermediate/ | spec | Specify an executable in-order model between the emitted model and the Sail adapter with composition obligations that fit V0 | Give proof credit to a model that passed only differential runs |
| LT1 | RV2b V0 | proposals/tracked/ | spec | Specify a read-only symbolic tracked-instruction monitor whose tag is a theorem parameter and relate it to the explicit RVFI trace | Choose the tracked entry from its result or derive RVFI fields from the monitor |
| LS1 | BO1 | examples/boom-targets/ | spec | Select three public BOOM assertions. Record module paths, state bits, cut points, the first emitter refusal and simulator build cost under the lock with pinned tools | Use an unpublished configuration or report a subsystem size as the full design |
| LP2 | LP1 | proposals/certificates/ | spec | Decide between checked model checking certificates and Lean re-proof. List the trusted tools of each route | Admit a solver verdict without a certificate or approve native code checking implicitly |
| LM1 | LI1 V9 V10 | proposals/memory-model/ | spec | List the observations and reference a multi-hart claim needs and the single-hart limits of V9 and V10 | Infer cross-hart order from single-hart traces or claim weak memory from sequential tests |

### Gated build commitments

| ID | Needs | Write | Suite | Deliverable and positive check | Negative control |
|---|---|---|---|---|---|
| LG2 | LG1 LP1 V5c | automation/graphFixture/ | lean | Prove a proof graph with a cross-cycle handshake edge over the emitted V5c model signals only and replay it from storage with empty caches | Remove the delay from the cross-cycle edge or read the binding or RVFI |
| LC2 | LC1 LS1 | examples/boom-cex/ | sim | Replay a candidate counterexample program with the target monitor on the full pinned BOOM in Verilator. Classify it as confirmed or spurious | Report a subsystem trace as confirmed |
| LO1 | LT1 V5c | examples/add-reorder/ | lib | Emit an ADD fixture with a reorder buffer of depths 2 and 4, completion out of order and retirement in order, with a distinct explicit binding | Retire a younger completed entry before an older one |
| LT2 | LO1 RV2b V5b | rvfi/refinement/tracked/ | lean | Prove the tracked-instruction relation for every slot at depth 2 and replay the unchanged proof at depth 4 | Prove depth 2 only and report depth 4 |
| LW2 | LW1 LO1 V5e | rvfi/refinement/progressReorder/ | lean | Prove the LW1 progress form on the reorder fixture under the stated fairness rule with a fair reachable witness under actual demand | Accept a state where the oldest entry never completes or fairness that assumes oldest retirement |
| LI2 | LI1 LT2 | rvfi/refinement/intermediate/ | lean | Prove the reorder fixture refines the in-order model, which refines the Sail ADD step. Compare effort with LT2 | Credit an intermediate model that passed only differential runs |
| LX1 | LG2 LP1 LB0 | automation/transfer/ | lean | Preregister the engine commit. Then an independent second person selects a held-out design and discloses its digest. Run the unchanged engine with empty caches and record all baseline fields | Tune the engine after the reveal, let an engine author select the design or reuse a warm cache |

## Expansion rule

These rows start the proof library. They do not cover a profile. For each missing instruction and configuration, create separately reviewed rows like P5 for dispatch, V2 for state effects, V4 for a fixture and RV3 for composition. Give each a stable profile and requirement ID, disjoint paths, a fault, a command and explicit prerequisites. Share an existing row only after proving its parameter range. Split traps, multi-hart ordering, device effects, translation, permission checks and progress by observable behavior. A maintainer registers these rows before assignment. Unknown and absent requirements remain open. Reserve the real [blind test](../../docs/SPINALLEAN_ACCEPTANCE.md#first-use-on-an-unseen-core) until a complete matching profile can run. PORT prepares the test only.
