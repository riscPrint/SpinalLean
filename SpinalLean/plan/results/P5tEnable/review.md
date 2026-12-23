# P5tEnable: the state-enable mutual block on both Lean versions

Base `c76ad189ef1a868d63e61fb006edae4f54c3edba`. The change adds
[the Enable case](../../../profiles/add/transportCases/Enable/) and this
result directory. The [P5t ledger](../P5t/review.md) records
`LeanRV64D.Functions.check_stateen_bit._mutual` as `OPEN NO_PROOF`. This task
does not change the ledger, the
[result table](../../../profiles/add/transport/results.tsv) or the
[work table](../../../profiles/add/transport/work.tsv). An integrator can
change the ledger after review.

**Result.** Local transport of the mutual block and of its 11 wrappers is
proved. Full transport stays OPEN. One changed model dependency,
`read_senvcfg`, and the changed toolchain declarations in the closure are not
compared here.

## Goal and fault

The goal from `show P5tEnable`: compare the mutually recursive state-enable
helper, including the privilege-dependent masks and failure paths. The fault:
omit the hypervisor mask for a guest user.

## The pinned source

The generated model has the same `PlatformConfig.lean` on both sides. Its
`mutual` block has 11 members: `check_stateen_bit`, `currentlyEnabled`,
`get_hstateen`, `get_mstateen`, `get_sstateen`, `get_xLPE`,
`is_hstateen_accessible`, `is_sstateen_accessible`,
`is_zfinx_enabled_by_stateen`, `legalize_mstateen0` and `read_mstateen0`. Lean
compiles the block to one constant, `check_stateen_bit._mutual`, over a
`PSum` of the 11 argument types. Each member is a wrapper that applies
`_mutual` to one summand. Both versions define `_mutual` with
`WellFounded.Nat.fix` and the same measure. The P5a dumps differ only in
`_mutual`. Nine wrappers are in both dumps with the same text.
`get_sstateen` and `is_zfinx_enabled_by_stateen` are in neither dump, because
no P5a root reaches them.

`check_stateen_bit p b r` computes a mask and tests bit
`stateen_bit_index_forwards b` of it.

| Privilege | Mask, in call order |
|---|---|
| Machine | all ones, no read |
| Supervisor | `get_mstateen r` |
| User | `get_mstateen r &&& get_sstateen r` |
| VirtualSupervisor | `get_mstateen r &&& get_hstateen r` |
| VirtualUser | `get_mstateen r &&& (get_hstateen r &&& get_sstateen r)` |

`get_hstateen` gives all ones unless `is_hstateen_accessible` holds, that is
`misa` H, I and S are set. `get_sstateen` gives all ones unless `misa` S is
set, and the upper 32 bits are always ones. `get_mstateen` has no effective
check on this hart, because `hartSupports Ext_Smstateen` is `true`. Index 0
calls `read_mstateen0`. It reads `mstateen0` twice and legalizes it with
values from `misa`.

## What the kernel checked

The model uses the `Sail.ArchSem` free monad. The pinned sequential
interpreter `SpinalLean.Riscv.run` turns a read of a missing register into
`.error .Unreachable s`. A read does not change the state.

### Both Lean versions, each with its own compiled constants

[EnableNative.lean](../../../profiles/add/transportCases/Enable/EnableNative.lean)
runs unchanged in the P5a base project (Lean 4.29.0) and the P5a target
project (Lean 4.36.0). Each run proves these statements about the constants
that its Lean version compiled.

| Theorem | Statement |
|---|---|
| `check_stateen_bit_reads` | For every privilege, bit and index, `check_stateen_bit p b r = stateenMask p r >>= fun mask => pure (stateenBit mask b)`, with the masks of the table above as free-monad terms. |
| `get_mstateen_reads`, `get_hstateen_reads`, `get_sstateen_reads` | The register reads of each getter for every index, including the accessibility checks. |
| `hart_supports`, `hart_supports_legalize` | The configuration constants that the helpers test. |
| `run_is_hstateen_accessible`, `run_is_sstateen_accessible` | The interpreter result of each check: `misaHypervisor` or `misaSupervisor` of `misa`, `Unreachable` without `misa`. |
| `run_legalize_mstateen0` | The interpreter result of `legalize_mstateen0 m v` is `legalMstateen0 a m v` for `misa = a`, `Unreachable` without `misa`. |
| `check_stateen_bit_run` | For every privilege, bit, index and state, the result is `ofOption ((maskValue s p r).map fun m => stateenBit m b) s`. `maskValue` is `none` exactly when a register that the privilege reads is missing. |
| `check_stateen_bit_mstateen0_missing` | Index 0, every privilege except Machine, no `mstateen0`: `Unreachable`. |

