# N4a integration check

Base `7e8e4679fef458c3c18f20d5d10c8e3c05bb65af`. The [path table](../../../proposals/native/remap/README.md)
and [task reader](../../../../scripts/spinallean_tasks.py) use the relocated
implementation. This changes no Scala or hardware behavior.

## Replay from a clean fork root

Use Bash and Python 3.11 or later. No hardware tools, network or random
seeds are needed.

```sh
set -eu
python3 -B scripts/spinallean_tasks.py show E1
python3 -B scripts/spinallean_tasks.py show E2
python3 -B scripts/test_spinallean_tasks.py
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope N4a --base 7e8e4679fef458c3c18f20d5d10c8e3c05bb65af
git diff --check 7e8e4679fef458c3c18f20d5d10c8e3c05bb65af
```

Check the fault in a disposable exported tree. This copies the translator
to the old location. It must fail the ownership check for that reason.

```sh
set -eu
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
git archive HEAD scripts SpinalLean/plan SpinalLean/backend/inventory.tsv \
  SpinalLean/backend/src/main/scala/spinallean \
  core/src/main/scala/spinal/core/internals/lean | tar -x -C "$d"
(
  cd "$d"
  cp core/src/main/scala/spinal/core/internals/lean/Translator.scala \
    SpinalLean/backend/src/main/scala/spinallean/
  if python3 -B scripts/test_spinallean_tasks.py > failure.log 2>&1
  then exit 1
  fi
  grep 'AssertionError:.*second editable translator' failure.log
)
```

## Results

With the old reader the new test failed at E1. The helper path still
pointed to the backend. The updated reader maps E1 and E2 as specified.
All nine planner tests passed. The extra translator failed only the new
check. An edit to the obsolete file is also outside E2 scope. The release
and source build evidence is in [N4](../N4/review.md).
