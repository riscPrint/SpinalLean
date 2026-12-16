# RV2 ordered single lane

Base `92f3cf2ba3dcb7d419180febeb1ca0dd201273fd` on `t3/rv2-rvfi-trace`.
The [package](../../../rvfi/trace/basic/) and this results directory are the only changes.
Independent review accepted this scope. See the integration checks below.

## Claim

[The model](../../../rvfi/trace/basic/RvfiTrace.lean) uses the [RVFI instruction metadata](https://yosyshq.readthedocs.io/projects/riscv-formal/en/latest/rvfi.html#instruction-metadata)
and the [explicit binding format](../../../rvfi/README.md). The caller supplies reset and
one sample per step. The type `α` carries all remaining fields unchanged.
The trace records the epoch, 64-bit order, trap bit and payload.

For all states `s` and `t` and reports `r`, `valid_exact` proves

```lean
step s ⟨false, true, r⟩ = .ok t ↔
  r.order.toNat = s.nextOrder ∧
  t = ⟨s.epoch, false, s.nextOrder + 1, s.events ++ [⟨s.epoch, r⟩]⟩
```

- The initial trace is empty. Epoch and expected order start at zero.
- Reset takes priority over valid. Each continuous reset starts one new epoch.
  It keeps the trace and sets the expected order to zero.
- Idle and stall both have valid low. There is no separate stall wire.
  Outside reset they only clear the reset marker. For either reset level,
  `invalid_irrelevant` proves identical results for any two invalid reports.
- An ordered valid report outside reset appends exactly one event, including a trap.
  The expected order is a natural number. Any mismatch returns the expected and
  observed orders with no successor state. This rejects duplicates, gaps and wrap.

## Replay

Run from the fork root in Bash with the pinned toolchain installed. The clean build
used Lean 4.36.0 (`611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9`), Lake 5.0.0-src+611c117
and Python 3.15.2 on macOS arm64. All inputs are deterministic. No seed is required.

```sh
set -eo pipefail
(
  cd SpinalLean/rvfi/trace/basic
  lake build
  lake env lean -DwarningAsError=true RvfiTrace.lean
  lake env lean Tests.lean | diff -u ../../../plan/results/RV2/axioms.txt -
)
python3 -B scripts/spinallean_tasks.py scope RV2 --base 92f3cf2ba3dcb7d419180febeb1ca0dd201273fd
python3 -B scripts/spinallean-smoke.py
git diff --check 92f3cf2ba3dcb7d419180febeb1ca0dd201273fd
```

## Results and limits

The build and [tests](../../../rvfi/trace/basic/Tests.lean) passed.
A normal event, a stall with order 77 and a trap produced orders 0 and 1 in epoch 0.
A held reset preserved the old event and allowed order 0 in epoch 1.
The gap returned expected 0, observed 1. The duplicate returned expected 1, observed 0.

Both faults were refuted by checked inequalities on the event lists.
Forcing valid high on an invalid order-zero report produced one event instead of zero.
Suppressing valid on an order-zero trap produced zero events instead of one.
The [actual axiom output](axioms.txt) shows no dependencies for all six library
theorems and both refutations. The proofs use Lean's kernel and import only `Init`
in the library. Scope, smoke and whitespace checks passed.

These are local transition proofs. They require no hardware or environment assumptions.
A future processor claim still requires RVFI fidelity and translation fidelity.
This package does not validate bindings, handle multiple lanes, rollback or reordering,
or establish a processor reset policy, progress, hardware correctness or Sail refinement.
The local reset and order conventions apply only to this model.
The disposable build directory is `SpinalLean/rvfi/trace/basic/.lake/`.
Remove it after replay. Keep the unmerged checkout until integration.

## Integration checks

The independent replay reproduced the eight axiom reports. The boundary
examples also check that zero after the maximum 64-bit order is rejected
in the same epoch. A reset permits a new order zero immediately. The
example preserves the last trap from the old epoch. This is the local
RV2 order rule. RV2c must address counter limits in a processor claim.
