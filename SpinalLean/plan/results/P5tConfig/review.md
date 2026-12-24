# P5tConfig: architecture and read_senvcfg on both Lean versions

Base `d1f17578ccd11cc92fb37f703e762a24970e7f98`. The change adds
[the Config case](../../../profiles/add/transportCases/Config/) and this
result directory. The [P5t ledger](../P5t/review.md) records both
`LeanRV64D.Functions.architecture` and `LeanRV64D.Functions.read_senvcfg`
as `OPEN NO_PROOF`. This task does not change the ledger or the
[work table](../../../profiles/add/transport/work.tsv). An integrator can
change the ledger after review.

**Result.** Local transport of both definitions is proved. Full transport
stays OPEN. The toolchain declarations in their closures are not compared.

## Goal and fault

The goal from `show P5tConfig`: check `architecture` and `read_senvcfg` for
all privileges, and keep the sequence of CSR reads and all missing-register
errors. The fault: read a hypervisor field unconditionally.

## What the kernel checked

The model uses the `Sail.ArchSem` free monad. A register read is an
`impure (regRead r)` node, so the term itself contains the sequence of reads.
The pinned sequential interpreter `SpinalLean.Riscv.run` turns a read of a
missing register into `.error .Unreachable s`. A read does not change the
state.

### Both Lean versions, each with its own compiled constants

[ConfigNative.lean](../../../profiles/add/transportCases/Config/ConfigNative.lean)
runs unchanged in the P5a base project (Lean 4.29.0) and the P5a target
project (Lean 4.36.0). Each run proves these statements about the constants
that its Lean version compiled.

| Theorem | Statement |
|---|---|
| `architecture_reads` | `architecture p = architectureReads p` for every privilege `p`. Machine reads `misa`, Supervisor and User read `mstatus`, VirtualSupervisor reads `hstatus`, VirtualUser reads `vsstatus`. Then `architecture_bits_backwards` decodes the field. |
| `read_senvcfg_reads` | `read_senvcfg () = readSenvcfgReads`. The reads are `senvcfg`, `menvcfg`, `senvcfg`, `cur_privilege`, then `henvcfg` only if `privLevel_is_virtual`. |
| `privLevel_is_virtual_values` | Only VirtualSupervisor and VirtualUser are virtual. |
| `architecture_run` | For every privilege and state, a missing register of that privilege gives `.error .Unreachable s`. Otherwise the result is the decode of the field. |
| `read_senvcfg_run` | For every state, a missing register that the term reads gives `.error .Unreachable s`. Otherwise the result is the computed `senvcfg` value. A missing `henvcfg` gives an error only for a virtual privilege. The statement nests the register checks in read order, but the result does not depend on that order: each missing register gives the same error, and a read does not change the state. Only `read_senvcfg_reads` fixes the order. |

The statements are equalities of free-monad terms or interpreter results
for all inputs. They have no premise that a register exists.

### The Lean 4.29.0 term against the Lean 4.36.0 term

[Config.lean](../../../profiles/add/transportCases/Config/Config.lean) runs in
the target project. It does these steps.

1. It checks that the target dump of each root equals the target environment
   constant under the dump rules. It rebuilds the base term from the base
   dump with the unpatched reader in `compat/lean/Transport.lean`. The base
   header and type equal the target header and type. The values differ.
2. It repeats the P5t trial. The bare reflexivity proof fails with a
   declaration type mismatch for both roots, as in P5t.
3. `architecture_transport : Base.architecture = architecture` and
   `read_senvcfg_transport : Base.read_senvcfg = read_senvcfg`. Lean 4.29.0
   binds the continuation after the `match` or the `if`. Lean 4.36.0 puts
   it in each branch through a `let`. For `architecture`, a case split on the
   privilege and `rfl` close each case. For `read_senvcfg`, `bind_assoc` and a
   case split on the result of `inVirtualPrivilege` close it.
4. It proves `architectureReads` and `readSenvcfgReads` for the rebuilt base
   terms directly, without the transport theorems.
5. It follows the base dump from each root. It does not follow proof terms.

| Root | Model closure | Changed model dependency | Toolchain closure |
|---|---|---|---|
| `architecture` | 460, 458 identical dumps | `Sail.ArchSem.FreeM.bind`, equal by `rfl` in the target kernel | 56 of 402 base entries differ or are absent in the target dump. 64 of 399 target entries differ or are absent in the base dump. |
| `read_senvcfg` | 455, 453 identical dumps | `Sail.ArchSem.FreeM.bind`, equal by `rfl` in the target kernel | 33 of 330 base entries differ or are absent. 44 of 337 target entries differ or are absent. |

The target closures also contain `Sail.ArchSem.FreeM.bind._f`, which only
the target has. The changed toolchain entries include `ite`, `dite`,
`Decidable`, `Decidable.isTrue`, `Bool.and` and the `Nat` arithmetic. They
stay OPEN.

### Faults

Each fault is a definition in `ConfigNative.lean`. A kernel-checked
inequality rejects it on both Lean versions.

