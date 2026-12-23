# SL-A5 shared process logging

Base `c4689bdb94d8bced4f44c31e8754bc49ac9adf7a`. SL-A5 is an audit finding, not a row in the task graph. This change does not touch the graph, the completion registry or QA2.

## Defect

[`Equivalence.run`](../../../backend/src/test/scala/spinallean/Equivalence.scala) gave one `ProcessLogger` function to stdout and stderr. `scala.sys.process` reads each stream on its own thread and calls that function from both. Both threads appended to one unsynchronized `StringBuilder`. When a process wrote to both streams at once, lines were lost, merged or filled with NUL bytes. Sometimes a logger thread stopped with `ArrayIndexOutOfBoundsException`. `compileLean`, `runLean`, `runVerilator`, `SequentialEquivalence`, `EventEquivalence`, `NamesSpec` and `SwitchSpec` all use this function.

## Fix

The log is now a `StringBuffer`. `StringBuffer.append` is synchronized, and the harness appends each line and its newline in one call. Thus each complete line goes into the log atomically. The two streams still go into one log, as before. Their relative order still depends on scheduling. `Process.!` joins both reader threads before it returns, so the log is complete when the exit code is checked. The command, the exit check, the failure message and the returned text are the same as before. `compileLean` still refuses any message on either stream.

## Test

[`ProcessLogSpec`](../../../backend/src/test/scala/spinallean/ProcessLogSpec.scala) runs a small `sh` script. In `both` mode two `awk` processes write `out N PAYLOAD` to stdout and `err N PAYLOAD` to stderr at the same time. N goes from 0 to 19999 on each stream. The payload is the fixed text `abcdefghijklmnopqrstuvwxyz0123456789`, so a lost or changed character is visible.

The checker requires the following. Each line matches the exact pattern. Each stream holds lines 0 to N-1 once, in order. The log ends with a newline. The checker does not look at the interleaving of the two streams.

| Test | What it checks |
|---|---|
| line checker | A hand-checked table. It accepts out-then-err, err-then-out, alternation, one stream and an empty log. It rejects a missing line, a duplicate, a reordered stream, two merged lines, a split line, a changed character, an unexpected stream and a missing final newline. |
| positive control | `printf 'a\nb\n'` gives exactly `a\nb\n`. `true` gives an empty log. A stderr message alone reaches the log. Five lines on each stream pass. |
| concurrent stress | 40 runs of 2 x 20000 lines at once (`PROCESS_LOG_REPS`, `PROCESS_LOG_LINES` change the size). The failure gives the number of bad runs. |
| one stream | Three runs each of stdout alone and stderr alone, 20000 lines. |
| failing exit | Exit code 3 after 2 x 20000 lines raises `IllegalArgumentException` with the unchanged message head `requirement failed: CMD failed (3) in DIR`, followed by a complete log. A silent `exit 7` gives exactly that head and an empty log. |

The script runs in a new temporary directory. The test deletes it afterwards.

## Evidence

The implementation commit is the parent of the commit that adds this file. The host was macOS 27.2.1 on arm64. The runs used Temurin 21.0.13, sbt 1.10.7, Lean 4.36.0, Verilator 5.049 devel (v5.048-26-g25d4827bd, modified), `/bin/sh` (GNU bash 3.2.57) and `/usr/bin/awk`. The release axis was SpinalHDL 1.15.0. The source axis was this checkout. Each batch ran in one slot of the `boom` lock (`risc-v-workstation/scripts/with-lock.sh`).

Before the fix, the spec ran on the base with only `ProcessLogSpec.scala` added (release axis, Scala 2.13.14). It ran three times, once with each revision of the spec. The revisions differ only in their failure messages.

| Run | Result on the base |
|---|---|
| 1 | Concurrent stress and failing exit failed. Lines started with NUL bytes, `our 3872` and `ert 6193` were merged fragments, and `err 9985 abccdefg...` had a repeated character. 3 logger threads stopped with `ArrayIndexOutOfBoundsException` at `Equivalence.scala:44`. |
| 2 | Concurrent stress: 40 of 40 runs lost or changed lines. Failing exit failed. 4 logger threads stopped with `ArrayIndexOutOfBoundsException`. |
| 3 | Concurrent stress: 40 of 40 runs lost or changed lines. Failing exit: 861 problems in the failure log, for example `out 366 ...err 74 ...` on one line. The positive control also failed: one of the 5 stdout lines was lost. 7 logger threads stopped with `ArrayIndexOutOfBoundsException`. |

The line checker table passed on the base in all three runs. Stdout alone and stderr alone also passed in all three runs, because one stream uses one thread. So the defect needs both streams. The positive control passed in runs 1 and 2. Thus a short concurrent output can also fail, but not every time.

After the fix, the final commit ran `ProcessLogSpec`, `LiteralSpec`, `NamesSpec` and `SwitchSpec`. These cover `compileLean`, `runLean`, `runVerilator`, `SequentialEquivalence` and direct calls of `Equivalence.run`.

| Axis | Scala | Result | sbt time |
|---|---|---|---|
| release | 2.13.14 | 16 of 16 tests passed | 54 s |
| release | 2.12.18 | 16 of 16 tests passed | 53 s |
| source | 2.13.14 | 16 of 16 tests passed | 58 s |
| source | 2.12.18 | 16 of 16 tests passed | 54 s |

