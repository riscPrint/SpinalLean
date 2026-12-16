# Explicit RVFI bindings

The [RISC-V Formal Interface](https://yosyshq.readthedocs.io/projects/riscv-formal/en/latest/rvfi.html) is the processor observation interface for the first core target. The core owner supplies each channel and field. There is no name matching, fallback map or automatic binding. The checker must get the expected top, number of retirement channels and binding digest from the reviewed target, outside the proof package.

## Choose the width

The current Scala adapter and the example below use RV64. The separate
[RV32 proposal](../proposals/rv32/README.md) checks an explicit RV32 map
and two sample channels. In both formats, `order` is 64 bits. Neither
check can establish that the mapped wires carry the correct values.

## Try the structural check

From the fork root, run this example with Python 3.11 or later.

```sh
python3 -B SpinalLean/rvfi/check.py --top Demo --lanes 1 \
  --binding SpinalLean/rvfi/example.json --manifest SpinalLean/rvfi/example.manifest.json
```

The example manifest is synthetic. For a real target, replace both files and specify its top and retirement width. [example.json](example.json) lists each field. Supply a separate object per lane in channel order. The initial format covers RV64, 32-bit instruction containers and distinct top-level outputs. Packed buses, optional CSR channels, memory fault extensions and wider instruction containers need separate reviewed formats. A binding can only support claims for which its observations suffice.

The tool checks completeness, uniqueness, directions and widths. Its output is always `STRUCTURE_ONLY` with `accepted: false` on success. Swapping equal-width signals can still pass. A digest identifies the submitted bytes. It cannot establish their fidelity. The processor prover and binding to a real elaborated Bundle remain open.

The current validator accepts only `spinallean.generated.sequential.v1`.
Use the explicit v1 API for current checks. Never relabel a native v2
result. The [library plan](../plan/verification.md#library-front-end-and-profile)
requires a separate v2 check before binding a real Bundle. This keeps
SpinalHDL lib independent of the external compatibility project.

## Supply a map from Scala

The [RV64 serializer](../../lib/src/main/scala/spinal/lib/misc/lean/riscv/binding/Rv64Binding.scala) lives in SpinalHDL lib. Give it the reviewed top name, retirement width and one complete map per lane. The key is an RVFI field in [example.json](example.json). The value is the exact RTL output name. Supply the lanes in binding order. The serializer never sorts them by name or guesses missing ports.

```scala
import spinal.lib.misc.lean.riscv.binding.Rv64Binding

def binding(top: String, lane0: Map[String, String], lane1: Map[String, String]): String =
  Rv64Binding.toJson(top, lanes = 2, channels = Vector(lane0, lane1))
```

See the [complete two-lane example](../../lib/src/test/scala/spinal/lib/misc/lean/riscv/RV1Spec.scala). To check the JSON it supplies to the Python validator, run the following command from the fork root.

```sh
scripts/with-lock.sh boom sbt -batch 'lib/Test/runMain spinal.lib.misc.lean.riscv.RV1Spec'
```

## Trace rules

The [single-lane Lean model](trace/basic/RvfiTrace.lean) preserves reports in order. A valid sample outside reset adds one event, including a trap. A gap or repeated order gives an error. A stall adds nothing. A held reset opens one new epoch. See [the proof and negative tests](../plan/results/RV2/review.md). These rules apply to the ordered single-lane model. A serialized binding alone proves none of them about a core.

The [two-lane model](trace/lanes/RvfiLanes.lean) orders two valid reports
on the same edge by their order fields. In the [dependency example](../plan/results/RV2a/review.md),
the second instruction reads the first write. The result is 43. Applying
the reports by lane number gives 8. A duplicate or a gap fails the step.
The [bounded buffer](../plan/results/RV2b/review.md) covers one epoch
and one slot across cycles. It allows one idle cycle while a later report
waits for its predecessor. It rejects a duplicate, overflow or expired gap.
A missing final report needs an independent expected count. General
reordering and rollback remain open.

The [reset model](trace/reset/RvfiReset.lean) rejects wrap after order
`2^64 - 1`. A report from old work can have the same bits as a new
report. The [epoch example](../plan/results/RV2c/review.md) shows why
the hardware proof must relate buffered work to the right request.
RVFI alone cannot establish that relation.

The [ADD retirement contract](../profiles/add/README.md) uses one ordered
lane. Its examples check synthetic observations against an independent
instruction image and register state. They include a stall after a correct
first retirement. The reference boundary starts with the supplied word
and uses Sail decode and dispatch. It excludes platform memory protection.
The examples use a Python relation. They do not execute Sail or a processor.
The [Lean interface](refinement/interface/AddInterface.lean) fixes the
drive, observed outputs and reference steps. The [mock](../plan/results/V0/review.md)
checks causality. The [startup proof](../plan/results/V1/review.md)
derives the first accepted request from independent reset values.

The [retirement proof](../plan/results/V3/review.md) covers an accepted
or pending request. It requires a continuing safety relation, fair
external service and a local progress proof for the selected machine.
After service, each stall must decrease a natural number. A machine
that loses a request can satisfy safety forever and still fail this check.
The first witness accepts only one request per reset.

The [repeated-service proof](../plan/results/V3a/review.md) also requires
readiness. Each offered request must eventually be accepted on a fair
suffix. The same reference must then reach the full requested count.
The counterexample retires once and permanently refuses the second offer.
It satisfies the single-request retirement property and fails both
readiness and repeated service. These proofs apply to a hardware model
only after it meets the safety and progress obligations.

## Conditional processor claim

Freeze the model, RTL, configuration, reset, clock, allowed environment, RVFI conventions, explicit binding and Sail profile before proof search. Record these two assumptions by name in every processor report.

1. **RVFI fidelity.** The bound interface reports every relevant architectural event exactly once, in the correct order and with the correct values. Instrumentation does not change the behavior under review.
2. **Translation fidelity.** The generated Lean transition system represents the selected RTL under the declared digital semantics.

For every permitted initial state, program and environment, prove that the ordered event trace of the Lean hardware model is permitted by the pinned Sail semantics under the same conditions. Allow cycles with zero or multiple events. Use architectural order, including across channels and cycle boundaries. Treat interrupts, traps and reset explicitly. Check instruction fetch and operand consistency against the reference state. Do not use an observed result as its own oracle.

One-way trace inclusion permits an implementation to choose among legal Sail outcomes. Require progress separately under explicit fairness assumptions. A core that never retires must not pass by producing an empty trace. Require non-vacuity, coverage and no dropped obligations. Leave device effects between commits, memory ordering, timing and other unobserved properties open unless separate evidence covers them.

A successful future result here is a **conditional RVFI refinement proof**. This target permits neither arbitrary extra hypotheses nor a claim of independently verified RTL. The stronger target can discharge either assumption later. The frozen Rocket component checker continues to require RTL correspondence. It never accepts a conditional processor result.
