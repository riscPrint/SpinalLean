# RV2c reset and order limits

Base `e37ef67e0f6aa588a251e73bb22570cc6671de11` on `t3/spinallean-rv2c-proofs`.
Changes cover the [reset package](../../../rvfi/trace/reset/) and this result
directory. The only package dependency is the unchanged [RV2 lane](../../../rvfi/trace/basic/).
The proofs use no V0 definitions.

## Claim

[The model](../../../rvfi/trace/reset/RvfiReset.lean) applies the reset-first
rule from [the ADD profile](../../../profiles/add/README.md) to one ordered
lane. It uses RV2's initial state, with epoch and order zero, an empty history
and reset low. The empty prefix succeeds. Before reset, any active edge
returns `resetRequired`, even with valid low. RV2 alone permits epoch-zero
events.

Reset takes priority over all report fields and the source epoch. The first
reset starts epoch 1. Each later entry increments the epoch, clears the
order and keeps all earlier events. Held reset preserves this state. An
active idle edge clears the reset flag. A valid edge can retire immediately
on release. For every input report, including a trap, `accept_exact` proves

```lean
check s ⟨⟨false, true, r⟩, e⟩ = .ok t ↔
  s.epoch ≠ 0 ∧ e = s.epoch ∧ r.order.toNat = s.nextOrder ∧
  t = ⟨s.epoch, false, s.nextOrder + 1, s.events ++ [⟨s.epoch, r⟩]⟩
```

`last_exact` requires exactly `0xffffffffffffffff#64` at count `2^64 - 1`.
The successor count is the natural number `2^64`. For every successful
reset-free suffix from this count, `no_wrap` proves all valid bits are low
and the count, epoch and history stay fixed. `bounded` preserves the upper
bound across finite runs, including resets. For any supplied payload,
`reachable_count` constructs a trace from the initial state for every
epoch-one count from zero through `2^64`. This is an induction proof.
The executable boundary test uses a short synthetic history.

## Origin of a report

The model input `Observation.sourceEpoch` identifies when the hardware
accepted the work that produced a report. RVFI supplies no such field.
Neither processor assumption establishes its value. RV2 records the epoch
of observation. P0 clears the reference request on reset and stamps a new
request with the current epoch. Neither stamp can identify old work.

For the ADD slice, prove that each item of buffered hardware work belongs
to its request and epoch. Prove that reset cancels old work. Derive the
source epoch from that invariant. Without this proof, claim only the
observable P0 checks. An extra observation requires a new profile review.
The model checks each active valid report for any supplied tag. It never
assumes that the tag equals the current epoch.

[The tests](../../../rvfi/trace/reset/Tests.lean) hold reset, retire orders
0 and 1 in epoch 1, assert and hold reset again, then idle. A fresh report
at order 0 in epoch 2 succeeds. Reusing the entire first report with its
original source epoch returns `wrongEpoch 2 1`. A later reset cannot erase
the error. The two complete sample lists are equal after removal of the tag.
Plain RV2 accepts the replay with event pairs `[(1, 0), (1, 1), (2, 0)]`.
The checked replay fails solely on the source epoch.

## Replay

Run in Bash at the fork root. Use Lean 4.36.0, Lake 5.0.0-src+611c117 and
Python 3.11 or later. The inputs are deterministic. No seed is required.

```sh
set -eo pipefail
base=e37ef67e0f6aa588a251e73bb22570cc6671de11
scripts/with-lock.sh boom bash -ec '
  set -o pipefail
  cd SpinalLean/rvfi/trace/reset
  lake build
  lake env lean -DwarningAsError=true RvfiReset.lean
  lake env lean -DwarningAsError=true Tests.lean | diff -u ../../../plan/results/RV2c/checks.txt -
'
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope RV2c --base "$base"
git diff --check "$base"
```

## Results

A clean build and both Lean checks passed on macOS arm64 with Python
3.15.2 and Lean revision `611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9`.
The [captured output](checks.txt) shows the plain event pairs and the
expected and observed epochs for the replay. All 15 public library theorems
and three test theorems reported no axiom dependencies. A second replay
matched the output exactly. Smoke, scope and whitespace checks passed.

## Limits

This is a finite trace policy. It does not establish hardware reset,
request or service behavior, binding fidelity, progress, ISA effects or
Sail refinement. A processor claim still needs RVFI fidelity and
translation fidelity under the [processor contract](../../../contracts/processor.md).
No core is covered. The disposable outputs are
`SpinalLean/rvfi/trace/{basic,reset}/.lake`. Keep the unmerged checkout
until integration. Independent review and closure belong to the integrator.
