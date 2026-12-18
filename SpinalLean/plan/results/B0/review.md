# B0 review record

Base `5289d5af49c5557618f2a1f5e2999c166ebbb679` on branch `t3/implement-spinallean-b0-pin`. The second revision is waiting for independent review.

## Revision after review

The first review confirmed the pin, the fields and the recorded evidence. It found that `verify` trusted the payloads that each field listed. A pin could delete a payload, its assignments and its gap, and still pass. This revision changes that:

- `verify` derives the direct payloads and the local value lines of each wired field from the commit objects. It uses every `val NAME = Payload(` declaration under `src` and follows the local values in the driver file. The lists in pin.json must be equal to the derived sets.
- `verify` requires that each payload `declared` line is a Payload declaration of that name.
- `check` refuses a payload in `up(...)` or `down(...)` on a driver or `via` line that the field does not list, a listed payload that those lines do not read, a payload entry that no field reads, and a transitive payload that no recorded assignment reads.
- Each wired field has a new `transitive` list. `LANE_SEL` moved there from the direct payloads of `valid`, because `valid` reads only `COMMIT`. COMMIT reads LANE_SEL at `writeBack.scala:18`. Transitive lists are a manual review boundary. The second revision replaced them with derived `oneHop` lists.
- The derivation found an omission in the first pin. `order` increments under `when(isCommitted)`, so it reads `COMMIT` directly. Its entry now lists `COMMIT`, transitive `LANE_SEL` and the `when` line `RvfiPlugin.scala:57`. The gap `valid-register-defaults` now also names `order`.
- The `next-pc` gap now states that the driver reads no trap payload and no trap vector, cites `CPU.scala:739`, and states that the trap destination in `pc_wdata` is unresolved.
- The README records that gap completeness is a manual review, the limits of the transitive lists and of the derivation, and that the build pin does not cover the JDK or indirect dependencies.

## Second revision after review

The second review confirmed all 21 direct mappings. It reported two findings. This revision is on top of `57dfe5c74`.

1. `rs1_addr` and `rs2_addr` are the raw decoded fields (`Decode.scala:149`, `150` to `RvfiPlugin.scala:70`, `71`). `SrcPlugin.scala:105` and `107` select zero data when the type is not `RS_INT`, for example for `LUI` and `AUIPC` (`Decode_table.scala:243`, `276`).
2. The README rule for transitive payloads was incomplete. A person chose the lists, and they were not complete.

Changes:

- I read the pinned RVFI specification that RV1b cites: riscv-formal `c992aa61fdfe0846c5ed90324c596202a1c69b76`, `docs/source/rvfi.rst`, SHA-256 `cd4dffb65822547b510ec8557234453fd7961cbad336469f364081f366de013b`. Lines 87 to 92 let the address of an unused source register have any value. If the address is nonzero, the data must be the pre-state value of that register. A raw address alone is thus permitted. The pair of a nonzero address and zero data is not established at stage 7. The new gap `rs-addr-unqualified` records the source facts. It also cites `ADDI` (`Decode_table.scala:245`), whose `RS2TYPE` is `IMMED`. It is not a confirmed defect, and no simulation ran.
- `transitive` is replaced by `oneHop`. Each payload entry has a `oneHop` list. `verify` derives it from each recorded assignment line at the commit and requires the same set. Each field `oneHop` must be the union for its direct payloads (`check`).
- The derivation now follows local values to any depth in the file of the assignment, the heads `when`, `elsewhen`, `otherwise` (with the earlier heads of the chain), `switch`, `is`, `default`, `if` and `foreach`, statements on more than one line, and assignments to a bit or member of a local value. It refuses `else`, `def`, `map` and other blocks. The block kinds are those that the 34 assignment lines meet at the pin: `when` 429, `switch` 311, `is` 269, `otherwise` 31, `default` 11, `elsewhen` 7, `foreach` 4 and `if` 3 visits. `else` did not occur and is refused.
- The direct derivation keeps its block guard: only `when` and structures. A test shows that it refuses an `elsewhen` that the one-hop derivation accepts. The direct sets and `via` lines at the pin did not change.
- `check` refuses a payload in `up(...)` or `down(...)` on the read side of a recorded assignment that the payload `oneHop` list omits, and a list that names the payload itself.
- The `LANE_SEL` payload entry was removed, because payload entries are now only direct payloads. `LANE_SEL` is in the `oneHop` lists of `valid` and `order`. The five quotes that only that entry used and the `scheduler.scala` blob were removed. Two `SrcPlugin.scala` quotes, three `Decode_table.scala` quotes and that blob were added. The quote count stays 158. There are still 18 blobs.
- The README records the derivation, its boundaries, the spec text, that a deleted `absent` entry is not detected, and that the lists can contain a word match that is not a hardware read, such as `new PC(` at `CPU.scala:90`.

