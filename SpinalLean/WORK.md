# Parallel work on SpinalLean

Start with [the contributor guide](CONTRIBUTING.md). Each row is one assignment. Search the fork's issues for the ID before claiming it. Open one issue per unclaimed ID, name the owner and record the base commit. If issues are disabled, coordinate in draft pull requests. The first three columns set the boundaries. Keep the task open until a second person reproduces the last column.

| ID | Prerequisite | Owned area | Deliverable and acceptance |
|---|---|---|---|
| RV1 | Ready | rvfi/scala | Add an explicit Scala binding builder that emits [the agreed format](rvfi/README.md). Round-trip two channels. Reject a missing field, no inference. |
| API1 | RV1 | api/scala | Expose the [one-call API](README.md#processor-interface). Compile a typed explicit example. Reject absent RVFI and width mismatch. Return unsupported until a checked proof is available. |
| RV2 | Ready | rvfi/trace | Define ordered Lean retirement traces. Check resets, stalls, simultaneous retirements and traps. Reject duplicate or skipped order numbers under the specified conventions. |
| RV3 | RV1, RV2 | rvfi/refinement | Check a conditional RV64 ADD retirement theorem with pinned Sail input and independent state. Require a reachable event and reject a permanently stalled core. Report both assumptions. |
| PORT | API1, RV3 | tests/portability | Prepare the [unseen-core test](../docs/SPINALLEAN_ACCEPTANCE.md#first-use-on-an-unseen-core). Run only after full profile support. Keep the reserved implementation out of development. |
| B1-core | Ready | examples/borb | Pin Borb e9ebe4c and document its explicit map. Use Verilator to check compressed next PC, trap writes and stalls against the core. Preserve a reproducible counterexample or state unknown. |
| A3 | Ready | backend | Support feedback that crosses a register boundary. Compare pre-edge outputs and post-edge registers. Reject a true combinational loop. |
| A4 | A3 | backend | Add single-clock memory semantics. Check read latency, masks and collisions. Reject unspecified read-during-write behavior until modeled. |
| C4 | Ready | rtl/sequential | Lower a one-clock counter independently. Prove reset, hold and update for all states against the backend. Reject a reset-priority mutant. This strengthens RTL evidence separately. |
| S1 | Ready | proposals/sub-v2 | Propose a separate SUB and SUBW contract and tests. Show operand swap and wrong sign extension fail. Keep Rocket v1 byte-identical. |
| S2 | S1 | integration/sub-v2 | Prove the reviewed subtraction results against generated hardware and Sail. Replay both faults. |
| P1 | Ready | profiles/rva23 | Derive a versioned requirement matrix from the ratified profile. Identify missing Sail, memory, timing and platform obligations. Mark unproved requirements open. |
| T1 | Ready | automation | Generate a reusable arithmetic proof for the existing ADD fixture. Recheck the original theorem type and allowed axioms. Fail on the existing mutant. |

IDs are local to this table. See [the plan](../docs/FORMAL_VERIFICATION_PLAN.md) for M0–M11 and the historical Rocket packages. RV3 is a single-instruction demonstration. A processor certificate also needs the complete profile, progress, legal environments and coverage. The longer-term targets are a small existing core, BOOM retirement and speculation, and finally RVA23S64. No date or profile compliance is implied.

The integrator owns this table, status, shared build scripts and CI. Sequence changes to shared files in separate PRs. A task can introduce its own fixtures and tests below its owned directory. If it needs to change an interface outside that directory, stop at a proposed contract and coordinate the dependent tasks. A reviewer must reproduce negative controls from a clean checkout before integration.
