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
  --binding-sha256 76546d977db22c347565c81778090a01ee92de67aa08068f95d4457a89d90712 \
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
| [ExtSlot](example/ExtSlot.v), [contract](example/slot.json) | One-entry buffer, one clock | Reset priority, latency 1, arbitrary initial state. Outputs before an illegal edge. The choice of `q` while the buffer is empty. A condition on the contract state. |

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

The relation digest covers one file. Thus v1 permits only imports from
`Init` and `Std` of the pinned toolchain. It refuses `Lean`, every other
module and `include_str`, because they can read files that no digest covers.
The checker searches all text for the word `import`, also in comments. Keep
each permitted import on its own line. v1 has no digest for a set of
relation files.

The compiler must write the sites from the checked graph at the translation
boundary. A person must not write them. IP2 must put them next to the
existing design, option and artifact identities in the manifest.

Each site also records facts that a contract cannot change.

| Site field | Rule |
|---|---|
| `inline` | `true` if the box has inline RTL (`impl != null`). v1 refuses it, also when the listed source files are correct. |
| `domain.clock` | The name of the top-level input that drives the clock pin through ports only. Use `null` for a gated, divided, inverted or internal clock, or for a box output. v1 refuses `null`. |
| `domain.edge` | `rising` or `falling`. |
| `domain.reset`, `domain.softReset`, `domain.enable` | `true` if the caller domain has this signal. v1 refuses a soft reset. |
| `domain.resetKind` | `sync`, `async` or `boot` from the domain configuration, also when there is no reset signal. v1 refuses `boot`. It accepts `async` only when `reset` is `false`, as the [backend](../../backend/SEQUENTIAL.md) does. |
| `paths` | Wiring from box outputs to box inputs within one edge. v1 refuses a path that ends on a clock pin. |

## Contract fields

All keys are mandatory. There are no defaults.

