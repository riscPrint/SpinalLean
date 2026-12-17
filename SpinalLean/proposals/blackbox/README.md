# External component contract v1

**Claim.** A black box enters a model only through a reviewed contract. The
contract fixes the implementation bytes, the pins, the clock, a transition
relation, the latency and the conditions on the caller. The behavior of the
box stays an assumption. Every result must show it.

Two faults must fail. A module name alone must not select a contract. A
result that we require from the box must not enter as a condition that we
may assume about the caller.

This is proposal IP1. It changes no emitter and no acceptance rule. The
[backend](../../backend/README.md) still refuses every `BlackBox`. IP2 and
IP3 must implement the rules below.

## Run the examples

Use Python 3.11 or later, elan and Lean 4.36.0. Run from the fork root.
No network is necessary after the toolchain is installed.

```sh
python3 -B -m unittest discover -s SpinalLean/proposals/blackbox
python3 -B -m SpinalLean.proposals.blackbox.check --top Top \
  --binding-sha256 a90b0e275e816996f85d87aa1a39c6346e168549de82c1da2711e9a14a55a250 \
  --binding SpinalLean/proposals/blackbox/example/binding.json \
  --sites SpinalLean/proposals/blackbox/example/sites.json \
  --root SpinalLean/proposals/blackbox
lean +"$(cat SpinalLean/plan/lean/lean-toolchain)" SpinalLean/proposals/blackbox/BlackBox.lean
```

The second command must print `STRUCTURE_ONLY` and `accepted: false`. The
Lean file must exit with code 0. It prints only the axioms of its theorems.

| Example | Shape | What it exercises |
|---|---|---|
| [ExtDiv](example/ExtDiv.v), [contract](example/divider.json) | Combinational, parameter `WIDTH` | The condition `b ≠ 0`. The caller drives `b \| 1`. |
| [ExtSlot](example/ExtSlot.v), [contract](example/slot.json) | One-entry buffer, one clock | Reset priority, latency 1, arbitrary initial state. The choice of `q` while the buffer is empty. A condition on the contract state. |

## Files and identity

Four inputs have separate owners. The recipient reviews the binding and
passes its SHA-256 on the command line. A submitted proof cannot change it.

| Input | Schema | Content |
|---|---|---|
| Contract | `spinallean.blackbox.v1` | One configuration of one component |
| [Binding](example/binding.json) | `spinallean.blackbox.binding.v1` | Instance path to contract file and SHA-256 |
| [Sites](example/sites.json) | `spinallean.blackbox.sites.v1` | All black boxes in the checked design, plus the caller wiring between them |
| [Relation](BlackBox.lean) | Lean source | The contract value and its obligations |

The binding digest covers the contract digests. Each contract digest covers
the digests of the RTL, the relation and the evidence files. Refuse an
unknown schema, an unknown key and a repeated JSON key. Never retry with
another schema. A change to one byte needs a new review.

The compiler must write the sites from the checked graph at the translation
boundary. A person must not write them. IP2 must put them next to the
existing design, option and artifact identities in the manifest.

## Contract fields

All keys are mandatory. There are no defaults.

