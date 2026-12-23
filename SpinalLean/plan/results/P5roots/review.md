# P5roots: which P5t changes affect the selected P0 computation

Base `c4689bdb94d8bced4f44c31e8754bc49ac9adf7a`. The change adds
[the roots case](../../../profiles/add/transportCases/roots/) and this result
directory. It does not change the [P5t ledger](../P5t/review.md), the
[result table](../../../profiles/add/transport/results.tsv), the
[work table](../../../profiles/add/transport/work.tsv) or any other row.
It adds no axiom, export or trust root.

**Result.** All 727 P5t ledger entries are classified: 17 SELECTED, 710
BYPASSED and 0 OUTSIDE. The closure of `obs` also gives 97 LIBRARY rows.

* SELECTED: 17 entries are in the closure of `obs` on one version or both.
  Each is PROVED in the Lean 4.36.0 kernel and in the Lean 4.29.0 kernel, and
  in each kernel `observable_transport` holds. This status is conditional on
  the 97 LIBRARY assumptions, because each kernel reads the other version's
  terms with its own library. The 17 entries do not all have the same
  evidence. Ten have a pointwise equality with the kernel's own constant in
  both kernels. Seven have no counterpart on one version and have narrower
  evidence there. [The SELECTED evidence](#the-selected-evidence) gives the
  details.
* BYPASSED: 710 entries, which include all 88 OPEN entries of P5t, are in
  the closure of `obsP0` and not in the closure of `obs`. On each Lean
  version, `p0_sel` proves that the native `obsP0` equals the `obs` of the
  same version on the P0 domain. So the P0 result on the two pins needs no
  paired equality of these entries across the versions. This result does not
  claim that these entries are unreachable, that they have no effect on
  execution, that they can be replaced by arbitrary terms, or any other
  property of their domain. NOT_RELIED depends only on `p0_sel` on both
  versions and on identical statements. It does not depend on
  `observable_transport`.
* No entry is outside both closures.

This result approves no new assumption, axiom or export. Full transport of
the toolchain stays OPEN.

**Use in V2.** V2 must require machine privilege, a defined `mseccfg` and
the result `Retire_Success` before it uses the result after `tick_pc`. A
swap of `NTL_P1` and `NTL_PALL` in the selected computation leaves the
observations unchanged, because each hint gives `Retire_Success ()` with no
state change. So equal observations do not show distinct decoder identities.
Distinct decoder identities need separate evidence, such as the
[P5j audit](../P5j/review.md#checks).

## Goal and fault

The goal from `show P5roots`: for the selected P0 computation, classify which
changes affect its observable result. Require proof at both pins or keep the
entry open. Include the library assumptions and specialization links.

The fault: treat an unused instruction in a sample as unreachable for all
inputs.

## The selected P0 computation

[RootsNative.lean](../../../profiles/add/transportCases/roots/RootsNative.lean)
defines these terms. The file runs unchanged on both Lean versions, each with
its own P5a project and its own P5u, P5b, P5d and P5j modules.

| Name | Term |
|---|---|
| `retire r` | `tick_pc () >>= fun _ => pure r` |
| `p0 w` | `(ext_decode w >>= fun x => P5a.preparePC >>= fun _ => execute x) >>= retire` |
| `obsP0 w s` | `run (p0 w) s` |
| `sel d i j` | `(P5a.preparePC >>= fun _ => P5j.selected d i j) >>= retire` |
| `obs d i j s` | `run (sel d i j) s` |

`run` is the pinned sequential interpreter. Its result holds the value or the
error, and the final state. This is the observable result. The
[P0 boundary](../../../profiles/add/README.md#reference-boundary) runs
`tick_pc ()` after normal success. Here `retire` runs it after every result,
so the result contains at least what P0 observes. V2 must still require
machine privilege, a defined `mseccfg` and `Retire_Success` before it uses
the result after `tick_pc`.

`p0_sel` is the main statement. Take any state `s` with machine privilege and
a defined `mseccfg`, and any word `w` with `w &&& 0xfe00707f = 0x33`. Then
`obsP0 w s = obs w[11:7] w[19:15] w[24:20] s`. The proof applies the generic
lemma `compose_run` to the P5j theorem `original_word`. `p0_sel_open` gives
the same statement for every assignment of the 73 external operations. It
applies `compose_run` to `open_word`.

## Classification rule

[Roots.lean](../../../profiles/add/transportCases/roots/Roots.lean) computes
two closures in the dumps of both versions. Proof terms are not followed.

* `S` is the closure of `obs`. It contains the nextPC setup, `P5j.selected`,
  `execute_RTYPE`, `execute_NTL`, `tick_pc` and the interpreter.
* `R` is the closure of `obsP0`. The run requires that `R` contains
  `ext_decode`, `execute` and `encdec_backwards` on both versions, and that
  `S` contains none of them.

[classify.py](../../../profiles/add/transportCases/roots/classify.py) then
gives each ledger entry one class. The tracked table is
[classification.tsv](../../../profiles/add/transportCases/roots/classification.tsv).

| Class | Rule | Status | Count |
|---|---|---|---:|
| SELECTED | In `S` on one version or both. The change can affect the observable result. | PROVED only if each kernel proves it, otherwise OPEN. PROVED is conditional on the LIBRARY rows. | 17 PROVED |
| BYPASSED | In `R`, not in `S`. On each version, `p0_sel` proves `obsP0 = obs` for the terms of that version on the P0 domain. | NOT_RELIED only if `p0_sel` holds on both versions and the two statements are identical, otherwise OPEN. It does not depend on `observable_transport`. | 710 NOT_RELIED |
| OUTSIDE | In neither closure | NOT_REACHED | 0 |
| LIBRARY | A changed toolchain name in `S` | ASSUMED, always | 97 |

No sample of P0 words decides a class. Only the two closures and the
theorems do.

### The SELECTED evidence

The evidence column of `classification.tsv` gives the evidence of each
kernel. The 17 SELECTED entries are in three groups.

| Entries | Lean 4.36.0 kernel | Lean 4.29.0 kernel |
|---|---|---|
| Ten on both versions: `execute_RTYPE`, `reg_name_forwards`, `tick_pc`, `wX`, `xreg_write_callback`, `FreeM.bind`, `FreeM.liftM`, `interpretInstructionEffect`, `readBytes` and the `tryCatch` of `instMonadExceptOfErrorPreSailM` | The rebuilt Lean 4.29.0 term equals the own constant, and its `Deep` copy equals the own constant | The rebuilt Lean 4.36.0 term equals the own constant, and its `Deep` copy equals the own constant |
| Four helpers only on Lean 4.36.0: `FreeM.bind._f`, `FreeM.liftM._f`, `tryCatch._f` and `readBytes._f` | No counterpart to rebuild. Only `observable_transport` covers them. | The Lean 4.36.0 term is rebuilt with its affected dependencies proved. There is no own constant to compare with. |
| `readBytes._proof_1` and `_proof_2`, only on Lean 4.29.0 in the ledger | The rebuilt Lean 4.29.0 statement is proved by the theorem of the same name in this kernel's environment | No counterpart. Only `observable_transport` covers them. |
| `readBytes._proof_3`, only on Lean 4.36.0 in the ledger | No counterpart. Only `observable_transport` covers it. | The rebuilt Lean 4.36.0 statement is proved by the theorem of the same name in this kernel's environment |

For the ten, `execute_RTYPE` is equal by a case split and the monad laws,
pointwise, and then by function extensionality. The other nine are equal by
`rfl`. The four helpers have no equality to a constant of the other version:
one kernel only rebuilds them, and the other kernel only has the observable
equality `observable_transport`. For the three proof constants, the evidence
is a proof of the statement, not an equality of proof terms. The other kernel
again has only `observable_transport`.

### The BYPASSED entries

The 710 BYPASSED entries include the 88 OPEN entries of P5t. Four of them are
the decoder dependencies `architecture`, `check_stateen_bit._mutual`,
`encdec_backwards` and `read_senvcfg`. Their status NOT_RELIED says only that
the P0 result on the two pins needs no paired equality of them, because
`p0_sel` gives `obsP0 = obs` on each version. It says nothing about their
reachability or their effect on other computations. This result does not use
the P5tConfig or P5tEnable proofs, and it does not depend on P5tDecode or P5e.

## What the kernel checked

### On each Lean version

`RootsNative.lean` gives the same report on both versions. The runner
compares each report with
[expected-base.txt](../../../profiles/add/transportCases/roots/expected-base.txt)
and
[expected-target.txt](../../../profiles/add/transportCases/roots/expected-target.txt).

| Theorem | Axioms | Specialization links |
|---|---|---|
| `compose_run` | the three foundations | none |
| `p0_sel_open` | the three foundations | none |
| `p0_sel` | the three foundations and the 73 external operations of `execute` | `Add.Specialize...execute`, `Add.Specialize...ext_decode` |
| `obs` (definition) | the three foundations | none |

The report checks that the external axioms of `p0_sel` are exactly those of
`execute`. They come in only through `original_word`, which rewrites with the
two P5u specialization links. `obs` and its closure use no external
operation. This approves no axiom.

### Lean 4.29.0 terms in the Lean 4.36.0 kernel, and the reverse

The runner dumps `obs`, `obsP0`, `p0_sel` and the two sample observables on
each version with the unpatched `compat/lean/Dump.lean`. `Roots.lean` then
runs twice: in the Lean 4.36.0 kernel with the Lean 4.29.0 dump, and in the
Lean 4.29.0 kernel with the Lean 4.36.0 dump. Each run does these steps.

1. Each model block of both P5roots dumps must equal the P5a block of the same
   version byte for byte: 5925 and 5934 blocks. The kernel's own dump must
   equal its environment on every name that `obs` reaches.
2. The two dumps of the statement of `p0_sel` must be identical.
3. A model or local declaration in the other version's closure of `obs` is
   affected if it changed or uses an affected declaration. A toolchain name
   that the kernel lacks is also rebuilt.
4. For each affected definition, dependencies first, the run rebuilds a
   `Deep` copy of the other version's term. Affected names in it refer to
   their `Deep` copies. The run proves `Deep.c = c` for the kernel's own
   constant `c`. It uses the P5t method on the term with the kernel's
   constants, `rfl` or the monad laws, and then rewrites the affected
   dependencies. A proof constant gets the other version's statement, proved
   by the kernel's theorem or proved again.
5. The last definition is `obs`. `observable_transport : Deep.obs = obs`.

| Kernel | Rebuilt closure of `obs` | Changed | Affected | Proved | Open |
|---|---:|---:|---:|---:|---|
| Lean 4.36.0 | 1219 names of Lean 4.29.0 | 12 | 27 | 27 | none |
| Lean 4.29.0 | 1239 names of Lean 4.36.0 | 15 | 59 | 54 | `Decidable.intro`, `Decidable.reflects_decide`, `Bool.decEq._proof_1`, `Nat.decEq._proof_1`, `Nat.decLe._proof_1` |

In both kernels `observable_transport` depends only on `propext`,
`Classical.choice` and `Quot.sound`. In the Lean 4.29.0 kernel, five toolchain
declarations of Lean 4.36.0 cannot be rebuilt. `Decidable.intro` is a
constructor of the changed inductive type `Decidable`. The four theorems
state facts about the new `Decidable`. No rebuilt definition on the path to
`obs` uses them, so `observable_transport` holds without them.

`execute_RTYPE` needs a case split on the operation and the monad laws in
each kernel, as in P5t. Every other changed model definition in `S` is equal
by `rfl`. `P5j.selected`, `sel` and `obs` need a rewrite with the
`execute_RTYPE` equality. The kernel then checks the rest by reflexivity.

### Library assumptions

A rebuilt term refers to the kernel's own toolchain constants. So each run
reads the other version's terms with the kernel's library. Each changed
toolchain name in `S` is a LIBRARY row. The evidence column gives a local
check in each kernel. `LOCAL_RFL` means that the other version's term,
read with this library, equals this constant by `rfl`. This is no proof of
the library. Examples:

* `Decidable` is a changed inductive type. `Decidable.isTrue` and
  `Decidable.isFalse` are constructors in Lean 4.29.0 and definitions in Lean
  4.36.0. Lean 4.36.0 adds the constructor `Decidable.intro`.
* `Decidable.decide`, `ite`, `dite`, `instDecidableAnd`, `BitVec.decEq`,
  `Nat.decEq` and `instDecidableEqFin` stay open in at least one kernel.
* 26 definitions such as `Nat.add`, `List.length` and the `AssocList`
  helpers are `LOCAL_RFL` in both kernels.

The P5a compatibility support, the support patch, code generation and the
Sail sources are not compared here.

### Faults and controls

The listed fault is a classifier that takes the instructions of a sample as
the only reachable ones. `RootsNative.lean` defines both such computations
and the kernel refutes each on both Lean versions.

| Sample | Computation that it selects | Kernel refutation | Effect on the table |
|---|---|---|---|
| `add x1, x1, x2` (`0x002080b3`) | `execute_RTYPE` only, no hint | `sample_add_rejected : ¬ Composes ext_decode execute onlyAdd`. For `ntl.p1` the dispatch is an immediate result, and the ADD clause reads a register first. | Its closure lacks `execute_NTL` and the `ntl_type` constructors. None is a ledger entry. |
| `ntl.p1` (`0x00200033`) | `pure (execute_NTL .NTL_P1)` only | `sample_hint_rejected : ¬ Composes ext_decode execute onlyHint`, at the word `add x1, x1, x2` | 6 SELECTED entries would become BYPASSED: `execute_RTYPE`, `reg_name_forwards`, `wX`, `xreg_write_callback`, `tryCatch` and `tryCatch._f` |

`classify.py --controls` changes one input at a time. Each control must
change exactly the stated rows of the tracked table.

| Control | Rows that change |
|---|---|
| `p0_sel` missing on Lean 4.29.0, or on Lean 4.36.0 | all 710 BYPASSED rows become OPEN |
| different `p0_sel` statements | all 710 BYPASSED rows become OPEN |
| no proof in the Lean 4.29.0 kernel, or in the Lean 4.36.0 kernel | all 17 SELECTED rows become OPEN |
| `observable_transport` open in the Lean 4.36.0 kernel | the 5 entries that only Lean 4.36.0 has become OPEN |
| `observable_transport` open in the Lean 4.29.0 kernel | the 2 entries that only Lean 4.29.0 has become OPEN |
| no proof of `execute_RTYPE` in one kernel | that row becomes OPEN |
| the closure of either sample instead of `S` | as in the table above |

The runner also rejects a native report without each `REJECTED` line. It
rejects the Lean 4.36.0 dump in place of the Lean 4.29.0 terms: the run stops
because its model blocks differ from the P5a base dump.

## Reproduction

Use Bash at the fork root with the [P5a prerequisites](../P5a/review.md#reproduce)
and Python 3.11 or later. There is no random seed. A clean checkout needs
network access for the first import.

```sh
set -e
base=c4689bdb94d8bced4f44c31e8754bc49ac9adf7a
d=SpinalLean/profiles/add
python3 -B scripts/spinallean_tasks.py show P5roots
scripts/with-lock.sh boom "$d/import/run.sh"
scripts/with-lock.sh boom "$d/transportCases/roots/check.sh"
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope P5roots --base "$base"
git diff --check "$base"
```

The [runner](../../../profiles/add/transportCases/roots/check.sh) runs the
P5a import check and hashes both model dumps again. On each Lean version it
compiles P5u, P5b, P5d and P5j as the P5j runner does, then
`RootsNative.lean`, then the dump. It runs `Roots.lean` in each kernel and
`classify.py`. Each report must equal its expected file line by line, and
the new table must equal `classification.tsv` byte for byte. The runner ends
with:

```text
REJECTED the Lean 4.36.0 dump as the Lean 4.29.0 terms: its model blocks differ from the P5a base dump
PASS P5roots classification of the P5t ledger for the selected P0 computation, controls rejected
```

The runner writes to a temporary directory and removes it on exit. If
`P5ROOTS_TMP` names a directory, the runner keeps its outputs there. Like the
P5j runner, it compiles `P5b.lean` into the private P5a projects. Remove
`SpinalLean/profiles/add/import/.build` after all dependent jobs stop.

## Local evidence

The final run used macOS 27.2.1 on arm64, at base
`c4689bdb94d8bced4f44c31e8754bc49ac9adf7a` with the change uncommitted. It
ran under `scripts/with-lock.sh boom` on 2026-12-23 and ended at 03:00:14
local time. The job waited in the lock queue first, behind other jobs. The
runner itself took 1 min 34 s (user 1 min 13 s, sys 14 s), because the P5a
projects already held the compiled P5u, P5b, P5d and P5j modules from the
development runs. A first build of these modules takes longer. The runner
ended with the `PASS` line above and exit status 0.

The new table had SHA-256
`f4c908a695ba4918aab95fc17458491424fc0de708b758c6139b635165758c4f`. This is
the hash of the tracked `classification.tsv`. The development runs gave the
same table with Python 3.15.2 and Python 3.11.18.

Other checks on the same tree:

| Check | Result |
|---|---|
| `scripts/spinallean-smoke.py` with Python 3.15.2 and 3.11.18 | `Repository checks passed` |
| `spinallean_tasks.py check` | OK |
| `spinallean_tasks.py scope P5roots --base c4689bdb9...` | all changes in the declared paths |
| `git diff --check` | no output |

## Limits

- The classification covers the P0 domain of P5j: every word with
  `w &&& 0xfe00707f = 0x33` and every state with machine privilege and a
  defined `mseccfg`. It says nothing about other words or states.
- A BYPASSED entry is not proved equal across versions. On each version,
  `p0_sel` proves that `obsP0` equals the `obs` of that version on the P0
  domain, so the P0 result on the two pins needs no paired equality of the
  entry. This is no claim of unreachability, of no effect on execution, of
  free replacement or of any other property of its domain. P5 and V2 must not
  use the entry elsewhere without its own proof.
- Seven SELECTED entries have no counterpart on one version. There the
  evidence is a rebuilt term, a proved statement or only
  `observable_transport`, not an equality with a constant of the other
  version.
- `retire` runs `tick_pc ()` after every result. Before V2 uses the result
  after `tick_pc`, it must require machine privilege, a defined `mseccfg` and
  `Retire_Success`. V2 must also relate the PC and GPRs to the events.
- A swap of `NTL_P1` and `NTL_PALL` leaves the observations unchanged. Equal
  observations do not show distinct decoder identities. That needs separate
  evidence.
- Each kernel reads the other version's terms with its own library. The 97
  LIBRARY rows are assumptions, and SELECTED PROVED is conditional on them.
  This result approves none of them. A local `rfl` check of a library name is
  no proof that the two libraries agree.
- The connection between the two statements of `p0_sel` is the byte equality
  of their dumps and the kernel equality of `obs`. The two native proofs are
  separate. No single kernel checks both.
- The dump reader of `compat/lean/Transport.lean` and `Dump.lean` are trusted
  to print and read the kernel terms faithfully. The P5a import supplies the
  model dumps.
- This result approves no export, axiom, reference pin or checker change. It
  does not expand the processor claim.

## Integration

The reviewed commit `610db5c52` (base `c4689bdb9`) was merged with
`--no-ff` as `b68b68cffe95f3d96413ce4a7e0df420cdadbb42` on `aad7b0235`.
The diff from `aad7b0235` to the merge is byte-identical to the reviewed
diff from `c4689bdb9` to `610db5c52`. No file under `import/`, `compat/`,
`transport/` or the P5a, P5u, P5b, P5d and P5j inputs changed between
`c4689bdb9` and `aad7b0235`; the only new profile files are under
`transportCases/Decode/`, which this case does not use. Before the merge, a
fetch showed that `origin/spinallean` was `aad7b0235` and contained
`8f95b549c`, so the merge is a fast-forward of `origin`.

An independent adversarial review accepted the change after a clean replay
of both kernels, and a final recheck of the wording of this record. The
scope check of the reviewed checkout against `c4689bdb9` passed with the
base copy of the planner tool.

The integrator ran a clean replay on a `git archive` of the merge (tree
`3f8bcb221`), in a directory that is not below a Git checkout, under
`scripts/with-lock.sh boom` with `spinal-boom/env.sh`:

- `import/run.sh` exited 0 in 11 min. The P5a dump hashes equal those of
  the P5tDecode merged replay.
- `transportCases/roots/check.sh` exited 0 in 1 min 16 s, after the clean
  import. Both kernels gave `observable_transport` with only `propext`,
  `Classical.choice` and `Quot.sound`. The report gives 17 SELECTED PROVED,
  710 BYPASSED NOT_RELIED and 97 LIBRARY ASSUMED, and 28 `REJECTED` lines.
  It ends with the `PASS` line in [Reproduction](#reproduction). The new
  table has SHA-256
  `f4c908a695ba4918aab95fc17458491424fc0de708b758c6139b635165758c4f`, the
  hash of the tracked `classification.tsv`.
- In that table all 88 OPEN entries of P5t are BYPASSED. Seven of the 17
  SELECTED entries have the narrower evidence of
  [The SELECTED evidence](#the-selected-evidence).

Smoke on Python 3.15.2 and 3.11.18, the planner check and `git diff --check`
passed on the records tree, which contains the merge. Logs are in the
workspace directory `.spinallean-paused-20261216/evidence/p5roots-merged/`.
They are not in this fork.

The registration records accepted work, not a proof of P5. BYPASSED means
only that the P0 result on the two pins needs no paired equality of the
entry. The 97 LIBRARY rows are assumptions and are not approved. P5 must
refuse a claim that this result does not support. V2 must require machine
privilege, a defined `mseccfg` and `Retire_Success`. The integrator did not
change the [P5t ledger](../P5t/review.md), `results.tsv`, `work.tsv`, a pin
or the trust base. The [limits](#limits) still apply.