| Field | Rule |
|---|---|
| `name` | A label for reports. It has no effect on a match. |
| `implementation` | Exact `module`, `language` = `"verilog"`, `parameters` and `sources`. List each source file with its SHA-256 in compile order. Include packages and submodules. The list must not be empty. |
| `parameters` | Exact names. Each value has type `int`, `bool` or `string`. One contract covers one set of values. |
| `ports` | Every port with its exact RTL `name`, `direction`, `type`, `width` in bits and `lean` field. Types are `Bool`, `Bits`, `UInt` and `SInt`. `lean` is a plain Lean identifier. The clock has `lean: null`. |
| `clocking` | `null` for a box with no state. Otherwise `clock`, `edge`, `reset` and `enable`. Give a missing reset or enable as `null`. |
| `latency` | One row for each output and one entry for each input except the clock. See [Latency](#latency). |
| `relation` | Lean `file`, `sha256`, `toolchain`, and the full names of the `contract`, its `total` theorem and its `late` theorem. |
| `environment` | An explanation of the Lean `env` for the reader. Each entry has an `id`, its `inputs`, a `state` flag and a `text`. It closes no obligation. An empty list does not mean that `env` is true. |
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
* **Broken condition.** Let `n` be the first edge where `env` fails. A
  *Moore* box still owes its outputs just before edge `n` (`firstViolation`).
  Any other box owes nothing at `n`. No box owes the update at `n` or any
  later value (`slotAfterViolation`). A report must not use these values. Do
  not model this case as a hold or a zero.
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
`env` held before `n`, also when `env` fails at `n`. For every other box the
outputs at `n` also need `env` at `n`. The theorem `discharge` uses this
rule. It lets a caller read `full` to decide `push` at the same edge.

The supplier must thus check the outputs of a Moore box before an illegal
edge too. `fullDrops` shows why. Its `full` falls only before an illegal
edge. The safe caller then has a solution that overflows the buffer.

Reject a cycle within one edge. Build a graph from the caller wiring
between boxes. A Moore box adds no arc. Every other box adds an arc from each
data input, with reset and enable, to each output. The Lean `env` can read
each input, and the checker does not read Lean. Thus the `environment` list
cannot remove an arc. These arcs prevent a circular argument. They can
refuse a design that has no logic loop.

## Who proves what

| Statement | Owner | Status in a v1 result |
|---|---|---|
| **Guarantee.** The real box obeys the relation while `env` holds. | Supplier of the IP | `ASSUMED`. Show it in each result. The enclosing claim is at most `CONDITIONAL`. |
| **Environment.** The caller meets the complete Lean `env` at every edge. | Caller | Always open in the checker report, also with an empty `environment` list. Lean must prove it for this instance. It is never a hypothesis of the final claim. |
| **Total.** A start exists, each state has a legal input, and each legal input has a legal choice. | Contract author | Open until Lean checks the named theorem. |
| **Late.** All `1` entries are correct. | Contract author | Open until Lean checks the named theorem. |
| **Pin fidelity.** The sites agree with the checked graph and the emitted RTL. | Compiler | Covered by the translation fidelity assumption. |

Without `Total`, a contradictory relation would prove every claim. `slotRuns`
also shows that the assumed guarantee has a model for every caller input.

### Recipient rules for total and latency

The name of a theorem is not evidence. Its file can declare a weaker
statement, use `sorry` or add an axiom. The recipient must do these steps.

1. Build the statements from the contract record. The report gives them in
   `statements`. `total` is `Total contract`. `late` is `Moore contract` if
   all entries are `1`. Otherwise it is one `Late` statement for each output
   that has a `1` entry. Its relation equates all inputs that have a `0` entry.
2. Compile the pinned relation with the pinned toolchain and no `LEAN_PATH`.
   Use the supplied name only as the proof of the rebuilt statement.
3. Check the axioms of the new theorem. Permit only `propext`,
   `Classical.choice` and `Quot.sound`. Refuse `sorryAx` and all others.
4. Compare `Contract`, `Total`, `Late`, `Moore` and `Guarantee` with the
   recipient's own copy. v1 puts them in the relation file. A changed
   definition can make a rebuilt statement weak.

[replay.py](../../plan/results/IP1/replay.py) shows steps 1 to 3. It refuses a
weaker theorem, a theorem for another contract, `sorry` and a new axiom. It
does not do step 4 and it is not an acceptance check.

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
| Inline RTL, with or without a source path | Refuse | Spinal prints the text as a second definition. Fact 20. |
| No source bytes, a missing path, or an encrypted primitive | Refuse | [addRTLPath](../../../core/src/main/scala/spinal/core/BlackBox.scala#L126-L129) stores only a path. Facts 2 and 3. |
| Declared ports that differ from the RTL source | Not detected here | Fact 4. IP2 needs an RTL front end for this check. |
| A Scala body inside the `BlackBox` class | Not evidence | [The printer skips it](../../../core/src/main/scala/spinal/core/internals/PhaseVerilog.scala#L58-L60). Fact 5. |
| `clearBlackBox` or `spinalSimWhiteBox` | Refuse as a black box | The printer then emits the body. Fact 6. |
| `Double`, time, expression or `VerilogValues` parameter | Refuse | [Parameter printing](../../../core/src/main/scala/spinal/core/internals/ComponentEmitterVerilog.scala#L409-L423). Raw text has no typed value. Fact 17. |
| Other name, width, direction, type or active level | Refuse | Exact comparison. An adapter inverts the level at the pin. Fact 11. |
| `inout`, analog, enumeration or zero width | Refuse | IO1 and later tasks |
| Falling edge, asynchronous reset, boot or soft reset, two clocks | Refuse | [SEQUENTIAL.md](../../backend/SEQUENTIAL.md). K tasks extend it. `mapClockDomain` accepts a soft reset that the box cannot see. Fact 21. |
| Clock that is not a direct top-level input, or a box output that reaches a clock pin | Refuse | [Clocking](../../../core/src/main/scala/spinal/core/internals/lean/Clocking.scala) has the same rule. A port can have another name in each component. Fact 22. |
| Reset kind or edge of the caller domain differs | Refuse | [mapClockDomain](../../../core/src/main/scala/spinal/core/BlackBox.scala#L157-L180) wires the same pins for both kinds. Facts 9 and 10. |
| Domain reset that the box does not use | Accept and report | Spinal gives no diagnostic. Fact 12. |
| Domain enable that the box does not use | Refuse | `mapClockDomain` also refuses. Manual wiring avoids that check. Facts 13 and 14. |
| Same-edge cycle through a box | Refuse | [PhaseCheckCombinationalLoops](../../../core/src/main/scala/spinal/core/internals/Phase.scala#L1852-L1916) stops at a box output. Facts 7 and 8. |
| Boxes on two caller clocks. Box output that another clock samples. | Refuse. The checker sees only the first case. | [PhaseCheckCrossClock](../../../core/src/main/scala/spinal/core/internals/Phase.scala#L2023-L2046) needs `setIoCd` to see it. Facts 15 and 16. |
| Relation with another toolchain, an outside import or `include_str` | Refuse | The digest covers one file. |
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
| `fullDrops` | [A decoy](example/full_drops/ExtSlot.v) is correct on every legal row. The 4096-row check finds it on 480 illegal rows. `Moore` is false. |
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
* Emit the complete Lean `env` as one goal for each instance. Do not build
  it from the JSON list.
* Apply the [recipient rules](#recipient-rules-for-total-and-latency) and
  verify the axioms before a result uses `Total` or `Late`.
* Put `ASSUMED` guarantees in the manifest and in every report.
* Compare the declared ports with the RTL source in an independent front end.

## Limits

The checker compares records. It does not parse Verilog or Lean. It only
searches the relation for imports. It cannot
prove that a relation, a text or a review is correct. A digest identifies
bytes. It does not authenticate a person. Real timing, X and Z values,
liveness and completion are outside v1. No contract here is approved for a
product.
