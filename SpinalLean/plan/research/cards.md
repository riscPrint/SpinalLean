# Experiment cards

Each card extends one row of the [verification graph](../verification.md#research-experiments-from-the-literature). Follow the [rules and sources](README.md). The row gives the paths, suite and dependencies. The planner output is authoritative. A card cannot widen a row.

Each card has the same fields. The exit criterion is positive and can fail. The decision says what to do on success, failure or UNKNOWN. Record the decision in `plan/results/ID/review.md`.

## Ready now

### LB0 Search and replay baselines

- **Owner**: proof tooling engineer. **Kind**: build of a measurement tool. **Needs**: nothing open.
- **Question**: How long do search and replay take for the closed proofs, and what manual inputs do they need?
- **Evidence**: A Python runner with its own pinned command table for T1, T3, T4, C4, V3a and S1b. Two clean runs per task. One record per run with all fields from rule 5 of the README. Unit tests with fake commands.
- **Scale limit**: Existing fixtures only. Heavy runs under the lock. No Sail rebuild.
- **Fault**: Count a warm cache run as a replay, or count a timeout as a pass.
- **Exit**: Pass if every listed task has two complete records and replay time is separate from search time where the task has a replay step. Fail if a seeded warm-cache run is accepted.
- **Decision**: Success: LP1, LG2 and LX1 compare with these numbers. Failure: record each task without a separate replay step. Propose a split row for it. UNKNOWN from lock contention: rerun and report queue wait separately.

### LF1 Fault replay

- **Owner**: verification engineer. **Kind**: build of a replay tool. **Needs**: nothing open.
- **Question**: Do the negative controls of closed tasks still fail for their stated reason on the current tree?
- **Evidence**: A runner with a pinned table of task ID, fault command and expected diagnostic. Classes: REJECTED_AS_STATED, REJECTED_OTHER, ACCEPTED, NOT_REPRODUCIBLE. Unit tests with fake commands.
- **Scale limit**: Closed lean and bind tasks with an offline fault command under ten minutes each. Write only LF1 results. Do not edit other results.
- **Fault**: Classify a build failure or a missing file as REJECTED_AS_STATED.
- **Exit**: Pass if every listed fault gets one class and the seeded missing-file fault gets NOT_REPRODUCIBLE. Fail otherwise.
- **Decision**: Success: give the table to the maintainer. Any ACCEPTED fault: report it so that the maintainer can reopen that task. NOT_REPRODUCIBLE: report the missing input. This row changes no CI and no registry.

### LG1 Circular proof graph

- **Owner**: Lean proof engineer. **Kind**: research prototype. **Needs**: T0 and T3, both closed.
- **Question**: Can a small Lean checker accept assume-guarantee graphs with cross-cycle cycles, and reject unsound same-cycle cycles, with a kernel-checked soundness theorem?
- **Evidence**: A soundness theorem for nodes with same-cycle and cross-cycle edges over a generic transition system. A fixture with two registers whose guarantees depend on each other through a cross-cycle edge. The CONDITIONAL report lists open leaves. `#print axioms` output.
- **Scale limit**: At most ten nodes. Fixtures that are not processors. No hardware claim.
- **Fault**: Accept a same-cycle cycle that proves a false lemma, or assume a child lemma in the reset cycle.
- **Exit**: Pass if the theorem and fixture check with standard axioms only and both faults are rejected for the stated reason. Fail if a fault graph is accepted or an extra axiom is needed.
- **Decision**: Success: start LG2. Failure: record the unsound edge class. Restrict the checker to acyclic graphs and propose a new row. UNKNOWN from a timeout: report UNKNOWN as in T4 and split the theorem.

### LC1 Kernel-checked counterexamples

- **Owner**: Lean proof engineer. **Kind**: research prototype. **Needs**: T4 and C4, both closed.
- **Question**: What must a DISPROVED verdict carry so that the kernel confirms the violation on the model of the request?
- **Evidence**: A checker that takes an initial state and one input per cycle. It accepts only if every input satisfies the environment predicate of the request and the unabstracted model violates the property at the stated cycle. Run it on a mutant of the counter fixture. Measure the longest trace the kernel replays within the T4 budget.
- **Scale limit**: Traces up to 4,096 cycles. Dovetail needed 2,048 cycles on BOOM.
- **Fault**: Accept a trace of an abstraction with a free module output, or a trace that breaks the environment predicate.
- **Exit**: Pass if the mutant gets DISPROVED, the correct design accepts no trace and both fault traces are rejected for the stated reason. Fail otherwise.
- **Decision**: Success: LC2 uses this trace format. Failure: keep DISPROVED unavailable and record why. UNKNOWN when traces are too long for the kernel: record the length limit and propose a separate compiled replay row with its trust stated.

### LW1 Progress statement for a reordering core

- **Owner**: formal methods researcher. **Kind**: research. **Needs**: V3a, closed.
- **Question**: Which progress statement fits a reordering core: WEB refinement with a well-founded rank, a bounded response such as n instructions within cn cycles, or the V3a recurrent form? Which environment assumptions does each need?
- **Evidence**: A decision table with the three forms, the V3a statement and their implications. A stalling fixture that each form must reject. A safety-only result that each form must not count as progress.
- **Scale limit**: Specification and small examples only.
- **Fault**: Count a safety bound on a failure counter, or a trace inclusion, as progress. Hide a bounded-response assumption on the environment.
- **Exit**: Pass if a reviewer reproduces the examples and the chosen form rejects the stalling fixture. Fail if the chosen form needs an assumption that the request does not state.
- **Decision**: Success: LW2 uses the chosen form. Failure: keep the V3a form only and record the limit. UNKNOWN: keep V3a and revisit when LO1 closes.

### LI1 Executable intermediate model

- **Owner**: formal methods researcher. **Kind**: research. **Needs**: V0, closed.
- **Question**: Does an executable in-order model between the emitted model and Sail reduce proof work? Where does it belong in the generic engine or the adapter?
- **Evidence**: A specification of the chain from the emitted model through the intermediate model to the Sail adapter, with the composition obligations. Types must fit the V0 interface. A rule that differential runs only select candidates.
- **Scale limit**: Specification and the ADD slice only.
- **Fault**: Give proof credit to an intermediate model that passed only differential runs, or let it read Sail outputs.
- **Exit**: Pass if the reviewed chain composes to the V0 statement without new assumptions. Fail if composition needs an assumption absent from V0.
- **Decision**: Success: start LI2 after LT2. Failure: file no intermediate rows and record why. UNKNOWN: wait for the effort data of V5b.

### LT1 Symbolic tracked instruction

- **Owner**: formal methods researcher. **Kind**: research. **Needs**: RV2b and V0, both closed.
- **Question**: Can one symbolic tracked instruction give a proof that holds for every reorder slot? How does it relate to the explicit RVFI adapter? Should depth be a parameter?
- **Evidence**: A specification of a read-only monitor. A universally quantified tag is fixed at allocation. The tag is a theorem parameter, not a hidden input. RVFI stays the only observation. A comparison with quantified ghost trackers. An example on a two-entry reorder trace and a rejected example.
- **Scale limit**: Specification and traces only.
- **Fault**: Choose the tracked entry from its observed result, let the monitor drive the design, or derive RVFI fields from the monitor.
- **Exit**: Pass if the per-slot statement implies the RV2b ordered trace on the example. Fail otherwise.
- **Decision**: Success: start LO1 and LT2. Failure: use fixed-depth per-slot lemmas only. UNKNOWN: revisit after V5d.

### LS1 Public BOOM-scale targets

- **Owner**: processor integrator. **Kind**: research survey. **Needs**: BO1, closed.
- **Question**: Which public BOOM-scale targets exercise the new engine, and what blocks them today?
- **Evidence**: Three candidate assertions from the BO1 pin or upstream riscv-boom. Use the Dovetail categories: a writeback destination-type chain, a load-store invariant and a failure counter. For each, record the module path, state bits, cut points, the first emitter refusal in the subsystem, the Verilator build time and peak memory under the lock.
- **Scale limit**: Survey only. One configuration. No proof.
- **Fault**: Select a target from an unpublished configuration, or report a subsystem size as the full design.
- **Exit**: Pass if all three targets reproduce from public commits. Fail if any target needs a private input.
- **Decision**: Success: start LC2. File LS2 when the emitter accepts a target subsystem and LG2 closes. Failure: keep fewer targets. UNKNOWN: record the blocking refusal.

## Gated

### LP1 Checked invariant discovery

- **Owner**: Lean proof engineer. **Kind**: build of a checked discovery step. **Needs**: LB0, T3 and C4.
- **Question**: Can an untrusted PDR run on the independently lowered counter RTL supply invariants that Lean checks as T3 obligations?
- **Evidence**: Clauses mapped through the C4 state correspondence to Lean predicates. Lean proves initiation, consecution and consequence. The solver name and version are recorded as untrusted. Search and replay times in the LB0 format.
- **Scale limit**: The counter and one second fixture with at most a few hundred state bits. No processor.
- **Fault**: Accept an invariant that is inductive only with an unchecked strengthening, or credit the solver verdict.
- **Exit**: Pass if Lean accepts the mapped invariants for both fixtures without manual clause edits. Fail otherwise.
- **Decision**: Success: start LP2 and LG2. Failure: record the mapping gap. UNKNOWN from a solver timeout: record the budget and keep the obligation open.

### LP2 Certificates or re-proof

- **Owner**: formal methods researcher. **Kind**: research. **Needs**: LP1.
- **Question**: Should a model checking result enter through a checked certificate, or always through a Lean proof? What does each add to the trusted base?
- **Evidence**: A trust inventory for each route: Yosys, AIGER or BTOR2 translation, certificate checker, SAT solver and native LRAT checking. LP1 timings. An accepted and a rejected example.
- **Scale limit**: The LP1 fixtures only.
- **Fault**: Admit a verdict without a certificate, or approve a native code dependency without review.
- **Exit**: Pass if the reviewer reproduces both examples and the trust inventory is complete. Fail otherwise.
- **Decision**: Certificate route: file an import check row and a separate trust review for the maintainer. Lean route: no new trust. UNKNOWN: keep the Lean route.

### LM1 Weak memory observations

- **Owner**: formal methods researcher. **Kind**: research. **Needs**: LI1, V9 and V10.
- **Question**: What observations and reference does a multi-hart claim need? Does the core refinement to an in-order core fit the LI1 chain?
- **Evidence**: A list of missing observations, reference candidates and the single-hart limits of V9 and V10.
- **Scale limit**: Specification only. No fixture.
- **Fault**: Infer cross-hart order from single-hart RVFI traces, or claim weak-memory conformance from sequentially consistent tests.
- **Exit**: Pass if a reviewer confirms each missing observation against the cited sources. Fail otherwise.
- **Decision**: Research only. Success: file LM2 when a multi-hart fixture with explicit memory events exists and a reference is pinned. Failure or UNKNOWN: multi-hart stays unsupported.

### LG2 Proof graph on an emitted handshake

- **Owner**: Lean proof engineer. **Kind**: build. **Needs**: LG1, LP1 and V5c.
- **Question**: Does the LG1 checker work on an emitted fixture with a circular ready and valid handshake?
- **Evidence**: A graph over the V5c model with a cross-cycle edge between producer and buffer. Nodes are closed in Lean or by LP1 invariants. The graph reads only model signals, not the RVFI adapter. A clean replay from the stored graph. LB0 fields.
- **Scale limit**: The V5c fixture. At most twenty nodes.
- **Fault**: Remove the delay from the cross-cycle edge.
- **Exit**: Pass if the replay proves the graph with empty caches and the fault is rejected. Fail otherwise.
- **Decision**: Success: start LX1. Failure: record the blocking node. UNKNOWN: report CONDITIONAL with the open leaves.

### LC2 BOOM counterexample replay

- **Owner**: verification engineer. **Kind**: build. **Needs**: LC1 and LS1.
- **Question**: Can a candidate counterexample from a subsystem be confirmed on the full pinned BOOM?
- **Evidence**: A program and the target monitor replayed in Verilator on the full design. A record of the confirmed or spurious class.
- **Scale limit**: One LS1 target. At most 4,096 cycles. Under the lock.
- **Fault**: Report the subsystem trace as confirmed.
- **Exit**: Pass if the classification reproduces on a clean build. Fail otherwise.
- **Decision**: Confirmed: report a bug, not a Lean DISPROVED. File a Lean replay row when the emitter accepts the design. Spurious: keep the trace as input for LS2. UNKNOWN from a simulation limit: record the limit.

### LO1 Reorder fixture

- **Owner**: fixture engineer. **Kind**: build. **Needs**: LT1 and V5c.
- **Question**: Can the emitter produce a small reordering ADD core with an explicit binding?
- **Evidence**: An ADD fixture with a reorder buffer of depth 2 and 4, completion out of order, retirement in order and a distinct explicit binding.
- **Scale limit**: Two depths. One instruction class.
- **Fault**: Retire a younger completed entry before an older one.
- **Exit**: Pass if both depths emit with a reachable positive trace and the binding validates. Fail otherwise.
- **Decision**: Success: start LT2 and LW2. Failure: record the refusal as a compiler gap. UNKNOWN does not apply, because this row has no proof search.

### LT2 Tracked instruction proof

- **Owner**: Lean proof engineer. **Kind**: build. **Needs**: LO1, RV2b and V5b.
- **Question**: Does one tracked-instruction proof hold for every slot and transfer to a larger depth?
- **Evidence**: The tracked relation proved for every slot at depth 2. The unchanged proof replayed at depth 4. LB0 fields.
- **Scale limit**: Depths 2 and 4.
- **Fault**: Prove depth 2 only and report depth 4.
- **Exit**: Pass if the depth 4 replay succeeds without new lemmas. Fail otherwise.
- **Decision**: Success: start LI2. Failure: record the depth dependence and file a parameterised row. UNKNOWN: report the open slots.

### LW2 Progress on the reorder fixture

- **Owner**: Lean proof engineer. **Kind**: build. **Needs**: LW1, LO1 and V5e.
- **Question**: Does the LW1 form hold on a reordering fixture?
- **Evidence**: The LW1 form proved on LO1 under the stated fairness rule. All environment assumptions listed.
- **Scale limit**: Depth 2.
- **Fault**: Accept a reachable state where the oldest entry never completes.
- **Exit**: Pass if the proof checks and the fault is rejected. Fail otherwise.
- **Decision**: Success: offer the form to V6 scope through a separate review. Failure: keep V3a scope. UNKNOWN: report the open goals.

### LI2 Intermediate model chain

- **Owner**: Lean proof engineer. **Kind**: build. **Needs**: LI1 and LT2.
- **Question**: Does the chain through an in-order model cost less than the direct LT2 proof?
- **Evidence**: LO1 refines the in-order model, which refines the Sail ADD step. Effort and time compared with LT2 in the LB0 format.
- **Scale limit**: Depth 2 and the ADD slice.
- **Fault**: Credit an intermediate model that passed only differential runs.
- **Exit**: Pass if the composed proof checks. Report the effort ratio either way. Fail if it does not check.
- **Decision**: Success with lower effort: propose the chain for V5d reuse. Higher effort: keep direct proofs. UNKNOWN: report the open hop.

### LX1 Held-out transfer

- **Owner**: proof tooling engineer. **Kind**: build. **Needs**: LG2, LP1 and LB0.
- **Question**: Does the unchanged engine work on a design that its authors did not see?
- **Evidence**: The unchanged engine on a held-out design that is not a processor. Fix the design by digest before the search. Empty caches. LB0 fields.
- **Scale limit**: One design. The LB0 time budget.
- **Fault**: Tune the strategy after seeing the design, or reuse a warm cache.
- **Exit**: Pass if the result and all fields reproduce from a clean run. Fail otherwise.
- **Decision**: Success: report transfer evidence. Failure: record the missing capability as a new research question. UNKNOWN: report it with the budget. It is a valid result.
