# B0 review record

Base `5289d5af49c5557618f2a1f5e2999c166ebbb679` on branch `t3/implement-spinallean-b0-pin`. The change is waiting for independent review.

## Revision after review

The first review confirmed the pin, the fields and the recorded evidence. It found that `verify` trusted the payloads that each field listed. A pin could delete a payload, its assignments and its gap, and still pass. This revision changes that:

- `verify` derives the direct payloads and the local value lines of each wired field from the commit objects. It uses every `val NAME = Payload(` declaration under `src` and follows the local values in the driver file. The lists in pin.json must be equal to the derived sets.
- `verify` requires that each payload `declared` line is a Payload declaration of that name.
- `check` refuses a payload in `up(...)` or `down(...)` on a driver or `via` line that the field does not list, a listed payload that those lines do not read, a payload entry that no field reads, and a transitive payload that no recorded assignment reads.
- Each wired field has a new `transitive` list. `LANE_SEL` moved there from the direct payloads of `valid`, because `valid` reads only `COMMIT`. COMMIT reads LANE_SEL at `writeBack.scala:18`. Transitive lists are a manual review boundary.
- The derivation found an omission in the first pin. `order` increments under `when(isCommitted)`, so it reads `COMMIT` directly. Its entry now lists `COMMIT`, transitive `LANE_SEL` and the `when` line `RvfiPlugin.scala:57`. The gap `valid-register-defaults` now also names `order`.
- The `next-pc` gap now states that the driver reads no trap payload and no trap vector, cites `CPU.scala:739`, and states that the trap destination in `pc_wdata` is unresolved.
- The README records that gap completeness is a manual review, the limits of the transitive lists and of the derivation, and that the build pin does not cover the JDK or indirect dependencies.

## Goal and fault

Resolve Borb `e9ebe4c` to an accessible immutable source and configuration. List explicit RVFI field availability and gaps. The named fault uses a dirty working copy or unverified signal defaults. The fault must fail because of the source of the claim, not because of a missing file.

## Inputs

| Input | Value |
|---|---|
| Borb | `e9ebe4ced070e8062d86ce4cf94990ab4731e5b4`, tree `a9d364b945591fa641ed16ab5a3f074897252d85`, public, head of `main` on 2026-12-17 |
| Design | `CPU` with `CpuConfig.default`, one RVFI lane |
| Tools | Python 3.15.2, Git 2.56.1, macOS arm64. No Scala, SpinalHDL, Verilator or Lean tool ran. |

There is no random seed. The [record](../../../examples/borb/pin/README.md) gives the pin, the field classes, the gaps and the decision table.

## Resolution evidence

- `gh api repos/MahirAbbas/borb-risc-v/commits/e9ebe4c...` returned the commit with tree `a9d364b`. The repository is public. The clone remote `mahirabbas/borb` redirects to it.
- A depth-one fetch of the full SHA into an empty bare repository succeeded. `verify` matched all 158 quoted lines and 18 blobs. The revision was checked against a new fetch from the public repository on 2026-12-17. No local Borb clone was read.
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
python3 -B -m unittest discover -s SpinalLean/examples/borb/pin
rm -rf "$(dirname "$BORB")"
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope B0 --base 5289d5af49c5557618f2a1f5e2999c166ebbb679
git diff --check 5289d5af49c5557618f2a1f5e2999c166ebbb679
```

## Results

- The offline check printed 4 constant fields, 17 wired fields, 10 gaps, `"accepted": false` and empty coverage.
- `verify` on the fresh fetch printed `"verified": 158`, no dirty files and `"readFrom": "commit objects"`. The fetched tree was `a9d364b945591fa641ed16ab5a3f074897252d85`.
- All 25 tests passed with `B0_BORB`. Without it, 19 passed and 6 skipped.
- Smoke, scope and whitespace checks passed.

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
- A transitive `PC` on `valid` fails, because no recorded assignment of `COMMIT` or `LANE_SEL` reads it.
- Removing both transitive `LANE_SEL` entries fails with `LANE_SEL: no RVFI field reads this payload`.
- In the temporary repository, a local alias `val result = up(RESULT)` omitted from `via` fails. Then `RESULT` omitted from the payloads fails. A `declared` line that is not the Payload declaration fails.

## Points for the reviewer

- pin.json was produced once by a disposable script from the commit objects. The script is not part of the change. `verify` is the check.
- Each gap is a quoted source fact. None is a confirmed defect. B1-core owns simulation.
- `rd-unqualified`, `rs-dont-care` and `valid-register-defaults` depend on SpinalHDL assignment order and pipeline propagation. B0 does not resolve them.
- Only direct payloads and local value lines are derived. Transitive payloads and the gap list are checked by hand. A pin that deletes only a gap passes.
- `pc_wdata` on a trap is unresolved. `BRANCH_TAKEN` is `doJump && !willTrap` at `branch.scala:86`, and the driver does not read `TRAP` or `trapVector`.
- The committed formal RTL and wrapper predate the pin. Do not use them as the RTL of the pin.

## Limits

This is the spec suite. No elaboration, simulation, RTL comparison, Lean build or proof was run. The payload search and the derivation are lexical. The derivation reads only the driver file and refuses enclosing blocks other than `when` and structural blocks. The build pin does not cover the JDK or indirect dependencies. RTL port names, the reset state and RVFI fidelity are not established. The SoC top, other configurations and the fork's SpinalHDL version were not surveyed. The integrator owns the registry and the trackers.

Temporary outputs were in the session scratchpad: a disposable pin generator and a bare fetch of the pin in the first round, and two bare fetches and a copy of the first-round `b0.py` in the revision. They were deleted after the runs.
