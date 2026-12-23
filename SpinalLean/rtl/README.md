# Independent RTL path

This package reads emitted Verilog and gives Lean definitions of what that Verilog does. It is the RTL half of work package C2. It does not read SpinalHDL, the generated Lean model or any proof.

**Status.** The [Rocket replay](../integration/README.md) passed for ADD and ADDW. This frontend alone leaves `rtl-correspondence` as `UNKNOWN`. The checker verifies the model against the independently lowered view.

The [sequential counter example](../plan/results/C4/review.md) has a
separate [lowering](sequential/lower/) and [trace proof](sequential/counter/).
Lean compares both models for every initial count and input sequence.
The proof assumes the pinned Yosys output and the mapping of cells and ports.
The CLI below still accepts combinational designs only.

## Use

Python 3.11 or later, the pinned Yosys `0.64+174` (`18b832247`) and the Lean toolchain in `lean-toolchain` are necessary. The Lean library uses no external package.

```sh
cd SpinalLean/rtl
python3 -m spinallean_rtl check \
  --rtl tests/fixtures/mini_alu.v --binding tests/fixtures/mini_alu.binding.json \
  --module MiniAlu --out out
```

`lower` writes the files and does not need Lean. `check` also compiles the proofs, checks the axioms and runs the audit. Exit code 0 is success, 2 is an unsupported design, and 1 is any other failure. A failure prints one JSON object with `status`, `code`, `message` and `where`.

| File in `--out` | Content |
|---|---|
| `<Module>.lean` | The netlist as data, one function for each net, one function for each output, and the proofs |
| `netlist.json` | The Yosys netlist, for the audit |
| `manifest.json` | Hashes, ports, a count of every cell type and width, tool versions, axioms and trusted parts |

The binding file gives each module port a contract name and width. List every output that the contract does not observe under `unobserved`. The Rocket v1 request requires the exact top, port order and physical mapping in `rocket-v1.binding.json`. The caller must independently approve the request and target RTL.

## How it works

1. The source scan accepts a small Verilog subset. It rejects text that Yosys reads differently from a simulator, such as `ifdef SYNTHESIS`, `full_case` comments, delays, incomplete sensitivity lists and `x` literals.
2. Yosys runs a fixed script: `read_verilog`, `hierarchy -check`, `proc -noopt -norom`, `flatten`, `check -assert`, `write_json`. No optimisation pass runs. A warning is an error.
3. The Python reader checks every cell, parameter, width, port and net bit. It then writes the Lean file.
4. Lean proves `correspondence` in the generated file:

   ```lean
   theorem correspondence (fn : BitVec 5) (dw : BitVec 1) (in1 in2 : BitVec 64) (outs) :
     netlist.Runs [("io_fn", ⟨5, fn⟩), …] outs ↔ outs = [("io_out", ⟨64, out fn dw in1 in2⟩), …]
   ```

   `netlist.Runs ins outs` means that some valuation satisfies every cell equation and shows these port values. So the function `out` is the only behaviour that the netlist permits, for every input. Here, "correspondence" is between the netlist and its functions. It is not the contract's `rtl-correspondence` obligation.
5. A second reader in Lean (`Audit.lean`) compares the Lean netlist with `netlist.json` bit by bit. It shares no code with the Python reader. It also applies the reader rules that the Lean netlist cannot show: unsigned ports, widths from 1 to 128, no module parameters and only the attributes that Yosys adds itself. For a module, these are `top`, `src` and `dynports` with the value 1. Yosys adds `dynports` when a `localparam` gives the range of a port, a wire or a reg, with ANSI or non-ANSI ports. The netlist is then the same as with a literal range.

6. A separate Lean type check reconstructs the expected correspondence theorem from the approved binding and Yosys output order. This catches an emitter that proves a different statement or swaps the observed port with an auxiliary signal.

## Accepted input

- One ASCII Verilog file with combinational modules. Yosys flattens the hierarchy.
- Cells: `$pos $not $neg $and $or $xor $xnor $reduce_and $reduce_or $reduce_bool $reduce_xor $reduce_xnor $logic_not $logic_and $logic_or $add $sub $eq $ne $lt $le $gt $ge $shl $shr $sshl $sshr $mux $pmux`.
- Operand and result widths from 1 to 128 bits. Both operands must have the same signedness. Shift amounts must be unsigned.
- `$pmux` only if Lean can prove that at most one select is active. The generator handles selects that compare one `case` subject with different constants.

All other input is rejected. This includes registers, latches, memories, multiply, divide, `$shiftx`, `x` and `z`, `casez`, loops, undriven bits, several drivers, inout ports, functions, parameter overrides, attributes and black boxes.

Two common forms are also rejected with `net.unknown-bit`:

- A nested conditional, such as `else if`, or an `if` inside a `case` arm. Yosys gives the inner result the value `x` in the branches that do not use it. The Rocket ALU source has no nested conditional, but general SpinalHDL designs do. To accept them, the proof must show that the outputs do not depend on the unknown value. Do not add an optimisation pass that removes the `x`, because that pass may choose a value.
- A `case` that lists every label. Yosys drops the unreachable `default` and leaves `x` for "no match". The last choice must be `default`.

Add a cell in `Semantics.lean`, `Audit.lean` and `netlist.py` together, and extend `tests/fixtures/cells.py`.

## Trust boundary

A wrong result is possible only if one of these parts is wrong:

