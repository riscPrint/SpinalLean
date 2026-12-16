# RV2a two-lane retirement

Base `b1e1cbc42c027e924a198a140bcf97f69a86af4b`. Changes cover the
[lanes package](../../../rvfi/trace/lanes/) and this result directory.
Lake imports the unchanged RV2 package from `../basic`.

## Local claim

For any states `s`, `t` and reports `a`, `b`, [both_exact](../../../rvfi/trace/lanes/RvfiLanes.lean)
proves

```lean
merge s false ⟨true, a⟩ ⟨true, b⟩ = .ok t ↔
  Consecutive s t a b ∨ Consecutive s t b a
```

`Consecutive s t a b` requires orders `s.nextOrder` and `s.nextOrder + 1`.
The output keeps the epoch and the entire prefix. It appends exactly
`[⟨s.epoch, a⟩, ⟨s.epoch, b⟩]`, clears the reset marker and advances by two.
Both trap flags and payloads are unrestricted. Equal valid orders return
`.duplicate` before either RV2 step. A mismatch returns the RV2 expected
and observed orders with no partial state.

`low_exact` and `high_exact` require the single valid order to match and
append only that report. Two invalid lanes clear only the reset marker.
Reset overrides both lanes. A held reset starts only one epoch and keeps
the history.

## Replay

Run in Bash from a clean fork root. The inputs have no random seed.
Use Lean 4.36.0 and Lake 5.0.0-src+611c117 with Python 3.15.2 on macOS arm64.

```sh
set -eo pipefail
base=b1e1cbc42c027e924a198a140bcf97f69a86af4b
scripts/with-lock.sh boom bash -ec '
  set -o pipefail
  cd SpinalLean/rvfi/trace/lanes
  lake build
  lake env lean -DwarningAsError=true RvfiLanes.lean
  lake env lean -DwarningAsError=true Tests.lean | diff -u ../../../plan/results/RV2a/checks.txt -
'
python3 -B scripts/spinallean_tasks.py scope RV2a --base "$base"
python3 -B scripts/spinallean-smoke.py
git diff --check "$base"
```

## Evidence and limits

The [examples](../../../rvfi/trace/lanes/Tests.lean) start with x1 = 40 and x5 = 7.
Lane 1 at order 0 writes x5 = x1 + 2. Lane 0 at order 1 writes x6 = x5 + 1.
The [output](checks.txt) shows `some 43` for the merged trace and `8` for lane
order. Applying RV2 in lane order instead rejects order 1 when it expects 0.
Each order-zero report succeeds alone. Together they return `.duplicate 0`.
Orders 0 and 2 return a mismatch with expected 1 and observed 2.
All seven printed declarations have no axiom dependencies.
The clean build, example replay, scope, smoke and whitespace checks passed.

This checks local transitions and a synthetic register example. It assumes
no hardware or reference behavior. Cross-cycle buffering, rollback, processor
reset and wrap policy, progress, and Sail refinement remain open. Processor
claims still require RVFI fidelity and translation fidelity. After replay,
the disposable Lake outputs are `SpinalLean/rvfi/trace/{basic,lanes}/.lake`.
An independent Opus review found no blocking issue. A second clean build
and replay matched every line of `checks.txt`, including all seven axiom
reports.
