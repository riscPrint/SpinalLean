# K1. Register events v1

**Claim.** One instant has one settled observation and one simultaneous
state update. If A and B rise together and each register loads the other,
`(0,1)` must become `(1,0)`. Updating A first gives `(1,1)`. Updating B
first gives `(0,0)`. Both orders fail, even if one matches Scala construction.
This example assumes that A and B are synchronous. An edge schedule
alone does not justify that assumption.

This proposal defines `spinallean.events.v1` against fork commit
`5708f48746ac44e031bd59672ffc87888b96ef7f`. It extends the meaning in
[SEQUENTIAL.md](../../backend/SEQUENTIAL.md) for future K tasks. It changes
no acceptance gate. The [compiler contract](../../contracts/compiler.md)
still applies.

## Inputs

Bind the following to each run. Reject missing or inconsistent fields.

* **Design.** Fix the checked elaboration, top, parameters, compiler revision,
  options, port and instance map, widths, model identity and artifact hashes.
  For each register bind its path, type, root clock input, selected edge,
  init and data assignments, main reset kind, control identities and active
  levels. Preserve absent controls. Trace clocks through direct input port
  connections to the same top pin. Two domains using that pin share its
  transition, even with different edges or enables.
* **Start.** Supply an arbitrary two-state value for every register, including
  child state. Supply every input level, including clocks. Start with
  asynchronous resets inactive. Settle without inventing an edge. Use an
  explicit assertion for a reset at startup. An `init` assignment alone
  makes no power-on guarantee.
* **Schedule.** Use strictly increasing logical instants. Give each instant
  a complete new input vector. Derive the unordered edge set
  `E = {(pin, rising) for 0→1} ∪ {(pin, falling) for 1→0}` over all clock
  pins. Equal levels give no edge. If supplied separately, the edge set
  must match exactly. Reject duplicate entries, unknown pins, conflicting
  directions and multiple transitions of one pin in one instant. Never
  guess periods, order equal timestamps or combine distinct instants.

These are semantic inputs. K2 needs a new manifest version with this
policy, bindings and supported subset. Neither the
[current sequential v1](../../../core/src/main/scala/spinal/core/internals/lean/ManifestWriter.scala)
nor the [native v2 proposal](../native/README.md) describes these extensions.
Refuse unknown versions. Keep clock levels outside the Lean data inputs.

## Schedule and settle

1. **Drive.** Change ordinary data, synchronous reset, soft reset and enable
   pins in a separate instant with clocks and asynchronous pins unchanged.
   Allow idle instants. Keep these inputs stable through every trigger and
   its settle phase. Internal controls can change when the circuit settles.
2. **Observe.** At a trigger instant keep the previous levels until sampling.
   Compute `P = settle(s, i)` from the old state and these stable inputs.
   Read the public `out` from P. Evaluate combinational nodes and child
   outputs in dependency order with registers as sources. Use the final
   widths, slices and assignment priorities. Require a defined, acyclic
   evaluation. For an ordinary drive, settle with the new data and report
   that output with unchanged state. An idle instant also holds state.
3. **Trigger.** Apply all clock transitions and any permitted asynchronous
   transitions together. Use the new asynchronous levels only for the
   asynchronous tests below. Read every other control, guard, selector and
   right hand side from P. A register sees at most one update.
4. **Commit.** Form the complete next state from the table, then replace
   all register values together across the hierarchy. No process can read
   another process's result in this instant.
5. **Settle again.** Compute `settle(next, newInputs)` with no further
   register update. Keep this post-event output separate from `out`. Carry
   the new state and levels to the next instant. Its observation can differ
   again if data changes. Reject generated triggers or failure to settle.

For v1, asynchronous pins are dedicated top inputs with direct port paths,
one active polarity per pin and no data or other control uses. An assertion
may coincide with clock edges under this restriction. A release must be
separate from any clock edge. Reject ambiguous release, mixed drive and
trigger, and unrecorded pulses. These are scheduling restrictions of this
proposal. They do not resolve physical timing races.

## Register decision table

Use the first matching row. `hit` means the register's exact clock and
edge belong to E. Test each control at its own active level. An absent
enable is active. An absent reset is inactive. For a register without
`init`, ignore **all** reset tests and reset events, even in a shared domain.

| Condition | Next value |
|---|---|
| Asynchronous main reset becomes active, or is active at a hit | Init branch, regardless of enable |
| No hit, including asynchronous release alone | Old value |
| Enable inactive | Old value |
| Synchronous main reset active **or** soft reset active | Init branch |
| Otherwise | Data branch |

A main reset is either synchronous or asynchronous when present. Soft
reset is synchronous even with an asynchronous main reset. Both reset
paths select the same init assignments. A held asynchronous reset alone
does not retrigger on a data change. Within a branch, start with the old
bits and apply enabled writes in checked statement order. Later writes
win on overlap. Unwritten bits hold. Reads always use P.

## Source checks and limits

