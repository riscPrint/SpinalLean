# Digital net resolution v1

IO1 proposes the digital meaning of one SpinalHDL analog net. Several
drivers can be active on the net at the same time. If they disagree, the
result is a conflict. A conflict has no Boolean value. A model that returns
0 or 1 for it must fail.

This proposal changes no emitter. The backend still
[refuses](../../../core/src/main/scala/spinal/core/internals/lean/Translator.scala)
each analog signal and each inout port. IO2 can implement the shape below.

## Run the cases

Run from the fork root. Put Lean 4.36.0, JDK 21, Coursier `cs`, Icarus
Verilog, GHDL and Verilator 5 on PATH. The first run downloads SpinalHDL
1.15.0 and the Scala compiler. The second command takes about 35 s.

```sh
(cd SpinalLean/proposals/resolution && lean Resolution.lean)
python3 -B SpinalLean/proposals/resolution/check.py
```

[Probe.scala](Probe.scala) holds the designs. [check.py](check.py) generates
Verilog and VHDL, applies every two-state input and records each settled net
bit. [Resolution.lean](Resolution.lean) replays each bit. The expected
drivers in `check.py` come from the Scala text by hand, not from the RTL.

## Resolution table

Each driver gives one pair `(enable, data)` for each bit. The external
driver is one of them and is always explicit. Count the active drivers of
one bit after the logic settles.

| Active data values | Net | RTL value | Boolean for a reader |
|---|---|---|---|
| None | `floating` | z | None with `reject`. The witness bit with `choose`. |
| Only 0, from one or more drivers | `level false` | 0 | 0 |
| Only 1, from one or more drivers | `level true` | 1 | 1 |
| 0 and 1 | `conflict` | x | None. No policy can select one. |

The order of the drivers has no effect. An external driver cannot repair an
internal conflict. For each internal level, some external drive causes a
conflict. Lean proves these three facts and the table for any number of
drivers (`order`, `persists`, `external`, `exact`).

Example. Row `1 2 1 1 1 1 0 0 1` has two active drivers at 1 and passes.
Row `1 2 1 0 1 1 0 0 1` resolves 0 against 1 to 1 and fails.

## Driver types

[PhaseAnalog](../../../core/src/main/scala/spinal/core/internals/Phase.scala)
creates these nodes from the type of the **driving** signal. The classes are
in [Analog.scala](../../../core/src/main/scala/spinal/core/internals/Analog.scala).
The printers are `emitAnalogs` in
[Verilog](../../../core/src/main/scala/spinal/core/internals/ComponentEmitterVerilog.scala)
and [VHDL](../../../core/src/main/scala/spinal/core/internals/ComponentEmitterVhdl.scala).
All five have one Bool `enable` for the whole `data` value.

| Class | Verilog | VHDL | v1 |
|---|---|---|---|
| AnalogDriverBool | `en ? d : 1'bz` | `d when en = '1' else 'Z'` | One drive. Also used for one fixed bit of a vector. |
| AnalogDriverBits | `en ? d : n'bz…z` | `d when en = '1' else (others => 'Z')` | One drive for each bit, with a shared enable. |
| AnalogDriverUInt | Same as Bits | Same as Bits on `unsigned` | Same as Bits. The number has no effect on resolution. |
| AnalogDriverSInt | Same as Bits | Same as Bits on `signed` | Same as Bits. No sign extension occurs. |
| AnalogDriverEnum | `SpinalError("???")` | `SpinalError("???")` | Refuse. No printed meaning exists. An inferred encoding fails earlier in PhaseAnalog. |

An analog enum port without a driver does print. In VHDL it has an enum type
with no resolution function. Verilog uses plain bits. v1 refuses it.

## Directions

| Declaration | Generated port | v1 |
|---|---|---|
| `inout(Analog(t))` | `inout` | Accept on the top component with an external driver |
| `out(Analog(t))` | `output` with z in the driver | Refuse. Another driver outside can still cause a conflict and the direction hides it. |
| `in(Analog(t))` | `input` | Refuse. The port says nothing about float or conflict outside. |
| `inout(t)` without Analog | None | SpinalHDL refuses it |
| `Analog(t)` without direction | Internal net | Refuse in v1. The table applies, with the external driver fixed off. |
| Two inout ports joined in one component | None | SpinalHDL refuses it |
| Child or black-box inout | Wire to the parent net or to `analog_wrap_N` | Refuse in v1. The table covers drivers in children. IP needs an IP1 contract. |

## Rules

