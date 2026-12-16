# V3 accepted request progress

Base `faac59a16bbd0608f9bb1bd8bf55ac7362d72c87` on
`t3/spinallean-v3-progress-proof`. The changes are confined to
[progress](../../../rvfi/refinement/progress/) and this result directory.
The package imports V1, V0 and RV2 through local Lake dependencies.

## Claim

[AddProgress.lean](../../../rvfi/refinement/progress/AddProgress.lean)
proves [P0 RETIRE](../../../profiles/add/README.md#transition-and-progress).
Open `SpinalLean.RVFI.Add.Progress`. For every hardware type, fixed V0
machine, schedule, run and continuing reference, the goal is

```lean
theorem retire (L : Local m) (safe : Matches r ref) : Retire r ref

def Retire (r : Run m s) (ref : Nat → Boundary) : Prop :=
  ∀ t, s.FairFrom t →
    (Handshake r t → Retires r ref t (ticketAt r ref t)) ∧
    (∀ q b, PendingAt ref t q b → Retires r ref t q)
```

The first clause uses the actual offer and ready sample at edge t.
The ticket contains the RV2 epoch, the pre-edge acceptance count and
the independent request at that index. The second clause includes work
already pending at t, with either service bit. Both clauses apply after
earlier events. `Retires` gives a finite edge u ≥ t with valid high and
no valid sample in [t,u). `EventAt` checks the epoch, order, original
address and word, V0 `Effect`, cleared pending slot, incremented order
and RV2 event append. An immediate handshake, grant and event can use u = t.

[Schedule.FairFrom](../../../rvfi/refinement/interface/AddInterface.lean)
requires a continuing clock suffix without reset and arbitrarily late
external grants. It sets no grant spacing bound. Reset can cancel work.
V0 `Matches` supplies safety on one reference for the whole run. An
integration must prove it for every run. It cannot discard unsafe runs.

## Local proof obligations

`Local` takes no schedule. It requires a predicate on hardware state and
the service bit, a natural rank on hardware state and two proofs over all
active drives and all allowed successors.

1. A handshake with valid low establishes the predicate for the current grant.
2. A tracked stall preserves it with the old service bit OR the grant.
   If service was already recorded, the rank must strictly decrease.

`tracked` derives this predicate for every pending boundary by induction
from V0 initialization and transitions. The proof handles reset and event
clearing. `edge` uses V0 and RV2 to show that work either retires with
the specified identity or stays pending through the stall. `pending` uses
induction on the distance to a grant. `serviced` uses induction on the rank
and needs only continued absence of reset. No new grant, ready response,
event or eventual terminal state is a premise of that induction.

## Witness and fault

[Witness.lean](../../../rvfi/refinement/progress/AddProgress/Witness.lean)
defines a fixed, total, single-slot machine with arbitrary power-on state.
It loads the reset drive. It accepts once per epoch. It can retire directly
or store the offered address and word. The service grant moves a waiting
request to delay. The next stall changes delay to send, decreasing the
rank from 1 to 0. Send emits even if grant stays low. `certificate` proves
both local obligations for the good machine on all states and drives.

[Tests.lean](../../../rvfi/refinement/progress/Tests.lean) uses the V1
schedule constructor and reset lemmas. `run` checks every transition of
each infinite execution. `safe` checks V0 `Matches` for each execution,
including the infinite tail. The examples reset at edge 0, start at PC 0
with x1 = 7 and x2 = 9, and request one `add x1,x1,x2` (0x002080b3).
Both schedules grant on edge 3 and all edges from 6 onward.

* With grant also high on 1, acceptance and retirement occur on 1.
* With grant low on 1, acceptance occurs on 1 and service on 3. The slot
  stalls on 4 and retires on 5. Grant is low on both edges. Both positive
  cases write 16 to x1, advance PC to 4 and record epoch 1, order 0.
* The mutant changes only capture without a grant. It enters done and
  loses the request. On the same delayed schedule the reference still
  holds a serviced request at boundary 4. `silent_forever` proves valid
  stays low from 1 onward. `reject_lost` proves failure from acceptance and
  from boundary 4, failure of `Retire` and impossibility of any `Local`
  certificate for this mutant. The executable checks only sample the runs.
  The infinite proof establishes the failure.

## Replay

Run in Bash from the fork root in a clean checkout with the pinned Lean
toolchain installed. The four disposable Lake directories hold V3, V1,
V0 and RV2 outputs in that order. Remove them after the jobs stop.

```sh
set -e
base=faac59a16bbd0608f9bb1bd8bf55ac7362d72c87
python3 -B scripts/spinallean_tasks.py show V3
(
  cd SpinalLean/rvfi/refinement/progress
  for dir in .lake ../state/.lake ../interface/.lake ../../trace/basic/.lake; do
    test ! -e "$dir" || exit 1
  done
  ../../../../scripts/with-lock.sh boom bash -ec '
    set -o pipefail
    lake --version
    lake env lean --version
    lake build
    lake env lean -DwarningAsError=true AddProgress.lean
    lake env lean -DwarningAsError=true AddProgress/Witness.lean
    lake env lean -DwarningAsError=true --run Tests.lean | diff -u ../../../plan/results/V3/checks.txt -
  '
  rm -rf .lake ../state/.lake ../interface/.lake ../../trace/basic/.lake
)
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope V3 --base "$base"
git diff --check "$base"
```

## Observed results

The clean build and direct checks passed on macOS arm64 with Python
3.15.2, Lake 5.0.0-src+611c117 and Lean 4.36.0 at
`611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9`. The proofs use the Lean
kernel. No random seed is needed. [The output](checks.txt) contains
14 axiom reports with no dependencies and the three executable checks.
A second execution matched byte for byte. Smoke passed its 9, 5 and 11
tests. Smoke checks repository structure separately from the Lean replay.
V3 scope and whitespace checks passed. All four build directories were removed.

## Limits

The example proves safety for the displayed executions. It makes no
all-schedule safety claim. The machine stops accepting until reset.
V3a must establish READY and REPEAT under continued demand. A real target
must supply a faithful binding and projection, prove safety for all runs,
relate any internal buffers, and discharge the local progress obligations
or give a separate proof of the same RETIRE goal. These local conditions
are sufficient and can be stronger than necessary.

A processor claim requires **RVFI fidelity** and **translation fidelity**.
Neither implies progress. This work checks no real hardware, RTL, Sail
dispatch, profile completeness or recipient certificate. `EventAt` uses the service check in `Matches`. On its own it does
not establish service. The integrator rebuilt from clean sources and
matched all 14 axiom reports and three executable results in `checks.txt`.