Derived `oneHop` lists at the pin, from `verify`:

| Payload | `oneHop` |
|---|---|
| `COMMIT` | `LANE_SEL` |
| `DECODED_INSTRUCTION` | `INSTRUCTION` |
| `RS1_ADDR`, `RS2_ADDR` | `DECODED_INSTRUCTION` |
| `RS1` | `RS1TYPE`, `RS1_ADDR`, `VALID` |
| `RS2` | `RS2TYPE`, `RS2_ADDR`, `VALID` |
| `TRAP` | `DECODED_INSTRUCTION`, `LANE_SEL`, `MicroCode`, `PC`, `RS1`, `SENDTOAGU`, `SENDTOALU`, `SPEC_EPOCH`, `VALID` |
| `RESULT` | `DECODED_INSTRUCTION`, `EXECUTION_UNIT`, `IMMED`, `IS_COMPRESSED`, `LANE_SEL`, `LEGAL`, `MicroCode`, `PC`, `RD_ADDR`, `RS1`, `RS2`, `SENDTOAGU`, `SENDTOALU`, `SENDTOBRANCH`, `SPEC_EPOCH`, `VALID` |
| `PC` | none. Its inputs are driven from another file. |
| `BRANCH_TAKEN` | `EXECUTION_UNIT`, `IMMED`, `LANE_SEL`, `MicroCode`, `PC`, `RS1`, `RS2`, `SENDTOBRANCH`, `VALID` |
| `BRANCH_TARGET` | `IMMED`, `MicroCode`, `PC`, `RS1` |
| `MEM_ADDR` | `IMMED`, `MicroCode`, `RS1`, `SENDTOAGU` |
| `MEM_RMASK`, `MEM_WMASK`, `MEM_RDATA`, `MEM_WDATA` | `DECODED_INSTRUCTION`, `IMMED`, `LANE_SEL`, `MicroCode`, `RS1`, `RS2`, `VALID` |

## Goal and fault

Resolve Borb `e9ebe4c` to an accessible immutable source and configuration. List explicit RVFI field availability and gaps. The named fault uses a dirty working copy or unverified signal defaults. The fault must fail because of the source of the claim, not because of a missing file.

## Inputs

| Input | Value |
|---|---|
| Borb | `e9ebe4ced070e8062d86ce4cf94990ab4731e5b4`, tree `a9d364b945591fa641ed16ab5a3f074897252d85`, public, head of `main` on 2026-12-17 |
| RVFI specification | riscv-formal `c992aa61fdfe0846c5ed90324c596202a1c69b76`, `docs/source/rvfi.rst`, SHA-256 `cd4dffb6...e013b`, as in RV1b |
| Design | `CPU` with `CpuConfig.default`, one RVFI lane |
| Tools | Python 3.15.2 and 3.11, Git 2.56.1, macOS arm64. No Scala, SpinalHDL, Verilator or Lean tool ran. |

There is no random seed. The [record](../../../examples/borb/pin/README.md) gives the pin, the field classes, the gaps and the decision table.

## Resolution evidence

- `gh api repos/MahirAbbas/borb-risc-v/commits/e9ebe4c...` returned the commit with tree `a9d364b`. The repository is public. The clone remote `mahirabbas/borb` redirects to it.
- A depth-one fetch of the full SHA into an empty bare repository succeeded. `verify` matched all 158 quoted lines and 18 blobs. The first revision was checked against a new fetch from the public repository on 2026-12-17, and the second revision against a new fetch on 2026-12-18. No local Borb clone was read.
- The five gitlinks exist on GitHub at the recorded commits. `.gitmodules` also names `verif/sail-riscv` without a gitlink.
- Maven Central returned HTTP 200 for the `spinalhdl-core`, `spinalhdl-lib` and `spinalhdl-idsl-plugin` 1.12.3 POM files for Scala 2.13.
- A local clone has HEAD at the pin and four modified tracked files. Its `build.sbt` names SpinalHDL 1.15.0. In the first round, `verify` on that clone passed and reported `dirtyPinned` with all four files. It read only commit objects. The revision did not read that clone.

## Commands