`PROCESS_LOG_REPS=2000` on release 2.13.14 passed all 5 tests: 2000 runs of 2 x 20000 lines in 57 s. No log of the fixed runs has an exception in a logger thread. The earlier spec revisions also passed on the fix: 16 of 16 on all four combinations with revision 1, 5 of 5 on all four combinations with revision 2, and 400 runs with revision 2.

`python3 -B scripts/spinallean-smoke.py` passed. `git diff --check` from the base found no whitespace problem.

## Replay

Use Bash at the fork root with the [backend tools](../../../backend/README.md). The first block shows the defect on the base. The second block checks the fix and the representative suites on both axes and both Scala versions.

```sh
set -e
root="$PWD"
fix=$(git rev-parse HEAD)
base=c4689bdb94d8bced4f44c31e8754bc49ac9adf7a
spec=SpinalLean/backend/src/test/scala/spinallean/ProcessLogSpec.scala

# Before: the base harness with only the new spec added. Expect 2 failed tests.
tmp=$(mktemp -d)
git worktree add --detach "$tmp/base" "$base"
git show "$fix:$spec" > "$tmp/base/$spec"
(cd "$tmp/base/SpinalLean/backend" && unset RVW_SPINAL_SOURCE &&
  "$root/scripts/with-lock.sh" boom sbt -batch '++2.13.14!' 'testOnly spinallean.ProcessLogSpec') || true
git worktree remove --force "$tmp/base"; rmdir "$tmp"

# After: expect every test to pass on each of the four combinations.
tests='spinallean.ProcessLogSpec spinallean.LiteralSpec spinallean.NamesSpec spinallean.SwitchSpec'
(
  cd SpinalLean/backend
  for axis in release source; do
    unset RVW_SPINAL_SOURCE
    if [ "$axis" = source ]; then export RVW_SPINAL_SOURCE="$root"; fi
    "$root/scripts/with-lock.sh" boom sbt -batch '++2.13.14!' "testOnly $tests" '++2.12.18!' "testOnly $tests"
  done
)
python3 -B scripts/spinallean-smoke.py
git diff --check "$base"
```

Set `PROCESS_LOG_REPS=400` for a longer stress run.

## Limits

- This checks one host, one JDK and the `scala.sys.process` versions of Scala 2.13.14 and 2.12.18. A passing stress run cannot prove the absence of a race. The fix relies on the documented synchronization of `StringBuffer` and on `Process.!` joining its reader threads.
- The log is still one merged text. A caller cannot tell stdout from stderr. `runLean` and `runVerilator` still parse stderr lines as result rows if a tool writes any. This behavior is unchanged.
- Four specs outside the assigned paths have the same pattern: `ShiftSpec.scala` (two functions, one `StringBuilder`), `ProofSpec.scala`, `SequentialProofSpec.scala` and `MEM1Spec.scala` (one function for both streams). They are not changed here. They should get the same fix in a separate change. Their Lean runs rarely write to both streams at once, but the hazard is the same.
- The test uses `sh`, `awk` and a writable temporary directory.

## Integration

The reviewed commit `2d77be684` (base `c4689bdb9`) was merged with `--no-ff`
as `e7eefc2df6c0a5fe9aca5298892940365a71b0ed` on `1a01ae579`. The diff from
`1a01ae579` to the merge is byte-identical to the reviewed diff from
`c4689bdb9` to `2d77be684`. No other file under `SpinalLean/backend/` changed
between `c4689bdb9` and `1a01ae579`. Before the merge, a fetch showed that
`origin/spinallean` was `1a01ae579` and contained `8f95b549c`, so the merge is
a fast-forward of `origin`. SL-A5 is an audit ID: no planner task closes, and
`completed.json` does not change.

An independent review accepted the change. Its mutants were the old
`Equivalence.run` code, a line and its newline in two appends, a dropped
stderr stream and a lost exit code. The test detected each mutant.

The integrator ran these checks on a `git archive` of the merge (tree
`f94d7c532`), in one `scripts/with-lock.sh boom` job with
`spinal-boom/env.sh`:

| Run | Result |
|---|---|
| Red: the merge tree with the `Equivalence.scala` of `c4689bdb9`, release, Scala 2.13.14, `ProcessLogSpec` | 3 passed, 2 failed: the concurrent stress test and the failing exit test. 2 logger threads stopped with `ArrayIndexOutOfBoundsException` |
| `ProcessLogSpec LiteralSpec NamesSpec SwitchSpec`, release 1.15.0, Scala 2.13.14 | 16 of 16 passed |
| Same, release 1.15.0, Scala 2.12.18 | 16 of 16 passed |
| Same, source axis (SpinalHDL built from the merge tree), Scala 2.13.14 | 16 of 16 passed |
| Same, source axis, Scala 2.12.18 | 16 of 16 passed |

No green log has an exception in a logger thread. Smoke on Python 3.15.2
and 3.11.18, the planner check (190 tasks, 72 closed) and `git diff --check`
passed on the merge. Logs are in the workspace directory
`.spinallean-paused-20261216/evidence/sla5-merged/`. They are not in this
fork.

The four sibling specs in [Limits](#limits) do not change in this merge.
The Limits bullet about them is historical. The
[sibling change](sibling-logs.md) `84e6f1684` fixed them, and it was merged
as `cdfe88b662c35fcdfd78ee878268c7cc7bc004dd` on `19dc5c337`, the records of
this merge. After that merge, no backend test file gives one
`StringBuilder` to a process logger. See
[its integration](sibling-logs.md#integration).