* [SpinalVerilogBoot](../../../core/src/main/scala/spinal/core/internals/Phase.scala#L3571-L3613)
  pulls clocks, normalizes widths and runs latch, loop and crossing checks.
  [PhasePullClockDomains](../../../core/src/main/scala/spinal/core/internals/Phase.scala#L1393-L1413)
  pulls the actual domain controls. Use the checked graph at
  [Translate](../../../core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala)
  before the Verilog printer. Keep the existing printer configuration
  checks and crossing checks. An event set cannot authorize a crossing.
* [ClockDomainConfig](../../../core/src/main/scala/spinal/core/ClockDomain.scala#L72-L90)
  defaults to rising and ASYNC. [VerilogBase](../../../core/src/main/scala/spinal/core/internals/VerilogBase.scala#L66-L82)
  maps rising and active-high assertion to `posedge`, falling and active-low
  assertion to `negedge`. [ComponentEmitter](../../../core/src/main/scala/spinal/core/internals/ComponentEmitter.scala#L206-L219)
  groups by domain, scope and `hasInit`, optionally by target.
  [emitClockedProcess and emitSynchronous](../../../core/src/main/scala/spinal/core/internals/ComponentEmitterVerilog.scala#L514-L620)
  supply the sensitivity list, guard nesting and nonblocking `<=` writes
  behind the table. Group iteration order gives no update priority.
* For this version, accept a register crossing only for the same clock
  pin or an explicit, recorded synchronous relation between the clocks.
  Check the data path, enable, synchronous reset and soft reset sources.
  [PhaseCheckCrossClock](../../../core/src/main/scala/spinal/core/internals/Phase.scala#L2082-L2084)
  visits register assignments. It skips tagged registers and does not
  check all domain control inputs. A `crossClockDomain` tag suppresses a
  check. It supplies no sampling guarantee. Preserve
  [synchrony declarations](../../../core/src/main/scala/spinal/core/ClockDomain.scala#L324-L329)
  as assumptions. K7 must specify what a receiver may sample across an
  unrelated domain before that crossing can be admitted.
* Require the ordinary clock and assertion sensitivity list. Refuse
  asynchronous reset with `asyncResetCombSensitivity=true`. The printer
  can add init dependencies at lines 542 to 547. The
  [default](../../../core/src/main/scala/spinal/core/Spinal.scala#L192-L193)
  is false. Reject clocks used as data, derived or glitching clocks,
  unresolved crossings, BOOT, simulation initialization, X/Z, memories,
  opaque state and any unsupported process or dependency. K6, K7 and
  memory tasks need separate rules. This model makes no metastability,
  setup or hold claim.
* [Clocking](../../../core/src/main/scala/spinal/core/internals/lean/Clocking.scala#L35-L72)
  still refuses a second root, falling edges, actual asynchronous reset
  and soft reset. ASYNC without a reset pin has no main reset. K2 to K5
  must enable only tested subsets. On unsupported design input report
  construct, path, source if available and policy. Produce no successful
  manifest. On invalid stimulus report the instant, pin and violated rule.
  Return no transition or passing trace for that input.

## Reduction to one rising clock

Take any currently supported state and input stream. Start with the clock
low. For each `i n`, drive and settle it while low, rise once, then fall
with unchanged inputs. This follows the existing
[comparison driver](../../backend/src/test/scala/spinallean/SequentialEquivalence.scala#L108-L118).
Project the trace onto rises. Drive and fall preserve every register.
At each rise all registers hit, asynchronous and soft tests are false,
and the table reduces to enable, synchronous reset if initialized, then
data. This is exactly [Reader.register and block](../../../core/src/main/scala/spinal/core/internals/lean/Translator.scala#L357-L413).

With equal pre-states, [scheduled nodes](../../../core/src/main/scala/spinal/core/internals/lean/Translator.scala#L432-L470)
have equal arguments in dependency order. Recursively each child supplies
its pre-edge output and saves its own next state. Thus the
[assembled step](../../../core/src/main/scala/spinal/core/internals/lean/Translator.scala#L506-L525)
has the same `out = eval s i` and `next = next s i` field by field.
The initial states agree by choice. Induction on rises now gives
[stateAt and observe](../../../core/src/main/scala/spinal/core/internals/lean/Translator.scala#L555-L570)
at every index, including edge zero. This argument assumes the same
combinational and branch functions on both sides.

## Reproduce

Run [Events.lean](Events.lean) from the fork root with the pinned toolchain.

```sh
lean +"$(cat SpinalLean/plan/lean/lean-toolchain)" SpinalLean/proposals/events/Events.lean
```

Expect the swap and both faulty results above. The falling register checks
cover opposite-edge hold, data, enable priority, soft reset, asynchronous
assertion and release, and a clock edge while reset stays active.

For `tick`, start with `q=0` and `(clk, resetN, D)=(0,1,0)`. Use a rising
register with active-low asynchronous clear and output `q XOR D`.

| Change in order | Observation | Next q | Settled output |
|---|---|---|---|
| Drive D high | 1 | 0 | 1 |
| Raise clk | 1 | 1 | 0 |
| Assert resetN low | 0 | 0 | 1 |
| Release resetN high | 1 | 0 | 1 |

With q and D high, asserting reset on a rise must clear q.
Combining the first two changes must return `none`. Releasing reset while
lowering the clock must also return `none`. These are local examples.
The Lean file does not implement a general schedule parser or RTL driver.
See [the integration record](../../plan/results/K1/review.md) for a
separate comparison with generated RTL.
