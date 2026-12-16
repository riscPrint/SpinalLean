# RV2b bounded cross-cycle reordering

Base `dc13009b5a0925a9285404ebb9a485e1f006f4e5`. The change covers the
[buffer package](../../../rvfi/trace/buffer/) and this result directory.
The package imports RV2a and its RV2 dependency by local path.

## Claim and fixture policy

[The model](../../../rvfi/trace/buffer/RvfiBuffer.lean) consumes one cycle
at a time. A cycle carries one valid report with an independent source
epoch, an idle indication or a reset indication. The `startup` theorem
matches the initial state to RV2a reset followed by idle release. The
fixture covers only epoch 1. A reset during the trace or any other source
epoch on a valid report fails the run. The source epoch is fixture data.
RVFI alone cannot identify work left over from a prior epoch.

Let `k` be the next expected order. It starts at zero and uses `Nat`.
Each observed order is a `BitVec 64`. There is no modular subtraction
or wrap. The slot holds at most one report. The output history is separate.

| Input | Result |
|---|---|
| Order below `k` | Reject as stale, including a replay after retirement |
| Order `k` | Use RV2a `merge` to append this report and then any saved report |
| Order `k + 1` with an empty slot | Save the whole report |
| Same order as the saved report | Reject as duplicate even if the payload differs |
| Other future order | Reject as overflow, including an order outside the window when empty |
| Idle with a pending report | Allow one idle cycle. Reject the second with the missing order |
| End of input | Reject a pending report. Otherwise require the independent expected event count |

`run` checks prefixes. `check` also calls `finish`. Errors terminate the
trace without a partial successor. The count detects a truncated suffix
only if the caller knows the expected length independently. Zero events
can pass for count zero. Idle cycles with an empty slot have no deadline.

For any payload type, `prefix_safe` proves the retired events plus the
slot form a permutation of all arrivals. The proof compares whole
`Event α` values, including epoch, order, trap and payload. The retired
orders are `List.range k`. The pending order, if present, is `k + 1`.
Arrival orders have no duplicates. The proof uses RV2a `low_exact`
and `both_exact` for the two drain cases. The completed claim is

```lean
theorem complete (n : Nat) (xs : List (Cycle α)) (out : List (Event α))
    (ok : check n xs = .ok out) :
    out.Perm (xs.flatMap incoming) ∧ out.map index = List.range n ∧
    (out.map index).Nodup ∧ ((xs.flatMap incoming).map index).Nodup
```

`deadline` proves that any successful continuation of two or more
cycles with a pending report supplies the missing order in its first
two cycles. `persistent_gap` proves two idle cycles cause a timeout
regardless of the suffix. No fairness assumption is needed. This is a
fixture deadline. It cannot establish progress of a processor.

## Replay

Use Bash from a clean fork root. There is no random seed.
The local run used macOS arm64, Python 3.15.2, Lean 4.36.0 and
Lake 5.0.0-src+611c117. The first build needed explicit event constructors
in the proof and a replacement for a deprecated lemma. The commands below
show the successful run. To compare a replay without writing evidence,
replace `tee` with `diff -u` and add ` -` after `checks.txt`.

```sh
source /Users/mahir/fun/saviour/spinal-boom/env.sh
set -eo pipefail
base=dc13009b5a0925a9285404ebb9a485e1f006f4e5
python3 -B scripts/spinallean_tasks.py show RV2b
scripts/with-lock.sh boom bash -ec '
  set -o pipefail
  cd SpinalLean/rvfi/trace/buffer
  lake --version
  lake build
  lake env lean -DwarningAsError=true RvfiBuffer.lean
  lake env lean -DwarningAsError=true Tests.lean | tee ../../../plan/results/RV2b/checks.txt
  bash faults.sh
'
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope RV2b --base "$base"
git diff --check "$base"
```

## Evidence and limits

[The tests](../../../rvfi/trace/buffer/Tests.lean) start a synthetic register
at 7. Order 0 writes 40. Order 1 adds 2. Order 2 traps on a write of 999.
Order 3 adds 1. Arrivals are 1, idle, 0, 3, 2. [The captured output](checks.txt)
shows orders 0 through 3 with the trap at order 2. It shows 43 in
architectural order and 41 in arrival order. The ordered RV2
lane rejects the first arrival. A separate synthetic state checks order
zero after the maximum 64-bit order. It makes no reachability claim.

[The fault probes](../../../rvfi/trace/buffer/faults.sh) change one branch
at a time in memory. They check the faulty result by equality in Lean.
Both inputs request two events. The late fill arrives after two idle
cycles. The excess report is a trap at order 2 while order 1 waits for
order 0. Silently dropping that trap would leave the expected count
unchanged. The original `timeout_fault` and `overflow_fault` proved
`.error (.timeout 0)` and `.error (.overflow 0 2)`, respectively.
The probes printed `Mutant accepted late` and `Mutant accepted excess`.
Both returned just the producer and consumer.

Lake reported a successful build with ten jobs. Both direct Lean checks passed with warnings
treated as errors. Of 13 axiom reports, seven list no dependencies.
Four list only `propext`. The two list proofs `prefix_safe` and `complete`
use `propext`, `Classical.choice` and `Quot.sound`. These are the three
[allowed dependencies](../../../checker/README.md). No new axiom was
introduced. No checker replay was performed. The root smoke command
passed 25 tests. The scope and whitespace checks passed.

The bound, timeout, reset and count are local choices. This does not cover
rollback, multiple arrivals per cycle, larger windows or arbitrary epochs.
There is no hardware binding, Sail comparison, ISA result or processor
proof. RVFI fidelity and translation fidelity remain open for hardware.
The parent owns review and integration. I removed the disposable Lake
outputs under `SpinalLean/rvfi/trace/{basic,lanes,buffer}/.lake` after the
jobs stopped. Keep the unmerged checkout until integration.