Run from the fork root.

```sh
python3 -B SpinalLean/examples/borb/pin/b0.py
python3 -B SpinalLean/examples/borb/pin/b0.py SpinalLean/examples/borb/pin/fault-default.json
BORB="$(mktemp -d)/borb.git"
git init -q --bare "$BORB"
git -C "$BORB" fetch -q --depth 1 https://github.com/MahirAbbas/borb-risc-v e9ebe4ced070e8062d86ce4cf94990ab4731e5b4
python3 -B SpinalLean/examples/borb/pin/b0.py verify "$BORB"
python3 -B SpinalLean/examples/borb/pin/b0.py verify "$BORB" SpinalLean/examples/borb/pin/fault-dirty.json
B0_BORB="$BORB" python3 -B -m unittest discover -s SpinalLean/examples/borb/pin
B0_BORB="$BORB" python3.11 -B -m unittest discover -s SpinalLean/examples/borb/pin
python3 -B -m unittest discover -s SpinalLean/examples/borb/pin
rm -rf "$(dirname "$BORB")"
curl -fsSL https://raw.githubusercontent.com/YosysHQ/riscv-formal/c992aa61fdfe0846c5ed90324c596202a1c69b76/docs/source/rvfi.rst | shasum -a 256
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope B0 --base 5289d5af49c5557618f2a1f5e2999c166ebbb679
git diff --check 5289d5af49c5557618f2a1f5e2999c166ebbb679
```

## Results

Second revision, 2026-12-18:

- The offline check printed 4 constant fields, 17 wired fields, 11 gaps, `"accepted": false` and empty coverage.
- `verify` on the fresh fetch printed `"verified": 158`, no dirty files and `"readFrom": "commit objects"`. The fetched tree was `a9d364b945591fa641ed16ab5a3f074897252d85`.
- All 36 tests passed with `B0_BORB` on Python 3.15.2 and on Python 3.11, in about 34 seconds. Without it, 29 passed and 7 skipped on both versions.
- The specification fetch printed SHA-256 `cd4dffb65822547b510ec8557234453fd7961cbad336469f364081f366de013b`. Lines 87 to 92 have the text that the README quotes.
- Smoke, scope and whitespace checks passed.

The first revision had 10 gaps and 25 tests.

The fault for a signal default exited with code 1.

```text
B0: rd_addr: src/main/execute/IntAlu.scala:132 (an assignment to RESULT) is not the RVFI driver. A value needs the driver line
```

The fault for a dirty working copy exited with code 1.

```text
B0: build.sbt: blob differs from the pin
```

fault-dirty.json differs from pin.json in three values: the SpinalHDL version, the quoted `build.sbt` line and the `build.sbt` blob. The blob is `git hash-object build.sbt` of the dirty clone, which writes nothing. The offline check accepts this fault, because only the commit objects can show a dirty source. The tests also show these failures:

- In a temporary repository, a quote taken from a modified work tree fails with `differs at`. The same work tree, unquoted, is reported and not read.
- Omitting the don't-care default `SrcPlugin.scala:100` fails `verify` on the real commit. Omitting a default in the temporary repository fails the same way.
- An extra `config.xlen` read or an extra `io.rvfi.rs1_rdata.assignDontCare()` fails `verify`.
- A configuration value or SpinalHDL version that differs from its quoted line fails `check`.

## Payload regressions

Each forged pin keeps every quoted line. `forge` in test_b0.py builds them. The first-round `b0.py` accepted all six forged pins with `check` and `verify` on the fresh fetch. The revision refuses each one for the stated reason.

| Forged pin | `check` | `verify` |
|---|---|---|
| A: `rs1_rdata` and `rs2_rdata` cite their own driver lines as `via`. `RS1`, `RS2` and `rs-dont-care` deleted. | `rs1_rdata: src/main/formal/RvfiPlugin.scala:74 reads payload RS1, which the field does not list` | `rs1_rdata: direct payloads at e9ebe4c are ['RS1']` |
| B: `BRANCH_TAKEN` deleted from `pc_wdata` and from the payloads | `pc_wdata: src/main/formal/RvfiPlugin.scala:87 reads payload BRANCH_TAKEN, which the field does not list` | `pc_wdata: direct payloads at e9ebe4c are ['BRANCH_TAKEN', 'BRANCH_TARGET', 'PC']` |
| B, and line 87 deleted from `via` | Passes | Same as B |
| C: `RESULT` deleted from `rd_addr`, `rd_wdata` and the payloads. `rd-unqualified` deleted. | `rd_addr: src/main/formal/RvfiPlugin.scala:77 reads payload RESULT, which the field does not list` | `rd_addr: direct payloads at e9ebe4c are ['RESULT']` |
| C, and `via` set to the driver line | Passes | Same as C |
| The local alias `val result = up(...RESULT)` deleted from `rd_addr` | `rd_addr: payload RESULT is not read on the driver or via lines` | `rd_addr: local value lines at e9ebe4c are ['src/main/formal/RvfiPlugin.scala:77']` |