The interpreter statements have no premise that a register exists. The state
theorems use small register files.

| State | Model result |
|---|---|
| Machine, empty register file | success, bit of all ones |
| VirtualUser, H enabled, `hstateen1` bit 63 clear | `.ok false` |
| VirtualSupervisor, H disabled, no `hstateen1` | `.ok true` |
| VirtualSupervisor, H enabled, no `hstateen1` | `Unreachable` |
| VirtualSupervisor, `sstateen1` zero, FCSR bit | `.ok true` |

### The Lean 4.29.0 term against the Lean 4.36.0 term

[Enable.lean](../../../profiles/add/transportCases/Enable/Enable.lean) runs in
the target project. It does these steps.

1. It checks that the target dump of `_mutual` equals the target environment
   constant under the dump rules. It rebuilds the base term from the base
   dump with the unpatched reader in `compat/lean/Transport.lean`. The base
   header and type equal the target header and type. The values differ.
2. It repeats the P5t trial with the P5t kernel budget. The bare reflexivity
   proof fails with a declaration type mismatch, as in P5t.
3. `mutual_transport : Base.block = check_stateen_bit._mutual`. The proof
   unfolds both sides to `WellFounded.Nat.fix`, applies `congr 1` and splits
   the argument into the 11 summands. Ten summands close by `rfl`.
   `currentlyEnabled` needs a further case split on the extension. For
   `get_sstateen`, Lean 4.29.0 binds `pure (0xFFFFFFFF#32 +++ ·)` after the
   `if`, and Lean 4.36.0 has it in both branches. `bind_assoc` and a case split
   on the accessibility result close it.
4. It rebuilds the nine dumped wrappers from the base dump around the base
   block. For the two wrappers in neither dump, it uses the target wrapper
   around the base block. Eleven theorems prove each base wrapper equal to its
   target constant. The base `check_stateen_bit` then satisfies
   `check_stateen_bit_reads` and `check_stateen_bit_run`, and the listed fault
   differs from it.
5. It follows the base dump from `_mutual`. It does not follow proof terms.

| Closure | Count |
|---|---|
| Model declarations in the base dump | 886 |
| Identical model dumps | 883 |
| Changed model dependencies | `Sail.ArchSem.FreeM.bind`, equal by `rfl` in the target kernel; `LeanRV64D.Functions.read_senvcfg`, OPEN here |
| Target-only model dependency | `Sail.ArchSem.FreeM.bind._f` |
| Toolchain, base side | 55 of 503 entries differ or are absent in the target dump |
| Toolchain, target side | 170 of 652 entries differ or are absent in the base dump |

`get_xLPE` calls `read_senvcfg`, so the block reaches it. The plain
reflexivity check fails for it, as in P5t. The separate P5tConfig result
proves `read_senvcfg_transport` in commit `38c744b77`, which is not in this
base. This task does not import that proof.

### Faults

Each fault is a definition in `EnableNative.lean`. A kernel-checked
inequality rejects it on both Lean versions. Every register that each
computation reads exists, unless the row says otherwise.

| Fault | Rejection | Control |
|---|---|---|
| VirtualUser omits the `hstateen` mask (the listed fault) | H enabled, `mstateen1` and `sstateen1` all ones, `hstateen1` zero, bit SE: the model gives `.ok false`, the fault gives `.ok true` | `guest_user_hstateen_set`: with bit 63 of `hstateen1` set, both give `.ok true`. `faultGuestUserNoHMask_run`: for every index and state, the fault result is the model formula without the `hMask` factor and its errors |
| VirtualSupervisor also applies `sstateen` | `sstateen1` zero, bit FCSR: the model gives `.ok true`, the fault gives `.ok false` | |
| VirtualSupervisor reads `hstateen` without the accessibility check | H disabled, no `hstateen1`: the model gives `.ok true`, the fault gives `Unreachable` | `guest_supervisor_missing_hstateen`: with H enabled, the model gives `Unreachable` too |
| Machine also reads `mstateen` | Empty register file: the model succeeds, the fault gives `Unreachable` | |

