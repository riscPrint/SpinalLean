# S1b review record

Base `5b5e5cf234b388ac70887d306e9c3e9671efed32` on `t3/implement-s1b-rtl`.
Only [integration/sub-v2/rtl](../../../integration/sub-v2/rtl/) and this
record change. Independent review accepted commit `12c83baba`.
See [integration](#integration).

## Claim

For the [S1 request](../../../proposals/sub-v2/request.json)
`spinallean.rocket.sub.v2`, the two `rtlCorrespondence` goals of
[goals.txt](../../../proposals/sub-v2/goals.txt) are proved for every pair of
64-bit operands:

```lean
SpinalLean.Cert.RV64.SUB.rtlCorrespondence : ∀ a b : BitVec 64, SpinalLean.rtlOut 10#5 1#1 a b = SpinalLean.rocketOut 10#5 1#1 a b
SpinalLean.Cert.RV64.SUBW.rtlCorrespondence : ∀ a b : BitVec 64, SpinalLean.rtlOut 10#5 0#1 a b = SpinalLean.rocketOut 10#5 0#1 a b
```

`rtlOut` is exactly `RocketRtl.out` from a fresh lowering of the stored
production Verilog. `rocketOut` is the [pinned adapter](../../../rocket/formal/spinallean/RocketModel.lean)
over a freshly generated model with the recorded digest. Both theorems use
only `propext`, `Classical.choice` and `Quot.sound`.

| Target | RTL SHA-256 | Netlist SHA-256 | Lowered Lean SHA-256 |
|---|---|---|---|
| production | `3e7ebffd687e767a9dca5b6debe801ba7effb47c6d5c9b1ab5ed86c0c1f4819b` | `f2d666066eea675c7c4d097341525798573722cea5187ea2ee6f68ebea47608d` | `1cf0435b1e605f54e0eee1c7f89537e668e0706645d1306d2e2101bcfd036d6f` |
| [lost-borrow](../../../integration/sub-v2/rtl/lost-borrow/record.json) | `4843b70a276a2077294d7515a900e4bc7c586b8173b1fde3f6942bebd7e7f8c2` | `0cd1c8bdfbab2a2d5dedf7980129978e100cef38d4a5d023219541cbdeb5b7aa` | `d4ccd1587a6a5ddc62170fd074b60e70b35320c1e06134e5555f8d936d3bb5b8` |

The production netlist equals the S1 pin `recordedSha256.netlist`. The
lowered production Lean file equals `RocketRtl.lean` in the v1
[comparison](../../../rocket/formal/spinallean/comparison.json). The generated
model `RocketALU.lean` has the S1 pin `1799df1a79218d3ab6b8dd66018a6e69fad14d7770e109d82a8f1a986c6664f4`.
It was made again in this run. See [records](../../../integration/sub-v2/rtl/correspondence.json).

### Lost borrow

The lost-borrow RTL changes one production line. `io_adder_out` becomes two
32-bit adders. Each takes the carry-in `io_fn[3]`. Bit 32 never gets the
borrow of the low word. It is a token edit, not an elaboration.
[SubLostBorrow.lean](../../../integration/sub-v2/rtl/SubLostBorrow.lean)
proves on its fresh lowering, for every operand pair:

- `sub`: SUB gives `(a[63:32] - b[63:32]) ++ (a[31:0] - b[31:0])`.
- `sub_refuted`: `¬ ∀ a b, RocketRtl.out 10#5 1#1 a b = rocketOut 10#5 1#1 a b`, at `(0x100000000, 1)`.
- `subw`: `∀ a b, RocketRtl.out 10#5 0#1 a b = rocketOut 10#5 0#1 a b`.

| Operands | SUB required | Lost-borrow SUB | SUBW required and both RTL |
|---|---|---|---|
| `0x100000000, 1` | `0x00000000ffffffff` | **`0x00000001ffffffff`** | `0xffffffffffffffff` |
| `0, 1` | `0xffffffffffffffff` | **`0x00000000ffffffff`** | `0xffffffffffffffff` |

The other eight S1 table rows agree. Verilator and the lowered netlist gave
the same values on all ten rows for both targets.

## Reproduce from the fork root

The runs used macOS arm64, Python 3.15.2, Lean 4.36.0, Yosys 0.64+174 at
`18b832247-dirty`, Verilator 5.049 devel and JDK 21 from
`spinal-boom/env.sh`. The RTL suite used Python 3.13.5 with pytest 9.2.0,
because the Python 3.15.2 installation has no pytest. Inputs are fixed.
There is no random seed.

First make the model and RTL in one elaboration. The documented route
fetches the pinned source. This run instead cloned a local spinal-boom
repository and checked out the same revision. `run.py emit` checks the
source tree against `24c1ddd6887cbe7310a72ec9b8a6468bd069519b` either way.

```bash
set -e
WS="$PWD"; base=5b5e5cf234b388ac70887d306e9c3e9671efed32
unset RVW_SPINAL_SOURCE
BOOM="$(mktemp -d)/boom"; GEN="$(dirname "$BOOM")/generated"
scripts/prepare-rocket.sh "$BOOM"
(cd "$BOOM" && "$WS/scripts/with-lock.sh" boom python3 -B formal/spinallean/run.py emit "$GEN" \
  --backend "$WS/SpinalLean/backend")
shasum -a 256 "$GEN/RocketALU.lean"   # 1799df1a...
python3 -B scripts/spinallean_tasks.py show S1b
scripts/with-lock.sh boom python3 -B SpinalLean/integration/sub-v2/rtl/rtl.py --generated "$GEN"
(cd SpinalLean/integration/sub-v2/rtl &&
  S1B_GENERATED="$GEN" ../../../../scripts/with-lock.sh boom python3 -B -m unittest -v)
scripts/with-lock.sh boom python3 -B SpinalLean/integration/sub-v2/faults/faults.py
(cd SpinalLean/integration/sub-v2/faults && ../../../../scripts/with-lock.sh boom python3 -B -m unittest)
python3 -B SpinalLean/proposals/sub-v2/examples.py --boom "$BOOM" --yosys "$HOME/opt/oss-cad-suite/bin/yosys"
(cd SpinalLean/rtl && ../../scripts/with-lock.sh boom python3 -B -m pytest -q -p no:cacheprovider tests)
(cd SpinalLean/checker && ../../scripts/with-lock.sh boom bash -ec \
  'lake build; export PATH="$(lake env lean --print-prefix)/bin:$PATH"; python3 -B -m unittest discover -s tests')
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope S1b --base "$base"
git diff --check "$base"
```

## Observed results

- `run.py emit` passed its pinned-source, frozen-RTL and shared-elaboration
  checks. `RocketALU.lean` had the recorded digest.
- `rtl.py` checked the S1 pins and map digest, then lowered both targets. It
  proved both goals on production, rejected the production proof on the
  lost borrow and compiled `SubLostBorrow.lean`. Both records matched.
- 12 S1b tests, `faults.py`, 9 S1f tests, the S1 examples with the pinned
  Yosys, 100 RTL tests and 58 checker tests passed.
- Smoke, S1b scope and whitespace checks passed on the committed files.

## Required faults

**Swapped equal-width ports.** The test exchanges two 64-bit ports in the map
in three ways. Each gives `input.map: the physical port map is not the S1 map`
before lowering. No directory is written. Each swap was also lowered past
the digest, through the frontend alone, to show what the digest protects:

| Swap | SUB proof | SUBW proof |
|---|---|---|
| `in1 → io_in2`, `in2 → io_in1` | fails | fails |
| `out → io_adder_out` | **passes**: `io_adder_out` is also `a - b` at `fn = 10` | fails |
| names `in1` and `in2` only | **passes**: Lean arguments follow port order | **passes** |

So the proofs alone cannot detect two of the three swaps. The digest check
before lowering is necessary.

**Faulty SUB.** Lowering the lost-borrow RTL under the production name gives
`rtl.label: expected production, found lost-borrow RTL and lost-borrow netlist`.
The reverse also fails. On the lost-borrow lowering, the production SUB
proof stops on `unsolved goals` with the split sum as residual. The SUBW
script also fails there, because it follows the production netlist.
`SubLostBorrow.subw` proves the SUBW correspondence for that lowering.
`check_operands` refuses the lost-borrow results as production. It also
refuses a table without the borrow pair. On the production lowering,
`sub_refuted` fails because `decide` proves the instance false. No failure
is a timeout, a recursion limit or an unknown name.

**Other controls.** `rtlOut := rocketOut` with `rfl` proofs gives
`rtl.shared`. Exchanged binders in the SUB statement give `statement.type`,
although the theorem is true. A changed `RocketALU.lean` gives `model.pin`.
A v1 request ID, another target's netlist and a changed axiom list give
`record.request`, `rtl.label` and `record.stale`.

## Limits

No Sail result, model result or replay is claimed. S1a proves the model
goals. S2 must reconstruct the types, export the proofs and replay them
offline. The results are two-state and combinational with `fn = 10`. Trust
Yosys, the RTL frontend, the cell semantics, the SpinalLean model
generator, the pinned adapter and the Lean kernel. The statement probe
compares elaborated types in the same Lean process that compiled the proof.
It is not an independent checker. The digests depend on the pinned Yosys
build. The `subw` scripts are specific to their netlist, so each negative
run reports the proof failures of both theorems. The model export digest
`modelExport` was not reproduced. The v1 checker, pins, binding, trust
policy and reports did not change. The full v1 Rocket replay and the
backend suites were not run.

## Temporary outputs

The runs used a scratch directory for the BOOM clone, the generated model
and copies of `SpinalLean/backend`, the Lean emitter and `scripts/sbt` from
the base. They also wrote `SpinalLean/rtl/.lake`, `SpinalLean/checker/.lake`
and temporary lowering directories. All were removed after the jobs stopped.

## Integration

An independent Claude Opus 5.5 adversarial review accepted the exact commit
`12c83baba6baafca9b57d1b7df189c92c3508d72`. The items below are the
reviewer's report.

- A clean replay of `12c83baba` passed in two parts. On 18 December:
  `run.py emit`, `rtl.py`, the 12 S1b tests and `faults.py`. On
  22 December: the 9 S1f tests, the S1 examples, 100 RTL tests and 58
  checker tests.
- A separate fresh lowering confirmed both targets and all digests in the
  table above. `rtlOut` is exactly `RocketRtl.out`. Both statements match
  [goals.txt](../../../proposals/sub-v2/goals.txt). Both theorems use only
  `propext`, `Classical.choice` and `Quot.sound`.
- The map digest is necessary. The name-only swap passes both proofs. The
  output swap passes SUB.
- The lost borrow breaks SUB. The separate theorem `SubLostBorrow.subw`
  keeps SUBW.

The reviewer also found these points. They do not change the verdict.

- **Failure name.** On the lost-borrow lowering the SUB proof stops on
  `unsolved goals`. This is an elaboration failure in Lean. The kernel does
  not see a proof term. The value `KERNEL_REJECTED` in
  [lost-borrow/record.json](../../../integration/sub-v2/rtl/lost-borrow/record.json)
  and the test text "The kernel refuses its SUB proof" use the wrong name
  for this failure. The fault is still found for the right reason.
  `check_rejected` refuses a timeout, a recursion limit and an unknown name.
  The integration did not change the record.
- **S1f dependency.** `rtl.py` imports `faults.py` from
  [integration/sub-v2/faults](../../../integration/sub-v2/faults/). It uses
  the production pair, the frontend semantics, the table rows and the
  evaluation of S1f. The graph lists only S1 as a prerequisite. S1f is
  closed, so the dependency is met. A change to S1f requires a new S1b run.
- **No Sail or export credit.** S1b gives no Sail, model or replay result.

The integrator confirmed that the diff from `5b5e5cf23` to `12c83baba`
stays inside the paths of `show S1b`. Main changed no file of these paths
after `5b5e5cf23`. The integrator merged the commit with `--no-ff` as
`c56a3e8b94522b28b1da25d00fae839095f2012b` on `c4689bdb9`, with no
conflict. Its Git tree is `9ce63ac249e7061d55be5e55418eb9cabe25edb2`. The
merge changes only the ten S1b files. They are byte-identical to the
reviewed commit. All other inputs of the replay are byte-identical to
`12c83baba`: the RTL frontend, the checker, the S1 proposal, S1f, the
Rocket evidence, the backend main sources, the Lean emitter and the scripts.
Main changed only backend tests, plan records and the P5tEnable transport
case.

The runs below used a `git archive` of the merge in a directory that is not
below a Git checkout. The BOOM source was a local clone of spinal-boom at
`24c1ddd6887cbe7310a72ec9b8a6468bd069519b`. The fixture was copied in as
`scripts/prepare-rocket.sh` does. There was no network fetch. The tools
were macOS arm64, Python 3.15.2, Python 3.11.18 with pytest 9.0.3 for the
RTL tests, JDK 21.0.13, Lean 4.36.0, Yosys 0.64+174 at `18b832247-dirty`
and Verilator 5.049 devel. All steps ran in one job under the `boom` lock.

| Step | Result |
|---|---|
| `run.py emit --backend` | All checks passed. `RocketALU.v` is `3e7ebffd…` and `RocketALU.lean` is `1799df1a…`. |
| `rtl.py --generated` | S1 pins and map digest passed. Both goals proved on production. On the lost borrow 2 of 10 rows differ: SUB at `(0, 1)` and `(0x100000000, 1)`. Both records equal the fresh run. |
| 12 S1b tests | Passed, with the three map swaps before lowering and the faulty SUB |
| `faults.py` and 9 S1f tests | Passed |
| S1 examples with the pinned Yosys | Passed |
| 100 RTL tests, 58 checker tests | Passed |
| Committed records and lost-borrow RTL after the run | Unchanged |

Smoke on Python 3.15.2 and 3.11.18, the planner check and `git diff
--check` from `5b5e5cf23` and from the first parent passed on the merged
tree. `scope S1b --base 5b5e5cf23` passed on the reviewed commit. Logs and
the replay script are in the workspace directory
`.spinallean-paused-20261216/evidence/s1b-merged/`. They are not in this
fork.

The integrator did not repeat the reviewer's separate lowering. Neither
the reviewer nor the integrator ran the full v1 Sail replay or the backend
suites. The model export digest `modelExport` was not reproduced. The
audit SL-A4 of the RTL frontend (`Audit.lean` and `netlist.py`) was still
open at this merge. S1b trusts that frontend at the S1 digests. If SL-A4
changes the frontend, the cell semantics, the checker or a pin, `rtl.py`
stops with `input.frontend` or `input.pins`. Then S1b and S1f must run
again and be reviewed again. S1a, S1r, S1p and S2 remain open.
