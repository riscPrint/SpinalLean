# SpinalLean

SpinalLean aims to make Lean a native SpinalHDL output for any digital design. The RISC-V proof library is an optional client. A successful generation produces a hardware model. It makes no ISA claim. The [emitter](../core/src/main/scala/spinal/core/internals/lean/) lives in SpinalHDL core. The current [Scala API](backend/README.md) generates both Lean and Verilog. The fork includes the SpinalHDL sources, backend, checker, Sail references, Rocket fixture and tests. No workstation checkout is needed.

**Start here** · [Roadmap](ROADMAP.md) · [Compiler map](COMPILER.md) · [Backend contract](contracts/compiler.md) · [Processor contract](contracts/processor.md) · [Open assignments](WORK.md) · [Contribute](CONTRIBUTING.md) · [Verification milestones](../docs/FORMAL_VERIFICATION_PLAN.md) · [Acceptance criteria](../docs/SPINALLEAN_ACCEPTANCE.md) · [Terms](../GLOSSARY.md)

## Status

| Scope | Evidence | Open work |
|---|---|---|
| General emitter | [Current support and refusals](backend/README.md), [class inventory](backend/inventory.tsv) | Native Lean-only API and the remaining digital semantics |
| Rocket ALU ADD and ADDW | [Seven obligations accepted](integration/evidence/rocket-accepted.json), [zero-extension fault rejected](integration/evidence/rocket-rejected.json) | Decode, retirement and the rest of the core are outside v1 |
| Single-clock registers | [Verilator comparisons and Lean invariants](backend/EVIDENCE.md). [Counter trace proof](plan/results/C4/review.md) for all 16 initial states and all input sequences | Extend independent RTL checks beyond this counter. The proof relies on Yosys and the checked lowering. |
| SUB and SUBW | [Sail reference proofs](riscv/sub/README.md) | Separate hardware contract and proof |
| ADD reference | [All 32,768 ADD encodings](plan/results/P5b/review.md), [dispatch to ADD and four NTL hints](plan/results/P5c/review.md) | Check their composition and reference export. The original decoder depends on one external operation. The original dispatcher depends on 73. |
| Processor verification | [Explicit Scala bindings](rvfi/README.md#supply-a-map-from-scala), [one- and two-lane trace proofs](rvfi/README.md#trace-rules) and [progress lemmas](plan/results/V3a/review.md) under the [ADD retirement contract](profiles/add/README.md) | Apply the proof to an emitted design. Show safety, progress, reachability and coverage for every permitted execution. |
| RV64I | [Base instruction inventory](profiles/rv64i/README.md) with 52 main patterns, two FENCE subcases and 30 rules | All entries remain open. Select the execution environment before checking traps. |
| RVA23S64 | [Ratified profile index](profiles/rva23/index/README.md) with 106 open entries | Map requirements to observations, platform obligations and proofs. The index grants no coverage. |

## Setup

From the fork root, check the repository and the RVA23 index. Run the RVFI binding and ADD retirement examples with Python 3.11 or later. This needs no network, Lean or hardware tools.

```sh
python3 -B scripts/spinallean-smoke.py
```

For the backend use JDK 21, sbt, a C++ toolchain, Verilator 5 and elan. Run these commands from the root in Bash. The source build uses this checkout. Omit RVW_SPINAL_SOURCE for the SpinalHDL 1.15.0 release build used by Rocket.

```sh
elan toolchain install "$(cat SpinalLean/backend/lean-toolchain)"
export RVW_SPINAL_SOURCE="$PWD"
(cd SpinalLean/backend && ../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' test)
unset RVW_SPINAL_SOURCE
```

See the [Scala API](backend/README.md) for model generation. Generation alone needs no Lean installation. The [full replay](integration/README.md) additionally uses the pinned Yosys 0.64+174 build, Git, curl, rsync, patch, zstd, tar and both Lean 4.29.0 and 4.36.0. Reference scripts download verified private copies on first use. Allow several GB of disk space. Recorded end-to-end tests used macOS arm64. Linux CI is a separate check.

## Processor interface

The intended Scala API is shown below. It is a design proposal. Today use the [explicit binding validator](rvfi/README.md). No channel is inferred.

```scala
SpinalLean(new MyCore(config)) { dut =>
  dut.riscvVerify(profile = RiscV.RV64G, rvfi = dut.io.rvfi)
}
```

The [portability test](../docs/SPINALLEAN_ACCEPTANCE.md#first-use-on-an-unseen-core) requires a new contributor to run this on a previously unseen supported core without reading its internals or writing Lean. The profile must match the hardware. An RV32 VexRiscv configuration needs an RV32 profile. The current structural check only handles RV64.

The processor target assumes faithful RVFI wiring and faithful SpinalHDL-to-Lean translation. A future proof establishes that the bound events are permitted by Sail under these assumptions. A separate progress obligation prevents a permanent stall from passing. See [the decision](../docs/adr/0010-explicit-rvfi.md). The original Rocket component proof checks its selected RTL results independently and uses no RVFI.

Original SpinalLean code is [MIT licensed](LICENSE). Read the [notices and source revisions](THIRD_PARTY_NOTICES.md) for exceptions.

## First proof contract

The independent checker takes [the approved request](contracts/rocket-v1.json) and the actual emitted RTL from the recipient. A proof package cannot replace either. The request fixes two operation claims. The reference package must prove its result functions against pinned generated Sail semantics. The compiler must elaborate once and retain the actual port mapping and emitted Verilog. Bind the selected core parameters, generated artifacts, toolchains and approved dependencies before checking a concrete run. An unbound request is not a certificate.

Use Lean 4 namespace `SpinalLean`. The backend supplies `rocketOut (fn : BitVec 5) (dw : BitVec 1) (a b : BitVec 64) : BitVec 64`. The reference supplies `sailAdd` and `sailAddw`, each of type `BitVec 64 → BitVec 64 → BitVec 64`. Put adapters in separate modules. Keep the compiler generic. Prove equality for every operand pair. Require a separate RTL correspondence proof for the same ports and operation settings.

Reject any proof restricted to operands whose low-word sum has bit 31 clear. That restriction hides the zero-extension defect on 0x7fffffff plus 1. Reject a missing operation, changed definition, stale target or unapproved proof dependency. No decode, retirement or processor claim follows from this component contract.

Use the [plan's result statuses](../docs/FORMAL_VERIFICATION_PLAN.md#proof-automation). Only PROVED closes a required obligation. The offline checker at local commit `d6d6363b` accepted the two Rocket results and rejected a zero-extension mutant. The [accepted report](integration/evidence/rocket-accepted.json) and [mutant report](integration/evidence/rocket-rejected.json) record both results.

## Reproduce the pilot

Use this checkout and the preparation script in the integration guide. The workstation components were consolidated at `8406db14`. The table lists the source revisions for the original run.

| Component | Commit |
|---|---|
| Direct SpinalHDL backend | `38a21a46` |
| Stored generated Sail model and proofs | `9806258e` |
| Lean 4.36 compatibility | `cab19950` |
| Rocket fixture and proof in spinal-boom | `86bc27f` |
| Offline checker and reports | `d6d6363b` |

Follow the [replay instructions](integration/README.md#replay-the-full-contract). The checker verified seven obligations with network access blocked on macOS arm64. The initial reference build downloaded dependencies. The reference used the stored generated model. Review the compatibility guards and the selected Sail state before relying on this result beyond the pilot. The checker trusts the Lean kernel and the specified Verilog frontend and cell semantics.