In the listed fault, both results are successes. The two register files differ
only in bit 63 of `hstateen1`. So the rejection comes from the hypervisor
mask, not from a missing register.

The runner also mutates the statements. It removes the `hstateen` factor of
VirtualUser from `stateenMask` and, in a second copy, from `maskValue`. On each
Lean version, the first error must be a proof failure inside
`check_stateen_bit_reads` or `check_stateen_bit_run`. So the theorems about
the actual model reject the faulty specification. The
[shared mutant check](#shared-mutant-check) gives the full rule. The runner
also rejects a report without each `REJECTED` line, on each version and in
the transport report, and a rebuild that takes the target dump as the base.

### Axioms and support

The model constant `check_stateen_bit._mutual` itself depends on the external
operation `sys_enable_experimental_extensions`. `hartSupports` uses it for
Zibi, Zilx, Zvabd and Svukte. P5a records the same axiom for `ext_decode`.
Every theorem here mentions the block or a member, so `#print axioms` lists
`propext`, `Classical.choice`, `Quot.sound` and
`sys_enable_experimental_extensions`. The audit rejects any other axiom,
including `sorryAx`. For each theorem it also lists the axioms that the proof
adds to those of the constants in its statement. That list is empty for every
theorem. Each report lists the support declarations from `SpinalLean.Riscv`
that a proof uses: `State`, `run`, `run_bind`, `run_pure`, `liftM_bind`, and
for some proofs `freeM_bind_assoc` and the `LawfulMonad` instance for
`FreeM`. The [support library](../../../riscv/SpinalLeanRiscv/Execution.lean)
proves them. P5a builds it with the reviewed support patch on both versions.

`#print axioms` in Enable.lean gives:

```text
'SpinalLean.Add.Enable.mutual_transport' depends on axioms: [propext,
 sys_enable_experimental_extensions,
 Classical.choice,
 Quot.sound]
'SpinalLean.Add.Enable.check_stateen_bit_transport' depends on axioms: [propext,
 sys_enable_experimental_extensions,
 Classical.choice,
 Quot.sound]
'SpinalLean.Add.Enable.base_faultGuestUserNoHMask_rejected' depends on axioms: [propext,
 sys_enable_experimental_extensions,
 Classical.choice,
 Quot.sound]
```

## Reproduction

Use Bash at the fork root with the [P5a prerequisites](../P5a/review.md#reproduce)
and Python 3.11 or later. There is no random seed.

```sh
set -e
base=c76ad189ef1a868d63e61fb006edae4f54c3edba
d=SpinalLean/profiles/add
python3 -B scripts/spinallean_tasks.py show P5tEnable
scripts/with-lock.sh boom "$d/import/run.sh"
scripts/with-lock.sh boom "$d/transportCases/Enable/check.sh"
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope P5tEnable --base "$base"
git diff --check "$base"
```

The [runner](../../../profiles/add/transportCases/Enable/check.sh) runs the P5a
import check and hashes both model dumps again. It then runs
`EnableNative.lean` with Lean 4.29.0, compiles it with Lean 4.36.0 and runs
`Enable.lean`. Each of the three reports must equal its expected file line by
line:
[expected-base.txt](../../../profiles/add/transportCases/Enable/expected-base.txt),
[expected-target.txt](../../../profiles/add/transportCases/Enable/expected-target.txt)
and [expected.txt](../../../profiles/add/transportCases/Enable/expected.txt).
The two native reports must agree on every line except the `AXIOMS` lines.
The runner writes only to a temporary directory, which it removes on exit.
The private `SpinalLean/profiles/add/import/.build` holds the P5a projects.
Remove it after all dependent jobs stop.

The runner ends with:

```text
REJECTED target dump as base: the base value is the target value
REJECTED base mutant without the VirtualUser hstateen mask in stateenMask: check_stateen_bit_reads fails at line 51
REJECTED base mutant without the VirtualUser hstateen mask in maskValue: check_stateen_bit_run fails at line 410
REJECTED target mutant without the VirtualUser hstateen mask in stateenMask: check_stateen_bit_reads fails at line 51
REJECTED target mutant without the VirtualUser hstateen mask in maskValue: check_stateen_bit_run fails at line 410
PASS P5tEnable local transport of check_stateen_bit._mutual and its 11 wrappers, controls rejected
OPEN P5tEnable full transport: read_senvcfg, toolchain constants and other P5t entries are not compared here
```

## Local evidence

On macOS arm64 I continued an interrupted session in this checkout. The P5a
import from that session was complete: its dumps and summary matched the
tracked evidence, and the runner's import check passed again. No partial build
or stopped job of this task remained. One partial `EnableNative.lean` from the
interrupted session was the starting point. I completed it and checked every
file again from the start.

| Lean | Commit | Model dump SHA-256 |
|---|---|---|
| 4.29.0 | `98dc76e3c0a9b856c9b98726b713fb04fab16740` | `2e6a2bf46631e52718703354416c353342ae20736386ca9539904353a0926864` |
| 4.36.0 | `611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9` | `11f2577c5e2c761851d4663f40251e9b3627114ff0d7e6c213e78a8a205f685e` |

The limits were a 131072 KiB thread stack, warnings as errors, the default
heartbeats for the theorems, and the P5t kernel budget of 3,500,000
heartbeats for the reflexivity trials. I ran the full runner once under the
lock. It waited about 13 minutes for the lock and then used about 40 seconds
of CPU. Smaller single-file trials ran outside the lock. Each used one Lean
process for less than 10 seconds.

In the stateenMask mutant, the first error is the `rfl` in
`check_stateen_bit_reads`. Its left side, the compiled model, calls
`get_mstateen`, `get_hstateen` and `get_sstateen`. The mutant mask calls no
`get_hstateen`.

## Limits

- The transport is local. Model names in the rebuilt base terms refer to the
  target constants, and the target kernel and library check the proofs.
  The changed dependency `read_senvcfg` and the changed toolchain
  declarations are not compared here, so full transport stays OPEN.
- Two wrappers are in neither dump. For them the base wrapper is the target
  wrapper around the base block. Their base text is not evidence here.
- `EnableNative.lean` gives the same statement text on both versions. Each
  version elaborates it with its own library. No theorem connects the two
  elaborated statements. The transport theorems connect the terms only in
  the target kernel.
- The interpreter results depend on the support lemmas and on the pinned
  `lean-sail` interpreter. A missing register is the only read error.
  `legalMstateen0` restates the legalization with the configuration constants
  of this hart. The theorem `run_legalize_mstateen0` checks it against the
  model. The read order inside `legalize_mstateen0` is not restated.
- `currentlyEnabled`, `get_xLPE` and `is_zfinx_enabled_by_stateen` are covered
  only by the transport theorems. No native statement describes them beyond
  the extensions that the state-enable checks use.
- The result covers only this block. The other P5t entries stay open. This
  result does not expand the processor claim and approves no export.

## Integration

An independent Claude Opus 5.5 adversarial review accepted
`c6b760772aa65cc25ea501c57337738568bd1d2f`. The reviewer rebuilt the P5a
import from hash-verified archives and ran `check.sh` with Lean 4.29.0 and
4.36.0. All three reports matched their expected files, and all negative
controls were rejected on both versions. All 11 compiled wrappers matched,
including `get_sstateen` and `is_zfinx_enabled_by_stateen`, which are in
neither dump. An additional reviewer probe with H disabled passed on Lean
4.29.0 only and timed out on 4.36.0. That probe is not part of this result.

The integrator confirmed that the diff from `c76ad189e` stays inside the
paths of `show P5tEnable`. Main changed no file of these paths after
`c76ad189e`. Between `c76ad189e` and `b7610b3ae`, main changed no file
under `compat` or `riscv`. Under `profiles` it added only the P5tConfig
case `profiles/add/transportCases/Config/`, which `check.sh` does not read.
The inputs of `check.sh` are therefore unchanged. The integrator merged the
commit with `--no-ff` as `86c050a62c039f15330ff2322f1761bb3372536d` on
`7b6ac4eeb`, with no conflict. Its Git tree is
`a1337ce3c0b3c74415c9386dbd8249ff655920a0`. The paths of `show P5tEnable`
in the merge are byte-identical to the reviewed commit. The merge changes
no other file. The integrator did not repeat the Lean replay, because the
inputs did not change. The reviewer's run is the only independent replay.

Two docstrings in `EnableNative.lean` are stale. The docstrings of
`maskValue` and `faultGuestUserNoHMask_run` say "from 1 to 3", but both
take every register index `r : Nat`, and the theorems cover all indices.
The integrator did not change the Lean source, because a change would make
the reviewed replay inputs different.

P5tEnable adds no Scala source.
The runs below used a `git archive` of main at
`86c050a62c039f15330ff2322f1761bb3372536d`, in a directory that is not
below a Git checkout. That tree contains the IR8, IR9 and P5tEnable merges
on `b7610b3ae`.

| Build | Scala | Tests | Passed | Failed |
|---|---|---|---:|---:|
| SpinalHDL 1.15.0 | 2.13.14 | all suites | 217 | 0 |
| This fork, no Git | 2.13.14 | all suites | 217 | 0 |
| SpinalHDL 1.15.0 | 2.12.18 | all suites | 217 | 0 |
| This fork, no Git | 2.12.18 | all suites | 217 | 0 |

Each run completed 30 suites and skipped no test. The 217 tests are the
208 tests of the previous integration at `b7610b3ae`, the 5 ShiftSpec tests
of IR8 and the 4 SwitchSpec tests of IR9. Each run printed the IR8 line
`mutant line 14 rejected by verilator (1), iverilog (2), yosys (1)` and the
IR9 line `first for op = 4..7: Lean and RTL 1,1,1,1, mutant 0,3,2,2`. Each
run also printed the IR7 mutant lines and reported 768 and 2048 differing
vectors for the two N5m capture mutants.

Smoke on Python 3.15.2 and 3.11.18, the planner check and `git diff
--check` passed on the merged tree. Logs and XML reports are in the
workspace directory
`.spinallean-paused-20261216/evidence/ir8-ir9-p5tenable-merged/`. They are
not in this fork.

The result is LOCAL. It covers `check_stateen_bit._mutual` and its 11
wrappers only. The target kernel and library check the transport proofs.
`sys_enable_experimental_extensions` is a model axiom that P5a already
records for `ext_decode`. This result approves no new axiom and no export.
Full transport stays OPEN. The integrator did not change the
[P5t ledger](../P5t/review.md), `results.tsv`, `work.tsv` or the P5t
counts. The [limits](#limits) still apply.

## Runner follow-up

This change is not a new proof. It changes only the shell logic of
[check.sh](../../../profiles/add/transportCases/Enable/check.sh) and of the
[Config runner](../P5tConfig/review.md#runner-follow-up). The Lean sources
and the expected reports are unchanged. No planner row covers it, so
`spinallean_tasks.py scope` reports `Config/check.sh` and
`transportCases/test_runners.py` outside the P5tEnable paths.

Two defects came from the P5tDecode integration record:

1. The runner did not source `compat/checks.sh`, so `die` was not defined.
   A failed check still stopped the run, but with
   `die: command not found` (exit 127) instead of its message.
2. The mutant control counted any first error inside the named theorem as a
   rejection. A resource limit inside the theorem, for example a heartbeat
   timeout on a true statement, was printed as `REJECTED`.

The fix sources `compat/checks.sh`. After a mutant fails, the runner now
stops if the output has a resource-limit message. The pattern is not case
sensitive and covers the messages in the pinned Lean 4.29.0 and 4.36.0
binaries: `maximum number of heartbeats`, `(kernel) deterministic timeout`,
`maximum recursion depth has been reached`, `(kernel) deep recursion
detected`, `Stack overflow detected`, `excessive memory consumption`,
`out of memory` and `maximum number of steps exceeded`. The Decode runner
matches only the first three and a lower-case `stack overflow`.

[test_runners.py](../../../profiles/add/transportCases/test_runners.py) runs
the unchanged runners of Enable, Config and Decode in a temporary copy. A
stub replaces the P5a import check. A fake `lake` and `lean`, in the
toolchain directories that the real `common.sh` names, print the tracked
expected reports. So the test checks only the runner, never a proof.

```sh
python3 -B -m unittest discover -s SpinalLean/profiles/add/transportCases -v
```

| Test | Before the fix | After the fix |
|---|---|---|
| Expected rejections pass (all three runners) | pass | pass |
| A wrong P5a dump hash stops with `FAIL: base dump/model.txt is ...` | Enable and Config print `die: command not found` | pass |
| A mutant that passes, or fails outside the theorem, stops with its message | Enable prints `die: command not found` | pass |
| Each of 8 resource-limit messages inside the theorem stops the run | Enable prints `PASS` for all 8 | pass |

The same harness shows that the Decode runner accepts five of the eight
messages as rejections: kernel deep recursion, stack overflow, excessive
memory, out of memory and the `simp` step limit. Decode is not changed here.

One other control differs from Decode. The Decode runner also checks that the
comparison notices each removed `REJECTED` line of its `expected.txt`. The
Enable runner has no such control for the one `REJECTED` line of its
`expected.txt`, although the same `compare` function must find that line.
This change does not add the control.

### Locked replay of the changed runners

The runner commit is `2c3b68280b18263c84fa28d9f27185da2937be9d`. The replay
used a `git archive` of it in a directory that is not below a Git checkout,
under `scripts/with-lock.sh boom`, after `source spinal-boom/env.sh`. On
macOS arm64 on 2026-12-23:

- A clean `import/run.sh` exited 0 in 602 s and printed
  `PASS P5a import inventory and negative controls only`. The model dumps
  are the P5a values: base
  `2e6a2bf46631e52718703354416c353342ae20736386ca9539904353a0926864`,
  target
  `11f2577c5e2c761851d4663f40251e9b3627114ff0d7e6c213e78a8a205f685e`.
- `transportCases/Enable/check.sh` exited 0 in 38 s with Lean 4.29.0
  (commit `98dc76e3c0a9b856c9b98726b713fb04fab16740`) and Lean 4.36.0
  (commit `611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9`). Its last lines are
  the lines in [Reproduction](#reproduction): the four mutants fail at
  lines 51 and 410 on both versions, then `PASS` and `OPEN`.
- `transportCases/Config/check.sh` exited 0 in 17 s and printed the `PASS`
  and `OPEN` lines of its review.
- A real resource limit, in the same lock: a copy of `EnableNative.lean`
  with `set_option maxHeartbeats 1 in` before the true theorem
  `check_stateen_bit_reads`. On both versions the first error is at line 48,
  inside the theorem (lines 48 to 52):

  ```text
  48:83: error: (deterministic) timeout at `elaborator`, maximum number of heartbeats (1) has been reached
  ```

  The old classification gives `REJECTED at line 48`. The new runner stops.

Logs, the batch and demo scripts, and the test output before and after the
fix are in the workspace directory
`.spinallean-paused-20261216/evidence/p5t-runner-fix/`. They are not in this
fork. The archive and its 7.1 GB P5a import were removed after the jobs
stopped.

This change does not change the Lean sources or expected reports of
P5tEnable and P5tConfig, the [completion registry](../../completed.json), the
P5t ledger, the pins or the trust base. An integrator who merges this change must replay
both runners again on the merged tree. The Decode runner keeps its narrower
pattern; a fix there needs its own review and Decode replay.

### Shared mutant check

A second runner change closes the two items that the first follow-up left
open. The Decode runner now refuses all eight resource-limit messages. The
Enable runner now checks that the comparison notices the removed `REJECTED`
line of its `expected.txt`:

```text
REJECTED transport report without: REJECTED base: omit the hstateen mask for VirtualUser
```

The runner prints this line before `REJECTED target dump as base`. The other
lines in [Reproduction](#reproduction) do not change.

Both runners now use `check_mutant` in
[mutant.sh](../../../profiles/add/transportCases/mutant.sh). Besides the eight
limit messages, it requires exit status 1, no crash sign, every error in the
mutant file, a proof failure as the first error inside the theorem, and the
audit line `<theorem> uses the axioms [sorryAx]` of the mutated theorem as the
last error. The Enable pattern for resource limits is unchanged. The other
checks are new for both runners.
The [P5tDecode runner follow-up](../P5tDecode/review.md#runner-follow-up)
records the rule, the 12 real mutant outputs on which it rests, the red and
green tests and the locked replay of both runners.

The runner logs of the merged P5tEnable state are those of the review and of
the locked replay of `2c3b68280` above. That replay used the eight limit
messages, but not the other checks. The Scala logs in
`.spinallean-paused-20261216/evidence/ir8-ir9-p5tenable-merged/` do not run
this runner. In the probe of the follow-up, the two Enable mutants fail with
``Tactic `rfl` failed`` at lines 51 and 410 on both versions, with no limit
message.

This change does not change the Lean sources or expected reports of
P5tEnable, the [completion registry](../../completed.json), the P5t ledger,
the pins or the trust base.
