# Sequential slice

This file fixes the meaning of generated sequential models. It was written before the implementation. It prepares milestone M4 of the [verification plan](../../docs/FORMAL_VERIFICATION_PLAN.md). It does not close M4.

## Claim

Take a supported design and the Verilog from the same elaboration. Let `s` hold the register values just before a rising clock edge. Let `i` hold the settled input values just before the same edge. Then:

- `eval s i` gives the settled outputs just before the edge.
- `next s i` gives the register values just after the edge.

The translator is not proved. The tests give evidence for this claim. A verified build needs an independent RTL correspondence proof, as for the combinational slice.

## Meaning

| Topic | Rule |
|---|---|
| Time | One step is one rising edge. `stateAt s i n` is the state just before edge `n`, counted from 0. `observe s i n` is the output at that time. |
| Outputs | An output can depend on the inputs of the same cycle. An output never shows the value that the same edge writes. |
| Update | All registers read the values from before the edge. Two registers can exchange values in one step. |
| Reset | A synchronous reset loads only the registers that have an initial value. Other registers continue to take their normal input. Bits without an initial value hold. |
| Enable | The enable has priority over the reset. SpinalHDL prints the reset test inside the enable test. A reset has no effect while the enable is inactive. |
| Hold | A register keeps its value on every path that does not assign it. |
| Initial state | `s` is an argument. No value is assumed. `init` describes the reset value, not the power-on value. A proof that needs a reset must state it as a hypothesis on the inputs. |

## Assumptions

- All values have two states. X and Z are outside the model.
- Inputs, reset and enable are stable around the edge. Setup, hold and clock glitches are outside the model.
- The clock is one top-level input. It reaches each register through component ports only.

## Accepted and refused

Accepted: one clock, rising edge, no reset or a synchronous reset, an optional clock enable, and either polarity for both. The reset and the enable can be any visible signals. Different registers can use different ones.

Generation stops for each of these:

- A second clock, a falling edge, a clock that logic drives, or a clock that logic reads as data.
- An asynchronous reset, a boot reset or a soft reset.
- An initial value without a reset, `initial` assignments, `simInit` and `randBoot`.
- Memories, assertions and every construct that the combinational slice refuses.
- A path from an output of a child back to an input of the same child, even through a register. The model orders whole instances.

## Permitted dependencies

The generated file imports nothing. The test proofs can use `propext`, `Classical.choice` and `Quot.sound` only.

## Expected results

1. Combinational Lean, Verilog and manifests stay byte-identical, including the Rocket ALU.
2. Lean and Verilator agree on outputs before each edge and on every register after each edge, from arbitrary initial states.
3. Lean proofs show reset, enable priority, hold and simultaneous exchange for all states and inputs.
4. An invariant holds by induction for all input sequences after a reset. The same claim without the reset hypothesis is proved false.
5. The invariant proof fails for a defective design. Verilator shows the same defect.
6. A tampered model with sequential instead of simultaneous update is detected.
