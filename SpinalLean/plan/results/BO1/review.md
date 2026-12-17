# BO1 review record

Base `5d2cc4c9287dd4a02920831bb7891597beb7014e` on branch `t3/spinallean-bo1-implementation`. Independent review accepted commit `123999ce4`. See [integration](#integration).

## Goal and fault

Pin one Spinal BOOM configuration. List the first refusal, clocks, memories and explicit retirement ports. The named fault presents standalone Rocket evidence as processor coverage. The fault must fail because of the scope of the report, not because of a missing file or a broken build.

## Inputs

| Input | Value |
|---|---|
| BOOM | `24c1ddd6887cbe7310a72ec9b8a6468bd069519b`, tree `1698149e5172d6566eabb740176a8f7495522dc6`, public `master` |
| Design | `BoomFormalTop`, giga, `GenFormal.params()`, five retirement lanes |
| Emitter | Git tree `dec03efcff64ed298713b67891a2da6b3fb3fd22`, unchanged from the base |
| Tools | SpinalHDL 1.15.0 (`05a01af3`), Scala 2.13.14, sbt 1.10.7, Temurin 21.0.13, Python 3.15.2, macOS arm64 |

There is no random seed. The later local BOOM commit `86bc27f` is not on GitHub and is not the pin. It changes no file under `src/main`.

The [record](../../../examples/boom/README.md) gives the results, the decision table and the evidence classes. The survey phase runs directly before the v1 translation and reads the same netlist in one elaboration. The BOOM repository is read through `git archive`. No BOOM file was edited.

## Commands

Run from the fork root. `BOOM` is a clone that contains the pin.

```sh
out="$(mktemp -d)/bo1"
scripts/with-lock.sh boom SpinalLean/examples/boom/run.sh "$BOOM" "$out"
cmp "$out/evidence.json" SpinalLean/examples/boom/evidence.json
python3 -B -m unittest discover -s SpinalLean/examples/boom
python3 -B SpinalLean/examples/boom/bo1.py
python3 -B SpinalLean/examples/boom/bo1.py SpinalLean/examples/boom/fault.json
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope BO1 --base 5d2cc4c9287dd4a02920831bb7891597beb7014e
git diff --check 5d2cc4c9287dd4a02920831bb7891597beb7014e
```

## Results

- The emitter returned `UNSUPPORTED` with 975 distinct refusals. The first is `spinal.core.Mem` in the first TAGE table. It wrote no Lean and no RTL.
- Two runs under one lock gave byte-identical evidence and manifests. A third run used the command above on a fresh clone from GitHub. It matched the stored evidence byte for byte. One run takes about two minutes after it gets the lock.
- The SHA-256 of evidence.json is `694adb55d09bf277372bd4423b69788b5244dd2ac0d631bc0e7e868b52e4f037`. The SHA-256 of the refusal manifest is `17b01723a678852318770107457aeb998cc69318fcb0b2633301e89fd50687c6`.
- All 16 quoted source lines matched the archive. All eight unit tests passed.
- The accepted record printed `"accepted": false` and empty processor coverage.
- The fault exited with code 1 and this message.

```text
BO1: RV64.ADD: component evidence under scope combinational-alu-result for standalone RocketALU is not processor coverage of BoomFormalTop
```

fault.json differs from record.json only in the coverage claim. A second test renames the top inside a copy of the Rocket report. The checker still rejects it, because the contract digest sets the scope. An unknown report fails with `no approved processor contract`.

## Points for the reviewer

- Six `clock used as data` refusals come from the emitter. Each parent holds an `ALUUnit` with one clocked assertion and no register. The survey found no logic that reads the clock. The task that adds assertions must find these clock ports.
- Emitter counts are distinct refusals, not netlist sizes. Use the netlist counts for planning.
- Statements marked **S** in the record quote source. They are not checked behavior.

## Limits

This is the spec suite. No program, simulation, RTL comparison, Lean build or proof was run. The source axis, other BOOM configurations and other tops were not surveyed. RVFI fidelity was not tested. `bo1.py` accepts no processor coverage at all. A future processor report needs its own approved contract and checker. The integrator owns the full suites, the registry and the trackers.

## Integration

An independent Claude Opus 5.5 reviewer accepted the exact commit `123999ce4`. The reviewer reported a full clean run that matched the stored evidence byte for byte. All eight tests passed and the named fault failed for the stated reason.

The integrator merged it as `46ff5a2535a6e59910487c427f3c0a0fd75342b6`. The integrator did not repeat the full run. The emitter tree, backend, binding validator, contracts and Rocket evidence in the merge are identical to the replayed inputs. On the combined tree the integrator repeated the eight tests, the accepted record, the named fault, the 16 source lines, smoke, scope, whitespace and planner checks. All passed.

The integrator checked three corrections against the pinned source and the stored evidence, and added them to the record.

- BOOM logic also reads the reset as data. The count of reset values does not define the reset state.
- The full replay and the byte comparison are authoritative. The offline check accepted a changed register count, a removed memory, changed refusal counts, two exchanged RVFI ports and two exchanged lanes.
- The first `BoolPoison` is at `tage.scala:228`. The first poison literal is at `tage.scala:229`.

The accepted claim is the inventory of one configuration. It gives no processor, RVFI or coverage credit.
