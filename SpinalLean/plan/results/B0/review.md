# B0 review record

Base `5289d5af49c5557618f2a1f5e2999c166ebbb679` on branch `t3/implement-spinallean-b0-pin`. The change is waiting for independent review.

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
- A depth-one fetch of the full SHA into an empty bare repository succeeded. `verify` matched all 156 quoted lines and 18 blobs.
- The five gitlinks exist on GitHub at the recorded commits. `.gitmodules` also names `verif/sail-riscv` without a gitlink.
- Maven Central returned HTTP 200 for the `spinalhdl-core`, `spinalhdl-lib` and `spinalhdl-idsl-plugin` 1.12.3 POM files for Scala 2.13.
- A local clone has HEAD at the pin and four modified tracked files. Its `build.sbt` names SpinalHDL 1.15.0. `verify` on that clone passed and reported `dirtyPinned` with all four files. It read only commit objects.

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
- `verify` on the fresh fetch printed `"verified": 156`, no dirty files and `"readFrom": "commit objects"`.
- All 15 tests passed with `B0_BORB`. Without it, 12 passed and 3 skipped.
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

## Points for the reviewer

- pin.json was produced once by a disposable script from the commit objects. The script is not part of the change. `verify` is the check.
- Each gap is a quoted source fact. None is a confirmed defect. B1-core owns simulation.
- `rd-unqualified`, `rs-dont-care` and `valid-register-defaults` depend on SpinalHDL assignment order and pipeline propagation. B0 does not resolve them.
- The committed formal RTL and wrapper predate the pin. Do not use them as the RTL of the pin.

## Limits

This is the spec suite. No elaboration, simulation, RTL comparison, Lean build or proof was run. The payload search is lexical. RTL port names, the reset state and RVFI fidelity are not established. The SoC top, other configurations and the fork's SpinalHDL version were not surveyed. The integrator owns the registry and the trackers.

Temporary outputs were in the session scratchpad: a disposable pin generator and a bare fetch of the pin. They were deleted after the runs.
