# Research from the literature

This folder connects published processor verification results to SpinalLean tasks. The tasks are rows in the [verification graph](../verification.md#research-experiments-from-the-literature). The [experiment cards](cards.md) give the owner role, question, evidence, scale limit, fault, exit criterion and decision for each row. No experiment is implemented yet.

## Two kinds of row

- A **research row** answers one question and ends with a decision record in its results folder. It makes no build commitment. Most research rows use the spec suite.
- A **build row** implements a result. It needs a closed research row with a positive decision. If the research row ends in failure or UNKNOWN, do not start the build row. Follow the decision in the card.

## Start here

All prerequisites of these rows are closed. They have disjoint write paths and can run in parallel.

1. LB0 records search and replay baselines for closed proofs. Later rows compare against it.
2. LG1 checks the soundness of assume-guarantee proof graphs with circular dependencies in Lean.
3. LC1 defines a kernel-checked counterexample for a DISPROVED verdict.
4. LW1 selects the progress statement for a reordering core.

LF1, LI1, LT1 and LS1 are also ready. Start them when an owner is free. The other rows wait for these results or for the ADD fixtures.

## Rules for every row

1. **Status.** Only a Lean kernel replay of the complete statement with audited axioms gives PROVED. Simulation, differential runs and an unchecked solver verdict give no proof credit. A timeout gives UNKNOWN, as in [T4](../results/T4/review.md). A proof graph with an open leaf gives CONDITIONAL and names the leaf. DISPROVED needs a concrete trace that the kernel replays on the unabstracted model of the request (LC1). A trace from a subsystem with free module outputs is only a candidate.
2. **Circular assumptions.** A cycle of assumptions may close only through a cross-cycle edge. That edge assumes the child lemma at earlier cycles only. Same-cycle edges must form an acyclic graph. Assume nothing in the reset cycle. Monitors only read the design.
3. **Generic engine and adapter.** Generic rows write under `automation/`. They must not import `riscv/`, `rvfi/`, `profiles/` or Sail sources. They must run on a fixture that is not a processor. The Sail and RVFI adapter rows write under `rvfi/` or `profiles/`. A generic row fails if its fixture needs the adapter.
4. **Preserved boundaries.** No row gates plain Lean emission or edits the emitter. No row changes the registry, checker, trusted profiles, pins, approved axioms or the Rocket v1 request. New rows depend on the ADD path (V4, V4a, RV3, V5, V5a to V5e). Those rows never depend on new rows. Every processor result names [RVFI fidelity and translation fidelity](../../contracts/processor.md#trusted-inputs-and-assumptions).
5. **Baselines.** Record these fields for each run: search wall time, replay wall time, CPU time, peak resident memory, lock queue wait, the names of all assumptions, manual inputs (lemmas, hints, mappings and their line counts), cache state, tool versions and pins, and the status. A transfer run starts with empty caches on a held-out design. Fix the design by digest before the search starts.
6. **Scale.** Use public sources only: the [BO1 pin](../results/BO1/review.md) of Spinal BOOM and upstream [riscv-boom](https://github.com/riscv-boom/riscv-boom). Keep backlogs for unpublished configurations outside this fork. Run heavy jobs through `scripts/with-lock.sh boom`.

## Sources

All sources were read at the URL given on 2026-12-23. Each line records what we use and what the source does not show.

| Source | Finding used | Limit | Rows |
|---|---|---|---|
| [Dovetail](https://arxiv.org/abs/2612.25480), Abdullah, Ulitzsch, Song and Yan, 2026 | Assume-guarantee proof graph checked by a 1.1k-line trusted base. Cross-cycle edges delay the child lemma by one cycle and allow circular dependencies. Monitors pass a static read-only check. On MegaBOOM (1.3 million state bits) it proves and recertifies 10 of 25 selected non-local designer assertions, gives conditional proofs for 11 and refutes 1. The refutation is a 2,048-cycle program replayed on the full design in Verilator. The writeback destination-type assertion closes with an 8-node chain that follows the pipeline stage by stage. Search took 23.7 h of wall time (258 h summed). Recertification took 17 min. Monolithic rIC3 peaked at 66 GB per query. | Safety properties only. The refuted assertion bounds a failure counter. It is not a progress proof. Yosys and rIC3 are in the trusted base. Open leaves stalled on monitors with 400 to 2,500 ghost bits that quantify over all branch tags. | LG1, LG2, LC1, LC2, LB0, LT1, LS1, LW1 |
| [TheoremV](https://arxiv.org/abs/2611.36857), Cao et al., 2026 | Executable intermediate models between RTL and reference, filtered by differential runs, then proved in Lean. On RIDECORE (dual-issue, out-of-order) it found ten bugs and proved the repaired core for all 31 implemented RV32I instructions. The theorem combines a committed-trace prefix (PCs, non-x0 writes, word stores) with a bound: n valid instructions commit within 4,751n cycles. | The precondition excludes exceptions, unaligned accesses, self-modifying code and the unimplemented instructions. The proof also relies on native LRAT checking. The PicoRV32 proof assumes FENCE has rd = 0. One clock only, no x or z values. Its RTL to Lean compiler is Yosys-based, not a Spinal emitter. | LI1, LI2, LW1, LP2 |
| [Lee and Kang](https://arxiv.org/abs/2607.18727), 2026 | Out-of-order multiprocessor proved against an in-order weak-memory ISA in Rocq. The proof splits into a core refinement to an in-order one-instruction core and a system refinement to the ISA. | Trace inclusion gives safety only. Eventual retirement is out of scope. No fences, no mixed-size accesses. Caches, renaming, scoreboarding and superscalar issue are omitted. | LM1, LI1, LW1 |
| [CHERIoT-Ibex](https://arxiv.org/abs/2502.04738), Ploix et al., 2025 | The memory interaction stream equals the Sail stream from the same initial state. A pipeline follower aligns the core with Sail. Liveness holds under bounded memory response and bounded interrupt arrival. Invariants come from counterexamples to k-induction. | In-order three-stage core. Invariants were found by hand and are specific to the microarchitecture. The liveness bounds are environment assumptions. | LT1, LW1, LP1 |
| [ISA-Formal](https://alastairreid.github.io/papers/CAV_16/), Reid et al., CAV 2016 | Per-instruction end-to-end checks against a mechanically translated architecture specification. Applied to eight Arm processors, including out-of-order ones. | The paper presents a bug-finding method. It does not claim complete correctness or progress. | LT1 |
| [Andes, DVCon Taiwan 2024](https://dvcontaiwan.org/wp-content/uploads/2024/09/DVCon-Taiwan-2024_1.8_Andes_Adopts-ISA-Formal-On-High-End-Out-Of-Order-Execute-RISC-V-Cores.pdf) | Slides apply ISA-Formal to an out-of-order RISC-V core. The reorder buffer acts as the pipeline follower. Sail supplies a golden instruction model through a translation to SystemVerilog. | Slides only. No completeness, progress or run time claim was found. | LT1 |
| [Lahiri and Bryant](https://www.cs.cmu.edu/~bryant/pubdir/cav03a.pdf), CAV 2003 | Deductive verification of out-of-order models with superscalar issue, branch prediction, exceptions and load-store buffering in a decidable logic (CLU). Unbounded resources such as an arbitrarily large reorder buffer. | Abstract models, not RTL. Invariants and refinement maps are supplied by the user. | LT1, LT2 |
| [Manolios and Srinivasan](https://www.khoury.northeastern.edu/home/pete/research/todaes-safety-liveness-refinement.html), TODAES 2008 | WEB refinement proves safety and liveness together. It detects deadlock, which Burch and Dill correctness misses. | Pipelined machine models in CLU, not RTL. | LW1, LW2 |
| [PDR](https://www.cs.utexas.edu/~hunt/FMCAD/FMCAD11/papers/7.pdf), Een, Mishchenko and Brayton, FMCAD 2011 | Property directed reachability (IC3) produces inductive invariants as clause sets. | The solver is not a checker. Its verdict needs a certificate or a separate proof. | LP1 |
| [Certifaiger](https://fmv.jku.at/papers/YuBiereHeljanko-CAV21.pdf), Yu, Biere and Heljanko, CAV 2021 ([tool](https://github.com/Froleyks/certifaiger)) | Witness circuits certify hardware model checking results. A separate checker validates them with a SAT solver. | The certificate checker, SAT solver and AIGER translation stay trusted. | LP2 |
| [mcy](https://github.com/YosysHQ/mcy) | Mutation coverage with Yosys. A mutation must be detected for the intended reason. | Mutations are generated on RTL, not on Lean terms. | LF1 |

## Deferred topics

These need a trigger before any row is filed. The cards name the trigger.

- LS2: a stage-by-stage proof graph on a public BOOM target. File it when LS1 finds a target subsystem that the emitter accepts and LG2 closes.
- LM2: multi-hart memory ordering. File it when a multi-hart fixture with explicit memory-event observations exists and a weak-memory reference is pinned.
- A certificate import check. File it only if LP2 selects the certificate route and a maintainer reviews the new trust profile.
