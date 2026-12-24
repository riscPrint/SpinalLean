# P5tDecode: `encdec_backwards` on every P0 word on both Lean versions

Base `c4689bdb94d8bced4f44c31e8754bc49ac9adf7a`. The change adds
[the Decode case](../../../profiles/add/transportCases/Decode/) and this
result directory. The [P5t ledger](../P5t/review.md) records
`LeanRV64D.Functions.encdec_backwards` as `OPEN NO_PROOF`. This task does not
change the ledger, the [result table](../../../profiles/add/transport/results.tsv)
or the [work table](../../../profiles/add/transport/work.tsv). An integrator
can change the ledger after review.

**Result.** On every P0 word, the Lean 4.29.0 term of `encdec_backwards`
equals the Lean 4.36.0 term. The equality keeps every field and the four NTL
hints. It is local: the rebuilt base term uses the target constants for every
other name. The unrestricted comparison, for every 32-bit word, stays OPEN.
Full transport stays OPEN.

## Goal and fault

The goal from `show P5tDecode`: relate both `encdec_backwards` functions on
every P0 word. Preserve every field and all hint cases. Report the
unrestricted comparison separately. The fault: ignore a changed operand index
in a decoder branch.

A P0 word is a 32-bit word `w` with `w &&& 0xfe00707f = 0x33`, as in the
[P0 slice](../../../profiles/add/README.md). Its fields are `d = w[11:7]`,
`i = w[19:15]` and `j = w[24:20]`. The reviewed P5b function
`encode 0 d i j` builds the word from the fields, and P5b `reconstruct` shows
that every P0 word has this form.

## The pinned source

Both versions compile the same generated `encdec_backwards`, from
`LeanRV64D/InstsEnd.lean` of the pinned model. It is one non-recursive chain
of branches, about 64,000 source lines. Each branch is `cond >>= k`. A branch
that does not match gives `pure none`, and `k none` continues with the next
branch. For a P0 word the chain passes Zicbop, the NTL hints, PAUSE, LPAD,
U-type, JAL, JALR, branch, immediate and three shift-immediate branches, and
it takes the RTYPE ADD branch. The NTL branch comes before ADD. So
`add x0, x0, xN` for N from 2 to 5 decodes as an NTL hint.

The two compiled terms differ in their form, not in the generated source.

* Lean 4.36.0 makes the continuation `k` a join point (a `let` of a local
  function) and moves `k` into both arms of the condition. Lean 4.29.0 binds
  `k` after the `if`.
* From the PAUSE branch on, Lean 4.36.0 reads the PAUSE enable before the join
  point of the LPAD and U-type conditions.
* The four proof helpers `encdec_backwards._proof_1` to `_proof_4` have
  reversed numbers. P5t found the same pairs (1 and 4, 2 and 3).

Of the declarations named `encdec_backwards` or `encdec_backwards.*`, the P5a
dumps differ only in `encdec_backwards` and the four helpers. The 112
matchers `encdec_backwards.match_*` in the dumps have identical dumps on both
sides.

## What the kernel checked

### Both Lean versions, each with its own compiled constants

[DecodeNative.lean](../../../profiles/add/transportCases/Decode/DecodeNative.lean)
runs unchanged in the P5a base project (Lean 4.29.0) and the P5a target
project (Lean 4.36.0). It imports the reviewed
[P5b lemmas](../../../profiles/add/decode/P5b.lean), which the runner compiles
for each version in its temporary directory. Each run proves these
statements about the constants that its Lean version compiled.

```lean
def decodeTerm (d i j : BitVec 5) : SailM instruction :=
  if d = 0 ∧ i = 0 ∧ j = 2 then pure (.NTL .NTL_P1)
  else if d = 0 ∧ i = 0 ∧ j = 3 then pure (.NTL .NTL_PALL)
  else if d = 0 ∧ i = 0 ∧ j = 4 then pure (.NTL .NTL_S1)
  else if d = 0 ∧ i = 0 ∧ j = 5 then pure (.NTL .NTL_ALL)
  else currentlyEnabled .Ext_Zicfilp >>= fun _ =>
    pure (.RTYPE (.Regidx j, .Regidx i, .Regidx d, .ADD))
```

