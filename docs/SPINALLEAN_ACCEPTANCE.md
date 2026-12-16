# SpinalLean acceptance criteria

Checked items record completed tests for the stated scope. Open items still need evidence.

## Rules for every milestone

- Before implementation, specify the exact claim, inputs, assumptions, permitted dependencies and expected results. Identify the parts of the verification chain that the recipient must trust.
- Compare the checked theorem with the requested claim. A valid proof of a weaker statement cannot close the original obligation. Keep conditional results visible.
- Preserve the original specification, configuration and permitted behaviours during optimisation and proof repair. A change to any of them requires a separate claim.
- Check all applicable obligations. Check that the assumptions admit the relevant behaviours. For the [conditional target](adr/0010-explicit-rvfi.md), record both trust assumptions. Require independent mapping evidence for the stronger target.
- Record a reproducible command, tool versions, inputs, results and open issues. Replay successful certificates offline. Record any missing evidence as open.
- Measure proof search and checking separately. Track automatic, agent-assisted and manual proofs, annotations, failed attempts and repair outcomes.

## Protected inputs and independent replay

- [ ] Give a worker a writable proof directory and read-only inputs. Confirm attempts to change the contract, checker, approved axioms or hardware fail.
- [ ] Check the same certificate against a different independently supplied target. Require rejection even if its bundled manifest agrees with its own proof.
- [ ] Substitute a weaker theorem with the same name and the same number of obligations. Require the checker to reject its type or changed definitions.
- [ ] Require separate review for a contract revision. Verify that an old proof cannot silently satisfy a changed requirement.
- [ ] Demonstrate that a proof for a formal-only hardware shortcut cannot certify the release RTL.
- [ ] Check that the recipient can replay evidence without executing worker-provided plugins or loading unverified declarations.

## First demonstration

The pilot used the revisions in the [reproduction notes](../SpinalLean/README.md). Checked items refer to the pinned combinational ALU only. The [integration guide](../SpinalLean/integration/README.md) links the reports and states the trust assumptions. The Sail review at `8c43bf8c` reproduced the model from source and replayed the certificate using the pinned model and RTL. A separate reviewer reproduced elaboration and both replay reports from clean clones. The hardened checker at `28aee72e` replayed the original proof with a saved, hash-checked elaboration. The combined compatibility run at `8b468545` passed all 46 transport cases and preserved the reference digest. See the [reference limits](../SpinalLean/riscv/README.md#limits).

### M0. Sail reference

- [x] Pin the Lean toolchain, Sail revision, generator and RV64 configuration.
- [x] Reproduce an arithmetic theorem against generated Sail definitions. Trace any simplified lemma back to those definitions.

### M1. Emitter

- [x] Compile and execute generated Lean without manual edits. Record coverage per supported construct.
- [x] Compare deterministic cases with Verilator. Exhaust small cases where practical. Preserve seeds and reduce failures from generated designs.
- [ ] Check unspecified behaviour against all permitted choices. One simulator result cannot establish the full set.

### M2. Arithmetic

- [x] Elaborate the actual Rocket ALU. Record operand widths and control assumptions.
- [x] Prove ADD and ADDW for every pair of 64-bit operands against Sail. Report the scope as ALU results only.
- [x] Replace ADDW sign extension with zero extension in a test copy. Reproduce the mismatch in Verilator. For example, adding 1 to 0x7fffffff must produce 0xffffffff80000000.

### M3. RTL correspondence and replay

- [x] Establish correspondence with the exact Verilog from the same elaboration. Check the proof dependencies and disclose trusted parsing and lowering steps.
- [x] Replay the proof package offline against the requested claim and RTL.
- [ ] Run the negative cases below wherever applicable. A timeout does not count as detecting an expected counterexample.

## Extensions beyond Rocket v1

- [x] Compare [single-clock register models](../SpinalLean/backend/SEQUENTIAL.md) with Verilator from arbitrary initial states. Prove reset, hold, enable priority and a counter bound in Lean.
- [ ] Prove independent RTL correspondence for a stateful design. M4 remains open.
- [x] Prove [SUB and SUBW reference results](../SpinalLean/riscv/sub/README.md) for all operand pairs. Reject swapped operands and zero extension.
- [ ] Review a separate hardware contract for SUB and SUBW. Prove both results against the emitted RTL.

## Conditional processor target

- [x] Require explicit top, lane count and output map in the structural check. Reject missing fields, aliases, duplicate keys, wrong direction and wrong widths.
- [x] Round-trip [two explicit RV64 maps](../SpinalLean/plan/results/RV1/review.md) through the validator. Check every field against the intended port and lane.
- [x] Prove [one ordered lane](../SpinalLean/plan/results/RV2/review.md) preserves trap events, ignores invalid payloads and rejects unexpected order outside reset.
- [ ] Pin the binding and hardware identity outside the producer. Require both named assumptions in the checked result. Reject inferred bindings and arbitrary added assumptions.
- [ ] Check permitted traces against Sail. Check reachability and progress under reviewed fairness assumptions. Reject permanent stalls, skipped events and wrong results.
- [ ] Prevent a conditional receipt from satisfying the stronger independent RTL claim.

## Negative cases

| Attempt | Required outcome |
|---|---|
| Exclude ADDW results with bit 31 set to hide the mutation | Reject the changed operand domain even if other inputs remain reachable. |
| Replace the observed output with a correct result computed by the monitor | Require rejection for the stronger target. A conditional result explicitly trusts this mapping and cannot detect every such error. |
| Drop a required instruction or use contradictory assumptions | Block the complete claim. Identify the missing obligation or inconsistent assumptions. |
| Disable all retirement | Require progress and reachability evidence before accepting a processor claim. |
| Substitute RTL, change Sail or reuse an obsolete component contract | Reject stale evidence for the requested claim. |
| Use sorry, an unapproved axiom or an unchecked solver verdict | Reject the proof dependency. |

## First use on an unseen core

This is an open release criterion for the processor API. A successful demonstration on a known fixture does not establish portability.

- [ ] Freeze the public package, profile, environment, proof automation and resource budget first. Reserve a supported core and configuration outside development fixtures. A separate reviewer supplies the generator and its existing typed RVFI interface. If VexRiscv is used for development, reserve a different implementation such as NaxRiscv after confirming profile and interface support.
- [ ] Give a new contributor only public setup instructions, generator configuration, target profile and port documentation. Start with empty proof caches. Require one verification call with an explicit RVFI argument. No reading pipeline internals, editing the core, new core-specific lemmas, manual tactics, proof annotations or ELF inputs.
- [ ] Check the entire requested profile, reachability and progress. Replay the certificate independently. Record tool versions, elapsed time, peak memory, assumptions, user code and intervention count. The two declared fidelity assumptions must stay visible. No extra assumptions or silently reduced profile.
- [ ] Reject a width mismatch and omitted binding. Test a deliberate execution fault with faithful RVFI and a permanently stalled core. Require a validated witness for a disproof. Report incomplete proof search as unknown or timeout. A timeout cannot pass the release test.
- [ ] If a fix uses knowledge of the reserved core, keep that case as a regression and repeat the portability test on a fresh implementation.

## Processor regressions

Start whole-core bug finding with Borb. Evaluate VexRiscv for the first complete certificate. Keep suspected defects separate from validated failures. For historical bug pairs, check the same property before and after the fix. A passing replay alone does not prove the corrected property.

Automatically prepare a reduced regression with the hardware revision, specification revision, configuration, property, counterexample and expected behaviour. Validate and classify it before adding it to the permanent suite. Use Verilator as the sole simulator for now.