| Fault | Rejection | Control |
|---|---|---|
| Read `henvcfg` for every privilege (the listed fault) | Machine privilege, no `henvcfg`: the model succeeds, the fault gives `Unreachable` | `faultUnconditionalHenvcfg_same_run`: same interpreter result whenever `henvcfg` exists |
| Read `hstatus` for every privilege | Machine privilege, `misa.MXL = 2`, no `hstatus`: the model returns `RV64`, the fault gives `Unreachable` | |
| Read `menvcfg` before `senvcfg` | The first read of the free-monad term differs | `faultReadOrder_same_run`: same interpreter result in every state |
| Omit the `henvcfg` read for a virtual privilege | VirtualSupervisor, no `henvcfg`: the model gives `Unreachable`, the fault succeeds | |
| VirtualUser reads `mstatus` instead of `vsstatus` | The first read differs | |

The two controls show the reason for each rejection. The interpreter cannot
see the read order, because every read error is the same and a read does not
change the state. The free-monad equalities keep the order.

The runner also rejects a report without each `REJECTED` line, on each
version. It also rejects a rebuild that takes the target dump as the base:
the base value then equals the target value, and Config.lean stops.

### Axioms and support

Every theorem uses only `propext`, `Classical.choice` and `Quot.sound`. The
runner rejects any other axiom, including `sorryAx`. No theorem uses one of
the 73 external operations. Each report lists the support declarations from
`SpinalLean.Riscv` that a proof uses: `State`, `run`, `run_bind`,
`liftM_bind`, and on Lean 4.29.0 and in the transport proofs
`freeM_bind_assoc` and the `LawfulMonad` instance for `FreeM`. The
[support library](../../../riscv/SpinalLeanRiscv/Execution.lean) proves them.
P5a builds it with the reviewed support patch on both versions.

`#print axioms` in Config.lean gives:

```text
'SpinalLean.Add.Config.architecture_transport' depends on axioms: [propext, Quot.sound]
'SpinalLean.Add.Config.read_senvcfg_transport' depends on axioms: [propext, Quot.sound]
'SpinalLean.Add.Config.faultUnconditionalHenvcfg_rejected' depends on axioms: [propext, Classical.choice, Quot.sound]
'SpinalLean.Add.Config.faultUnconditionalHstatus_rejected' depends on axioms: [propext, Classical.choice, Quot.sound]
'SpinalLean.Add.Config.faultReadOrder_rejected' depends on axioms: [propext, Quot.sound]
'SpinalLean.Add.Config.faultNoHenvcfg_rejected' depends on axioms: [propext, Classical.choice, Quot.sound]
'SpinalLean.Add.Config.faultVirtualUserRegister_rejected' depends on axioms: [propext]
```

## Reproduction

