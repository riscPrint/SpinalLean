# Rocket SUB and SUBW result proposal

S1 proposes [spinallean.rocket.sub.v2](request.json) for review. It covers the
settled two-state combinational result of one Rocket ALU. Both claims quantify
over **all** pairs of 64-bit inputs. For example, at `a = 0, b = 1`, both must
return `0xffffffffffffffff`. Swapping the operands gives 1. Zero-extending the
word gives `0x00000000ffffffff`.

This proposal grants no proof credit. It uses the [contract fields](../../checker/SpinalLeanChecker/Contract.lean)
of [Rocket v1](../../contracts/rocket-v1.json) under a separate ID. It leaves
ADD, ADDW, their checker, pins and reports unchanged. It makes no claim about
instruction selection, decode, register writes, retirement, RVFI, progress,
processor profiles, timing or other ALU functions.

## Decision table

Drive the four inputs directly. Use bit 0 as the least significant bit. Bind
`a` to `in1` and `b` to `in2` by **name** even though the RTL lists `io_in2`
first. Neither high word is constrained. There is no clock or reset.

| Requirement | io_fn[4:0] | io_dw[0] | Required io_out[63:0] | Example with a = 0x100000000 and b = 1 |
|---|---|---|---|---|
| RV64.SUB | 01010 | 1 | (a − b) mod 2⁶⁴ | 0x00000000ffffffff |
| RV64.SUBW | 01010 | 0 | Subtract the low words modulo 2³². Copy result bit 31 to bits 63 through 32. | 0xffffffffffffffff |

The examples separate a borrow across bit 32 from word sign extension.
See [the reference arithmetic](../../riscv/sub/SpinalLeanRiscvSub/Arithmetic.lean)
for `sailSub_eq`, `sailSubw_eq` and `low_sub`. Arithmetic alone cannot
replace the generated clauses.

## Source and binding

[The pins](pins.json) use paths relative to SpinalLean and SHA-256 of file
bytes. The base commit fixes the remaining source context. Read the following
paths under `src/main/scala` of `riscPrint/spinal-boom` at
`24c1ddd6887cbe7310a72ec9b8a6468bd069519b`. The [provenance](../../rocket/formal/spinallean/evidence/provenance.json)
pins the Git tree of `src/main`, ALU source, classes, JDK, Scala and Spinal jars.

| Source | Binding to check |
|---|---|
| `rocketchip/rocket/ALU.scala` lines 13, 25, 58, 70 to 89, 163 to 179 | `FN_SUB = BitPat(10, 5)`. Bit 3 selects the complement of input 2 and adds one. The full function selects the adder. The word override changes only the final result. |
| `rocketchip/rocket/Consts.scala` lines 46 to 50 | `DW_XPR = DW_64 = 1`, `DW_32 = 0`. |
| `boom/exu/decode.scala` lines 86, 113, 558 to 583 | Both rows select `FN_SUB`. SUBW uses `DW_32` and SUB uses `DW_XPR`. The selectors default to RS1 and RS2. |
| `boom/exu/execution-units/functional-unit.scala` lines 148 to 172, 261 | The ALU takes op1 and op2 in order. The shifted RS1 width override does not apply here. The result path uses `alu.io.out`. These are wiring checks only. |
| [Generated RocketALU.v](../../rocket/formal/spinallean/evidence/correct/RocketALU.v) lines 6 to 14, 318 to 320, 770 to 773, 883 to 891 | `io_fn[3]` inverts `io_in2` and supplies carry-in. `5'h0a` selects `io_adder_out` into `out_1`. When `io_dw == 1'b0`, `io_out` repeats `out_1[31]` above its low word. |

Use [boomGiga](../../rocket/src/test/scala/boom/spinallean/RocketAluFixture.scala),
class `rocketchip.rocket.ALU`, top `RocketALU`, SpinalHDL 1.15.0,
`xLen = 64`, `useConditionalZero = false`, `useZbb = useZbs = true`.
Check these at generation. The [stored elaboration](../../rocket/formal/spinallean/evidence/correct/elaboration.json)
records parameters and ports with an empty phase list. A recipient still needs
the model and RTL from one checked elaboration.

Reuse the exact [physical port map](../../rtl/rocket-v1.binding.json). In
argument order the inputs are `io_fn:5`, `io_dw:1`, `io_in1:64`, `io_in2:64`.
Only `out → io_out:64` is observed. Leave `io_adder_out:64` and
`io_cmp_out:1` unobserved. Require both functions below to have type
`BitVec 5 → BitVec 1 → BitVec 64 → BitVec 64 → BitVec 64`.

- [SpinalLean.rocketOut](../../rocket/formal/spinallean/RocketModel.lean)
  selects `Generated.RocketALU.eval` with the named inputs and projects `.io_out`.
- `SpinalLean.rtlOut` selects `RocketRtl.out` from independent lowering of the
  recipient's actual production Verilog. Use the [RTL frontend](../../rtl/README.md).
  The [historical report](../../integration/evidence/rocket-accepted.json)
  pins the proposed `rtlView` inputs, including the Yosys 0.64+174 launcher,
  binary, script, frontend hashes, port map, netlist and cell semantics.
  Require the recipient to check that view against the cells and connections.
  Reject unsupported cells, missing ports, unknown bits and substituted bytes.

