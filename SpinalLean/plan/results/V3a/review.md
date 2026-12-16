# V3a recurrent progress

Base `c43a12408754041aa4754316ad17f73894677eb7`. The changes are in
[recurrent](../../../rvfi/refinement/recurrent/) and this result directory.
The local Lake dependency on V3 brings in V1, V0 and RV2. The
[P0 profile](../../../profiles/add/README.md#transition-and-progress),
V0 `Matches` and V3 `Retire` are unchanged.

## Claim and fault

[AddRecurrent.lean](../../../rvfi/refinement/recurrent/AddRecurrent.lean)
uses the namespace `SpinalLean.RVFI.Add.Recurrent`. For any machine, schedule,
run and single continuing reference, the goal is

```lean
theorem recurrent (L : ReadyRank m) (P : Local m) (safe : Matches r ref) :
    Ready r ref ∧ Retire r ref ∧ Repeat r ref
```

Each clause applies at every boundary t with V0 `Schedule.FairFrom t`.
There is no further reset and external grants occur arbitrarily late.
The grant spacing has no upper bound. Fairness says nothing about the DUT.

* READY applies when the retired and accepted counts agree below demand.
  It gives a finite first handshake for the ticket at t. There is no
  intervening valid report or handshake.
* RETIRE is [V3](../V3/review.md). It covers acceptance on the current
  edge and work pending at t with either value of the service bit.
* REPEAT applies whenever the retired count is below demand. It gives V3
  `Retires` for the current epoch, order and independent request, including
  the case before acceptance. It also gives a strictly later boundary
  where both counts equal the original demand and the pending slot is empty.

The fault retires order 0, then refuses order 1 forever despite continuing
offers and grants. It must satisfy safety and RETIRE but fail READY and REPEAT.

## Local obligations

`ReadyRank` supplies a natural number for each hardware state. On every
allowed step with an active offer and ready low, the rank cannot increase.
If grant is high, it must decrease. This sufficient condition also covers
offers while busy. It can exclude a machine that meets READY by other means.
The check has no schedule, future sample or liveness premise.

`refused` uses V0 safety to show that a refusal from idle preserves the
ticket and cannot emit a report. `ready` uses induction on rank and on
the distance to an external grant. `nextEvent` uses the two clauses of
V3 `retire` with its original local obligations. It joins the silent
prefix to the matching retirement in the idle case. `complete` inducts
on the remaining demand. It restarts after each event on the same run
and reference. The configuration stays fixed on the reset-free suffix.
This covers finite demand through 2^64 without requiring order wrap.

The integration check also covers `repeat_of_progress`. This lemma
takes READY, RETIRE and `Matches` for the same run and reference.
A machine can use its own reachable-state invariant to prove either
progress property. It need not decrease a rank in unreachable states.

## Examples

[Witness.lean](../../../rvfi/refinement/recurrent/AddRecurrent/Witness.lean)
uses the V3 single slot and adds an order register. Reset clears the order.
After an event the good machine spends one cycle in `done` and returns
to `empty`. Its rank falls from 4 to 0 through waiting, delay, send,
done and empty. Waiting without a grant preserves rank. The fault stays
in done until reset. Both versions use the V3 local retirement proof.

[Tests.lean](../../../rvfi/refinement/recurrent/Tests.lean) uses the same
independent boot, image and grants for both runs. Edge 0 resets. The
image supplies `add x1,x1,x2` at PC 0 and 4 with x1 = 7 and x2 = 9
at boot. Every active edge except 3 has grant high.

* Both machines accept and retire order 0 on edge 1 with x1 = 16.
* The good machine declines on 2, accepts on 3, receives service on 4
  and retires order 1 on 6 with x1 = 25. The proof covers completion
  from the idle boundary 2 and the pending boundary 4.
* `stalled` covers every edge from 2 onward on the faulty run.
  The offer stays high and ready and valid stay low. `reject_stall`
  proves failure of both goals and rules out any readiness rank.
  The executable samples a prefix. The proof covers the infinite tail.

## Replay

Run in Bash from the fork root in a clean checkout. The five disposable
Lake directories hold V3a, V3, V1, V0 and RV2 build products.

```sh
set -e
base=c43a12408754041aa4754316ad17f73894677eb7
python3 -B scripts/spinallean_tasks.py show V3a
(
  cd SpinalLean/rvfi/refinement/recurrent
  dirs=(.lake ../progress/.lake ../state/.lake ../interface/.lake ../../trace/basic/.lake)
  for dir in "${dirs[@]}"; do test ! -e "$dir" || exit 1; done
  ../../../../scripts/with-lock.sh boom bash -ec '
    set -o pipefail
    lake --version
    lake env lean --version
    lake build
    lake env lean -DwarningAsError=true AddRecurrent.lean
    lake env lean -DwarningAsError=true AddRecurrent/Witness.lean
    lake env lean -DwarningAsError=true --run Tests.lean | diff -u ../../../plan/results/V3a/checks.txt -
  '
  rm -rf "${dirs[@]}"
)
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope V3a --base "$base"
git diff --check "$base"
```

## Observed results

The clean build under the boom lock passed all 22 Lake jobs on macOS
arm64. Lake was 5.0.0-src+611c117. Lean was 4.36.0 at
`611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9`. Both direct file checks
passed with warnings treated as errors. The locked executable run
passed. Two direct replays produced identical [output](checks.txt).
All 16 axiom reports showed no dependencies. The three executable
checks confirmed the shared first event, the later order and the
fault prefix. The infinite rejection follows from the Lean proof.
No random seed was used.

Python 3.15.2 smoke passed 9, 5 and 11 tests. It checks structure
and examples separately from the proof replay. The V3a scope and
whitespace checks passed. All five Lake output directories were removed.

## Limits

A real target must establish safety on every legal execution and
discharge the local obligations or prove the same goals separately.
The example proves `Matches` only for the two displayed infinite runs.
Reset may cancel pending work. No completion claim applies to an unfair
or truncated suffix. A processor claim requires **RVFI fidelity** and
**translation fidelity**. Neither implies progress. No real hardware,
RTL correspondence, Sail dispatch, profile completeness or processor
certificate was checked. The independent review and the clean replay
covered the original 15 reports. The integrator generalized the progress
lemmas after review and reran the full set of 16 checks.