| Theorem | Statement |
|---|---|
| `decode_term` | For all `d`, `i` and `j`: `encdec_backwards (encode 0 d i j) = decodeTerm d i j`. This is an equality of free-monad terms with no state premise. |
| `decode_word_term` | For every `w` with `w &&& 0xfe00707f = 0x33`: `encdec_backwards w = decodeTerm w[11:7] w[19:15] w[24:20]`. |
| `decodeTerm_run` | With the P5b premises (privilege Machine, `mseccfg` present), the interpreter gives `.ok (addResult d i j) s`. `addResult` is the P5b result. |
| `decode_word_run` | The same interpreter result for `encdec_backwards w` on every P0 word. |

`decodeTerm` keeps each field: `rd`, `rs1` and `rs2` of the ADD are the
indices `d`, `i` and `j` of the word, and each hint field triple gives its own
NTL hint. It also keeps the effect of the decoder: outside the hints, the LPAD
condition reads the Zicfilp enable (the privilege and `mseccfg`) and ignores
the value. The hints read no register.

The proof is one tactic, `decode_walk`. It steps through the chain. Each step
applies a lemma (`miss`, `hit`, `read`, `iteFalse`, `pauseStep`, or the
Lean 4.36.0 forms `missIf` and `hitIf`) and proves the branch condition with
the P5b `fields` lemmas. A step fails unless the condition has the expected
value. The whole file takes less than 10 seconds on each version.

### The Lean 4.29.0 term against the Lean 4.36.0 term

[Decode.lean](../../../profiles/add/transportCases/Decode/Decode.lean) runs in
the target project. It does these steps.

1. It pairs each base proof helper with the one target helper whose statement
   equals the rebuilt base statement. The result is 1 and 4, 2 and 3. Without
   these pairs, the kernel rejects the rebuilt base term: it expects a function
   at `encdec_backwards._proof_1`.
2. It checks that the target dump of `encdec_backwards` equals the target
   environment constant under the dump rules. It rebuilds the base term from
   the base dump with the unpatched reader in `compat/lean/Transport.lean` and
   the helper pairs. The base header and type equal the target header and
   type. The values differ.
3. It proves `base_decode_term` for the rebuilt base term with the same
   `decode_walk`. So `transport_word`: for every P0 word `w`,
   `Base.encdec_backwards w = encdec_backwards w`. The base term also
   satisfies `decode_word_run`.
4. It follows the base dump from `encdec_backwards`. It does not follow proof
   terms.

| Closure | Count |
|---|---|
| Model declarations in the base dump | 2330 |
| Identical model dumps | 2223 |
| Renamed proof helpers, paired by statement | 4 |
| Changed model dependencies, equal by `rfl` in the target kernel | 99 |
| Changed model dependencies, OPEN here | `architecture`, `check_stateen_bit._mutual`, `read_senvcfg` |
| Target-only model dependencies | `Sail.ArchSem.FreeM.bind._f`, `Sail.ArchSem.PreSail.instMonadExceptOfErrorPreSailM.tryCatch._f` |
| Toolchain, base side | 58 of 548 entries differ or are absent in the target dump |
| Toolchain, target side | 184 of 708 entries differ or are absent in the base dump |

The three OPEN dependencies are the subjects of the separate P5tConfig
(`architecture`, `read_senvcfg`) and P5tEnable (`check_stateen_bit._mutual`)
results. This task does not import those proofs.

### The unrestricted comparison

This is a separate result. It is not part of the P0 claim.

| Check | Outcome |
|---|---|
| Bare reflexivity proof with the P5t kernel budget | Declaration type mismatch, as in P5t |
| First difference of the two terms | 1 place: a `bind` against a `let` (the first join point) |
| After every `let` is inlined and 392 binds of an `if` are moved into its arms | 2 places: a matcher application of `encdec_backwards.match_223` against a lambda, and the `BEq` instance of one `BitVec` comparison (`instBEqOfDecidableEq` against `Std.PreorderPackage.toBEq`) |
| Proof for every 32-bit word | None. OPEN |

