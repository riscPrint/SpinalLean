# Start processor verification with explicit RVFI bindings

Use the [conditional processor contract](../../SpinalLean/rvfi/README.md). Require explicit binding for every lane and field. Assume RVFI fidelity and SpinalLean translation fidelity for this target. Preserve both assumptions in the theorem context and the recipient's report. The processor proof must still establish the observed behavior against Sail and meet progress and coverage requirements.

A proof of observation fidelity relates a core's architectural effects to its trace. It can require invariants for speculation, rollback, memory effects and instrumentation. Defer this work and independent translation validation as prerequisites for the conditional processor target. Keep both as separate ways to strengthen the result.

This decision updates the processor scope of decisions 0001 and 0005. It leaves the Rocket v1 contract, checker policy and RTL certificate requirements unchanged.
