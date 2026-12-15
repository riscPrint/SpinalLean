# Conditional processor contract

This is the design target of the optional library. It is not an approved proof request. The only frozen hardware request is [Rocket v1](rocket-v1.json). Keep [decision 0010](../../docs/adr/0010-explicit-rvfi.md) and the [binding format](../rvfi/README.md) in force.

## Caller

The caller supplies the design, its real configuration, an approved matching profile and an explicit complete RVFI adapter. The proposed Scala call looks like this.

```scala
SpinalLean(new MyCore(config)) { dut =>
  dut.riscvVerify(profile = RiscV.RV64G, rvfi = dut.io.rvfi)
}
```

The example assumes a compatible typed Bundle. For a different shape, require an explicit field and channel map. Validate against final elaborated outputs. Never infer, silently fill or drop a field. The caller should need no internal pipeline description, ELF, custom Lean lemma or proof script on a supported profile. A missing feature must leave the request open with a diagnostic. A core may require new reusable automation before this succeeds.

## Trusted inputs and assumptions

The recipient fixes the request before search. Bind the hardware revision and parameters, model, emitted RTL identity where applicable, event clocks and reset epochs, top and lane map, XLEN, instruction lengths, privilege modes, extensions, initial relation, memory and device semantics, legal schedules, fairness, reference revisions, generator options, approved axioms, theorem schemas and mandatory requirement IDs. Derive requirements from the approved profile. Do not accept these choices from a submitted proof.

Every processor report must name both project assumptions.

1. **RVFI fidelity** means the explicit wires faithfully report all relevant architectural events and effects exactly once with the right order information. Instrumentation preserves the design. The structural validator cannot prove this.
2. **Translation fidelity** means the emitted Lean transition system faithfully represents the chosen hardware under the declared digital semantics.

These assumptions do not assert correct operands, instructions, results or progress. Check all observable consistency conditions. Expose environmental restrictions and tool trust separately. Do not assume an enabled instruction never occurs or that the design retires. Additional evidence may discharge an assumption in a different claim.

## Required theorem shape

For every legal initialization, program, input schedule and possible model execution, there must exist a consistent execution of the pinned Sail configuration under the same external inputs. After accounting for permitted stutters, every observed architectural event must match that execution in order. The relation must continue across events. Never choose a fresh Sail state per instruction. Implementation choices may select one of several legal outcomes.

| Obligation | Minimum evidence |
|---|---|
| Start | A feasible reset and initial relation, plus coverage witnesses for required event classes. Keep all legal initial states in the theorem. |
| Trace | Order valid reports across lanes and cycles. Preserve same-cycle dependencies. Detect duplicates, gaps and lost buffered events. Specify reset, wrap and reordering bounds. Reject unsupported rollback. |
| Step | For a related state, prove each observed transition agrees with independent fetch, decode, source values, writes, PC, traps and effects. Establish the next relation or preserve it on a permitted stutter. |
| Progress | Under approved external fairness, eventually make architectural progress whenever required, including after previous progress. Model permitted waits, reset and termination. A single reachable retirement is insufficient. |
| Completeness | Check all profile IDs, observation extensions, coverage and absence of extra assumptions. State precisely which memory, device and platform effects are observable. Leave missing properties open. |

Use the [RVFI specification](https://yosyshq.readthedocs.io/projects/riscv-formal/en/latest/rvfi.html) for ordering and optional signals. The initial structural validator covers only a subset. A strictly ordered single-lane contract can reject a reordering core. It cannot claim that core is wrong. When an observation cannot express a requirement, add an approved observation contract or report unsupported.

## Reference and result

[Sail RISC-V](https://github.com/riscv/sail-riscv) supplies the architecture. Use the [pinned generation process](../riscv/README.md) and [compatibility evidence](../compat/README.md). Check the exact generated clause, selected interpreter, dispatch, state and effects for each claim. The ADD result theorem alone skips instruction fetch and decode. The [RVA23 profile](https://docs.riscv.org/reference/rva23/rva23-profiles.html) also has requirements beyond base integer instructions. A matrix entry needs normative text, applicable parameters, a reference or another reviewed rule, observations, evidence and status.

Automation constructs proofs. The [Lean proof system](https://lean-lang.org/doc/reference/latest/Tactic-Proofs/) checks the resulting terms. Merely compiling the two definitions supplies no refinement proof. A recipient must reconstruct exact types, validate identity, replay terms and check all transitive axioms. Reject stale evidence, circular definitions, added hypotheses, missing goals and unapproved axioms. An unsupported case, timeout or failed proof search cannot certify a design. Require a checked witness to call a property false.

Only a fully discharged request may pass its declared conditional scope. Every required proposition under the fixed assumptions must be PROVED. Display the assumptions even on success. A smaller slice cannot satisfy a larger request. Preserve [status semantics](../../docs/FORMAL_VERIFICATION_PLAN.md#proof-automation). Independent RTL correspondence is optional for this processor target and mandatory for the original Rocket certificate.
