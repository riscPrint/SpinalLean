# Digital choices v1

X1 proposes an exact two-state relation for the fixture below. A register with no
power-on value can start at either bit. A hold preserves that bit. If the left
register reads 0 before a hold, a read of 1 before the next edge must fail.
A fresh source can change between those edges.

Run [Choices.lean](Choices.lean) with Lean 4.36.0 from the fork root.

```sh
(cd SpinalLean/proposals/choices && lean Choices.lean)
```

The expected tuple is `(true, false, false)` for a valid replay, a trace that
resamples a held bit, and a search with no witnesses.

## Identity and lifetime for X1a

Bind one site table to one checked design, configuration and policy version.
Use the key `(instance path segments, producer, bit, lifetime)`.
Set `lifetime` to `initial` or `fresh(n)`. Count edges from `n = 0`.
Use final instance names from the top down. Number bits from the LSB at 0. The producer
is the defining register or fresh source in its owning instance. In v1 these
are named `q` and `d` in each of `Top/left` and `Top/right`.

| Case | Decision | Basis |
|---|---|---|
| Register bit without a power-on value | Supply it once in the initial state. Read the state on all later edges. | [Sequential rules](../../backend/SEQUENTIAL.md) |
| Hold or partial write | Carry each unwritten bit forward. A written bit takes its assigned value until overwritten. Apply enable, synchronous reset and data priority. A reset never restarts the witness. | [Translator.register](../../../core/src/main/scala/spinal/core/internals/lean/Translator.scala) and [emitClockedProcess](../../../core/src/main/scala/spinal/core/internals/ComponentEmitterVerilog.scala) |
| Fresh bit | Add the edge index to its key. Supply one bit per edge. Reuse it for all reads, settling, outputs and updates at that edge. Different edges may agree or differ. | [Compiler contract](../../contracts/compiler.md) and v1 fixture policy |
| Alias, fan-out, port forwarding or slice | Follow the connection to the original producer bit. Reuse that slot even across instance boundaries. A captured value becomes state. | [Translator.collect and Reader.ref](../../../core/src/main/scala/spinal/core/internals/lean/Translator.scala) |
| Distinct producers, bits or instances | Permit all combinations unless an explicit relation constrains them. Shared module code gives no shared state or fresh slot. | [LeanModel](../../../core/src/main/scala/spinal/core/internals/lean/LeanModel.scala) and [manifest instance paths](../../../core/src/main/scala/spinal/core/internals/lean/ManifestWriter.scala) |
| Ambiguous producer, key collision or unknown policy | Refuse with path, construct, policy and available source location. Keep existing refusals. | [Compiler contract](../../contracts/compiler.md) |

Allocate before module sharing. Pass each child its own projection of the
table. A source line, namespace, expression text, object hash or order of
evaluation cannot identify a site. Preserve the mapping through rewrites.
For an unnamed source require a stable defining occurrence in the checked
graph before supporting it. Never allocate at a use. Reject a mismatched
table or version. There is no identity guarantee across design changes.

## Two-edge fixture for QA4

Two identical children each contain one uninitialized bit `q` and one fresh
bit `d`. Both see the same write enable. No reset. Each pair below lists
left then right. The two controls list edge 0 then edge 1. All values are
Boolean. Observe settled `(q, q.left, d, d.left)` before each rising edge.
The repeated left outputs are aliases. Observe both registers after it.
Compute all updates from the same pre-edge snapshot.

The v1 witness is a list of natural numbers in this exact order.

```text
[1, initial.left, initial.right, d0.left, d0.right, d1.left, d1.right]
```

The header selects only this fixture and slot table. Each payload slot must
be 0 or 1. Reject missing, extra and invalid slots. Each slot occurs once.
Controls and observations are separate arguments. `decode` checks the format.
`check` replays one decoded witness and compares the entire trace, including
aliases and next state. `permitted witnesses` tests whether any one complete
witness explains the trace. Never select a different witness per row or field.

| Write 0 | Write 1 | State after edge 0 | State after edge 1 |
|---|---|---|---|
| 0 | 0 | initial | initial |
| 0 | 1 | initial | d1 |
| 1 | 0 | d0 | d0 |
| 1 | 1 | d0 | d1 |

For controls `(0,1)` and witness `[1,0,1,1,0,1,1]`, the rows are
`(01,0,10,1 → 01)` and `(01,0,11,1 → 11)`. The faulty runner can replace
the second row with `(11,1,11,1 → 11)`. Both rows then pass in isolation.
The first next state contradicts the second pre-edge value.

QA4 should use explicit test inputs for the two fresh sources and seed the
two registers once per run. Follow [SequentialEquivalence](../../backend/src/test/scala/spinallean/SequentialEquivalence.scala)
for sampling. Compare the complete set against the table for each control
pair. Expect 64 distinct traces per pair because the outputs expose all six
bits. Reject missing and extra traces, including an empty set. A single
simulation can check membership only.

## Proof obligations and limits

For each legal input stream, require a nonempty initial relation. For every
reachable state and legal next input, require at least one permitted fresh
assignment and successor. Every legal prefix must extend. In v1 all initial
pairs and all fresh pairs are legal. The pure `step` always returns a result.
A deterministic site with no choice needs no slot. The one empty assignment
for zero slots differs from a domain with no assignments.

For safety prove `∀ initial, ∀ inputs, ∀ fresh, ∀ n, P(trace through n)`
over all legal streams. Use `stateAt 0 = initial` and
`stateAt (n+1) = (step (stateAt n) (inputs n) (fresh n)).next`.
Existence of one matching witness only certifies membership. Exact translation
requires equality of allowed trace sets per input. A conservative safety
model must contain all source traces and disclose any extra behavior.

This proposal changes no emitter or acceptance rule. The fresh source is a
fixture assumption. [The Verilog printer](../../../core/src/main/scala/spinal/core/internals/ComponentEmitterVerilog.scala)
can print zero or x for poison. [The backend](../../backend/README.md)
refuses those literals. Neither setting defines a general choice policy.
Four-state X/Z, formal random sources, power-on directives, memory collisions,
designs without a clock and other clock or event models require separate rules.
