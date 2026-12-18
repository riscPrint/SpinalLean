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
  --binding-sha256 a0460b57b9eb9821449be071266ab54664df3d4ae3116e50ea76bf1ffc19a34c \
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
| [Sites](example/sites.json) | `spinallean.blackbox.sites.v1` | All black boxes in the checked design, the caller wiring between them, and the names of all emitted modules |
| [Relation](BlackBox.lean) | Lean source | The contract value and its obligations |

The recipient also owns [Vocabulary.lean](Vocabulary.lean). It holds the
definitions that give the obligations their meaning.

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
| `modules` | A list for the whole design, not for one site. It holds the final `definitionName` of each component that the printer emits, with the top. Do not include black boxes or components inside them. |
| `paths` | Wiring from box outputs to box inputs within one edge. v1 refuses a path that ends on a clock pin. |

## Contract fields

All keys are mandatory. There are no defaults.

| Field | Rule |
|---|---|
| `name` | A label for reports. It has no effect on a match. |
| `implementation` | Exact `module`, `language` = `"verilog"`, `parameters` and `sources`. `"verilog"` means IEEE 1364-2005 Verilog only. SystemVerilog is outside v1. See [RTL dependencies](#rtl-dependencies). List each source file with its SHA-256 in compile order. Include submodules. v1 refuses `package`, so a source list cannot contain a package. The list must not be empty. |
| `parameters` | Exact names. Each value has type `int`, `bool` or `string`. One contract covers one set of values. |
| `ports` | Every port with its exact RTL `name`, `direction`, `type`, `width` in bits and `lean` field. Types are `Bool`, `Bits`, `UInt` and `SInt`. `lean` is a plain Lean identifier. The clock has `lean: null`. |
| `clocking` | `null` for a box with no state. Otherwise `clock`, `edge`, `reset` and `enable`. Give a missing reset or enable as `null`. |
| `latency` | One row for each output and one entry for each input except the clock. See [Latency](#latency). |
| `relation` | Lean `file`, `sha256`, `toolchain`, and the full names of the `contract`, its `total` theorem and its `late` theorem. |
| `environment` | An explanation of the Lean `env` for the reader. Each entry has an `id`, its `inputs`, a `state` flag and a `text`. It closes no obligation. An empty list does not mean that `env` is true. |
| `evidence` | Records with `claim`, `method`, `file`, `sha256` and `limits`. See [Evidence](#evidence). |

### RTL dependencies

A digest covers one file. The pinned files must thus not select anything
else. The checker reads the words of each source and refuses these items.

| Item | Reason |
|---|---|
| Each compiler directive except `` `timescale ``, `` `default_nettype ``, `` `resetall ``, `` `celldefine `` and `` `endcelldefine `` | `` `include `` reads another file. A macro or `` `ifdef `` can get its value from a tool option or an earlier file. |
| Each system task except `$signed`, `$unsigned` and `$clog2` | `$readmemh`, `$readmemb`, `$fread` and others read a file. `$test$plusargs` reads a tool option. |
| `bind`, `config`, `defparam`, `disable`, `export`, `extern`, `import`, `include`, `interface`, `library`, `package`, `program` | They can name or change something outside the pinned files. `disable` can stop a named block of the caller. |
| A hierarchical name | It can read a net of the caller. |
| A call of a function or task that the same module does not define | Verilog searches for the name in the modules above the instance. The caller then selects the body. |
| A function or task inside `begin` or `fork` | The search reads only the functions and tasks of a module. |
| An escaped name that contains `` ` ``, `"`, `//` or `/*` | A preprocessor can read a macro, a string or a comment in it. |
| An instance of a module that no pinned source defines | The tool would search for it. |
| A source list that defines the module zero times or two times | The name would not identify the bytes. |

All modules of a design share one namespace. Each definition in the sources
of a box counts, also a helper module. Refuse a name that is in the site
list `modules`. Refuse two boxes that define one name with different
source files. Two boxes can share a helper only through equal file bytes.
The build then compiles that file once.

The search reads words, not the grammar. It ignores comments and strings. It
can refuse a harmless file, for example an instance in a generate `case` item.
A name before `(` or `;` is a call, unless it is an instance name, a pin, a
gate or a module header. A name after a label, a delay or an event is never an
instance name. The search does not find a user primitive with no instance name
if a function or task of the same module has the same name. v1 does not refuse
this case. IP2 must refuse it and repeat all these checks with an RTL front end.

The search knows only the keywords of IEEE 1364-2005. It does not detect a
SystemVerilog file. It reads SystemVerilog keywords such as `return`,
`always_comb` and `final` as names. For example, it reads
`always_comb y = a;` as an instance of a module `always_comb`. Thus v1 can
misread the calls and instances of a SystemVerilog source. The result for such a
source is not defined. IP2 must refuse SystemVerilog or parse it with an RTL
front end.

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
| `1` | The output pin does not depend on the input at the same edge. This is true for each value of the pin, also where the relation leaves the value open. The input can act only through state, after one or more edges. | A Lean proof of `Late` for that pair. The supplier also owes `Independent`. It stays `ASSUMED`. |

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

### Independence of the witness

`Late` compares two inputs with the same witness `w`. It is a fact about the
relation only. The real box makes its choice in logic, and this logic can read
an input. Use `q = valid ? data : ~d` as an example. Each single run obeys the
relation of `slot`, because `w = ~d` is a legal choice at each edge. But `q` has
a path from `d` at the same edge. If a caller connects `q` to `d`, no solution
exists (`emptyBypass_loops`).

`Independent` states the missing rule on the pins. Fix the power-on state and
all other hidden choices of the box. The box is then a function from an input
stream to an output stream. Take two streams that are equal before edge `n`. At
edge `n` they can differ only in the inputs with a `0` entry for this output.
The output pin must be equal at `n`. The same limits as for the guarantee apply:
`env` held before `n`, and it holds at `n` if the box is not Moore.

This rule compares two runs. A `Guarantee` describes one run and cannot imply
it. Thus the report lists `independence` as assumed for each contract with a `1`
entry. Never derive it from `late`. A supplier test must change all inputs in
each state and compare the raw pins, also while a value is open. If the box has
such a path, use the entry `0`. The arcs below then apply.

### Cycles within one edge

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
| **Independence.** The real pins obey all `1` entries, with each witness included. | Supplier of the IP | `ASSUMED`, as the guarantee. |
| **Environment.** The caller meets the complete Lean `env` at every edge. | Caller | Always open in the checker report, also with an empty `environment` list. Lean must prove it for this instance. It is never a hypothesis of the final claim. |
| **Total.** A start exists, each state has a legal input, and each legal input has a legal choice. | Contract author | Open until Lean checks the named theorem. |
| **Late.** All `1` entries are correct. | Contract author | Open until Lean checks the named theorem. |
| **Pin fidelity.** The sites agree with the checked graph and the emitted RTL. | Compiler | Covered by the translation fidelity assumption. |

Without `Total`, a contradictory relation would prove every claim. `slotRuns`
also shows that the assumed guarantee has a model for every caller input.

### Recipient rules for total and latency

The name of a theorem is not evidence. Its file can declare a weaker
statement, use `sorry`, add an axiom, change the notation, turn off the
kernel or print false reports. The recipient must do these steps.

1. Compile the pinned relation with the pinned toolchain. Add no text to it.
   Permit one output module. Ignore all messages.
2. Load the compiled module as data in a second process. Do not load its
   extensions or run its initializers. Require all of `Init`, and permit only
   `Init` and `Std` modules.
3. Compare each vocabulary definition and all constants below it with the
   recipient's own compiled copy.
4. Build each expected type as a term from the contract record. Compare it with
   the type of the compiled theorem. Never parse a statement in the context of
   the relation. `total` is `Total contract`. `late` is `Moore contract` if all
   entries are `1`. Otherwise it is one `Late` statement for each output that has
   a `1` entry. Its relation equates all inputs that have a `0` entry. The fields
   of the two pin structures must be the `lean` names of the ports.
   Require a theorem. An unsafe definition can have the type and call itself.
5. Follow all constants below the contract value and below each theorem in the
   compiled module. Refuse each unsafe or partial declaration. Permit only the
   axioms `propext`, `Classical.choice` and `Quot.sound`.
6. Run `leanchecker --fresh` on the same module. It sends each declaration to the
   kernel again, also those of `Init` and `Std`. It skips each unsafe or partial
   declaration and gives no message. Thus step 5 must refuse them.

The report gives the statements in `statements` for a reader. The check does not
use this text. [replay.py](../../plan/results/IP1/replay.py) and
[Inspect.lean](../../plan/results/IP1/Inspect.lean) do all six steps. They check
the relation only, so they do not accept a design.

These items stay trusted.

* **Elaboration.** Lean runs code from the relation during step 1, with the
  rights of the user. This code can change the toolchain, the scripts or the
  compiled files. The steps find a false module. They do not find a changed
  machine. Review the pinned source first, or compile it in isolation.
* The Lean kernel and the reader for compiled modules. `leanchecker` uses the
  same kernel. It is not an independent checker.
* The recipient's `Vocabulary.lean`, `Inspect.lean` and Python code.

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

`claim` is `guarantee`, `independence`, `total` or `late`. Environment evidence belongs to the
caller, not to the contract.

## Decision table

| Case | Decision | Reason or source |
|---|---|---|
| Black box with no binding, or binding with no black box | Refuse | [Translator](../../../core/src/main/scala/spinal/core/internals/lean/Translator.scala) and [compiler contract](../../contracts/compiler.md) |
| Same module name, other source bytes | Refuse | [lockName](../../../core/src/main/scala/spinal/core/internals/Phase.scala#L3032-L3037) keeps the name. Fact 1. |
| One module name with two implementations in one design | Refuse | Verilog has one module namespace. [PhaseVerilog](../../../core/src/main/scala/spinal/core/internals/PhaseVerilog.scala#L67-L79) prints both. Fact 1. |
| Inline RTL, with or without a source path | Refuse | Spinal prints the text as a second definition. Fact 20. |
| Source with `` `include ``, `$readmemh`, `$readmemb`, a macro, a helper with no definition or a call that the caller resolves | Refuse | [RTL dependencies](#rtl-dependencies). The digest does not cover the second file. |
| Component with the module name of a box or of a helper | Refuse | The default `setDefinitionName` keeps the name. Other names also stay if the component comes first. Facts 23 to 25. |
| Two boxes with one helper name and different source files | Refuse | One Verilog namespace |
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
example. Fact 26 compares the `modules` list with the emitted text. See the [review record](../../plan/results/IP1/review.md).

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
| `emptyBypass` | [A decoy](example/empty_bypass/ExtSlot.v) has `q = valid ? data : ~d`. It agrees with every row of the table. Change the inputs on an empty slot. `q` then changes for 120 of 128 inputs. Lean proves that each run obeys `slot`, and refutes `Independent`. |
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
* Write `modules` from the same graph after names are final, and compare it with
  the emitted text. Include each module that the printer adds.
* Apply the [recipient rules](#recipient-rules-for-total-and-latency) and
  verify the axioms before a result uses `Total` or `Late`.
* Put `ASSUMED` guarantees in the manifest and in every report.
* Compare the declared ports with the RTL source in an independent front end.
* Resolve each function, task and primitive name in that front end. Refuse a
  name that the pinned files do not define, also an unnamed primitive instance
  with the name of a function or task of the same module. v1 does not refuse
  this last case.
* Refuse SystemVerilog sources, or parse them. The v1 word search knows only
  IEEE 1364-2005 keywords. It reads `return`, `always_comb` and `final` as
  names.

## Limits

The checker compares records. It does not parse Verilog or Lean. It only
searches the relation for imports and the RTL for words. It does not see tool
options, such as a parameter override or a library path. It does not see a
directive in one file that affects a later file. It cannot
prove that a relation, a text or a review is correct. A digest identifies
bytes. It does not authenticate a person. Real timing, X and Z values,
liveness and completion are outside v1. No contract here is approved for a
product.