| Rule | Basis | Case |
|---|---|---|
| 1. Treat digital assignments as separate drivers. Refuse any net bit that receives different bits of the same source signal in the same scope. PhaseAnalog can discard one of them. A later assignment does **not** override an earlier one. This differs from ordinary signals. | `AggregateKey(bt, scope)` in PhaseAnalog | Override, SameScope, Slices, Overlap |
| 2. The enable is true when all enclosing conditions select that scope. At the root it is constant true. | [ConditionalContext.isTrue](../../../core/src/main/scala/spinal/core/when.scala) | Exclusive |
| 3. Resolve each bit alone. A bit without an active driver floats. | `Bit` and island construction in PhaseAnalog | Slices |
| 4. Combine the drivers of connected nets. Refuse any connected net containing distinct bits of the same analog signal in any scope. PhaseAnalog can lose the external connection. | Island merge and the group host in PhaseAnalog | Children, Closed, Internal, SelfLink |
| 5. Refuse a connection between two analog signals inside a `when` or `switch`. PhaseAnalog discards its condition without an error. | The child branch ignores `key.scope`. The alias branch skips other scopes. | CondChild, CondAlias, CondLost |
| 6. Refuse a driver whose enable or data depends combinationally on the same net. SpinalHDL prints it without an error. | `emitAnalogs` and PhaseAnalog | Feedback |
| 7. Refuse a variable bit index on an analog target. | `targetRange` match in PhaseAnalog | DynamicBit |
| 8. Keep the external driver as input for every bit. Do not infer it from the direction or from an idle test bench. | Resolution table | External driver hidden |

Check rules 1, 4 and 5 before PhaseAnalog. First resolve type-node
aliases created by the compiler for slices to their underlying net bits.
Ignore the alias statements themselves. Merge connected net bits transitively before applying rules 1 and 4. Rule 1 can conservatively reject digital slices that would keep separate drivers. A write through a slice does
not read the target. In Slices, the conditional write remains legal.

Overlap drives bits 1 and 0 of a port from a two-bit input and also
drives bits 2 and 1 from that input. For input 01, bit 1 should have
conflicting drivers. The aggregate key omits the source bit offset.

SelfLink connects bits 0 and 1 of one port. With bit 1 driven high,
bit 0 should be high if released and in conflict if driven low.
The island has only one port signal. Skipping the host signal can
discard the path between its bits.

For rule 5, CondAlias has `t := a; when(en) { p := t }`. The RTL drives `p`
from `a` even when `en` is 0. A later phase cannot detect this, because the
remaining graph is an ordinary driver and an ordinary read.

## Read policy and obligations

State the policy in the model and in its manifest.

- `reject` is the default. Each bit that the design reads must have a level.
- `choose` supplies one [X1 choice](../choices/README.md) for each floating
  bit. Use the key `(instance path, port, bit, fresh(n))`. All readers of
  that bit at edge `n` share the slot. X1 covers clocked designs only, so
  refuse `choose` in a design without a clock.

A bit counts as read if any expression of the design refers to it, even from
a branch that is not selected. A floating bit that nobody reads is legal. A
conflict is illegal even if nobody reads it.

`legal` is an **obligation** for every reachable state and every permitted
external drive. Do not add it as an assumption. Do not remove illegal steps
from the trace set. A claim about read values alone holds for a conflict,
because no value exists. The Lean file shows this with the claim `False`.

A limit on the external driver is an environment assumption. Write it in the
claim and show that some drive satisfies it in each reachable state.

## Row format

The caller binds the design, port, bit and sample. The row alone
cannot establish that the caller included every driver.

```text
1 n  e1 d1 … en dn  xe xd  net
```

`1` is the version and `n` the number of internal drivers. Then come the
internal pairs, the external pair and the observed net. The net is 0, 1, 2
for z or 3 for x. The external pair is mandatory. Write `0 0` for a net with
no path outside. The checker rejects another version, a value that is not a
bit, missing data and extra data. The order of internal pairs is free.

Rows need two-state enables and data. Then x can only mean a conflict. A net
that shows x from an undefined input is outside this format.

## Work for IO2

Accept one `inout` port on the top component with type Bool, Bits, UInt or
SInt and no other analog signal. All its statements must be AnalogDriver
nodes with fixed targets. Give each bit an external enable and data input.
Return the resolved net and the `legal` result, not just a value. Keep the
existing refusal for all other shapes.

- Check rules 1, 4 and 5 before PhaseAnalog. For the first IO2 subset,
  reject every analog-to-analog connection after resolving slice aliases.
  The current write paths of IO2
  cover Translator, Support and Resolved. The phase list is in
  [LeanPrinter.scala](../../../core/src/main/scala/spinal/core/internals/lean/LeanPrinter.scala)
  and [SpinalLean.scala](../../../core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala).
  Agree on that path first.
- Do not use Verilator as the reference for z or x. In these cases it returned
  0 for a float. For a conflict it returned 0 in some rows and 1 in others.
  Compare driven rows with Verilator. Use Icarus Verilog for the rest.
- The [RTL checker](../../rtl/README.md) refuses inout ports, z and several
  drivers. v1 supplies no independent RTL proof for a bus.

## Limits

- Digital, settled values only. Two enables can overlap for a short time
  during a change. v1 does not see that, bus turnaround or any delay.
- All drivers have equal strength. Pull-ups, keepers, open-drain pull
  networks, charge storage, weak values (H, L, W) and wired logic need a new
  version. A floating net keeps no earlier value.
- Agreeing active drivers are legal in v1. A board or device can still forbid
  them. Add a separate one-driver claim for that.
- `choose` gives all readers the same bit. Real input buffers can disagree on
  a floating pin, and RTL simulation carries z or x instead. It is a declared
  abstraction. It is not trace equality with four-state RTL.
- Undefined enables or data, ports of black boxes and synthesis results are
  outside v1. The simulator runs check these fixtures, not every design.
