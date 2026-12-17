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
- `transitive`: payloads that a recorded assignment of a direct payload reads. A person chose these. An example is `LANE_SEL` for `valid`, because `up(COMMIT) := up(LANE_SEL)` at `writeBack.scala:18`.

`verify` does not trust the lists of direct payloads and `via` lines. It derives both from the commit objects. It finds every `val NAME = Payload(` declaration under `src`. Then it starts at the driver line and follows the local values in the driver file. A name of a Payload declaration is a direct payload. The derived sets must be equal to the lists. `check` also refuses a field whose driver or `via` lines read a payload in `up(...)` or `down(...)` that the field does not list, and a listed payload that those lines do not read. It refuses a payload entry that no field reads.

For each payload, pin.json lists every source line that assigns, defaults or registers it. `verify` searches the commit for these lines and requires the same set. A default that the pin omits makes `verify` fail. An example is `RS1.assignDontCare()` at `SrcPlugin.scala:100`.

The derivation stops at the direct payloads. It does not follow payload assignments. `check` requires only that each transitive payload is read on the right side of one recorded assignment of a direct or earlier transitive payload. The transitive lists are a manual review boundary. They are not complete. For example, the assignments of `BRANCH_TAKEN` and `PC` read other signals that the pin does not list.

## Gaps

Each gap quotes the lines in pin.json. A gap is a source fact. It is not a confirmed defect.

| ID | Fields | Fact |
|---|---|---|
| `next-pc` | `pc_wdata` | The driver selects the branch target or `pc_rdata + 4`. It reads no trap payload and no trap vector. C is enabled. On a trap the core sends `trapVector` to the PC exception port (`CPU.scala:739`). The value of `pc_wdata` after a compressed instruction or a trap is not established. The trap destination is unresolved. |
| `insn-expanded` | `insn` | Decode assigns `rvc.inst` to `DECODED_INSTRUCTION` for a compressed word. |
| `mode-constant` | `mode` | The driver is a constant. A privilege register `currentPriv` exists. |
| `no-intr-halt` | `intr`, `halt` | Both are constant `False`. An `mip` register exists. |
| `rd-unqualified` | `rd_addr`, `rd_wdata` | The drivers do not read `RESULT.valid`. The register file write does. `RESULT` has 15 assignments, nine with `allowOverride`. |
| `rs-dont-care` | `rs1_rdata`, `rs2_rdata` | `RS1` and `RS2` get a don't-care default first. |
| `valid-register-defaults` | `valid`, `order`, `pc_rdata`, `pc_wdata` | `COMMIT`, `LANE_SEL` and `PC` are also registers with `init`. The pin does not resolve the driving assignment. |
| `sim-top-no-rvfi` | - | The simulation top `SoC` has no RVFI port. `TestArch` simulates `SoC`. |
| `stale-rtl` | `mode`, `ixl` | The committed `formal/harness/src/CPU.v` has Git hash `24d0bce`. It has no `io_rvfi_mode` or `io_rvfi_ixl`. The committed wrapper binds both, and also `io_iBus` ports. |
| `unread-parameters` | - | Four `CpuConfig` parameters are not read under `src`. `M` and `D` only set `misa` bits. The PC width is the literal 64. |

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
| A payload entry that no field reads, or a transitive payload that no recorded assignment reads | Refused | `check` |
| A deleted gap, with its payloads still listed | Not detected | Manual review of the gap list |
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

Without `B0_BORB`, the tests skip the six checks against the real commit. The other tests use a small temporary repository.

## Limits

- The search for payload assignments is lexical. It finds `up(X) :=`, `down(X) :=`, `X :=`, `X.assign...`, `setAsReg`, `init` and `setDefault` on non-comment lines. It does not follow aliases, `insert` or generated assignments.
- The derivation of direct payloads is lexical and reads only the driver file. It follows local `val` and `var` names, their assignment lines and enclosing `when` conditions. It refuses other enclosing blocks such as `elsewhen`, `otherwise`, `switch` and `if`. It does not follow functions, constructor parameters, names from other files or pipeline control such as `down.isFiring`. A payload name that appears as a word on a followed line counts as read.
- Transitive payloads are reviewed by hand. The pin does not list every signal that a direct payload depends on.
- The pin does not resolve SpinalHDL pipeline propagation, assignment order or `allowOverride`. Field values remain open.
- No elaboration ran. RTL port names, widths in RTL and the reset state are not established.
- One configuration and one top. The `SoC` top, other `CpuConfig` values and the SpinalHDL version of this fork are not covered.
- B1-core must test the next PC, the trap destination in `pc_wdata` and stalls in simulation.
