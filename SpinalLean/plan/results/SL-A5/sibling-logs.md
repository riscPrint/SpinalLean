# SL-A5 sibling process logs

Base `8f95b549c89d7c3d38912acf5a9e01073483b08b`. The SL-A5 review of the `Equivalence.run` fix (commit `2d77be684`, branch `t3/fix-shared-process-logging`) named four specs with the same logging pattern. This change fixes them. It does not touch `Equivalence.scala`, `ProcessLogSpec`, main sources, the task graph, the completion registry, trusted inputs, pins or QA2. It adds no other SL-A5 file.

## Findings

`scala.sys.process` reads stdout and stderr on two threads and calls the logger from both. A `StringBuilder` is not synchronized.

| Spec | Pattern on the base | Verdict |
|---|---|---|
| `ShiftSpec.frontEnds` (Verilator, Icarus, Yosys) | Two logger functions, one `StringBuilder` | Confirmed: the same race. Both functions append to one builder from two threads. |
| `ProofSpec.prove` (`lean Proof.lean`) | One function for both streams, one `StringBuilder` | Confirmed. `ProcessLogger(fn)` calls `fn` for stdout and stderr. |
| `SequentialProofSpec.lean` (`lean Proof.lean`) | Same as ProofSpec | Confirmed. |
| `MEM1Spec.lean` (`lean Check.lean`) | Same as ProofSpec | Confirmed. |

All four combine both streams into one log, and all four return a failing exit code to the test, unlike `Equivalence.run`. The checks then read lines from that log: tool line numbers and `syntax error` in ShiftSpec, `unsolved goals` and an exact count of `#print axioms` lines in the proof specs. A merged, split or lost line can therefore fail a correct design or hide the refusal reason.

The race is confirmed by construction and by a reproduction of the exact base logger code (below). No corruption was seen in the four specs' own tool runs. Their outputs are short and mostly on one stream. Lean writes its messages to stdout, and the RTL front ends write mostly to stderr. A tool or `elan` message on the other stream at the same time is enough to trigger it.

## Fix

New test file [`ProcessCapture.scala`](../../../backend/src/test/scala/spinallean/ProcessCapture.scala) runs a command and returns `(exit code, log)`. The log is a `StringBuffer`. Each line and its newline go in one synchronized `append`, so each complete line is atomic. Both streams still go into one log, as before. Their relative order still depends on scheduling. `Process.!` joins both reader threads before it returns. The four specs now call it. Their commands, directories, exit handling and assertions do not change. The now-unused `scala.sys.process._` imports are removed.

## Test

[`ProcessCaptureSpec`](../../../backend/src/test/scala/spinallean/ProcessCaptureSpec.scala) has its own line checker and `sh`/`awk` emitter (`out N PAYLOAD` on stdout, `err N PAYLOAD` on stderr, N from 0 to 19999, at the same time).

| Test | What it checks |
|---|---|
| line checker | Hand-checked logs. Accepts three interleavings, one stream and an empty log. Rejects a missing line, a duplicate, a reordered stream, two merged lines, a split line, a changed character, a NUL byte, a line from an unexpected stream and a missing final newline. |
| positive control | `printf 'a\nb\n'` gives `(0, "a\nb\n")`. `true` gives `(0, "")`. `echo refused >&2; exit 4` gives `(4, "refused\n")`, so a failing tool and its stderr reason reach the caller. Five lines on each stream pass. |
| concurrent stress | 40 runs of 2 x 20000 lines at once. `PROCESS_LOG_REPS` and `PROCESS_LOG_LINES` change the size, as in `ProcessLogSpec`. |
| one stream, failing exit | 20000 lines on stdout alone and on stderr alone. Exit 3 after 2 x 20000 concurrent lines returns code 3 and a complete log. |
| call sites | The four specs contain `ProcessCapture(` and none of `sys.process`, `ProcessLogger`, `Process(` or `.!(`. Each base file has 2 such matches, so this check fails on the base. |

## Evidence

Host macOS 27.2.1 arm64, Temurin 21.0.13, sbt 1.10.7, Lean 4.36.0, Verilator 5.049 devel (v5.048-26-g25d4827bd, modified), Icarus Verilog 14.0 devel, Yosys 0.64+174, `/bin/sh`, `/usr/bin/awk`. Release axis (SpinalHDL 1.15.0, `RVW_SPINAL_SOURCE` unset). One `boom` lock slot of `risc-v-workstation/scripts/with-lock.sh`, 2026-12-23 05:27 to 05:29 GMT.

| Run | Result |
|---|---|
| Before: `ProcessCapture` body replaced by the ShiftSpec base code (`StringBuilder`, two functions), 2.13.14, `ProcessCaptureSpec` | 3 passed, 2 failed. Concurrent stress: 40 of 40 runs corrupted the log (NUL-filled lines, `err 279 ...012345678err 280 ...` merged, `abcfgh...` lost characters, a run with 0 of 20000 `err` lines). The failing-exit test failed the same way. 9 logger threads stopped with `ArrayIndexOutOfBoundsException`. The line checker, positive control and call-site check passed. 19 s. |
| After, 2.13.14: `ProcessCaptureSpec ShiftSpec ProofSpec SequentialProofSpec MEM1Spec` | 28 of 28 passed. 44 s. |
| After, 2.12.18: same | 28 of 28 passed. 52 s. |