The second row and the third row are a diagnostic. They count places by
structural hash and do not prove anything. They show that the differences
are of the kinds above. The `BEq` instance comes from the Lean 4.36.0 library.
No theorem here says that the two instances agree, and no theorem says that
the unrestricted terms are equal.

A note for later work, not evidence: in scratch trials outside the runner,
`rfl` showed the two `BEq` instances equal. A `simp` step with a
bind-of-`if` lemma, applied once at each place, left only the two places
above, but the kernel rejected the final reflexivity step. So the matcher
place is the open question. These trials are not in the runner and are not
part of this result.

### Faults

The listed fault changes an operand index in a decoder branch.
`swapAddSources` changes the actual compiled term. It finds the one
`RTYPE (rs2, rs1, rd, ADD)` in the term and exchanges the two source fields.
The runner requires exactly one site. The same change is made to each native
term (`Fault.swapped`) and to the rebuilt base term (`Base.swapped`). ADD is
commutative. So the faulty instruction reads the same two registers and gives
the same sum. A comparison of results alone can miss this fault. The term
relation does not.

| Check | Statement | Versions |
|---|---|---|
| `fault_term`, `base_fault_term` | The faulty term gives `swappedTerm`, with `RTYPE (i, j, d, ADD)` outside the hints. | Both native terms, base term |
| `fault_rejected`, `base_fault_rejected` | For every P0 word outside the hints with `i ≠ j`, the faulty term differs from the target `encdec_backwards`. The interpreter shows the exchanged fields. | Both, base |
| `fault_rejected_add`, `base_fault_rejected_add` | The same for `add x1, x2, x3`. | Both, base |
| `fault_control`, `base_fault_control` | On the hint words and on every word with `i = j`, the faulty term equals the model. So the rejection comes only from the exchanged sources. | Both, base |