Other tests show these failures:

- The `when` line 57 deleted from `order` passes `check` and fails `verify` with all four derived lines.
- The first-round entries fail `check`: `order` without `COMMIT`, and `valid` with `LANE_SEL` as a direct payload.
- In the first revision, a transitive `PC` on `valid` failed, and removing both transitive `LANE_SEL` entries failed. The second revision replaces these tests with the one-hop tests below.

## One-hop regressions

Each forged pin keeps every quoted line. `drop_read` in test_b0.py removes one payload from a payload `oneHop` list and recomputes the field lists, so that only the derivation can find it.

| Forged pin | `check` | `verify` |
|---|---|---|
| `DECODED_INSTRUCTION` dropped from `RS1_ADDR` | `RS1_ADDR: src/main/decode/Decode.scala:149 reads payload DECODED_INSTRUCTION, which its oneHop list omits` | `RS1_ADDR: one-hop reads at e9ebe4c are ['DECODED_INSTRUCTION']` |
| `LANE_SEL` dropped from `COMMIT` | `COMMIT: src/main/execute/writeBack.scala:18 reads payload LANE_SEL, which its oneHop list omits` | `COMMIT: one-hop reads at e9ebe4c are ['LANE_SEL']` |
| `RS1_ADDR` dropped from `RS1`. It is read through `rs1Reader.address`. | Passes | `RS1: one-hop reads at e9ebe4c are ['RS1TYPE', 'RS1_ADDR', 'VALID']` |
| `INSTRUCTION` dropped from `DECODED_INSTRUCTION`. It is read through `decodeInst`. | Passes | `DECODED_INSTRUCTION: one-hop reads at e9ebe4c are ['INSTRUCTION']` |
| `EXECUTION_UNIT` dropped from `RESULT`, `SPEC_EPOCH` dropped from `TRAP` | Passes | The derived list, which contains the dropped payload |
| `RD_ADDR`, `LEGAL`, `VALID` or `LANE_SEL` dropped from `RESULT`, `LANE_SEL` from `BRANCH_TAKEN` | Not run in the test | The derived list, which contains the dropped payload |
| `TRAP` added to `PC` | Not run in the test | `PC: one-hop reads at e9ebe4c are []` |

Other one-hop tests:

- A field `oneHop` list that adds `PC` or drops `LANE_SEL` (`valid`), `DECODED_INSTRUCTION` (`rs1_addr`), `LEGAL` (`rd_addr`), `RD_ADDR` (`rd_wdata`) or `VALID` (`rs1_rdata`) fails `check`: `oneHop must be the oneHop lists of its direct payloads`.
- A payload whose list names itself fails `check`. A payload entry for `IMMED`, which no field reads directly, fails `check`.
- In the temporary repository, a wrong `oneHop` list fails `verify` with the derived list.
- Small sources in memory show that the derivation reads the earlier heads of an `elsewhen` and `otherwise` chain, the subject of a `switch` for an inline `is`, a statement on three lines, an assignment to a bit of a local value, and a payload name after a `.`. They show that it does not read the words of a `foreach` head, and that it refuses `def`, `map`, `else` and an `elsewhen` without its closing brace. The direct derivation refuses the `elsewhen` that the one-hop derivation accepts.
- In the temporary repository, a local alias `val result = up(RESULT)` omitted from `via` fails. Then `RESULT` omitted from the payloads fails. A `declared` line that is not the Payload declaration fails.

## Points for the reviewer