Use Bash at the fork root with the [P5a prerequisites](../P5a/review.md#reproduce)
and Python 3.11 or later. There is no random seed.

```sh
set -e
base=d1f17578ccd11cc92fb37f703e762a24970e7f98
d=SpinalLean/profiles/add
python3 -B scripts/spinallean_tasks.py show P5tConfig
scripts/with-lock.sh boom "$d/import/run.sh"
scripts/with-lock.sh boom "$d/transportCases/Config/check.sh"
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope P5tConfig --base "$base"
git diff --check "$base"
```

The [runner](../../../profiles/add/transportCases/Config/check.sh) runs the P5a
import check and hashes both model dumps again. It then runs
`ConfigNative.lean` with Lean 4.29.0, compiles it with Lean 4.36.0 and runs
`Config.lean`. Each of the three reports must equal its expected file line
by line:
[expected-base.txt](../../../profiles/add/transportCases/Config/expected-base.txt),
[expected-target.txt](../../../profiles/add/transportCases/Config/expected-target.txt)
and [expected.txt](../../../profiles/add/transportCases/Config/expected.txt).
The two native reports must agree on every line except the `AXIOMS` lines.
The runner writes only to a temporary directory, which it removes on exit.
The private `SpinalLean/profiles/add/import/.build` holds the P5a projects.
Remove it after all dependent jobs stop.

The runner ends with:

```text
REJECTED target dump as base: the base value is the target value
PASS P5tConfig local transport of architecture and read_senvcfg, controls rejected
OPEN P5tConfig full transport: toolchain constants and other P5t entries are not compared here
```

## Local evidence

On macOS arm64 I continued an interrupted P5a import in this checkout. The
earlier run had stopped in the base Lake build and had no dumps, so I ran
`import/run.sh` again under the lock. The installer verified both Lean
trees. The import check passed and matched the tracked summary.

| Lean | Commit | Model dump SHA-256 |
|---|---|---|
| 4.29.0 | `98dc76e3c0a9b856c9b98726b713fb04fab16740` | `2e6a2bf46631e52718703354416c353342ae20736386ca9539904353a0926864` |
| 4.36.0 | `611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9` | `11f2577c5e2c761851d4663f40251e9b3627114ff0d7e6c213e78a8a205f685e` |

The limits were a 131072 KiB thread stack, the default heartbeats for the
theorems, and the P5t kernel budget of 3,500,000 heartbeats for the
reflexivity trials. I ran the full runner once under the lock. Smaller
single-file trials ran outside the lock. Each used one Lean process of
about 1.5 GB for a few seconds.

## Limits

- The transport is local. Model names in the rebuilt base terms refer to the
  target constants, and the target kernel and library check the proofs.
  All model dependencies are identical except `FreeM.bind`, which is equal
  by `rfl`. The changed toolchain declarations are not compared, so full
  transport stays OPEN.
- `ConfigNative.lean` gives the same statement text on both versions. Each
  version elaborates it with its own library. No theorem connects the two
  elaborated statements. The transport theorems connect the terms only in
  the target kernel.
- The interpreter results depend on the support lemmas and on the pinned
  `lean-sail` interpreter. A missing register is the only read error.
  `architecture_bits_backwards` is unchanged. Its `internal_error` for the
  field value 0 is not restated here.
- The result covers only these two definitions. The other P5t entries,
  including `check_stateen_bit._mutual` and `encdec_backwards` in the
  `ext_decode` closure, stay open. This result does not expand the processor
  claim and approves no export.

## Integration

An independent Claude Opus 5.5 adversarial review accepted
`38c744b774857a2d70898a0b91f941fad1b9d04f`. The reviewer ran a fresh P5a
import and `check.sh` with Lean 4.29.0 and 4.36.0. All three reports
matched their expected files. The harness controls and the target dump as
base were rejected. The reviewer also reproduced additional faults.

The integrator confirmed that the diff from `d1f17578c` stays inside the
paths of `show P5tConfig`. Between `d1f17578c` and `c76ad189e`, main
changed no file of these paths and no file under `profiles`, `compat` or
`riscv`, so the inputs of `check.sh` are unchanged. The integrator merged
the commit with `--no-ff` as `5b5e5cf234b388ac70887d306e9c3e9671efed32` on
`c76ad189e`, with no conflict. Its Git tree is
`1c12ea88b3e742330b878e3dd28ce8abef1e9749`. The paths of `show P5tConfig`
in the merge are byte-identical to the reviewed commit. The integrator did
not repeat the Lean replay, because the inputs did not change. The
reviewer's run is the only independent replay.

The integrator corrected the `read_senvcfg_run` row above. The
interpreter result does not depend on the order of the reads, because every
missing register gives the same error and a read does not change the
state. Only the free-monad equalities `architecture_reads` and
`read_senvcfg_reads` fix the order. The Lean sources and expected reports
are unchanged.

The runs below used a `git archive` of main at
`5b5e5cf234b388ac70887d306e9c3e9671efed32`, in a directory that is not
below a Git checkout. That tree contains the B0, IP1, V10, IR7 and P5tConfig
merges and the text corrections at `c76ad189e`.

| Build | Scala | Tests | Passed | Failed |
|---|---|---|---:|---:|
| SpinalHDL 1.15.0 | 2.13.14 | all suites | 208 | 0 |
| This fork, no Git | 2.13.14 | all suites | 208 | 0 |
| SpinalHDL 1.15.0 | 2.12.18 | all suites | 208 | 0 |
| This fork, no Git | 2.12.18 | all suites | 208 | 0 |

Each run completed 28 suites and skipped no test. The 208 tests are the
207 tests of the N5m integration plus the IR7 PrioritySpec test. Each run
printed the IR7 mutant lines `part with a=1 b=1 c=0: Lean and RTL 0x95,
mutant 0xa9` and `part with a=1 b=1 c=1: Lean and RTL 0x9c, mutant 0xa8`.
Each run reported 768 and 2048 differing vectors for the two N5m capture
mutants. The B0 unit tests ran on the same archive with `B0_BORB` set to a
bare fetch of the pin: 36 of 36 passed on Python 3.15.2 and on Python
3.11.18.

Smoke, the planner check and `git diff --check` passed on the merged tree.
Logs and XML reports are in the workspace directory
`.spinallean-paused-20261216/evidence/b0-ip1-v10-ir7-p5tconfig-merged/`. They are not in this fork.

The result is LOCAL. It covers `architecture` and `read_senvcfg` only. The
target kernel and library check the transport proofs. Full transport stays
OPEN. The integrator did not change the [P5t ledger](../P5t/review.md),
`results.tsv`, `work.tsv` or the P5t counts. The [limits](#limits) still
apply.

## Runner follow-up

[check.sh](../../../profiles/add/transportCases/Config/check.sh) did not
source `compat/checks.sh`, so `die` was not defined. A failed check stopped
the run with `die: command not found` (exit 127) and without its message.
The runner now sources `compat/checks.sh`. Nothing else changes. Config has
no statement mutants, so the resource-limit fix of the
[Enable runner](../P5tEnable/review.md#runner-follow-up) does not apply.
The test, the commands and the locked replay are in that section.