No logger-thread exception appears in either fixed run. ShiftSpec still reports each front end's `syntax error` at line 13. ProofSpec, SequentialProofSpec and MEM1Spec still pass their fault cases (`unsolved goals` and the other refusals). `python3 -B scripts/spinallean-smoke.py` passed. `git diff --check` found no whitespace problem.

## Replay

At the fork root with the [backend tools](../../../backend/README.md):

```sh
tests='spinallean.ProcessCaptureSpec spinallean.ShiftSpec spinallean.ProofSpec spinallean.SequentialProofSpec spinallean.MEM1Spec'
(cd SpinalLean/backend && unset RVW_SPINAL_SOURCE &&
  ../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' "testOnly $tests" '++2.12.18!' "testOnly $tests")
python3 -B scripts/spinallean-smoke.py
```

For the before case, replace the three body lines of `ProcessCapture.apply` with `val log = new StringBuilder`, `val code = Process(cmd, dir).!(ProcessLogger(l => log ++= l + "\n", l => log ++= l + "\n"))` and `(code, log.result())`, then run `testOnly spinallean.ProcessCaptureSpec`. Expect 2 failed tests.

## Limits

- One host, one JDK, release axis only. The source axis was not run. The change is test-only and uses no SpinalHDL API.
- A passing stress run cannot prove the absence of a race. The fix relies on the documented synchronization of `StringBuffer` and on `Process.!` joining its reader threads.
- The regression test drives the shared helper with `sh`, not with Lean or the RTL front ends. The call-site check is a source text check. It ensures the four specs use the helper; it does not run them under concurrent output.
- The log is still one merged text, as before. A caller cannot tell stdout from stderr.
- This base does not contain the `Equivalence.run` fix. The two changes touch different files and should merge without conflict.

## Integration

The reviewed commit `84e6f1684` (base `8f95b549c`) was merged with `--no-ff`
as `cdfe88b662c35fcdfd78ee878268c7cc7bc004dd` on `19dc5c337`. That parent
holds the merge `e7eefc2df` of the `Equivalence.run` fix `2d77be684` and its
records. The diff from `19dc5c337` to the merge is byte-identical to the
reviewed diff from `8f95b549c` to `84e6f1684`. Between `8f95b549c` and
`19dc5c337` only `Equivalence.scala` and `ProcessLogSpec.scala` changed under
`SpinalLean/backend/`, so the two fixes share no file. Before the merge, a
fetch showed that `origin/spinallean` was `19dc5c337` and contained
`8f95b549c`. The last limit above is historical: the merged tree has both
fixes. In it, only `Equivalence.run` and `ProcessCapture` give a process
logger to `scala.sys.process`, and both use a `StringBuffer`. SL-A5 is an
audit ID: no planner task closes, and `completed.json` does not change.

An independent review accepted the change. Its mutants were the old code, a
line and its newline in two appends, a dropped stderr stream and a lost exit
code. The test detected each mutant.

The integrator ran these checks on a `git archive` of the merge (tree
`f391201d7`), in one `scripts/with-lock.sh boom` job with
`spinal-boom/env.sh`. The nine specs are `ProcessLogSpec`,
`ProcessCaptureSpec`, `LiteralSpec`, `NamesSpec`, `SwitchSpec`, `ShiftSpec`,
`ProofSpec`, `SequentialProofSpec` and `MEM1Spec`.

| Run | Result |
|---|---|
| Red: the merge tree with the base body in `ProcessCapture.apply` (as in [Replay](#replay)), release, Scala 2.13.14, `ProcessCaptureSpec` | 2 passed, 3 failed: the concurrent stress test, the one stream and failing exit test, and also the positive control. The positive control lost lines and got NUL bytes when it wrote five lines to each stream at once. 6 logger threads stopped with `ArrayIndexOutOfBoundsException` |
| Nine specs, release 1.15.0, Scala 2.13.14 | 44 of 44 passed |
| Nine specs, release 1.15.0, Scala 2.12.18 | 44 of 44 passed |
| Nine specs, source axis (SpinalHDL built from the merge tree), Scala 2.13.14 | 44 of 44 passed |
| Nine specs, source axis, Scala 2.12.18 | 44 of 44 passed |

The red result differs from the 3 passed and 2 failed in [Evidence](#evidence)
only in the positive control. That test also writes both streams at once, so
the race can break it too, but not in every run. No green log has an
exception in a logger thread. In these runs the three front ends of ShiftSpec
report the syntax error at line 12, not 13: the archive has no Git, so
SpinalHDL writes no `Git hash` header line (see the
[IR8 integration](../IR8/review.md)). The test finds the line in the file.
Smoke on Python 3.15.2 and 3.11.18, the planner check (190 tasks, 72 closed)
and `git diff --check` passed on the merge. Logs and test reports are in the
workspace directory `.spinallean-paused-20261216/evidence/sla5-sibling-merged/`.
They are not in this fork.
