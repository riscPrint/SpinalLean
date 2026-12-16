# V0 transition interface

Base `6c0e37e6e7951d1e18f51414733a09de4b3b2bde` on `t3/v0-lean-transition-interface`.
The changes are confined to [the interface](../../../rvfi/refinement/interface/) and this directory.

## Claim and fault

For [P0](../../../profiles/add/README.md), the drive at edge t is equal for schedules
equal through t and ready signals equal strictly before t. The hardware transition
takes only the current hardware state and drive as inputs. The mock must accept
an ADD, wait for service, retire it and accept another ADD. If a step copies
the next output's valid bit to current ready, two future outputs demand
different results for the same state and drive. No single transition can
equal that rule for both futures. Check this in Lean 4.36 with the local
[RV2 library](../../../rvfi/trace/basic/) and Lean's kernel.

## How to use the interface

Import `AddInterface` and open `SpinalLean.RVFI.Add`. The [source](../../../rvfi/refinement/interface/AddInterface.lean)
uses a local Lake dependency on RV2. No hardware or reference package enters the build.

* Fix `Machine H` before selecting a schedule. Its power-on set must have a
  witness. Its transition relation must allow a result for each state and drive.
  For a deterministic function use equality to its result as in the mock.
  A hardware adapter must include all possible successors. The output contains
  ready and all 21 explicit RVFI fields. RV2 stores order and trap. Reset comes
  from the external edge. Sample ready and the lane before updating H.
* Supply `Schedule` independently. The image is a partial function from addresses
  to packed little-endian words. Its legality proof checks alignment and the
  ADD mask. Unmapped words read as 0x33. Every epoch supplies x0 = 0, arbitrary
  x1 through x31, aligned PC and demand in 1..2^64. The active hardware sees
  only offer, address, word and grant. It cannot read the rest of the image or
  the demand count from a drive. `Schedule.FairFrom` refers only to external
  reset and grants on a continuing suffix of clock edges.
* Quantify over all `Run m s` values. They include runs with bad RVFI and
  illegal second handshakes. For safety require a single `ref : Nat → Boundary`
  satisfying `Matches run ref`. `Initial` imposes no projected power-on values.
  `Advance` uses RV2 and independently checks the request, service and effects.
  `Related` checks the projection after every edge, including reset, and ties
  pending work to the epoch, fetch and counts. Prove any required internal
  buffer invariant separately. `Effect` states the projected ADD requirements.
  It does not implement Sail dispatch. Retain the actual reference state
  across events when proving the Sail correspondence.

## Reproduction

Run these commands in Bash from the fork root in a clean checkout. The local
run used macOS arm64, Python 3.15.2, Lake 5.0.0-src+611c117 and Lean 4.36.0
at `611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9`. No seed or network is needed
with the pinned toolchain installed.

```sh
set -e
base=6c0e37e6e7951d1e18f51414733a09de4b3b2bde
python3 -B scripts/spinallean_tasks.py show V0
(
  cd SpinalLean/rvfi/refinement/interface
  ../../../../scripts/with-lock.sh boom bash -ec '
    set -o pipefail
    lake build
    lake env lean -DwarningAsError=true AddInterface.lean
    lake env lean -DwarningAsError=true Tests.lean | diff -u ../../../plan/results/V0/axioms.txt -
  '
)
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope V0 --base "$base"
git diff --check "$base"
```

## Evidence and limits

A clean build of RV2 and V0 passed. Both Lean files passed with warnings
treated as errors. The axiom output matched byte for byte. Smoke, V0 scope
and whitespace checks passed. Both disposable build directories were removed.

The [tests](../../../rvfi/refinement/interface/Tests.lean) check the following.

* `accepted_causal` uses equal schedules and ready bits strictly before t.
  `drive_causal` also uses the schedule at t. Neither uses any RVFI field.
* `mockPrefix` checks seven consecutive edges. Two reset edges mask valid
  and trap and start epoch 1. Edge 2 accepts the first request. Edge 3
  grants service. The address 4 offer stays on the bus through edge 4,
  which retires order 0 without a new grant. ADD writes 7 + 9 to x1.
  Edge 5 accepts, services and retires order 1. Both sources read 16 and
  x0 stays zero. Edge 6 has no offer and drives zero address and word.
  Separate cases check reset with pending work, a trap observation, default
  fetch and rejection of a second acceptance on the old retirement edge.
* `#guard_msgs` checks the specific type mismatch for `lookAhead`. Lean
  reports `Mock → Drive → Output → Result Mock → Prop` where it expects
  `Transition Mock`. The extra `Output` is the next edge's output. Independently,
  `reject_future` proves that no relation of the required type agrees
  with this rule for every future. At edge 2 the same candidate with ready
  high must be both allowed and forbidden when only future valid changes.
  This test does not rely on a build error or assume determinism.
* [Axiom output](axioms.txt) covers the two causality theorems, the mock
  and the fault proof. All four have no axiom dependencies.

The mock is scripted for this finite prefix. No result here proves hardware
behavior, Sail execution, progress, full reachability or binding fidelity.
A future processor claim requires **RVFI fidelity** and **translation fidelity**.
A recipient must fix the machine, projection and adapter independently.
The types alone cannot check hidden data in an arbitrary state or a model
chosen after seeing a schedule. V1 through V4a retain their proof obligations.
An independent Opus review found no blocking issue. The integrator rebuilt
both packages and reproduced the four axiom reports and negative case.
In V4a, account for the boot signals even on active cycles. Hold their
specified values or prove independence. Align a registered report with
the correct architectural state without reconstructing it from RVFI.

Lake creates `SpinalLean/rvfi/refinement/interface/.lake/` for V0 and
`SpinalLean/rvfi/trace/basic/.lake/` for its RV2 dependency. Remove these
disposable outputs after replay in the clean checkout.
