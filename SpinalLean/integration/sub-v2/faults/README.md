# SUB and SUBW fault targets

This package holds two wrong RTL targets for the [proposed v2 request](../../../proposals/sub-v2/README.md). They are negative controls. A later recipient must reject each affected claim. **Nothing here proves a v2 requirement or changes the v1 checker.**

| Fault | RTL | SUB | SUBW | `io_out` at `in1 = 0`, `in2 = 1` |
|---|---|---|---|---|
| `input-swap` | [RocketALU.v](input-swap/RocketALU.v) | Returns `in2 - in1` | Returns the word result of `in2 - in1` | `0x0000000000000001` for both. Both must be `0xffffffffffffffff`. |
| `zero-extension` | [Stored v1 mutant](../../../rocket/formal/spinallean/evidence/mutant/RocketALU.v) | Correct for every operand pair | Fills the upper word with zero | `0x00000000ffffffff` for SUBW. It must be `0xffffffffffffffff`. |

[InputSwap.lean](InputSwap.lean) and [ZeroExtension.lean](ZeroExtension.lean) prove these results for every operand pair. They also refute each affected claim at the operands above. The expected results are the closed forms in [Arithmetic.lean](../../../riscv/sub/SpinalLeanRiscvSub/Arithmetic.lean).

The input-swap RTL is the stored production RTL with every `io_in1` and `io_in2` token exchanged after the port list. The port names, order and widths do not change. It is not a new elaboration. The zero-extension RTL comes from the stored elaboration of a patched `ALU.scala`.

## Check

Use the [setup](../../../README.md#setup) tools and the pinned Yosys. Run from the fork root.

```sh
scripts/with-lock.sh boom python3 -B SpinalLean/integration/sub-v2/faults/faults.py
(cd SpinalLean/integration/sub-v2/faults &&
  ../../../../scripts/with-lock.sh boom python3 -B -m unittest -v)
```

The first command checks every S1 pin, which includes the physical port map. It makes the swapped RTL again. It then lowers the production control and both faults from their Verilog. It compares Verilator with the lowered netlist on the ten S1 table rows. It compiles the Lean files against each fresh lowering and compares the result with the stored records. `--write` replaces the swapped RTL and both records. Review each change.

## Records

[input-swap/provenance.json](input-swap/provenance.json) and [zero-extension/provenance.json](zero-extension/provenance.json) name the v2 request. Each record binds the origin, RTL, netlist, port map, frontend, operands and Lean result of one fault. Do not use v1 provenance for these targets.

A target needs the RTL digest and the netlist digest of its own name. The check returns `fault.label` if one half comes from another target. It returns `fault.origin` if the stored elaboration does not describe the zero-extension RTL. The operands and the Lean refutations also reject the production RTL without use of these digests. S1p must take the pairs from this reviewed source, not from a proof package.
