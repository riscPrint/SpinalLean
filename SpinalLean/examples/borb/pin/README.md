# Borb pin

This directory pins Borb for B0. It names one public commit, one top and one configuration. It lists which RVFI fields the source drives explicitly and the gaps that the source shows. **It gives no proof, simulation or coverage result.** No Borb RTL was elaborated or simulated.

## Pin

| Input | Value |
|---|---|
| Source | [MahirAbbas/borb-risc-v](https://github.com/MahirAbbas/borb-risc-v/tree/e9ebe4ced070e8062d86ce4cf94990ab4731e5b4) at `e9ebe4ced070e8062d86ce4cf94990ab4731e5b4`, tree `a9d364b945591fa641ed16ab5a3f074897252d85` |
| Top | `CPU`, built by `CPU.main` as `new CPU()` with `CpuConfig.default` |
| Configuration | RV64 (`xlen = 64`), C on, M and D only in `misa`, one retirement lane |
| Clock | Inputs `io.clk` (rising edge), `io.reset` (synchronous, active high) and `io.clkEnable` |
| Tools named by the commit | SpinalHDL 1.12.3, Scala 2.13.14, sbt 1.10.11 |
| Not pinned | The JDK and all indirect dependencies. See [Build pin](#build-pin). |

[pin.json](pin.json) holds the pin. Each claim cites quoted lines. `b0.py verify` reads each line from the commit objects and compares it. It also checks the Git blob of each cited file.

The commit is public. The GitHub API returned it with the same tree. A depth-one fetch of the SHA from GitHub into an empty repository verified all quoted lines. The five submodule commits exist on GitHub. Maven Central serves the three SpinalHDL 1.12.3 artifacts.

## Dirty source

The local clone at the pin has uncommitted edits in `build.sbt`, `CPU.scala`, `SoC.scala` and `TestArch.scala`. Its `build.sbt` names SpinalHDL 1.15.0. The commit names 1.12.3. A pin made from that work tree is a different configuration.

`b0.py verify` reads only commit objects. It reports the work-tree state and does not read it. A record such as [fault-dirty.json](fault-dirty.json), made from the dirty `build.sbt`, fails because its blob differs. The offline check cannot see a dirty source. Only `verify` can.

## RVFI fields

The top has one RVFI bundle, `io.rvfi`, connected from `RvfiPlugin` at stage 7. It has the 21 fields of the [RV64 binding format](../../../rvfi/README.md) with the expected widths in source. It has no extra field. RTL port names are not established. See [stale RTL](#gaps).

| Class | Fields | What the source shows |
|---|---|---|
| Constant | `halt`, `intr` = `False`; `mode` = `B"11"`; `ixl` = `B"10"` | The driver line is a literal |
| Wired | `valid`, `order`, `insn`, `trap`, `rs1_addr`, `rs2_addr`, `rs1_rdata`, `rs2_rdata`, `rd_addr`, `rd_wdata`, `pc_rdata`, `pc_wdata`, `mem_addr`, `mem_rmask`, `mem_wmask`, `mem_rdata`, `mem_wdata` | The driver reads named pipeline payloads or a local register. The value is not checked. |

Each wired field lists three things:

- `payloads`: the direct payloads. These are the pipeline payloads that the driver line or a `via` line reads.
- `via`: the lines of the local values that the driver reads, with their assignment lines and enclosing `when` conditions. An example is `val result = up(borb.execute.WriteBack.RESULT)` at `RvfiPlugin.scala:77` for `rd_addr`.
- `oneHop`: the one-hop payloads. This list is the union of the `oneHop` lists of the direct payloads. An example is `LANE_SEL` for `valid`, because `up(COMMIT) := up(LANE_SEL)` at `writeBack.scala:18`.

`verify` does not trust the lists of direct payloads and `via` lines. It derives both from the commit objects. It finds every `val NAME = Payload(` declaration under `src`. Then it starts at the driver line and follows the local values in the driver file. A name of a Payload declaration is a direct payload. The derived sets must be equal to the lists. `check` also refuses a field whose driver or `via` lines read a payload in `up(...)` or `down(...)` that the field does not list, and a listed payload that those lines do not read. It refuses a payload entry that is not a direct payload of a field.

For each direct payload, pin.json lists every source line that assigns, defaults or registers it. `verify` searches the commit for these lines and requires the same set. A default that the pin omits makes `verify` fail. An example is `RS1.assignDontCare()` at `SrcPlugin.scala:100`.

### One-hop payloads

Each payload entry has a `oneHop` list. These are the payloads that its recorded assignments read. `verify` derives the list from the commit objects and requires the same set. It runs the same derivation as for the driver, once from each assignment line, in the file of that line. The derivation reads:

- the read side of the assignment. That is the right side of `:=`, or the whole line for `assignDontCare`, `setAsReg` and `init`.
- each local `val` or `var` that it names, with its declaration and every assignment to it, to a bit of it (`target(0) :=`) or to a member of it (`rs1Reader.data :=`) in scope. The rule accepts at most one index, directly after the name, and then member selections. It skips an index after a member selection, so it does not read `x.a(0).b :=` or `x.a(0) :=` as an assignment to `x`. The derivation follows these local values again, to any depth, in the same file.
- the head of each enclosing block. The accepted heads are `when`, `elsewhen`, `otherwise`, `switch`, `is`, `default`, `if` and `foreach`, and also `class`, `object`, `trait` and `new ... {` structures. These are the kinds that the derivation meets in the pin. For `elsewhen` and `otherwise` it also reads the earlier heads of the same chain. The words of a `foreach` head are not read.
- statements on more than one line. A statement goes on while a parenthesis or bracket is open, while the line ends with an operator, `=` or `,`, or while the next line starts with `.`.

A word that names a Payload declaration is a payload, also after a `.` (`Decoder.RS1_ADDR`). The payload itself is not in its own list. The derivation does not follow the assignments of a one-hop payload. Thus `oneHop` stops after one hop. The list is exact for this lexical derivation at the pin. It is not proved equal to the hardware dependencies. See [Limits](#limits). For example, `RS1` reads `RS1TYPE`, `RS1_ADDR` and `VALID` through the local values `rs1Data` and `rs1Reader` in `SrcPlugin.scala`. `RESULT` reads `RD_ADDR`, `LEGAL`, `VALID`, `LANE_SEL` and 12 other payloads. `DECODED_INSTRUCTION` reads `INSTRUCTION` through `decodeInst`.

`check` cannot see the source behind a local value. It refuses a payload in `up(...)` or `down(...)` on the read side of a recorded assignment that the `oneHop` list omits. It refuses a `oneHop` list of a field that is not the union for its direct payloads. A read behind a local value, such as `RS1_ADDR` for `RS1`, is found only by `verify`.

The derivation refuses `else`, `def`, `match`, `map` and any other block that is not in the list above. Then the pin needs a change to the derivation, not a manual list.

## Gaps

Each gap quotes the lines in pin.json. A gap is a source fact. It is not a confirmed defect.

| ID | Fields | Fact |
|---|---|---|
| `next-pc` | `pc_wdata` | The driver selects the branch target or `pc_rdata + 4`. It reads no trap payload and no trap vector. C is enabled. On a trap the core sends `trapVector` to the PC exception port (`CPU.scala:739`). The value of `pc_wdata` after a compressed instruction or a trap is not established. The trap destination is unresolved. |
| `insn-expanded` | `insn` | Decode assigns `rvc.inst` to `DECODED_INSTRUCTION` for a compressed word. |
| `mode-constant` | `mode` | The driver is a constant. A privilege register `currentPriv` exists. |
| `no-intr-halt` | `intr`, `halt` | Both are constant `False`. An `mip` register exists. |
| `rd-unqualified` | `rd_addr`, `rd_wdata` | The drivers do not read `RESULT.valid`. The register file write does. `RESULT` has 15 assignments, nine with `allowOverride`. |
| `rs-addr-unqualified` | `rs1_addr`, `rs2_addr`, `rs1_rdata`, `rs2_rdata` | The address drivers read `RS1_ADDR` and `RS2_ADDR`. Decode assigns them bits 19 to 15 and 24 to 20 of `DECODED_INSTRUCTION` for each instruction (`Decode.scala:149`, `150`). The drivers do not read `RS1TYPE` or `RS2TYPE`. `SrcPlugin` selects zero for `RS1` or `RS2` when the type is not `RS_INT` (`SrcPlugin.scala:105`, `107`). `LUI` and `AUIPC` have `RS1TYPE` `RS_NA` and `RS2TYPE` `IMMED`, so neither operand is `RS_INT`. `ADDI` has `RS2TYPE` `IMMED` (`Decode_table.scala:243`, `276`, `245`). For these operands the address bits are immediate bits. See [RVFI rule](#rvfi-rule-for-unused-source-registers). |
| `rs-dont-care` | `rs1_rdata`, `rs2_rdata` | `RS1` and `RS2` get a don't-care default first. |
| `valid-register-defaults` | `valid`, `order`, `pc_rdata`, `pc_wdata` | `COMMIT`, `LANE_SEL` and `PC` are also registers with `init`. The pin does not resolve the driving assignment. |
| `sim-top-no-rvfi` | - | The simulation top `SoC` has no RVFI port. `TestArch` simulates `SoC`. |
| `stale-rtl` | `mode`, `ixl` | The committed `formal/harness/src/CPU.v` has Git hash `24d0bce`. It has no `io_rvfi_mode` or `io_rvfi_ixl`. The committed wrapper binds both, and also `io_iBus` ports. |
| `unread-parameters` | - | Four `CpuConfig` parameters are not read under `src`. `M` and `D` only set `misa` bits. The PC width is the literal 64. |

### RVFI rule for unused source registers

The pinned RVFI specification is [riscv-formal `c992aa61fdfe0846c5ed90324c596202a1c69b76`, `docs/source/rvfi.rst`](https://github.com/YosysHQ/riscv-formal/blob/c992aa61fdfe0846c5ed90324c596202a1c69b76/docs/source/rvfi.rst), SHA-256 `cd4dffb65822547b510ec8557234453fd7961cbad336469f364081f366de013b`. This is the source that [RV1b](../../../plan/results/RV1b/review.md) cites. Lines 87 to 92 say:

> ``rvfi_rs1_addr`` and ``rvfi_rs2_addr`` are the decoded ``rs1`` and ``rs2`` register addresses for the retired instruction. For an instruction that reads no ``rs1``/``rs2`` register, this output can have an arbitrary value. However, if this output is nonzero then ``rvfi_rs1_rdata`` must carry the value stored in that register in the pre-state.

The quoted text names only `rvfi_rs1_rdata`. The pin applies the same rule to `rvfi_rs2_addr` and `rvfi_rs2_rdata`. That is an analogous reading, not a quote. Thus a raw address is permitted for an instruction that reads no source register. The rule applies to the pair of address and data. For `LUI` and `AUIPC` (both operands) and `ADDI` (`rs2`) the source shows a decoded address that can be nonzero and a data selection of zero. Whether stage 7 shows that pair is unverified. The pin does not establish or exclude the values at stage 7, because it does not resolve pipeline propagation or assignment order. No simulation ran. `rs-addr-unqualified` is a source fact for B1-core to test. It is not a confirmed defect.

The gap list is a manual review. `check` and `verify` test only that each gap cites quoted lines that match the commit. They do not find a missing gap. A pin that deletes a gap and changes nothing else passes. A pin that deletes a gap together with its payload fails, because the derived payloads differ. A reviewer must decide that the list is complete.

`.gitmodules` names `verif/sail-riscv`, but the tree has no commit for it. That reference is not pinned. The core build does not use it.

## Decision table

| Submitted evidence | Result | Rule |
|---|---|---|
| A pin whose lines, blobs, tree, reads, payload assignments and RVFI drivers match the commit objects | Accepted as a source inventory. No coverage. | `check` and `verify` |
| Any line, blob or setting taken from a work tree that differs from the commit | Refused | `verify`: blob or line differs |
| A field value taken from a payload assignment or default | Refused | `check`: a value needs the RVFI driver line |
| A configuration value that differs from its quoted default | Refused | `check` |
| A payload default, extra RVFI driver or parameter read that the pin omits | Refused | `verify`: the search finds a different set |
| A direct payload or local value line that a field omits, or one that the field does not read | Refused | `verify`: the derived set differs. `check` also refuses a payload in `up(...)` on a listed line. |
| A payload entry that is not a direct payload of a field | Refused | `check` |
| A one-hop payload that a `oneHop` list omits or adds | Refused | `verify`: the derived set differs. `check` also refuses a payload in `up(...)` on a recorded assignment, and a field list that is not the union. |
| An assignment of a direct payload inside a block kind that the derivation does not accept | Refused | `verify`: the derivation does not follow this block |
| A deleted gap, with its payloads still listed | Not detected | Manual review of the gap list |
| A deleted `absent` entry | Not detected | Manual review of the `absent` list |
| Any request for processor, RVFI or proof credit | Refused. `accepted` is always false. | [Processor contract](../../../contracts/processor.md) |

[fault-default.json](fault-default.json) differs from pin.json in one field. It claims `rd_addr` is the constant `0` from the default `IntAlu.scala:132`. `check` refuses it.

## Build pin

The commit names SpinalHDL, Scala and sbt. It does not name a JDK. It has no `.jvmopts`, `.java-version`, `project/plugins.sbt` or dependency lock file. The pin does not cover the JDK, the dependencies of the three SpinalHDL artifacts, scalatest or the sbt launcher. A build can resolve different versions of those on another day or machine. B0 does not run a build.

## Reproduce

Run from the fork root with Git and Python 3.11 or later. `BORB` is any repository that contains the pin. The fetch needs network access. It writes only into the new directory.

```sh
python3 -B SpinalLean/examples/borb/pin/b0.py
python3 -B SpinalLean/examples/borb/pin/b0.py SpinalLean/examples/borb/pin/fault-default.json   # must fail
BORB="$(mktemp -d)/borb.git"
git init -q --bare "$BORB"
git -C "$BORB" fetch -q --depth 1 https://github.com/MahirAbbas/borb-risc-v e9ebe4ced070e8062d86ce4cf94990ab4731e5b4
python3 -B SpinalLean/examples/borb/pin/b0.py verify "$BORB"
python3 -B SpinalLean/examples/borb/pin/b0.py verify "$BORB" SpinalLean/examples/borb/pin/fault-dirty.json   # must fail
B0_BORB="$BORB" python3 -B -m unittest discover -s SpinalLean/examples/borb/pin
rm -rf "$(dirname "$BORB")"
```

Without `B0_BORB`, the tests skip the seven checks against the real commit. The other tests use a small temporary repository or small sources in memory. With `B0_BORB`, `verify` runs the one-hop derivation on 34 assignment lines. The test run takes about 35 seconds.

## Limits

- The search for payload assignments is lexical. It finds `up(X) :=`, `down(X) :=`, `X :=`, `X.assign...`, `setAsReg`, `init` and `setDefault` on non-comment lines. It does not follow aliases, `insert` or generated assignments.
- The derivation of direct payloads is lexical and reads only the driver file. It follows local `val` and `var` names, their assignment lines and enclosing `when` conditions. It refuses other enclosing blocks such as `elsewhen`, `otherwise`, `switch` and `if`. This block guard did not change. The direct derivation now also joins statements on more than one line and follows an assignment to a bit or member of a local value. The direct sets at the pin did not change.
- The one-hop derivation is lexical and reads only the file of each assignment. It does not follow functions (`def`), constructor parameters, names from other files, local names after a `.` (`branch.logic.willTrap`), assignments with an index after a member selection (`x.a(0).b :=`), `/* */` comments or pipeline control such as `up.isFiring`. Thus `PC` has an empty `oneHop` list: its assignment at `pc.scala:63` reads the register `PC_cur`, whose inputs `jump`, `flush` and `exception` are driven from `CPU.scala`. Strings that contain `//`, braces or parentheses can change the result.
- A payload name that appears as a word on a followed line counts as read. A name that also names a class counts too, for example `new PC(` at `CPU.scala:90`. The lists can therefore contain more than the hardware reads. They cannot omit a payload name on a followed line.
- The derivation stops after one hop. The pin does not list the payloads that the one-hop payloads read.
- The `absent` list is a manual review. `verify` tests that each listed text is absent. A pin that deletes an entry passes.
- The pin does not resolve SpinalHDL pipeline propagation, assignment order or `allowOverride`. Field values remain open.
- No elaboration ran. RTL port names, widths in RTL and the reset state are not established.
- One configuration and one top. The `SoC` top, other `CpuConfig` values and the SpinalHDL version of this fork are not covered.
- B1-core must test the next PC, the trap destination in `pc_wdata` and stalls in simulation.
