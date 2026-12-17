# Spinal BOOM onboarding record

This directory pins one BOOM configuration for BO1. It records what the v1 emitter refuses, and it lists the clocks, memories and explicit retirement ports. The emitter produced no model and no RTL. **Processor coverage is empty.**

## Pin

| Input | Value |
|---|---|
| Source | [riscPrint/spinal-boom](https://github.com/riscPrint/spinal-boom) at `24c1ddd6887cbe7310a72ec9b8a6468bd069519b`, the revision in the [Rocket v1 contract](../../contracts/rocket-v1.json) |
| Top | `BoomFormalTop`, with `GenFormal.params()` and reset vector `0x80000000` |
| Configuration | giga: RV64, decode and retirement width 5, 130 ROB entries, RVFI on, commit trace off |
| Tools | SpinalHDL 1.15.0, Scala 2.13.14 |

[pin.json](pin.json) holds the pin. [evidence.json](evidence.json) holds all parameters and the Git tree of the emitter sources. `BoomFormalTop` is the top of the existing BOOM riscv-formal flow and exports RVFI without new wiring. The survey keeps the clock crossing check that `GenFormal` removes.

## Evidence classes

| Class | Where | What it supports |
|---|---|---|
| Source text | `static` in pin.json, marked **S** below | A quoted line exists at the pin. The run checks each line. The reader interprets it. |
| Checked netlist | evidence.json, marked **N** below | A fact about the elaborated graph directly before translation |
| Emitter result | `firstRefusal` and `refusals` in evidence.json, marked **E** below | What this emitter refused |

None of these classes is a simulation, an RTL check or a proof.

## First refusal

The first refusal (**E**) is `spinal.core.Mem` in `BoomFormalTop/tile/frontend/bpd/banked_predictors_0/components_1/tt_0_0`. The source is `mem.scala:16`, called from `tage.scala:79`. It is the first TAGE usefulness table, with 128 words of 8 bits.

"First" means first in emitter order. The emitter checks registers, then visits children before parents. Removal of this memory would expose the next refusal. The manifest lists 975 distinct refusals.

| Construct | Count | First source |
|---|---|---|
| `Mem`, `MemReadAsync`, `MemWrite` | 63, 130, 64 | `mem.scala:16` |
| `AssertStatement` | 332 | Added by the BOOM assertion phase in `SpinalBoomConfig.scala` |
| Don't-care values: `poison literal`, `BoolPoison`, `EnumPoison` | 134, 71, 5 | `tage.scala:229`, `tage.scala:228`, `dcache.scala:85` |
| Enumerations: signals, literals, `Equal`, mux, two casts | 67, 31, 35, 2, 3, 2 | `Bus.scala:235` |
| `combinational feedback` between whole signals | 28 | `frontend.scala:394` |
| `clock used as data` | 6 | See [clocks](#clocks) |
| `out-of-range index` | 2 | `tage.scala:291` |

Do not use these counts as netlist sizes. The emitter merges refusals with the same component, detail and source. It reports each asynchronous read twice, as a statement and as an expression. It does not look inside a refused expression. Later refusals can therefore appear. Use the **N** counts for size.

## Clocks

All 95,621 registers, 175 memory write ports and 1,183 assertions use one domain (**N**). The clock is the top input `clk` on its rising edge. The reset is the top input `reset`, synchronous and active high. There is no clock enable, soft reset or power-on value. 372 input ports, including the top, carry the clock, and no logic reads it.

The same statement does not hold for the reset. BOOM logic also reads `reset` as data through `ClockDomain.current.isResetActive`. Examples at the pin are `CSR.scala:1435` and `lsu.scala:1916`. These assignments set registers that can have no reset value in the netlist count. The survey does not count these reads.

The emitter still reports `clock used as data` six times (**E**). This is a limit of the emitter, not a BOOM clock defect. [Clocking](../../../core/src/main/scala/spinal/core/internals/lean/Clocking.scala) finds clock ports from registers only. Six `ALUUnit` instances each have one clocked assertion and no register at or below them (**N**, `clockedWithoutRegister`). Their six parents are the six refusal locations. The emitter then reads the port connection as data. Support for assertions must also find these clock ports. The source location on these refusals is the survey driver, because the compiler creates the connection.

## Memories

The netlist has 102 memories with 1,229,404 bits in 43 components (**N**). They have 124 asynchronous read ports and 175 write ports. There is no synchronous read port, no initial content and no black box. Each write port uses `clk`. Each read port has the policy `dontCare`.

| Group | Memories | Words x bits | Ports per memory |
|---|---|---|---|
| Branch predictors, two banks | 24 TAGE, 10 BTB, 16 BIM | 128 or 256 x 8 to 120 | 1 read, 1 write |
| Instruction cache | 1 tag, 2 data | 64 x 160, 256 x 512 | 1 read, 1 masked write |
| Data cache | 2 tag, 16 data | 64 x 176, 256 x 128 | 1 read, 1 masked write |
| Register files | integer, FP, predicate, immediate, branch | 128 x 64, 128 x 65, 40 x 1, 32 x 20, 20 x 14 | 3/8, 6/4, 5/1, 8/5, 5/5 reads/writes |
| Reorder buffer | 2 instruction data, 5 debug write data | 26 x 160, 26 x 155, 26 x 64 | 1 read, 1 masked write. Debug data has 12 writes. |
| Fetch target queue, L2 TLB | 3, 1 | 40 x 240, 40 x 72, 512 x 45 | 1 read, 1 write |
| Queues and store data | 15 | 2 to 17 words, 64 to 625 bits | 1 read, 1 write |

evidence.json lists each memory. Three facts matter for a memory model.

- BOOM clocked reads are a registered address and an asynchronous read (**S**). A model of `readSync` alone does not help this core.
- 22 memories have a word count that is not a power of two (**N**). An address can exceed the memory unless a proof excludes it.
- The register files and the debug data have several write ports (**N**). A model needs a rule for two writes to one address.

## Retirement ports

The top exports five channels as `io_rvfi_<lane>_<field>` (**N**). The survey reads the named bundle `io.rvfi`. It does not search for port names. Each lane has the 21 fields of the [RV64 binding format](../../rvfi/README.md) and one extra output, `mem_fault`. All 110 ports are distinct top outputs with the expected widths.

| Field behavior at the pin | Class |
|---|---|
| A report leaves one register after commit. `order` counts valid lanes from lane 0. | S |
| `halt` is always false. An interrupt creates no report. | S |
| After a trap or xRET, `pc_wdata` is the front-end redirect target. | S |
| `mem_wdata` of an AMO is recomputed by the tracker. It is not the value the cache wrote. | S |
| The format has no field for `mem_fault`. A binding needs a reviewed extension. | N |

The [binding validator](../../rvfi/check.py) refuses this target because no generated manifest exists. RVFI fidelity stays an assumption. BO1 does not test it.

## Decision table

| Submitted evidence | Permitted claim | Rule |
|---|---|---|
| Source line or netlist survey | The stated structural fact | [Processor contract](../../contracts/processor.md#trusted-inputs-and-assumptions) |
| `UNSUPPORTED` manifest | The listed refusals. No model. | [Backend contract](../../contracts/compiler.md#observable-meaning) |
| `GENERATED` manifest for this top, when one exists | A hardware model. No ISA claim. | [SpinalLean status](../../README.md#status) |
| Rocket v1 report | Two result claims for standalone `RocketALU` | [First proof contract](../../README.md#first-proof-contract) |
| Discharged processor request for this top | Its exact conditional scope | [Reference and result](../../contracts/processor.md#reference-and-result) |

The Rocket row is easy to misuse. This netlist contains six instances of `rocketchip.rocket.ALU` (**N**) at the revision that the Rocket contract names. The Rocket report still covers a different top with its own RTL. It says nothing about operand delivery, decode, issue, writeback or retirement. [record.json](record.json) is the accepted example. [fault.json](fault.json) adds only the Rocket report as RV64.ADD coverage, and the checker rejects it.

## Reproduce

Run from the fork root. Use JDK 21, sbt, Git and Python 3.11 or later. `BOOM` is a clone that contains the pin. The run copies the commit to a temporary directory and removes it. It does not write to the clone. Allow 12 GB of heap.

```sh
out="$(mktemp -d)/bo1"
scripts/with-lock.sh boom SpinalLean/examples/boom/run.sh "$BOOM" "$out"
cmp "$out/evidence.json" SpinalLean/examples/boom/evidence.json
python3 -B -m unittest discover -s SpinalLean/examples/boom
python3 -B SpinalLean/examples/boom/bo1.py
python3 -B SpinalLean/examples/boom/bo1.py SpinalLean/examples/boom/fault.json   # must fail
```

The full replay and the `cmp` are the authoritative check of evidence.json. The offline commands check the pin, the structure and the claim rule. They do not validate all counts or mappings. For example, they accept a changed register count, a removed memory or two exchanged RVFI ports of equal width.

An emitter change can change the refusals, the manifest hash and `emitterTree`. Compare those fields first.

## Limits

- The record covers one configuration, one top and the released SpinalHDL build. It does not cover the source build.
- `BoomFormalTop` restricts the environment (**S**). Its memory accepts one A request at a time and never probes the data cache. A claim for a general memory system needs another top.
- The pinned BOOM replaces the SpinalHDL `ComponentEmitter` class to print faster. The refusal occurs before printing, so BO1 does not exercise that class.
- The netlist has 95,621 registers, and 1,329 have a reset value (**N**). This count does not define the reset state, because logic also [reads the reset](#clocks). An initial relation must cover the other registers and those assignments.
- BO1 ran no program. It shows no retirement, progress or correct RVFI value.