The runner also mutates the statement. It changes one line of `decodeTerm` in
a copy of `DecodeNative.lean`. On each version, the first error must be a proof
failure inside `decode_term`, the theorem about the actual compiled decoder.
The [runner follow-up](#runner-follow-up) gives the full rule.

| Mutant of `decodeTerm` | Rejection |
|---|---|
| Exchanged `rs1` and `rs2` in the ADD | `decode_walk` fails at the ADD branch |
| `rd` in place of `rs1` | `decode_walk` fails at the ADD branch |
| `NTL.PALL` for the field triple of `NTL.P1` | `decode_walk` fails at the NTL branch |
| No Zicfilp read before the ADD | `decode_walk` fails at the LPAD branch |

The runner rejects a report without each `REJECTED` line, and a rebuild that
takes the target dump as the base.

### Axioms and support

The model constant `encdec_backwards` depends on the external operation
`sys_enable_experimental_extensions` through `hartSupports`. P5a records the
same axiom for `ext_decode`. Every theorem here mentions `encdec_backwards`,
so `#print axioms` lists `propext`, `Classical.choice`, `Quot.sound` and
`sys_enable_experimental_extensions`. The audit rejects any other axiom,
including `sorryAx`. For each theorem it also lists the axioms that the proof
adds to those of the constants in its statement. That list is empty for every
theorem. The changed model dependencies that close by `rfl` use no axiom other
than these. Each report lists the support declarations from `SpinalLean.Riscv`
that a proof uses: `freeM_bind_assoc` and the `LawfulMonad` instance for
`FreeM`, and for the interpreter statements `State`, `run`, `run_bind`,
`run_bind_ok` and `liftM_bind`. The
[support library](../../../riscv/SpinalLeanRiscv/Execution.lean) proves them.
P5a builds it with the reviewed support patch on both versions.

`#print axioms` in Decode.lean gives:

```text
'SpinalLean.Add.Decode.transport_word' depends on axioms: [propext,
 sys_enable_experimental_extensions,
 Classical.choice,
 Quot.sound]
'SpinalLean.Add.Decode.base_fault_rejected' depends on axioms: [propext,
 sys_enable_experimental_extensions,
 Classical.choice,
 Quot.sound]
```

## Reproduction

Use Bash at the fork root with the [P5a prerequisites](../P5a/review.md#reproduce)
and Python 3.11 or later. There is no random seed.

```sh
set -e
base=c4689bdb94d8bced4f44c31e8754bc49ac9adf7a
d=SpinalLean/profiles/add
python3 -B scripts/spinallean_tasks.py show P5tDecode
scripts/with-lock.sh boom "$d/import/run.sh"
scripts/with-lock.sh boom "$d/transportCases/Decode/check.sh"
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope P5tDecode --base "$base"
git diff --check "$base"
```

The [runner](../../../profiles/add/transportCases/Decode/check.sh) runs the P5a
import check and hashes both model dumps again. It compiles P5b for each
version, runs `DecodeNative.lean` with Lean 4.29.0, compiles it with
Lean 4.36.0 and runs `Decode.lean`. Each of the three reports must equal its
expected file line by line:
[expected-base.txt](../../../profiles/add/transportCases/Decode/expected-base.txt),
[expected-target.txt](../../../profiles/add/transportCases/Decode/expected-target.txt)
and [expected.txt](../../../profiles/add/transportCases/Decode/expected.txt).
The two native reports must agree on every line except the `AXIOMS` lines. In
this run they agree on every line. The runner writes only to a temporary
directory, which it removes on exit. It does not change the P5a projects. The
private `SpinalLean/profiles/add/import/.build` holds the P5a projects. Remove
it after all dependent jobs stop.

The runner ends with:

```text
REJECTED target mutant without the Zicfilp read: decode_term fails at line 151
PASS P5tDecode local transport of encdec_backwards on every P0 word, controls rejected
OPEN P5tDecode unrestricted transport of encdec_backwards and full transport: see the UNRESTRICTED lines and the toolchain constants
```

## Local evidence

These facts come from one local run on 2026-12-23. They are not portable
evidence.

- Platform: macOS on arm64 (`Darwin arm64`).
- Base Lean 4.29.0, commit `98dc76e3c0a9b856c9b98726b713fb04fab16740`.
  Target Lean 4.36.0, commit `611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9`.
- SHA-256 of the P5a dumps that the runner read. The runner checks the
  `model.txt` values against the P5a summary.

  | Dump | SHA-256 |
  |------|---------|
  | base `model.txt` | `2e6a2bf46631e52718703354416c353342ae20736386ca9539904353a0926864` |
  | base `core.txt` | `a0b1a179411b7c5a8fb0835bfe11c382162d3f1e98a4b55faa858049bbb4c9b5` |
  | target `model.txt` | `11f2577c5e2c761851d4663f40251e9b3627114ff0d7e6c213e78a8a205f685e` |
  | target `core.txt` | `bedaacc29776d7a237a3e4ef0e30009bfd709826178ff915f27f3c9f08a0cf84` |

- `import/run.sh` took 24 min 1 s (real) under the `boom` lock and exited 0.
- The final locked `transportCases/Decode/check.sh` took 1 min 34 s (real)
  after about 1 h 50 min in the lock queue, and exited 0.
- The first locked run failed in the target-dump-as-base control. The
  plain-name kernel trial ran before the value check and threw first. The
  shell also had no `die`, because the runner did not source
  `compat/checks.sh`. The fix moved the plain-name trial after the value check
  and sourced `compat/checks.sh`. The report lines did not change. Only their
  order changed, so `expected.txt` was written again. A second locked run
  stopped in the queue at a 2 h harness limit and did not run.
- Each mutant fails inside `decode_term` on both versions. The runner rejects
  a mutant failure that reports heartbeats, maximum recursion depth, a
  deterministic timeout or a stack overflow.
- The P5a projects in `SpinalLean/profiles/add/import/.build` used 7.1 GB.
  They were removed after the runs.

## Limits

- The transport is local. Model names in the rebuilt base term refer to the
  target constants, and the target kernel and library check the proofs. The
  three OPEN model dependencies and the changed toolchain declarations are not
  compared here, so full transport stays OPEN.
- The relation covers P0 words only. The unrestricted comparison is OPEN. Its
  diagnostic counts places by structural hash and proves nothing.
- `DecodeNative.lean` gives the same statement text on both versions. Each
  version elaborates it with its own library. No theorem connects the two
  elaborated statements. The transport theorem connects the terms only in the
  target kernel.
- `decodeTerm` keeps the Zicfilp read as the term
  `currentlyEnabled .Ext_Zicfilp`. The interpreter statements need the P5b
  premises. A missing privilege or `mseccfg` register is not described here.
- The fault is one mutation, at the ADD branch. Other branches are not
  mutated. The statement mutants change `decodeTerm`, not the model.
- P5b `encode`, `fields`, `reconstruct`, `reg` and `addResult` are reused
  unchanged. This task does not review them again.
- The result covers only `encdec_backwards`. The other P5t entries stay open.
  This result does not expand the processor claim and approves no export.

## Integration

The reviewed commit `2a2e6f1f6` (base `c4689bdb9`) was merged with
`--no-ff` as `56e3daa81f1857ac55c3476053803124a16e2100` on `a6da36b5d`.
The diff from `a6da36b5d` to the merge is byte-identical to the reviewed
diff from `c4689bdb9` to `2a2e6f1f6`. No file under `import/`, `decode/` or
`compat/` changed between `c4689bdb9` and `a6da36b5d`. Before the records
commit, a fetch showed that `origin/spinallean` was `a6da36b5d` and contained
`8f95b549c`, so the merge is a fast-forward of `origin`.

An independent review accepted the change. It replayed both kernels from a
clean import. It also rejected extra mutations of the operand fields in the
dumps and swaps of the hint cases.

The integrator ran a clean replay on a `git archive` of the merge (tree
`9446b21ad`), in a directory that is not below a Git checkout, under
`scripts/with-lock.sh boom` with `spinal-boom/env.sh`:

- `import/run.sh` exited 0 in 10 min 35 s. The P5a dump hashes equal the
  values in [Local evidence](#local-evidence).
- `transportCases/Decode/check.sh` exited 0 in 1 min 25 s. It printed the
  `PASS` and `OPEN` lines above and 31 `REJECTED` lines. Each of the eight
  statement mutants fails inside `decode_term` on its version. The axiom
  lines list only the Lean foundations and the model axiom
  `sys_enable_experimental_extensions`, which P5a already records.

Smoke on Python 3.15.2 and 3.11.18, the planner check and `git diff --check`
passed on the records tree, which contains the merge. Logs are in the workspace
directory `.spinallean-paused-20261216/evidence/p5tdecode-merged/`. They are
not in this fork.

The result is LOCAL. Full transport and the unrestricted comparison stay
OPEN. The integrator did not change the [P5t ledger](../P5t/review.md),
`results.tsv`, `work.tsv`, a pin or the trust base. The [limits](#limits)
still apply.

## Runner follow-up

This change is not a new proof. It changes only the shell logic of the
mutant control in [check.sh](../../../profiles/add/transportCases/Decode/check.sh)
and in the [Enable runner](../P5tEnable/review.md#shared-mutant-check). The
Lean sources, the expected reports, the pins, the
[completion registry](../../completed.json), the [P5t ledger](../P5t/review.md)
and the trust base are unchanged. No planner row covers it, so
`spinallean_tasks.py scope P5tDecode` reports `mutant.sh`, `Enable/check.sh`
and `test_runners.py` outside the P5tDecode paths.

### The gap

The [P5tEnable runner follow-up](../P5tEnable/review.md#runner-follow-up)
found it. The merged runner accepted a failed mutant if its first error was
inside `decode_term` and the output did not match the case-sensitive pattern
`heartbeats|maximum recursion depth|deterministic timeout|stack overflow`.
So five of the eight resource-limit messages of the pinned Lean 4.29.0 and
4.36.0 binaries counted as a rejection: `(kernel) deep recursion detected`,
`Stack overflow detected. Aborting.`, `(kernel) excessive memory consumption
detected`, `out of memory` and the `simp` step limit. The runner also did not
check the exit status, a crash, the kind of the first error, or the errors
after it.

These are synthetic results. The fake Lean of
[test_runners.py](../../../profiles/add/transportCases/test_runners.py)
prints each message. No real run is known to have hit one of them. See
[Merged runs](#merged-runs).

### The rule

The Decode and Enable runners now use the same check, `check_mutant` in
[mutant.sh](../../../profiles/add/transportCases/mutant.sh). A failed mutant
is a rejection only if all of these hold:

1. Lean exits with status 1. Any other status stops the run, for example 134
   (abort) or 137 (kill).
2. The output has none of the eight resource-limit messages. The match is not
   case sensitive.
3. The output has no crash sign (`PANIC`, `uncaught exception`, a signal
   message) and no line that starts with `error` without a position.
4. Every error is in the mutant file.
5. The first error is inside the theorem. Its message starts with
   ``Tactic `rfl` failed``, ``Tactic `rewrite` failed``, `Type mismatch` or
   `unsolved goals`.
6. The last error is the audit of the file: `<theorem> uses the axioms
   [sorryAx]`, with the name of the mutated theorem and no other axiom. Lean
   closes a theorem with `sorryAx` after its proof fails. But an explicit
   `sorry` in the proof gives the same audit line. So this line alone cannot
   show that the intended proof failed. It shows only that the audited
   theorem is the mutated theorem and that no other axiom entered it. Rule 5
   is necessary: the first error must be a proof failure inside the theorem.
   An explicit `sorry` gives `declaration uses 'sorry'`, which
   `warningAsError` makes an error. Rules 5 and 7 refuse it. No other error
   names axioms.
7. Each other error is one of the proof failures above or the linter
   message `This simp argument is unused:`, which `warningAsError` makes an
   error.

The REJECTED lines keep their text, and the line is that of the first error.

### Real mutant outputs

The kinds above come from real runs, not from the fake Lean. Under
`scripts/with-lock.sh boom` with `spinal-boom/env.sh`, on a `git archive` of
`a3e9546b7` that is not below a Git checkout, a clean `import/run.sh` exited 0
in 721 s. A probe then ran the six statement mutants of the two runners (four
of Decode, two of Enable) with each pinned Lean, 12 runs, and kept the full
output. The Decode and Enable sources and
runners of `a3e9546b7` are those of the merges `56e3daa81` and `86c050a62`
(`git diff` shows no change in the Lean files, the expected reports, `import/`,
`decode/` or `compat/`).

| Mutant | Lean | Exit | First error | Other errors |
|---|---|---|---|---|
| Decode, 4 mutants | 4.29.0, 4.36.0 | 1 | line 151 in `decode_term` (149 to 152): ``Tactic `rfl` failed``; on 4.29.0 the Zicfilp mutant gives `Type mismatch` | ``Tactic `rfl`/`rewrite` failed`` or `unsolved goals` in later theorems, then `SpinalLean.Add.Decode.decode_term uses the axioms [sorryAx]` |
| Enable stateenMask | both | 1 | line 51 in `check_stateen_bit_reads`: ``Tactic `rfl` failed`` | ``Tactic `rewrite` failed`` at line 408, then the audit of `check_stateen_bit_reads` |
| Enable maskValue | both | 1 | line 410 in `check_stateen_bit_run`: ``Tactic `rfl` failed`` | ``Tactic `rfl` failed`` and six `This simp argument is unused:`, then the audit of `check_stateen_bit_run` |

No output has a resource-limit message, a crash sign or an error without a
position. `check_mutant` accepts all 12 outputs, at the lines that the merged
logs record.

### Merged runs

The merged Decode replay
(`.spinallean-paused-20261216/evidence/p5tdecode-merged/decode-check.log`)
records eight `REJECTED` lines, all at line 151. The runner did not keep the
error text. So that log alone cannot show that the errors were proof
failures and not one of the five accepted limit messages. The probe ran the
same sources on the same pinned binaries and found proof failures at line 151
and no limit message. This agrees with genuine rejections in the merged run.
It is a new run, not a record of the old one.

### Red and green

`test_runners.py` runs the unchanged runners with a fake Lean. Each failure
kind runs on both runners.

| Test | Old runners (`a3e9546b7`) | New runners |
|---|---|---|
| Three real forms of a rejection pass, with the REJECTED controls | Enable fails: no control for its `expected.txt` | pass |
| A wrong P5a dump hash names its reason | pass | pass |
| A mutant that passes | pass | pass |
| First error outside the theorem, or an error in another file | both accept an error in another file after the first | pass |
| Eight limit messages, and a stack overflow with exit 134 | Decode accepts six | pass |
| Exit 2, 127, 134, 137 or 139; a crash sign; an error without a position | both accept all ten | pass |
| An error in the theorem, or a later error, that is not a proof failure | both accept all nine | pass |
| No audit line, an audit line of another theorem or with another axiom, an error after the audit | both accept all eleven | pass |
| A comparison that accepts any report for `expected.txt` | Enable accepts | pass |

The old runners fail 72 subtests in 7 of the 9 tests. The new runners pass
all 9 tests on Python 3.15.2 and 3.11.18.

### Locked replay

The runner commit is `6fc8b47e0`. The replay used a `git archive` of it in a
directory that is not below a Git checkout, under `scripts/with-lock.sh boom`,
after `source spinal-boom/env.sh`. On macOS arm64 on 2026-12-23, with Lean
4.29.0 (commit `98dc76e3c0a9b856c9b98726b713fb04fab16740`) and Lean 4.36.0
(commit `611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9`):

- A clean `import/run.sh` exited 0 in 613 s and printed
  `PASS P5a import inventory and negative controls only`. The model dumps are
  the P5a values in [Local evidence](#local-evidence).
- `transportCases/Decode/check.sh` exited 0 in 79 s. It printed the `PASS`
  and `OPEN` lines of [Reproduction](#reproduction) and 31 `REJECTED` lines,
  as in the merged replay. The eight genuine mutants fail at line 151.
- `transportCases/Enable/check.sh` exited 0 in 37 s. It printed 31
  `REJECTED` lines, one more than the replay of `2c3b68280`: the new
  transport-report control. The four genuine mutants fail at lines 51
  and 410.
- `transportCases/Config/check.sh` exited 0 in 17 s and printed its `PASS`
  and `OPEN` lines.
- A real resource limit through each changed runner, on each version. A copy
  of the runner has one mutant: `set_option maxHeartbeats 1 in` before the
  true theorem (before its doc comment for Decode). All four runs exit 1 with
  `FAIL: the heartbeats mutant hit a resource limit on base` or `on target`.
  The first error is inside the theorem:

  ```text
  DecodeNative.lean:150:29: error: (deterministic) timeout at `isDefEq`, maximum number of heartbeats (1) has been reached
  EnableNative.lean:49:53: error: (deterministic) timeout at `elaborator`, maximum number of heartbeats (1) has been reached
  ```

  The theorem is then missing, so the later errors include
  `Unknown identifier` and, in Decode, a `run_cmd` that stops on the `sorry`
  axiom. These are not proof failures, and no audit line names the theorem
  with `[sorryAx]`. So the other checks would also stop these runs. A first Decode attempt put the option after the doc comment. It
  also stopped with the resource-limit message, but it had a parse error too,
  so it is not used here.

The heartbeat limit is the only real resource limit that this replay
produced. The other seven limit messages and the abnormal exits are tested
only with the fake Lean.

### Checks and evidence

`python3 -B scripts/spinallean-smoke.py` passed on Python 3.15.2 and 3.11.18.
`git diff --check` from `49772d25b` passed. Logs, the probe and replay
scripts, the 12 probe outputs and the red and green test output are in the
workspace directory `.spinallean-paused-20261216/evidence/p5t-mutant-check/`.
They are not in this fork. The archives and their P5a imports were removed
after the jobs stopped.

The result stays LOCAL. Full transport and the unrestricted comparison stay
OPEN. An integrator who merges this change must replay the Decode and Enable
runners on the merged tree.

### Review follow-up

An independent review of `a110962e2` found a test gap. The first test of
`test_runners.py` checked the `REJECTED transport report without:` controls,
but not the `REJECTED base report without:` and `REJECTED target report
without:` controls. So a runner without its per-side control loop still
passed the test. The test now requires, for each case, the lines of
each control with the expected text, in the order base, target and
transport. Each line is `REJECTED <side> report without: ` followed by one
`REJECTED` line of `expected-base.txt`, `expected-target.txt` or
`expected.txt`. The counts are 2, 2 and 3 for Decode, 4, 4 and 1 for Enable,
and 5, 5 and 0 for Config. The runners, `mutant.sh`, the Lean sources and the
expected reports are unchanged. The [rule](#the-rule) now also says that the
audit line of rule 6 cannot show alone that the intended proof failed.

Disposable stubs removed one loop from a copy of each runner: the whole
per-side loop, its `base` pass, its `target` pass, or the transport loop. The
test of `a110962e2` failed only when the transport loop was removed. The new
test failed for all four stubs of each runner and passed on the unchanged
runners, on Python 3.15.2 and 3.11.18. All 9 tests pass on both versions. The
stubs and their output were in a temporary directory, removed after the runs.

The [red and green](#red-and-green) table and the [locked replay](#locked-replay)
above are the records of `6fc8b47e0` and stay as they were. A failed proof
and a disproved mutant stay different things. The [fault](#faults) checks
such as `fault_rejected` prove that the faulty term differs from the model.
A statement mutant shows only that the proof of `decode_term` fails on each
version. It is not a proof that the mutated statement is false.

### Runner integration

The runner follow-up `2b09feaec` (base `49772d25b`; commits `2c3b68280`,
`a3e9546b7`, `6fc8b47e0`, `a110962e2` and `2b09feaec`) was merged with
`--no-ff` as `dab9256c6e002a79fdeed6dfe90dc5d4c29e28c3` on `d7778965f`. The
diff from `d7778965f` to the merge is byte-identical to the reviewed diff
from `49772d25b` to `2b09feaec`. No file of that diff changed between
`49772d25b` and `d7778965f`. Independent reviews covered `a3e9546b7` and
`a110962e2`. The review of `a110962e2` found the test gap that `2b09feaec`
closes, and an independent review accepted `2b09feaec`.

Scope. `spinallean_tasks.py --base d7778965f scope` exits 1 for each of
P5tDecode, P5tEnable and P5tConfig. Together the three rows cover each
runner and each `review.md`. No planner row covers the shared
`transportCases/mutant.sh` and `transportCases/test_runners.py`. Mahir, the
maintainer, explicitly approved this scope exception and the merge on
24 December 2026. No registry entry changes.

The integrator ran these checks on a `git archive` of the merge (tree
`fea2b6444`), in a directory that is not below a Git checkout:

- `python3 -B scripts/spinallean-smoke.py`, the planner check (190 tasks, 75
  closed, 41 ready), the 25 compat unit tests and
  `python3 -m unittest discover -s SpinalLean/profiles/add/transportCases`
  (9 of 9) passed on Python 3.11.18 and 3.15.2. `git diff --check` from
  `d7778965f` passed.
- Under `scripts/with-lock.sh boom` with `spinal-boom/env.sh`, a clean
  `import/run.sh` exited 0 in 705 s. `Decode/check.sh` (98 s),
  `Enable/check.sh` (67 s) and `Config/check.sh` (19 s) each exited 0. They
  printed 31, 31 and 29 `REJECTED` lines, with 7, 9 and 10 report controls.
  The statement mutants fail at line 151 in `decode_term`, and at lines 51
  and 410 in the two Enable theorems, on both versions. Every `PASS`,
  `LOCAL`, `OPEN`, `UNRESTRICTED` and `REJECTED` line equals the locked
  replay of `6fc8b47e0`.

The results stay LOCAL. The unrestricted comparison and full transport stay
OPEN. The pins, the P5t ledger, the trust base, `completed.json` and the
P5roots hold are unchanged. The logs are in the workspace directory
`.spinallean-paused-20261216/evidence/p5t-runner-merged/`.