- pin.json was produced once by a disposable script from the commit objects. The script is not part of the change. `verify` is the check.
- Each gap is a quoted source fact. None is a confirmed defect. B1-core owns simulation.
- `rd-unqualified`, `rs-addr-unqualified`, `rs-dont-care` and `valid-register-defaults` depend on SpinalHDL assignment order and pipeline propagation. B0 does not resolve them.
- `rs-addr-unqualified` is checked against the pinned RVFI text. That text permits a raw address for an unused source register. Only the pair of a nonzero address and data that is not the register value would break the rule. The pin does not show that pair at stage 7.
- Direct payloads, local value lines and one-hop payloads are derived. The gap list and the `absent` list are checked by hand. A pin that deletes only a gap or an `absent` entry passes.
- The one-hop lists are exact for the lexical derivation. They are not proved equal to the hardware dependencies. Word matches can add a name, for example the class `PC` at `CPU.scala:90`. Reads through functions, other files and member selections are not followed, so `PC` has an empty list.
- `pc_wdata` on a trap is unresolved. `BRANCH_TAKEN` is `doJump && !willTrap` at `branch.scala:86`, and the driver does not read `TRAP` or `trapVector`.
- The committed formal RTL and wrapper predate the pin. Do not use them as the RTL of the pin.

## Limits

This is the spec suite. No elaboration, simulation, RTL comparison, Lean build or proof was run. The payload search and the derivations are lexical. The direct derivation reads only the driver file and refuses enclosing blocks other than `when` and structural blocks. The one-hop derivation reads only the file of each assignment, accepts the eight block kinds that it meets at the pin and refuses others. The build pin does not cover the JDK or indirect dependencies. RTL port names, the reset state and RVFI fidelity are not established. The SoC top, other configurations and the fork's SpinalHDL version were not surveyed. The integrator owns the registry and the trackers.

Temporary outputs were in the session scratchpad: a disposable pin generator and a bare fetch of the pin in the first round, and two bare fetches and a copy of the first-round `b0.py` in the first revision. In the second revision: two bare fetches of the pin, a copy of the specification, copies of 12 Borb source files for reading, and three probe scripts with their output. pin.json was edited with scripts from the derived lists. They were deleted after the runs.

## Integration

An independent Claude Opus 5.5 adversarial review accepted
`7379d5e800d61ede0dbb0707b053119ce316325a`. The reviewer ran the 36 tests
with `B0_BORB` on Python 3 and on Python 3.11. `verify` matched all 158
quoted lines on a fresh fetch of the pin.

The integrator confirmed that the diff from `5289d5af4` stays inside the
paths of `show B0`. Main changed no file of these paths after `5289d5af4`.
The integrator merged the commit as
`1865d8eb7b02e929923682c414ae2c8c60e75854` on `f7d3d5414`, with no
conflict. Its Git tree is `99b130aa66b923702d3cb853b42586c8f12c48c0`. The paths of `show B0` in the
merge are byte-identical to the reviewed commit. The merge changes no
other file.

The text corrections at `c76ad189e` changed only the pin README. They
describe the one-hop rule after a member selection, the missing `RS_INT`
operand of LUI and AUIPC, the analogous reading of `rs2` and the
unverified stage 7 pair.

The runs below used a `git archive` of main at
`5b5e5cf234b388ac70887d306e9c3e9671efed32`, in a directory that is not
below a Git checkout. That tree contains the B0, IP1, V10, IR7 and P5tConfig
merges and the text corrections at `c76ad189e`.

| Build | Scala | Tests | Passed | Failed |
|---|---|---|---:|---:|
| SpinalHDL 1.15.0 | 2.13.14 | all suites | 208 | 0 |
| This fork, no Git | 2.13.14 | all suites | 208 | 0 |
| SpinalHDL 1.15.0 | 2.12.18 | all suites | 208 | 0 |
| This fork, no Git | 2.12.18 | all suites | 208 | 0 |

Each run completed 28 suites and skipped no test. The 208 tests are the
207 tests of the N5m integration plus the IR7 PrioritySpec test. Each run
printed the IR7 mutant lines `part with a=1 b=1 c=0: Lean and RTL 0x95,
mutant 0xa9` and `part with a=1 b=1 c=1: Lean and RTL 0x9c, mutant 0xa8`.
Each run reported 768 and 2048 differing vectors for the two N5m capture
mutants. The B0 unit tests ran on the same archive with `B0_BORB` set to a
bare fetch of the pin: 36 of 36 passed on Python 3.15.2 and on Python
3.11.18.

Smoke, the planner check and `git diff --check` passed on the merged tree.
Logs and XML reports are in the workspace directory
`.spinallean-paused-20261216/evidence/b0-ip1-v10-ir7-p5tconfig-merged/`. They are not in this fork.

The integrator did not repeat the faults. The [limits](#limits) still
apply. B0 gives no RVFI fidelity, no RTL check and no processor credit.