## Sail boundary

Use [the generator pins](../../riscv/pins.env) and [stored model](../../riscv/model/SHA256SUMS).
Sail RISC-V `a83603b6995428b9df2c464f98e18a7b0ae488fe` uses
`rv64d_v256_e64.json`, Sail `0f51056900af85d0b18928d6ea2d2271d18184e8`
and lean-sail `1e5b216bf881ef08da160db63b44ecda430802d6`. This configuration
supplies the two RV64 clauses only. In the archive, see
`model/LeanRV64D/InstsEnd.lean` lines 70174 to 70211.

Use the [sequential interpreter](../../riscv/SpinalLeanRiscv/Execution.lean)
and [operandState](../../riscv/SpinalLeanRiscv/Reference.lean). Start with
x1 = a, x2 = b, other registers absent, empty memory and output, unit tags
and cycle count zero. The [SUB package](../../riscv/sub/SpinalLeanRiscvSub/Reference.lean)
passes **rs2 first** to `execute_RTYPE (xreg 2) (xreg 1) (xreg 3) .SUB`
and `execute_RTYPEW (xreg 2) (xreg 1) (xreg 3) .SUBW`. Both subtract
rs2 from rs1. Require `retiredX3` to find x3 after `Retire_Success`.
The partial functions in [pins.json](pins.json) take two `BitVec 64` values
and return `Option (BitVec 64)`. The total references take the same arguments
and return `BitVec 64` by proved existence. A default for `none` is forbidden.

## Exact statements and handoff

[goals.txt](goals.txt) lists the required names and Lean types. Follow
[the obligation and composition rules](../../checker/SpinalLeanChecker/Check.lean)
with the separate request and semantics map. For each operation require
three explicit universal equalities. Preserve operand order, widths,
literal controls, fixed definitions and equality direction.

| Stage | Required evidence | Reject or leave open |
|---|---|---|
| S1a | Prove both `sailSemantics` and both `modelResult` goals against regenerated target sources and the direct model. | Reject swapped adapter inputs, a handwritten reference, extra premises, a missing word case or a failed Sail outcome. |
| S1b | Prove both `rtlCorrespondence` goals against the same model. Lower the actual RTL independently. | Reject a shared model as RTL, a wrong port or a lost borrow into bit 32. Test the borrow pair above. |
| S2 | Independently reconstruct all six types. Replay the proof terms offline. For each operation compose RTL to model to reference by transitivity, lift with `congrArg some` and apply `sailSemantics`. Check both `SpinalLean.Checker` types. | Reject a v1 package, changed binding, missing goal, weakened domain, swapped operands, zero extension or unapproved dependency. Keep v1 replay separate. |

Independent replay is one further required result. The two compositions are
recipient checks inside it. Only seven `PROVED` results can close this request.
Use the [plan statuses](../../../docs/FORMAL_VERIFICATION_PLAN.md#proof-automation).
A timeout or missing input cannot certify or refute the hardware.

- **Recorded identities.** The [comparison](../../rocket/formal/spinallean/comparison.json)
  and historical report supply the proposed generated model, model export
  and netlist hashes in `recordedSha256`. Reproduce these before relying on
  them. The stored mutant is a negative input only. No v1 verdict transfers.
- **Reference still needed.** The [SUB checks](../../riscv/sub/README.md)
  cover Lean 4.29.0 and 4.36.0 with the [compatibility pins](../../compat/pins.env)
  and two patches. [compat.sh](../../riscv/sub/scripts/compat.sh) compares terms
  and removes its target copy. It produces no SUB export. Rebuild from source,
  audit the guards and dependencies, export the two total and two partial
  roots with their closure, and separately review the target digest. The
  existing `REFERENCE_SHA256` covers ADD and ADDW only. Exclude full dispatch.
- **Replay still needed.** A separate reviewed recipient profile must bind
  this request, definitions, toolchains and target independently of the
  candidate. Supply a fresh binding and proof export. Audit transitive axioms
  against only `propext`, `Classical.choice` and `Quot.sound`. Reject placeholders
  and unchecked evaluation. Run no producer code during replay. Trust remains
  in the Lean kernel and foundations, Sail generation and interpreter, selected
  adapters, checker, artifact binding, Verilog frontend and cell semantics.
  A changed pin needs separate review. S1 approves none of these inputs.

## Run the examples

From the fork root use Python 3.11 or later. The first command checks file
hashes, signature text, arithmetic and three faults. The second also checks
the Git objects and evaluates the stored RTL with the pinned macOS arm64
Yosys build. Adjust the two tool paths if needed.

```sh
python3 -B SpinalLean/proposals/sub-v2/examples.py
python3 -B SpinalLean/proposals/sub-v2/examples.py --boom ../spinal-boom \
  --yosys "$HOME/opt/oss-cad-suite/bin/yosys"
```

The second run exchanges the production inputs for the swap tests and uses
the [existing word mutant](../../rocket/formal/spinallean/evidence/rtl.diff)
for zero extension. SUB must still match on that mutant. Neither command
runs Lean, checks a certificate or proves any universal equality.
