# SpinalLean verification plan

For current compiler scope and work sequencing use the [fork roadmap](../SpinalLean/ROADMAP.md). This document records verification milestones and earlier design decisions. The [conditional processor contract](../SpinalLean/contracts/processor.md) governs the RVFI target. Requirements for independent RTL correspondence below apply to the stronger verified build and Rocket v1.

**Rocket v1 replayed. M4 in progress.** See [current assignments](../SpinalLean/WORK.md). See the [Rocket v1 request](../SpinalLean/README.md). The first deliverable is a replayable proof of Rocket ADD and ADDW against Sail, tied to the emitted RTL. The [offline checker](../SpinalLean/integration/README.md) accepted both combinational results and rejected the zero-extension mutant.

Start with the [execution plan](#execution-plan), [protected library](#protected-risc-v-proof-library) and [acceptance checklist](SPINALLEAN_ACCEPTANCE.md). The [glossary](../GLOSSARY.md) defines certificate terms. Q numbers refer to the design interview.

## Current processor target

[Decision 0010](adr/0010-explicit-rvfi.md) defines the conditional processor proof. Require an explicit RVFI binding. Assume RVFI and translation fidelity. Prove the observed architectural behavior against pinned Sail with separate progress obligations. Keep the stronger RTL target available. The frozen Rocket v1 proof still requires independent correspondence. The profile roadmap starts with RV64I and aims for RVA23S64. Coverage for a smaller profile never establishes the larger one.

## Agreed scope

- Q1. Build a general hardware verification platform. Use RISC-V as the pilot. Keep ISA rules separate from the general hardware model.
- Q2. Require architectural refinement and progress under explicit environment assumptions. A core that stalls forever while memory responds must fail a required progress check. Include externally visible effects such as device writes.
- Q3 and Q4. Keep development builds available. Apply the [verified build requirement](adr/0001-verified-build.md) to the exact emitted RTL. A proof about an internal model alone is insufficient.
- Q5. Aim for fully automatic proof generation, including decomposition, invariant discovery and proof repair. If search fails, report the open obligation. A failed search alone does not establish a hardware bug.
- Q6. Use independent specifications. Start with the official Sail RISC-V model. Deriving expected behaviour from the processor decoder could hide a shared error.
- Q7. Distribute a [proof package](../GLOSSARY.md) with the design. A recipient must be able to check the evidence independently of the proof generator.
- Q8. Track dependencies from the start. Reuse proofs when their assumptions, statements and dependencies remain valid. A predictor change should preserve unrelated ALU proofs and trigger checks of affected integration claims.

## Mathematical foundations

- Q9 and Q14. [Use Lean 4 to check proofs](adr/0002-lean-proof-checking.md). Require checkable evidence from external solvers. Record the remaining trusted components.
- Q11. Define permitted initial states, a transition relation and observations. Supply executable step functions for deterministic behaviour.
- Q12. Preserve hardware hierarchy and component contracts. Allow selective flattening for individual proofs.
- Q13 and Q15. Accept user-defined mathematical, functional, architectural, temporal and protocol specifications. Use the same public interface for RISC-V.
- Q16. Distinguish unknown physical values, simulation X states, implementation choices and environmental choices. For example, an uninitialised register that holds its value cannot choose a fresh bit on each read.
- Q17. Support infinite executions and explicit fairness assumptions. Stage automation for progress proofs separately.
- Q18. Require checked translation validation for each independent RTL certificate. Pursue reusable proofs of translation algorithms and ultimately the compilation chain through synthesis within a documented trust boundary.

## Compiler architecture

- Q10, Q19 and Q20. [Generate Lean directly from SpinalHDL](adr/0003-direct-spinal-lean-backend.md). Require integration with upstream SpinalHDL throughout development. Start with an external phase and aim for an upstream merge. Revisit a separate IR after the first combinational, sequential and processor component proofs. Investigate Yosys as an independent RTL validation route.
- Q21. Share one elaboration between Lean and RTL. Record configuration, dependencies and artifact hashes.
- Q22 and Q23. Optimise generated Lean for proof processing. A successful verified build should require no manual inspection. Retain source provenance across transformations so an agent can trace failures through generated expressions to hardware instances and Scala statements.
- Q24. Keep replaceable generated definitions separate from maintained specifications, contracts and proofs.
- Q25. Report conditional proofs and list open assumptions. Proving compatibility with an IP contract leaves the IP implementation claim open until separate evidence establishes it. Discharge all open contract assumptions before claiming unconditional system correctness.
- Q26. Use [one authoritative Lean model](adr/0004-digital-verification-scope.md). Optimise it for proof processing and check that transformations preserve its hardware semantics.
- Q27 and Q28. Support individual components and check their assumptions at integration. Pilot the public interface against the RISC-V ISA. Use high-level structure to select proof strategies. Establish each contract against the implementation before relying on it.

## Hardware semantics and evidence

- Q29. Model clock edges and reset events with explicit relationships. Cover coincident edges and all permitted relative phases. Allow a simpler single-clock representation with the same semantics.
- Q30. Check digital behaviour under uncertain sampling and stated synchroniser assumptions. Defer analogue metastability characterisation. Any later statistical estimate must identify its data and assumptions separately from proof results.
- Q31 and Q32. Start from every permitted power-on state. Cover reset assertion, release, warm reset and independent domain resets as applicable. Preserve each unknown register value until a write or reset changes it.
- Q33. Specify memory initialisation, latency, masks, collisions and port priority. Cover all permitted behaviours unless a target guarantee narrows them.
- Q34 and Q35. Standardise IP contracts for behaviour, timing, reset, protocol and progress. Automatically check connected guarantees against assumptions. Reject circular progress arguments without an independent justification.
- Q36. Permit nondeterministic choices within the specification. Keep probability claims separate from claims about all allowed executions.
- Q37. Prioritise architecture and RTL. Treat netlists and timing as separate follow-on targets. Show which claims each build establishes. Exclude physical verification.

## RISC-V pilot contract

- Q38 and Q50. Define a [processor-independent contract](adr/0005-riscv-refinement.md) early and develop its proof obligations alongside hardware proofs. Pin the official Sail revision and configuration. Investigate differences from the normative ISA documents. Identify any supplementary specifications and state which claims depend on them.
- Q39 and Q40. Declare register width, extensions, privilege modes, address translation and platform choices. Reject inconsistent configurations. Check required instructions and permitted handling of all other encodings. Use automatic feature discovery for diagnostics only.
- Q41 and Q42. Issue a Lean certificate for all permitted programs, initial states and environments. Require no ELF. For the conditional processor claim, assume faithful explicitly bound RVFI. For the stronger claim, prove mapping and observation fidelity. Include externally visible effects between retirements.
- Q43. Exclude forbidden speculative effects, including device writes and wrong-path traps. Treat timing side channels as a separate claim.
- Q44. Cover applicable exceptions, interrupts, delegation, privilege changes, CSR rules, trap entry and return.
- Q45. Check memory ordering separately, including forwarding, fences, atomics, LR/SC and device accesses. Start with one hart. Require the applicable RVWMO obligations for multicore claims.
- Q46. Cover translation end to end, including page walks, permissions, superpages, accessed and dirty bits, TLB invalidation and faults.
- Q47. Check floating-point result bits and flags for all applicable operands and rounding modes. Preserve the full set of permitted outcomes.
- Q48. Recheck modified cores against the same contract. Compare implementations directly only where the specification and environment justify that comparison.
- Q49. Derive a machine-readable coverage matrix from the declared configuration. Link each requirement to evidence. Block a complete certificate when any applicable requirement remains open, unsupported or dependent on an undischarged internal contract.

## Proof automation

- Q51. Aim for zero required proof annotations beyond the design, reviewed specification and explicit RVFI port binding for processors. Accept optional mappings, invariants and lemmas. Check all supplied claims.
- Q52 and Q53. Build hardware tactics and route each obligation to a suitable proof technique. Examples include bit-vector reasoning for arithmetic and induction for sequential logic.
- Q54 and Q55. Discover candidate invariants from structure, traces and counterexamples. Prove initial validity and preservation. Build a pattern library starting with common SpinalHDL primitives.
- Q56 and Q57. [Separate proof discovery from checking](adr/0006-proof-discovery.md). Make AI assistance optional. Store proofs for deterministic offline replay.
- Q58. Automatically repair affected proofs after changes. Never weaken the claim or add assumptions to restore a pass.
- Q59. Validate and minimise counterexamples. Link them to Scala sources and generate replay inputs, traces and regression tests where possible. An ELF is optional for debugging.
- Q60. Report each obligation as `PROVED`, `DISPROVED`, `CONDITIONAL`, `UNKNOWN`, `UNSUPPORTED`, `TIMEOUT` or `INVALID_MODEL`. Require a validated counterexample for `DISPROVED`. A failed search alone leaves hardware correctness unresolved.
- Q61. Check assumption consistency, relevant reachability and circular dependencies. For example, demonstrate that retirement is possible under the assumptions used to prove retirement correctness.
- Q62. Begin with concrete elaborations. Reuse parameterised theorems after checking the connection between each generated instance and the theorem.
- Q63 and Q64. Schedule independent obligations in parallel with resource limits and a persistent cache. Reuse checked evidence when its dependencies match. Use historical tactics, solver results and invariant templates to guide new searches.

## Verification targets and limits

- Q65 to Q67. Independently parse the emitted Verilog and check it against the Lean model. Start with Yosys and document which parsing and lowering steps must be trusted. Support intermediate checkpoints to locate divergence. Prove reusable transformation rules as the supported subset grows.
- Q68 to Q71. Keep synthesis inputs tool-independent. Start with Yosys for ASICs. FPGA support is optional. Attempt sequential equivalence only for supported transformations with adequate state mappings and library evidence. A process design kit alone does not establish cell semantics. Leave unsupported cells and transformations open. Do not require a general cell library project for the RTL pilot.
- Q72 to Q74. Later, check timing under supplied constraints and delay models. Check path coverage and require justification for exceptions. Distinguish analysis reports from independently checked timing certificates. Leave multi-mode, multi-corner signoff and physical characterisation to silicon engineers.
- Q75. Recheck clock crossings, reset crossings and relevant timing assumptions after synthesis when analysing a netlist.
- Q76. [Separate verification targets](adr/0007-verification-targets.md). The RTL certificate covers architectural correctness and correspondence to emitted RTL. Netlist and timing claims each require the applicable prior evidence. Missing technology inputs leave those claims open without blocking RTL verification.
- Q77. Record artifact identities from the start. Defer comprehensive cryptographic binding of the certificate and dependency graph.

## Developer interface

The [proposed Scala call](../SpinalLean/README.md#processor-interface) is the usability target. A single explicit typed RVFI bundle supplies all of its fields. Its reviewed type defines their layout. Reject ambiguous, absent or incompatible fields. A nonstandard layout requires an explicit adapter. Never search for matching signal names. Profile defaults must fully declare the execution environment. Require explicit choices where the configuration leaves them open.

Make [first use on an unseen core](SPINALLEAN_ACCEPTANCE.md#first-use-on-an-unseen-core) a release test. Keep core-specific proof hints optional. A successful assisted proof remains valuable but cannot close this usability test.

- Q78. Defer public import of third-party RTL. Independent parsing of generated RTL remains part of validation.
- Q79 to Q81 and Q90. Name the project [SpinalLean](adr/0008-spinallean-boundaries.md). Target a native SpinalConfig.generateLean entry point. Separate generation, proof search and certificate checking, with a combined verified build. Keep hardware generation generic, proof automation reusable and Sail integration in a separate RISC-V package.
- Q82 and Q83. Support Scala specifications and direct Lean definitions. Preserve the semantics of SpinalHDL assertions, assumptions and cover statements. Report constructs whose semantics cannot be preserved.
- Q84 and Q85. Provide a standalone CLI and an rvw integration with structured diagnostics. Leave IDE and MCP integration optional and undecided.
- Q86 and Q87. Run verification automatically only when configured. Version the design, specification and verification target together. Keep local worker counts and resource budgets separate.
- Q88 and Q89. Generate Lean source without installing Lean. Automatically resolve pinned proof dependencies and support offline use after setup. Distribute an independent checker that needs neither the original hardware generator nor the search infrastructure.

## Implementation sequence

Q91 and Q92. Develop under `SpinalLean/` in this SpinalHDL fork. Keep `backend/`, `semantics/`, `proofs/`, `riscv/`, `checker/`, `cli/`, `examples/` and `tests/` separable. Test the backend against the BOOM dependency and upstream SpinalHDL from the start. Keep core adapters with their cores. Avoid a permanent compiler fork.

Q93 to Q101. Each milestone requires a reproducible demonstration and recorded evidence. The table describes planned work. Begin Sail and backend development in parallel. Start checking certificates and testing upstream compatibility early. Exercise BOOM components throughout development.

| Milestone | Evidence required |
|---|---|
| M0 | Reproduce a pinned Lean and Sail build and check an arithmetic theorem independently of the emitter. |
| M1 | Compile and execute generated Lean for literals, Boolean logic, signed and unsigned arithmetic, widths, comparisons, muxes, conditional assignments, slices, concatenation and hierarchy. |
| M2 | Prove the real RV64 Rocket ALU ADD and ADDW results against Sail for all operand pairs under explicit control inputs. Detect a zero-extension mutation. This proves neither decode nor retirement. |
| M3 | Complete the first demonstration by checking correspondence to the emitted Verilog and replaying the ALU evidence independently. |
| M4 | Check register updates and resets. Prove a sequential invariant by induction. |
| M5 | Check memory semantics and hierarchical contracts, including integration assumptions. |
| M6 | Discover an invariant automatically and check its proof. |
| M7 | Check conditional RVFI refinement and progress for an existing small core under an explicit configuration. A counterexample is useful evidence but leaves this milestone open. |
| M8 | Prove speculative BOOM component contracts, including allocation and rollback. |
| M9 | Establish BOOM architectural refinement and progress for the selected configuration. |
| M10 | Demonstrate independent distribution and upstream integration. Track upstream merge status separately. |
| M11 | Extend to supported ASIC netlists and timing evidence as follow-on work. |

### Core selection and regression evidence

Use existing cores. Do not build a new teaching processor. Candidates include Spinal BOOM, VexRiscv, VexiiRiscv, NaxRiscv and [Borb](https://github.com/MahirAbbas/borb-risc-v). Retain upstream Chisel BOOM as a reference. Consider PicoRV32 and emitted Chisel RTL when the appropriate import path exists. BOOM remains the scaling benchmark.

Keep the [Borb baseline](https://github.com/MahirAbbas/borb-risc-v/tree/e9ebe4ced070e8062d86ce4cf94990ab4731e5b4) distinct from local edits. Treat suspected bugs as hypotheses until a counterexample is validated. Record the revision, configuration and reproduction evidence for each finding.

Maintain a mutation suite for extension, carry, shift direction, signed comparisons, priority and reset. Include counters, priority encoders, FIFOs, arbiters, register files, ALUs, rename structures, the reorder buffer and whole processors in the benchmark suite. Record proof time, memory, certificate size, replay time, automation success and counterexample quality.

### Research backlog

Q102. Track automatic invariant discovery, architectural mapping, out-of-order scaling, parameterised proofs and proof repair separately from implementation tasks. Keep earlier demonstrations usable when research remains open.

## Testing and acceptance

Apply the [acceptance criteria](SPINALLEAN_ACCEPTANCE.md) before declaring any milestone complete.

- Q103 and Q104. Start whole-core bug finding with Borb. Evaluate VexRiscv for the first complete certificate. Validate historical bug pairs before relying on them.
- Q105 to Q108. Track construct coverage, generate seeded designs and reduce failures. Exhaust small cases when practical. Use Verilator as the only simulator for now.
- Q109 and Q110. Test fraudulent certificates and weakened claims. Pin the reference and explicitly upgrade it with a change report and dependency checks. Keep old certificates scoped to their original revisions.
- Q111 to Q113. Measure human and agent intervention. Write acceptance checklists before implementation. Automatically prepare regression cases and validate them before admission.
- Q114. Preserve the requested claim during optimisation and proof repair. Require negative tests that attempt to hide actual hardware defects, including through a plausible but incomplete input domain.

## Protected RISC-V proof library

Q115 to Q119. [Freeze the verification contract](adr/0009-protected-contract.md) before search. Give the checker the approved contract and actual target independently of the proposed proof package. A package cannot select its own acceptance rules.

| Boundary | Content | Change policy |
|---|---|---|
| Protected RISC-V library | Sail revision, generator and generated semantics, configuration rules, architectural observations, allowed environment, progress requirements and theorem statements | Maintainers review changes separately. Publish a new contract revision and a semantic change report. |
| Protected checker | Requirement catalogue, coverage derivation, expected theorem construction, permitted axioms and evidence rules | Review independently of the candidate proof. Pin the checker and its dependencies outside the worker workspace. |
| Frozen target | Release configuration, RTL, Lean hardware model, port mapping and chosen profile | A change creates a new verification request. Pin the explicit observation mapping. Require a fidelity proof for the stronger target. |
| Writable search workspace | Proof scripts, candidate invariants, tactics, auxiliary lemmas and counterexamples | Workers may replace candidates. Check every dependency before using the result. |

### How a recipient checks a certificate

1. Start with the requested target, approved profile and trusted checker distribution. Compare the actual artifacts with the identities referenced by the evidence. Reject a substituted device, specification or configuration.
2. Derive the required obligations from the protected profile independently of the proof producer. Check each required theorem against the expected type and fixed definitions. A name or count match is insufficient.
3. Check proof terms in a clean environment against pinned declarations. Audit transitive dependencies for unapproved axioms, placeholders and unchecked evaluation. Never run package-provided build scripts, tactics or plugins as part of trusted replay.
4. Check the composition proof. Check required reachability and progress. Discharge internal assumptions except those named by the reviewed conditional target. Expose the approved external assumptions. A missing component guarantee blocks the complete processor certificate.
5. For an independent RTL claim, check the RTL correspondence evidence against the actual release artifact. Require non-interference evidence if the observation build differs. Emit the coverage matrix and the narrowest supported result. Only a fully checked requested target can pass.

**Residual trust.** For the first demonstration, document the Lean kernel and approved foundations, the contract definitions and their correspondence to the intended specification, the Sail translation, the checker and its artifact binding, and the independent Verilog parsing and lowering path. Either validate the conversion from lowered RTL into the checker representation or name that conversion as trusted too. The Lean kernel alone cannot detect a mistranslated specification. Verilator, proof agents and search solvers supply tests or candidate evidence. Their success cannot close a theorem.

## Execution plan

Q120 to Q125. Use the approved work package and coordinate changes to protected inputs. Use isolated worktrees for substantial independent changes. Give each package one owner, a separate reviewer and one reproducible demonstration. Record worktree purpose and cleanup conditions. Integrate against one shared semantics revision. Measure effort before estimating dates.

### First deliverable

Prove the result of ADD and ADDW for all pairs of 64-bit operands on the actual Rocket ALU used by Spinal BOOM. Drive the documented ALU controls directly. Compare the output with the Sail result before architectural register write suppression. Include the controls, input domain and observed output in the protected claim. This scope excludes instruction decode, operand selection, retirement and whole-core correctness.

The core adapter should use the ALU in `spinal-boom/src/main/scala/rocketchip/rocket/ALU.scala`. Check its bindings against `boom/exu/execution-units/functional-unit.scala` and `boom/exu/decode.scala` under the same Scala source root. Keep BOOM signal names out of the generic backend.

### Initial work packages

The identifiers below sequence work after approval. A dependency means the earlier package must supply its reviewed output.

| ID | Owner | Depends on | Output and acceptance |
|---|---|---|---|
| P0 | Shared interface review | Approval | Freeze the two operation claims, port widths and controls, target identity, evidence schema and failure statuses. Include a deliberately weakened claim that the checker must reject. |
| A1 | Compiler | P0 | Insert a compiler phase before Verilog emission. Produce source mappings and matching RTL and Lean artifacts from one elaboration. Test the BOOM dependency and a pinned upstream revision. |
| B1 | Lean and Sail | P0 | Pin Lean, Sail and the RV64 configuration. Generate the reference and prove a simple arithmetic result. Record dependencies and assumptions for M0. |
| C1 | Independent validation | P0 | Derive both expected claims independently. Demonstrate offline rejection of a missing claim, altered operand domain, extra axiom and substituted target on small fixtures. |
| A2 | Compiler | A1 | Implement the M1 construct matrix. Elaborate the existing ALU with a thin adapter. Reject unknown constructs with source locations. |
| C2 | Independent validation | A2 | Compare deterministic cases with Verilator. Parse the same emitted RTL independently. Account for every cell and width used by the proof. Record trusted transformations. |
| B2 | Lean and Sail | A2, B1 | Prove both M2 results over all operands. Connect any simplified Sail definition to the pinned original by proof. |
| C3 | Independent validation | B2, C1, C2 | Check RTL correspondence for both claims. Replay offline with the approved target. Detect the zero-extension mutation and reject attempts to hide it. |
| P1 | Independent reviewer | C3 | Reproduce M0 to M3 from a clean environment. Publish the exact claim, limitations, metrics and acceptance results for review before expanding scope. |

After P0, A1, B1 and C1 can proceed in parallel. C2 and B2 can overlap once their inputs exist. If a dependency fails, preserve the failing fixture and narrow the diagnosis. Keep the requested claim fixed.

### Later work and upstream sequence

- M4 and M5 add state, reset, memory and hierarchy. Introduce Borb regressions as soon as the relevant semantics work. Revisit the need for a separate IR after the component proofs.
- M6 develops invariant discovery. Begin manual component proofs earlier where practical. M7 requires a confirmed VexRiscv profile or another existing supported core. Record the actual elaboration and ISA configuration before freezing its requirements. Do not select a weaker profile to bypass a failure.
- M8 and M9 combine BOOM component contracts into whole-core evidence. An open memory or progress obligation blocks the affected claim. Later research does not invalidate completed component results.
- Test upstream compatibility from A1. Demonstrate the external phase first. Propose minimal generic compiler hooks only where required, then propose native Lean generation. Keep the RISC-V library and search infrastructure separate. M10 tracks distribution and upstream integration. M11 remains follow-on work.

The [existing Lean experiment](LEAN_VERIFICATION_SPIKE.md) describes a Yosys import path. Its translator is no longer the primary route. Its translation tests and block proofs alone cannot establish a verified processor build.