| Trusted part | Reason |
|---|---|
| Lean kernel with `propext`, `Classical.choice` and `Quot.sound` | It checks the proofs. `check` rejects every other axiom, so `bv_decide` and `native_decide` are not accepted. |
| `SpinalLeanRtl/Semantics.lean` | It defines the meaning of each cell. The tests compare it with Verilator for all inputs of small widths. |
| `SpinalLeanRtl/Audit.lean`, `Lean.Json` and the Lean interpreter | They connect the Lean netlist with the JSON file. This step is a run, not a kernel proof. |
| Yosys front end, the fixed passes and `write_json` | They parse the Verilog and give the cells. No proof covers this step. |
| The binding file, `source.py`, `binding.py` and the independent type probe | They reject ambiguous text and connect ports with contract names. |

Trusted preprocessing. These steps run before the two readers compare anything:

- The source scan is the only check that rejects `parameter` and user attributes before Yosys runs. `netlist.py` does not reject a non-empty `parameter_default_values` or an unknown module attribute. The audit rejects both. It accepts the module attribute `dynports` only with the value 1.
- `read_netlist` alone is not an acceptance check. Called directly from Python, it accepts a netlist with any module attributes and with parameter defaults. Make a trusted claim only from the `check` subcommand. It runs `cli.lower` and then `cli.check` in one run. `cli.lower` runs the source scan before Yosys and `read_netlist` after it, and writes the Lean file and `netlist.json`. `cli.check` then proves and audits those files. `cli.check` alone does not run the source scan. A Python caller must call `cli.lower` first, in the same run and with the same output directory.
- Both readers reject a duplicate JSON key in any object before they use the netlist. `netlist.py` uses `object_pairs_hook`. `Lean.Json.parse` in the pinned Lean refuses a repeated key, also when an escape spells it. `Audit.check` itself receives parsed JSON, so a caller must parse with `Lean.Json`.
- `cli.check` reads the output order again with plain `json.loads` from `netlist.json` in the output directory. In the `check` subcommand, these are the bytes that `read_netlist` accepted in the same run, on the assumption that no other process writes to the output directory. `cli.check` does not compare the file with the digest in the manifest.

Trust the Python path that selects the input and invokes Yosys, including `netlist.py` and `cli.py`. The audit compares the Lean view with the resulting JSON. It cannot verify the origin of that JSON. The independent checker pins the Python sources and both Rocket RTL and netlist pairs.

Other limits:

- The values are two-state. The model does not describe `x` propagation or the timing of a simulator.
- Yosys uses synthesis rules for an `always @(*)` block that reads a variable before it assigns it. A simulator can differ. SpinalHDL does not emit this form, and the scan does not detect it.
- `check` generates its own files from the RTL. Do not give it a Lean file or a netlist from a proof package. Protection from a hostile package is the work of the separate checker.
- The contract hash is recorded, but this package does not decide if a contract or an RTL file is the approved one.

## Integration

To reproduce the pre-integration test, set `ROCKET_EVIDENCE` to the absolute path of `SpinalLean/rocket/formal/spinallean/evidence` in this fork. Run the following under the BOOM lock.

```sh
python3 -m pytest -qs tests/rocket_replay.py
```

This checks both pinned RTL hashes. It proves the production arithmetic against local definitions and refutes the mutant ADDW claim at 0x7fffffff plus 1. The Verilator comparison checks all output ports on 14,816 vectors per design. These tests do not use Sail.

For the shared A2 elaboration:

1. Check the elaboration against `rocket-v1.binding.json`. Keep the approved mapping and contract fixed.
2. Run `check` on the exact Verilog from the shared elaboration. Use the module name `RocketRtl`. Compare the `rtl` hash in the manifest with the A2 artifact record.
3. In C3, import `RocketRtl` and the generated model. Prove `RocketRtl.out 0#5 dw a b = rocketOut 0#5 dw a b` for both `dw` values and all `a` and `b`. The argument order follows the binding, so it can match `rocketOut (fn) (dw) (a) (b)`.
4. `simp [rtl_net, rtl_norm, Op.mux, -BitVec.replicate_succ]` evaluates the RTL for fixed controls. `tests/lean/FixtureProofs.lean` shows ADD and ADDW. `sign_extend_low` closes the sign extension step.
5. Run the Verilator comparison on the same RTL. `assert_same_as_verilator` in `tests/support.py` accepts any lowered design with ports of at most 64 bits.
6. The separate checker runs this package itself with `--lower-rtl`. It does not accept a view from a proof author. It replays the view in its own kernel and repeats the audit and the statement check. See [RTL view](../checker/README.md#rtl-view) and the [Rocket run](../integration/README.md).

## Tests

```sh
cd SpinalLean/rtl
python3 -m pytest tests
```

The tests run the real Yosys, Lean and Verilator. A missing tool is a failure, not a skip.

- All operators at small widths, signed and unsigned, and `case` shapes: every input against Verilator.
- `mini_alu.v`: ADD and ADDW proofs for all operands, and corner and seeded random vectors against Verilator. The expected results are local definitions, not Sail.
- Ten hardware mutants, including ADDW with zero extension. Verilator and the Lean kernel both reproduce each wrong result. The ADD or ADDW proof fails where it applies.
- Nine generator faults that the audit must find, and one that the kernel must find.
- Reader rules that the audit repeats: signed ports, attributes, parameters and duplicate keys on the real MiniAlu netlist, and zero and too large widths on hand-written netlists in `tests/lean/AuditPolicy.lean`.
- Three modules in which a `localparam` gives the range of the ports or of a wire, two with non-ANSI ports and one with ANSI ports. Yosys adds `dynports`. `check` proves and audits them, and Verilator gives the same results. Other `dynports` values, an unknown module attribute and a `dynports` attribute written in the source are rejected.
- Rejections for the source, netlist, binding, contract, axioms and tool version.