| Field | Rule |
|---|---|
| `name` | A label for reports. It has no effect on a match. |
| `implementation` | Exact `module`, `language` = `"verilog"`, `parameters` and `sources`. List each source file with its SHA-256 in compile order. Include packages and submodules. The list must not be empty. |
| `parameters` | Exact names. Each value has type `int`, `bool` or `string`. One contract covers one set of values. |
| `ports` | Every port with its exact RTL `name`, `direction`, `type`, `width` in bits and `lean` field. Types are `Bool`, `Bits`, `UInt` and `SInt`. The clock has `lean: null`. |
| `clocking` | `null` for a box with no state. Otherwise `clock`, `edge`, `reset` and `enable`. Give a missing reset or enable as `null`. |
| `latency` | One row for each output and one entry for each input except the clock. See [Latency](#latency). |
| `relation` | Lean `file`, `sha256`, `toolchain`, and the full names of the `contract`, its `total` theorem and its `late` theorem. |
| `environment` | Conditions that the caller must prove. Each has an `id`, its `inputs`, a `state` flag and a `text`. Use `[]` for none. |
| `evidence` | Records with `claim`, `method`, `file`, `sha256` and `limits`. See [Evidence](#evidence). |

Port order has no meaning because the printer uses named connections. Do
not extend, truncate, slice, reorder or guess a pin.

## Transition relation

`Contract S I O W` in [BlackBox.lean](BlackBox.lean) has five parts. `S` is
the contract state. `I` and `O` hold the pins. `W` holds the choices of one
edge. All values have two states and are read just before the edge, as in
[SEQUENTIAL.md](../../backend/SEQUENTIAL.md).

| Part | Meaning |
|---|---|
| `init s` | Permitted power-on states. Use all states if the RTL gives no guarantee. A reset value is not a power-on value. |
| `env s i` | The condition on the caller. It can read the inputs and the contract state. Its type cannot mention an output. |
| `legal s i w` | Permitted choices. `W = Unit` gives a deterministic box. |
| `out s i w` | Settled outputs just before the edge. |
| `next s i w` | State just after the edge. |

* **Witness.** An unspecified value needs an explicit field in `W`. IP2 must
  key it by instance path, producer, bit and edge as in
  [choices v1](../choices/README.md). Never set it silently to zero. For
  safety quantify over all legal witnesses.
* **Reset and enable.** Both are ordinary inputs of `next`. The relation
  states their priority. `clocking` states only the pin, the kind and the
  active level at the pin. A `null` reset means that the box ignores the
  reset of its domain. The report shows this as `ignoresDomainReset`.
* **Broken condition.** The box owes nothing from the edge where `env`
  fails. A report must not use a later value. Do not model this case as a
  hold or a zero.
* **Combinational box.** Use `S = Unit`. The same record applies.

## Latency

| Entry | Meaning | Necessary evidence |
|---|---|---|
| `0` | The output can depend on the input at the same edge. | None. This is the safe choice. |
| `1` | The output does not depend on the input at the same edge. The input can act only through state, after one or more edges. | A Lean proof of `Late` for that pair. |

The entry is a causal bound. The exact delay is in the relation. A pipeline
of three stages also uses `1` and has three stages of state. Every other
value is refused in v1. A combinational box can use only `0`.

A *Moore* box has only `1` entries. Its outputs at edge `n` are good if
`env` held before `n`. For every other box the outputs at `n` also need
`env` at `n`. The theorem `discharge` uses this rule. It lets a caller read
`full` to decide `push` at the same edge.

Reject a cycle within one edge. Build a graph from the caller wiring
between boxes, the `0` entries and, for a box that is not Moore, an arc from
each environment input to each output. The last arcs prevent a circular
argument. They can refuse a design that has no logic loop.

## Who proves what

| Statement | Owner | Status in a v1 result |
|---|---|---|
| **Guarantee.** The real box obeys the relation while `env` holds. | Supplier of the IP | `ASSUMED`. Show it in each result. The enclosing claim is at most `CONDITIONAL`. |
| **Environment.** The caller meets `env` at every edge. | Caller | Open until Lean proves it for this instance. It is never a hypothesis of the final claim. |
| **Total.** A start exists, each state has a legal input, and each legal input has a legal choice. | Contract author | Open until Lean checks the named theorem. |
| **Late.** All `1` entries are correct. | Contract author | Open until Lean checks the named theorem. |
| **Pin fidelity.** The sites agree with the checked graph and the emitted RTL. | Compiler | Covered by the translation fidelity assumption. |

Without `Total`, a contradictory relation would prove every claim. `slotRuns`
also shows that the assumed guarantee has a model for every caller input.

### Evidence

Evidence never changes `ASSUMED` in v1. The checker verifies its bytes and
repeats its limits. It does not read its result. A contract cannot hold a
verdict field.

| Method | What it can support |
|---|---|
| `review` | A person compared the relation with the data sheet or RTL. |
| `simulation` | The listed stimuli agree. The source and tool are fixed. |
| `bounded` | A solver checked a stated number of edges. |
| `proof` | A Lean or RTL proof exists. A later version must replay it with independently lowered bytes before the guarantee can be `PROVED`. |

`claim` is `guarantee`, `total` or `late`. Environment evidence belongs to the
caller, not to the contract.

## Decision table

| Case | Decision | Reason or source |
|---|---|---|
| Black box with no binding, or binding with no black box | Refuse | [Translator](../../../core/src/main/scala/spinal/core/internals/lean/Translator.scala) and [compiler contract](../../contracts/compiler.md) |
| Same module name, other source bytes | Refuse | [lockName](../../../core/src/main/scala/spinal/core/internals/Phase.scala#L3032-L3037) keeps the name. Fact 1. |
| One module name with two implementations in one design | Refuse | Verilog has one module namespace. [PhaseVerilog](../../../core/src/main/scala/spinal/core/internals/PhaseVerilog.scala#L67-L79) prints both. Fact 1. |
| No source bytes, a missing path, or an encrypted primitive | Refuse | [addRTLPath](../../../core/src/main/scala/spinal/core/BlackBox.scala#L126-L129) stores only a path. Facts 2 and 3. |
| Declared ports that differ from the RTL source | Not detected here | Fact 4. IP2 needs an RTL front end for this check. |
| A Scala body inside the `BlackBox` class | Not evidence | [The printer skips it](../../../core/src/main/scala/spinal/core/internals/PhaseVerilog.scala#L58-L60). Fact 5. |
| `clearBlackBox` or `spinalSimWhiteBox` | Refuse as a black box | The printer then emits the body. Fact 6. |
| `Double`, time, expression or `VerilogValues` parameter | Refuse | [Parameter printing](../../../core/src/main/scala/spinal/core/internals/ComponentEmitterVerilog.scala#L409-L423). Raw text has no typed value. Fact 17. |
| Other name, width, direction, type or active level | Refuse | Exact comparison. An adapter inverts the level at the pin. Fact 11. |
| `inout`, analog, enumeration or zero width | Refuse | IO1 and later tasks |
| Falling edge, asynchronous reset, boot or soft reset, two clocks | Refuse | [SEQUENTIAL.md](../../backend/SEQUENTIAL.md). K tasks extend it. |
| Reset kind or edge of the caller domain differs | Refuse | [mapClockDomain](../../../core/src/main/scala/spinal/core/BlackBox.scala#L157-L180) wires the same pins for both kinds. Facts 9 and 10. |
| Domain reset that the box does not use | Accept and report | Spinal gives no diagnostic. Fact 12. |
| Domain enable that the box does not use | Refuse | `mapClockDomain` also refuses. Manual wiring avoids that check. Facts 13 and 14. |
| Same-edge cycle through a box | Refuse | [PhaseCheckCombinationalLoops](../../../core/src/main/scala/spinal/core/internals/Phase.scala#L1852-L1916) stops at a box output. Facts 7 and 8. |
| Boxes on two caller clocks. Box output that another clock samples. | Refuse. The checker sees only the first case. | [PhaseCheckCrossClock](../../../core/src/main/scala/spinal/core/internals/Phase.scala#L2023-L2046) needs `setIoCd` to see it. Facts 15 and 16. |
| Environment condition that reads an output | Refuse | It is a guarantee. |
| Memory replaced by a RAM black box | Refuse | [MemBlackBox](../../../core/src/main/scala/spinal/core/MemBlackBox.scala). MEMB owns this case. |

The fact numbers are the line numbers of [facts.txt](../../plan/results/IP1/facts.txt).
The [probe](../../plan/results/IP1/BlackBoxProbe.scala) generates them from real
elaborations. It also extracts `sites.json` from a Scala version of the
example. See the [review record](../../plan/results/IP1/review.md).

## Named faults

| Fault | Where it fails |
|---|---|
| `nameOnly` | [A decoy](example/name_only/ExtDiv.v) has the same module, parameter and ports and rounds up. The checker reports `implementation sources differ from the contract`. Lean proves `y * b ≤ a` for the correct relation and refutes it for the decoy. |
| `assumedGuarantee` | The checker reports `q is an output. State it in the guarantee.` In Lean the condition has the wrong type. |
| `emptyRelation` | The same result forced through `legal`. `Total` is false. |
| `closedEnvironment` | `env` is false for all inputs. `Total` is false. |
| `undischarged` | A caller that ignores `full` breaks `env` when the buffer is full. |
| `sameCycle` | The pushed word appears at the same edge. `Moore` is false. |
| `lateReset` | Push has priority over reset. One step differs. |

## Work for IP2 and IP3

* Spinal stores the mapped pins by domain signal in `pulledDataCache`. It
  does not store the mapped `ClockDomain`. The edge and reset kind are
  available only if the box uses its own `clockDomain`. Refuse a box whose
  clock pin has no such entry.
* Extract `paths` through component ports and conditions. Extract every
  box, also in a child component. A missing path can hide a cycle.
* Generate the Lean instance from the pins and the `lean` fields. Let Lean
  check the field types and widths. The Python checker does not read Lean.
* Emit each environment condition as a separate goal for each instance.
  Put `ASSUMED` guarantees in the manifest and in every report.
* Compare the declared ports with the RTL source in an independent front end.

## Limits

The checker compares records. It does not parse Verilog or Lean. It cannot
prove that a relation, a text or a review is correct. A digest identifies
bytes. It does not authenticate a person. Real timing, X and Z values,
liveness and completion are outside v1. No contract here is approved for a
product.
