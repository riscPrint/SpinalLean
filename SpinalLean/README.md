# SpinalLean

SpinalLean aims to generate Lean hardware models directly from SpinalHDL and check them against independent specifications. The [implementation plan](../docs/FORMAL_VERIFICATION_PLAN.md) and [acceptance tests](../docs/SPINALLEAN_ACCEPTANCE.md) define the work. The first target is the Rocket ALU used by Spinal BOOM.

The [single-clock backend](backend/SEQUENTIAL.md) generates state transitions. The [SUB and SUBW package](riscv/sub/README.md) proves the Sail arithmetic. Both extensions are separate from the Rocket v1 certificate.

## First proof contract

The independent checker takes [the approved request](contracts/rocket-v1.json) and the actual emitted RTL from the recipient. A proof package cannot replace either. The request fixes two operation claims. The reference package must prove its result functions against pinned generated Sail semantics. The compiler must elaborate once and retain the actual port mapping and emitted Verilog. Bind the selected core parameters, generated artifacts, toolchains and approved dependencies before checking a concrete run. An unbound request is not a certificate.

Use Lean 4 namespace `SpinalLean`. The backend supplies `rocketOut (fn : BitVec 5) (dw : BitVec 1) (a b : BitVec 64) : BitVec 64`. The reference supplies `sailAdd` and `sailAddw`, each of type `BitVec 64 → BitVec 64 → BitVec 64`. Put adapters in separate modules. Keep the compiler generic. Prove equality for every operand pair. Require a separate RTL correspondence proof for the same ports and operation settings.

Reject any proof restricted to operands whose low-word sum has bit 31 clear. That restriction hides the zero-extension defect on 0x7fffffff plus 1. Reject a missing operation, changed definition, stale target or unapproved proof dependency. No decode, retirement or processor claim follows from this component contract.

Use the [plan's result statuses](../docs/FORMAL_VERIFICATION_PLAN.md#proof-automation). Only PROVED closes a required obligation. The offline checker at local commit `d6d6363b` accepted the two Rocket results and rejected a zero-extension mutant. The [accepted report](integration/evidence/rocket-accepted.json) and [mutant report](integration/evidence/rocket-rejected.json) record both results.

## Reproduce the pilot

Use this checkout and a clean spinal-boom checkout at `86bc27f`. The workstation components were consolidated at `8406db14`. The table lists the source revisions for the original run.

| Component | Commit |
|---|---|
| Direct SpinalHDL backend | `38a21a46` |
| Stored generated Sail model and proofs | `9806258e` |
| Lean 4.36 compatibility | `cab19950` |
| Rocket fixture and proof in spinal-boom | `86bc27f` |
| Offline checker and reports | `d6d6363b` |

Follow the [replay instructions](integration/README.md#replay-the-full-contract). The checker verified seven obligations with network access blocked on macOS arm64. The initial reference build downloaded dependencies. The reference used the stored generated model. Review the compatibility guards and the selected Sail state before relying on this result beyond the pilot. The checker trusts the Lean kernel and the specified Verilog frontend and cell semantics.
