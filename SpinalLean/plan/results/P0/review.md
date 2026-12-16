# P0 review record

Base `b1e1cbc42c027e924a198a140bcf97f69a86af4b` on
`t3/spinallean-add-retirement-slice`. Only [profiles/add](../../../profiles/add/)
and this result directory change.

The [version 1 contract](../../../profiles/add/README.md) requires the
same independent program and state through each accepted ADD. It requires
progress before and after acceptance, including after a previous retirement.
The two processor assumptions are **RVFI fidelity** and **translation fidelity**.
Neither grants a correct result or progress. The one-slot protocol, logical
boot inputs, grant rule and encoded source observations on hints are slice
choices for review.

## Reproduce from the fork root

The spec suite used Python 3.15.2 and Git 2.56.1 on macOS arm64. The
[examples](../../../profiles/add/examples.py) use fixed inputs and no seed.
The archive check reads members in memory.

```sh
set -e
base=b1e1cbc42c027e924a198a140bcf97f69a86af4b
python3 -B scripts/spinallean_tasks.py show P0
python3 -B - <<'PY'
from pathlib import Path
import hashlib, tarfile
root = Path("SpinalLean/riscv/model")
hashes = {name: h for h, name in (line.split() for line in (root / "SHA256SUMS").read_text().splitlines())}
with tarfile.open(root / "lean-rv64d.tar.gz") as archive:
    for member in archive:
        if member.isfile():
            digest = hashlib.sha256(archive.extractfile(member).read()).hexdigest()
            assert digest == hashes.pop(member.name.removeprefix("./")), member.name
assert not hashes
PY
python3 -B -m SpinalLean.profiles.add.examples
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope P0 --base "$base"
git diff --check "$base"
```

## Evidence and limits

* All 180 generated archive members matched the stored hashes. The source
  locations in the contract identify the ADD and NTL branches for review.
  This check does not regenerate Sail or prove a decode theorem.
* Eleven example groups passed on integration. The held reset and delayed response gave
  events (epoch 1, order 0) and (epoch 1, order 1). PC advanced from
  `0xfffffffffffffffc` to 0 to 4. The second instruction read the updated
  x1 = 16 and discarded 25. Reset during another pending request kept
  the old event and restarted at order 0 in epoch 2.
* All 32,768 index triples passed the input and state calculation checks
  for X[k] = k. Separate traces checked 64-bit wrap, x31, x0, and the
  single demand for `0x00200033`. Suppressing valid on that demand left
  one pending request. The unchanged fair silent suffix failed with
  `lost pending request`. A continuously refused offer failed with
  `never ready`. Both failures also occurred after one retirement.
* The [example relation](../../../profiles/add/slice.py) rejected a matching
  wrong report and wrong post-state of 15 with `rd_wdata`. A self-consistent
  operand swap failed with `insn`. A discarded sum on x0 failed with
  `rd_wdata`. Corrupting an untouched GPR failed with `architectural state`.
  Single-field mutations include PC, trap, order and memory masks. SUB
  and ADDW failed input validation with `ADD encoding`.
* Smoke, scope and whitespace checks passed. Smoke checks repository
  structure. No Lean replay, new Sail export, processor check, RTL build
  or hardware test ran. The explicit infinite silent suffix is one
  counterexample form. Finite examples cannot establish general liveness.
  P5 and the V tasks remain open. The examples create no build directory.
* Opus review found that the full platform fetch would fault at some
  legal start PCs. The integrator checked the PMA entries in the archive
  and pinned the instruction boundary to image fetch, generated decode,
  next PC setup, dispatch and PC update. No platform fetch, memory
  protection or interrupt proof follows. No start PC was removed.
* The integrator reproduced the archive hashes and all examples, including
  all four hint reports. The new cases rejected a wrong second source index
  or value, nonzero discarded write data and an altered x0 for each hint.
