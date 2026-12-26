# P5roots: which P5t changes affect the selected P0 computation

Base `c4689bdb94d8bced4f44c31e8754bc49ac9adf7a`. The change adds
[the roots case](../../../profiles/add/transportCases/roots/) and this result
directory. It does not change the [P5t ledger](../P5t/review.md), the
[result table](../../../profiles/add/transport/results.tsv), the
[work table](../../../profiles/add/transport/work.tsv) or any other row.
It adds no axiom, export or trust root. A later correction on base
`48ee0c9764756523c177c092f50d455caf789069` changes only the roots case and
this record. [The correction](#correction-the-scope-of-the-library-rows)
gives its reason, its rule and its evidence. A later
[guard hardening](#guard-hardening) makes `classify.py` and `scope.py`
stricter about the guard facts. It changes no class, status or table byte.

**Result, as corrected on 24 December 2026.** All 727 P5t ledger entries are
classified: 17 SELECTED, 710 BYPASSED and 0 OUTSIDE. The wide closure of
`obs` gives 137 LIBRARY rows. The merged result `b68b68cff` gave 97 LIBRARY
rows. The correction adds 40 changed toolchain names that `obs` reaches only
through the constructors of inductive types. The counts 17, 710 and 0 do not
change.

* SELECTED: 17 entries are in the closure of `obs` on one version or both.
  Each is PROVED in the Lean 4.36.0 kernel and in the Lean 4.29.0 kernel, and
  in each kernel `observable_transport` holds. This status is conditional on
  the 137 LIBRARY assumptions, because each kernel reads the other version's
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
  property of their domain. NOT_RELIED depends on `p0_sel` on both versions,
  on identical statements and on the domain guard in both kernels. The guard
  requires that each changed name in the domain of `p0_sel` is a LIBRARY row.
  So NOT_RELIED is conditional on the 116 LIBRARY rows in that domain. It
  does not depend on `observable_transport`.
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

## Correction: the scope of the library rows

**Provenance.** On 24 December 2026, an independent audit replayed the
merged P5roots on a `git archive` of `48ee0c976`. It found a scope gap and
reproduced it from the kept dumps. Its evidence is in the workspace directory
`.p5roots-scope-gap-20261224/`, which is not in this fork. The merged runner
was correct for the rebuild. The gap was in the list of LIBRARY rows.

**The gap.** `compat/lean/Dump.lean` dumps a closure that follows the type of
a theorem and the constructors of an inductive type. `Roots.lean` computed
`S` with a narrower rule: it does not expand a theorem, and it does not
follow constructors. The LIBRARY rows came from this narrow `S`. So 40
changed toolchain names that `obs` reaches only through constructors were
not LIBRARY rows. The paths pass through the constructors of `String` and
`Std.DHashMap` and of their `Prop` invariants, such as
`ByteArray.IsValidUTF8` and `Std.DHashMap.Raw.WF`. Two paths in the Lean
4.36.0 dump:

* `obs`, `Sail.Error`, `Sail.Error.Assertion`, `String`,
  `String.ofByteArray`, `ByteArray.IsValidUTF8`,
  `ByteArray.IsValidUTF8.intro`, `List.utf8Encode`, `List.flatMap`,
  `List.map`.
* `obs`, `SpinalLean.Riscv.run`, `Sail.ArchSem.interpretSailEffects`,
  `Sail.ArchSem.interpretInstructionEffect`, `Std.ExtDHashMap.get?`,
  `Std.DHashMap`, `Std.DHashMap.mk`, `Std.DHashMap.Raw.WF`,
  `Std.DHashMap.Raw.WF.erase₀`, `Std.DHashMap.Internal.Raw₀.erase`,
  `Std.DHashMap.Internal.AssocList.erase`.

The 40 names are definitions and helpers of `Array`, `List`,
`Std.DHashMap.Internal.AssocList` and `Std.Internal.List.keys`, and the
theorem `Nat.lt_of_lt_of_le`. The wide rule adds 1136 model or local names
to the closure of `obs`. None of them is changed, and none is a P5t ledger
entry. So the 17 SELECTED and 710 BYPASSED entries stay in their classes.

**The rule after the correction.**

* The narrow closure `S` stays the rule for SELECTED, for the rebuild and for
  `observable_transport`. Their report lines do not change.
* The wide closure `W` uses the rule of `Dump.lean` on the dumped blocks: the
  type of a theorem, the terms of every other block and the constructors of
  an inductive type. In each kernel, `W` of the five dumped roots must give
  the whole dump: 7289 names of Lean 4.29.0 and 7475 of Lean 4.36.0.
* LIBRARY rows: the changed toolchain names in the other version's `W` of
  `obs`, and the toolchain names in the kernel's own `W` of `obs` that the
  other version lacks. The Lean 4.36.0 kernel lists 84 + 53 names and the
  Lean 4.29.0 kernel lists 114 + 23. Both kernels list the same 137 names.
* A changed model or local name in `W` of `obs` and outside `S` is outside the
  rebuild. Its ledger entry would be SELECTED OPEN. There are none.
* The domain guard of `p0_sel`. The two native statements of `p0_sel` have
  identical dumps. But a name that the statement uses can mean different
  things on the two versions. Then the two theorems are about different
  domains. The guard takes the names that the statement uses besides `obs`
  and `obsP0`, and their wide closure on both versions: 2242 names. Each
  changed name among them must be a LIBRARY row of the kernel, or a model
  declaration that the kernel proved. 116 names are changed. All are
  toolchain names, and all are LIBRARY rows of each kernel. The guard is OK
  in both kernels. A failed guard, or a guard fact that is missing, gives
  each BYPASSED entry the status OPEN. After the
  [guard hardening](#guard-hardening), an ambiguous guard or incomplete
  domain facts also give OPEN.

| Class and status | Conditions after the correction |
|---|---|
| SELECTED PROVED | In `S` on one version or both. Each kernel proves the entry as before. Conditional on all 137 LIBRARY rows. |
| SELECTED OPEN | In `S`, without a proof in a kernel. Or changed, in `W` of `obs` and outside `S`. |
| BYPASSED NOT_RELIED | In `R`, outside `S` and outside `W` of `obs` if changed. `p0_sel` on both versions, identical statement dumps and the domain guard OK in both kernels. Conditional on the 116 LIBRARY rows in the domain. |
| BYPASSED OPEN | In `R`, outside `S`, and one of these conditions fails. |
| LIBRARY ASSUMED | A changed toolchain name in `W` of `obs` on one version or both. Never approved. |

[scope.py](../../../profiles/add/transportCases/roots/scope.py) checks the
scope facts again from the two dumps, independently of Lean. It repeats the
narrow and the wide rule. It checks that the facts of each kernel equal its
own result: the narrow names, the LIBRARY names, the changed model names
outside `S`, the domain rows and the guard. Then it runs the scope controls.

| Scope control | Result |
|---|---|
| The rule without constructors | The five roots miss 130 and 150 dumped names. 40 LIBRARY rows drop out, among them `List.map` and `Std.DHashMap.Internal.AssocList.erase`. Rejected. |
| The rule without theorem types | The five roots miss 7 and 17 dumped names. The 137 LIBRARY rows stay. Rejected. |
| The narrow rule of `b68b68cff` | The five roots miss 136 and 166 dumped names. 40 LIBRARY rows drop out. Rejected. |
| Facts of the Lean 4.36.0 kernel, or the table, without the row `List.map` or `Std.DHashMap.Internal.AssocList.erase` | Rejected |
| Facts of either kernel with a second GUARD fact (FAILED, then OK), with the GUARD OK and no DOMAIN facts, with a DOMAIN fact twice, or without one DOMAIN fact | Rejected. Added by the [guard hardening](#guard-hardening). |
| `LeanRV64D.Privilege.Machine` changes on Lean 4.36.0 | The statement dumps stay identical. The guard fails in both kernels: the changed constructor is a model name that no kernel proved. The name is outside `S`. The statement and `obsP0` use it, and `W` of `obs` also reaches it, as a constructor of `LeanRV64D.Privilege`. Rejected. |
| `obs` loses its `Std.ExtDHashMap.get?` path, and `Std.ExtDHashMap.get?` changes | The statement dumps stay identical. The guard fails in both kernels: `Std.ExtDHashMap.get?` is no LIBRARY row. Rejected. |
| `obs` loses the same path, and nothing changes | The guard stays OK. The wide closure reaches every changed name of the domain on another path. |
| `BitVec.extractLsb` changes on Lean 4.36.0 | It is in `S`. It becomes one more LIBRARY row in both kernels, 138 rows. The guard stays OK. Accepted. |

`classify.py --controls` adds these controls to those of
[Faults and controls](#faults-and-controls):

| Control | Rows that change |
|---|---|
| The guard of one kernel fails, with `Std.DHashMap.Internal.AssocList.getCast?` uncovered | all 710 BYPASSED rows become OPEN |
| The guard fact of one kernel is missing | all 710 BYPASSED rows become OPEN |
| One kernel lacks the LIBRARY row of `Std.DHashMap.Internal.AssocList.getCast?`, a domain name | all 710 BYPASSED rows become OPEN |
| One kernel, or both, with the GUARD facts FAILED and then OK, or OK twice, with the GUARD OK and no DOMAIN facts, or with a DOMAIN fact twice | all 710 BYPASSED rows become OPEN ([guard hardening](#guard-hardening)) |
| One kernel without a DOMAIN fact, with an extra DOMAIN fact, or with another name in place of one | all 710 BYPASSED rows become OPEN ([guard hardening](#guard-hardening)) |
| A BYPASSED entry is changed and only in `W` of `obs` | that row becomes SELECTED OPEN |

The runner also rejects a scope report without any one of its `KERNEL`,
`REJECTED` or `ACCEPTED` lines.

The new table has 40 more LIBRARY rows. The evidence text of the 710 BYPASSED
rows now names the guard. No other row changes.
[Correction evidence](#correction-evidence) gives the replay.

**A defect of the merged runner.** `check.sh` called `die` but did not source
`compat/checks.sh`, which defines it. Each failure path still stopped the
runner with exit status 127, so the runner failed closed, but without its
message. The correction sources `compat/checks.sh`.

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
| BYPASSED | In `R`, not in `S`. On each version, `p0_sel` proves `obsP0 = obs` for the terms of that version on the P0 domain. | NOT_RELIED only if `p0_sel` holds on both versions, the two statements are identical and the domain guard is OK in both kernels, otherwise OPEN. It does not depend on `observable_transport`. | 710 NOT_RELIED |
| OUTSIDE | In neither closure | NOT_REACHED | 0 |
| LIBRARY | A changed toolchain name in the wide closure `W` of `obs`. Before the correction: in `S` | ASSUMED, always | 137 (97 at `b68b68cff`) |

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
toolchain name in the wide closure `W` of `obs` is a LIBRARY row. Before the
correction, only those in `S` were rows. The evidence column gives a local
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
* None of the 40 rows that the correction adds is `LOCAL_RFL` in both
  kernels. 14 of them, such as `List.map` and
  `Std.DHashMap.Internal.AssocList.erase`, are `LOCAL_RFL` in the Lean 4.36.0
  kernel and `OPEN_UNREADABLE` in the Lean 4.29.0 kernel, because their Lean
  4.36.0 terms use `._f` helpers that Lean 4.29.0 lacks. The others are
  helpers or proofs on one side only, or open in both kernels.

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
base=48ee0c9764756523c177c092f50d455caf789069   # c4689bdb9... before the correction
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
`RootsNative.lean`, then the dump. It runs `Roots.lean` in each kernel,
`classify.py` and `scope.py`. Each report must equal its expected file line
by line, and the new table must equal `classification.tsv` byte for byte.
The runner ends with:

```text
REJECTED the Lean 4.36.0 dump as the Lean 4.29.0 terms: its model blocks differ from the P5a base dump
PASS P5roots classification of the P5t ledger for the selected P0 computation, controls rejected
```

The runner writes to a temporary directory and removes it on exit. If
`P5ROOTS_TMP` names a directory, the runner keeps its outputs there. Like the
P5j runner, it compiles `P5b.lean` into the private P5a projects. Remove
`SpinalLean/profiles/add/import/.build` after all dependent jobs stop.

## Local evidence

History. This section records the run of the change before the
correction, with the narrow rule and 97 LIBRARY rows. Its table is
superseded. [Correction evidence](#correction-evidence) gives the run of the
correction.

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

## Correction evidence

Development run. On 24 December 2026 one job under `scripts/with-lock.sh boom`,
with `spinal-boom/env.sh`, ran in the review checkout at base `48ee0c976`
with the change uncommitted. It started at 20:33 London time, after the job
waited in the lock queue. `import/run.sh` exited 0 in 11 min 37 s from an
empty `import/.build`. `transportCases/roots/check.sh` then ran in 1 min 37 s.
Both kernels gave the expected reports, the rebuild lines unchanged and
`observable_transport` with only `propext`, `Classical.choice` and
`Quot.sound`. `classify.py` gave 17 SELECTED PROVED, 710 BYPASSED NOT_RELIED
and 137 LIBRARY ASSUMED, and the guard OK in both kernels. The runner stopped
at the comparison with the tracked table of `b68b68cff`, as expected. The
new table differs from it only in the 40 added LIBRARY rows and in the
evidence text of the 710 BYPASSED rows. It has SHA-256
`394963404f368174a51649f6500a6692f8ecdabde0d2e53315aa210fb0bde8d9` and is
now the tracked `classification.tsv`. On the kept outputs of that run,
`classify.py --controls` and `scope.py` passed, and the scope report equals
`expected-scope.txt`.

Clean replay. The commit `f94198712` (tree `f4481937e`) was extracted with
`git archive` into a directory that is not below a Git checkout. One job
under `scripts/with-lock.sh boom`, with `spinal-boom/env.sh`, ran on macOS
27.2.1 on arm64 with Python 3.15.2. It started at 21:06 London time on 24
December 2026.

- `import/run.sh` exited 0 in 11 min 35 s from an empty `import/.build`. The
  P5a model dump hashes are `2e6a2bf4…` (base) and `11f2577c…` (target), as
  in the audit and the P5a record.
- `transportCases/roots/check.sh` exited 0 in 2 min 1 s. Both kernels gave
  their expected reports. The rebuild lines are those of `b68b68cff`, and
  `observable_transport` uses only `propext`, `Classical.choice` and
  `Quot.sound` in both kernels. The LIBRARY lines are 84 + 53 and 114 + 23.
  The guard is OK in both kernels, with 116 changed domain names, all
  LIBRARY rows. The classes are 17 SELECTED PROVED, 710 BYPASSED NOT_RELIED
  and 137 LIBRARY ASSUMED. The new table has SHA-256 `39496340…`, the hash of
  the tracked `classification.tsv`. The scope report equals
  `expected-scope.txt`. The run printed 45 `REJECTED` lines and ended with
  both `PASS` lines.

On the committed tree, `scripts/spinallean-smoke.py` passed with Python
3.15.2 and 3.11.18, `spinallean_tasks.py scope P5roots --base 48ee0c976…`
found all changes in the declared paths, and `git diff --check` gave no
output. The logs and reports of both runs are in the workspace directory
`.p5roots-fix-20261224/evidence/`. They are not in this fork.

This correction approves no LIBRARY row, axiom, export, pin or trust entry. It
changes no other task, the P5t ledger, `results.tsv` or `work.tsv`.

## Guard hardening

**Provenance.** On 24 December 2026 an independent adversarial review of
`48ee0c976..bd0414232` accepted the 137-row correction. It found two gaps
in `classify.py`. `read_facts` kept only the last GUARD fact and kept the
DOMAIN facts in a dictionary. So the GUARD facts FAILED and then OK gave
BYPASSED credit, and so did a GUARD OK with no DOMAIN fact. A DOMAIN fact
twice also gave credit. The review evidence is in the workspace directory
`.p5roots-review-20261224/`, which is not in this fork.

**The rule after the hardening.** `classify.py` keeps every GUARD and DOMAIN
fact. A kernel's guard is OK only if all these conditions are true:

* The kernel has exactly one GUARD fact, and it is OK. No GUARD fact gives
  MISSING, more than one gives AMBIGUOUS and FAILED gives FAILED.
* The kernel has at least one DOMAIN fact (else EMPTY), and no name occurs
  twice (else DUPLICATE).
* Each DOMAIN fact is a toolchain name with a LIBRARY row of the kernel, or
  a model name with a proof of the kernel (else FAILED).
* Both kernels name the same (name, kind) pairs. Both compute the domain
  from both dumps, so the pairs must agree. Otherwise each OK guard becomes
  MISMATCHED.

Only OK in both kernels gives NOT_RELIED. Each other status gives the 710
BYPASSED rows the status OPEN, with the same evidence text as before. A
GUARD fact other than `p0_sel` OK or FAILED, a DOMAIN fact without three
fields, an unknown cover, and a single GUARD OK with an UNCOVERED fact still
stop the run.

`classify.py` cannot see that the same DOMAIN fact is missing in both
kernels. The fact table has no count of the domain. `scope.py` computes the
domain again from the dumps and stops the run in that case. Its parser now
also stops the run on a second GUARD or STATEMENT fact and on a DOMAIN name
twice. The runner runs `scope.py` after `classify.py` and stops at the first
failure.

The scope control on `LeanRV64D.Privilege.Machine` said that only the
statement and `obsP0` use the constructor. `W` of `obs` also reaches it, as
a constructor of `LeanRV64D.Privilege`. It is outside `S`, so no kernel
proves it. The label in `scope.py` and in the scope controls table now says
this. The result of the control is unchanged.

**Delta.** `classify.py`, `scope.py`, `expected-scope.txt` and this record.
`Roots.lean`, `RootsNative.lean`, `check.sh` and the other expected reports
do not change. The classify report and `classification.tsv` (SHA-256
`39496340…`) do not change. The scope report gets eight `REJECTED` lines for
the fact-table controls and the new label of the `Privilege.Machine` line.
`classify.py --controls` prints 18 more `REJECTED` lines: ten fact faults in
each kernel instead of three, and four faults in both kernels. A run of the
runner must print 71 `REJECTED` lines instead of 45.

**Checks.** These used Python 3.15.2 and 3.11.18 on macOS 27.2.1, with the
kept inputs and no Lean job. The fact tables and native reports are those of
the review replay of `bd0414232`. The dumps are the audit dumps of
`.p5roots-scope-gap-20261224/`, from the same `RootsNative.lean`.

| Check | Result |
|---|---|
| `classify.py` on the kept facts | The report equals `expected-classify.txt`. The table equals `classification.tsv` byte for byte. |
| `classify.py --controls` | exit 0, 36 `REJECTED` lines, the same on both Python versions |
| `scope.py` on the dumps and the kept facts | exit 0, the report equals the new `expected-scope.txt`, the same on both Python versions |
| The fault inputs of the review with `classify.py` of `bd0414232` | GUARD FAILED then OK, GUARD OK without DOMAIN facts and a DOMAIN fact twice each give 710 NOT_RELIED, in one kernel or in both |
| The same inputs with the new `classify.py` | 0 NOT_RELIED, 710 BYPASSED OPEN. The guards are AMBIGUOUS, EMPTY or MISMATCHED, and DUPLICATE. |
| One DOMAIN fact missing in both kernels | Both versions of `classify.py` give 710 NOT_RELIED. Both versions of `scope.py` stop the run. |
| GUARD FAILED then OK, or a DOMAIN fact twice, with `scope.py` of `bd0414232` | exit 0 |
| The same with the new `scope.py` | stops the run |

The evidence of these checks is in the workspace directory
`.p5roots-guard-20261224/`, which is not in this fork. No locked replay of
the hardened tree had run when this section was written. The independent
review and the integrator later ran merged, locked replays of
`import/run.sh` and `transportCases/roots/check.sh`; see
[Integration of the correction and the guard hardening](#integration-of-the-correction-and-the-guard-hardening).

`.p5roots-fix-20261224/evidence/SHA256SUMS` lists itself with the hash of an
empty file, because the file was hashed while it was being written. So
`shasum -c` reports FAILED for that one line and OK for every other file.
The file is left unchanged.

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
- Each kernel reads the other version's terms with its own library. The 137
  LIBRARY rows are assumptions, and SELECTED PROVED is conditional on them.
  BYPASSED NOT_RELIED is conditional on the 116 of them in the domain of
  `p0_sel`. This result approves none of them. A local `rfl` check of a
  library name is no proof that the two libraries agree.
- The connection between the two statements of `p0_sel` is the byte equality
  of their dumps, the domain guard and the kernel equality of `obs`. The two
  native proofs are separate. No single kernel checks both.
- The LIBRARY rows and the domain guard use the closure rule of `Dump.lean`.
  The check requires that this rule gives each dump from the five roots, and
  `scope.py` repeats the rule outside Lean. A name that no term, theorem type
  or constructor list of a dumped block names is outside both. The guard
  counts a changed name as covered if it is a LIBRARY row. It does not ask on
  which path `obs` reaches the name.
- The rebuild and `observable_transport` still use the narrow closure. A
  changed model name that only the wide closure reaches would stay OPEN. On
  these pins there is none.
- `classify.py` checks that the DOMAIN facts are distinct, not empty and
  the same in both kernels. It cannot check that they are complete: the same
  fact missing in both kernels needs `scope.py`, which computes the domain
  from the dumps. Credit is valid only for a run in which both pass.
- The dump reader of `compat/lean/Transport.lean` and `Dump.lean` are trusted
  to print and read the kernel terms faithfully. The P5a import supplies the
  model dumps.
- This result approves no export, axiom, reference pin or checker change. It
  does not expand the processor claim.

## Integration

History. This section records the merge `b68b68cff` and its replay, with the
narrow rule and 97 LIBRARY rows. The correction does not change it.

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

## Integration of the correction and the guard hardening

The reviewed commit `2ff758df9589e99f6e3ef705749383c541c95e15` (base
`48ee0c976`) contains the correction `f94198712`, its replay record
`bd0414232` and the guard hardening. It was merged with `--no-ff` as
`640719696` on `bbbb791ad`, at 23:51 UTC on 25 December 2026. The merge tree
is `ddb8bb03f`, the same tree that the independent review replayed. The diff
from `bbbb791ad` to the merge is byte-identical to the reviewed diff from
`48ee0c976` to `2ff758df9`. No file of that diff changed between
`48ee0c976` and `bbbb791ad`. Before the merge, a fetch showed that
`origin/spinallean` was `bbbb791ad` and contained `8f95b549c`. The branch
tip `aaceffb7c` was not merged: its five commits after `2ff758df9` repeat
published commits by patch identity.

An independent review (Claude Opus 5.5, 25 December 2026) accepted
`2ff758df9`. It ran a locked replay of the merged tree and of `2ff758df9`
alone, 31 fact faults in each kernel and in both, and 14 mutants of the
guard code. It found no input that gives false NOT_RELIED credit. Its
residual notes do not block the merge: `classify.py` alone is not
sufficient (credit needs a full `check.sh` run), three mutants pass
`--controls` but `scope.py` stops their inputs, `check.sh` does not pin the
exact control statuses, and two error messages are unclear.

The integrator ran a clean replay on a `git archive` of the merge, in a
directory that is not below a Git checkout, in one
`scripts/with-lock.sh boom` job with `spinal-boom/env.sh` and Python 3.15.2
(00:08 to 00:25 UTC on 26 December 2026). No cached build or accelerated
runner was used:

- `import/run.sh` exited 0 in 851 s. Both toolchains equal their pinned
  archives. The P5a model dump hashes are `2e6a2bf4…` (Lean 4.29.0) and
  `11f2577c…` (Lean 4.36.0).
- `transportCases/roots/check.sh` exited 0 in 161 s, with 71 `REJECTED`
  lines and the three `PASS` lines. Both kernels proved
  `observable_transport` with only `propext`, `Classical.choice` and
  `Quot.sound`, and `p0_sel` holds on both versions. The guard of the
  `p0_sel` domain is OK in both kernels: 116 changed names, 116 LIBRARY rows,
  0 proved model names, 0 uncovered.
- The report gives 17 SELECTED PROVED, 710 BYPASSED NOT_RELIED and 137
  LIBRARY ASSUMED (84 + 53 in the Lean 4.36.0 kernel, 114 + 23 in the
  Lean 4.29.0 kernel). All 88 OPEN entries of P5t are BYPASSED. The new
  table has SHA-256
  `394963404f368174a51649f6500a6692f8ecdabde0d2e53315aa210fb0bde8d9`, the
  hash of the tracked `classification.tsv`.
- The runner log, the classify, scope, forward, reverse and native reports,
  the three tables and the import summary are byte-identical to the
  review's merged replay. The import log and `same.txt` differ only in the
  build path.

Smoke on Python 3.11.18 and 3.15.2, the planner check (190 tasks, 75
closed, 41 ready, 34 in one disjoint batch), `scope P5roots` against
`bbbb791ad` and `git diff --check` passed on the merge. Logs are in the
workspace directory `.spinallean-paused-20261216/evidence/p5roots-guard-merged/`.
They are not in this fork.

**Historical counts.** The merge `b68b68cff` and its replay recorded 97
LIBRARY rows with the narrow rule; [Integration](#integration) keeps that
record. The P5u integration replay also printed 97, because it ran before
this merge. From `640719696`, the tracked result is 137 LIBRARY rows by the
`Dump.lean` rule. The counts 17 SELECTED and 710 BYPASSED are the same in
both.

This merge approves no LIBRARY assumption, axiom, export, pin or trust root.
The 137 LIBRARY rows stay unapproved. It does not close P5, and it does not
change the registry: `completed.json` still names `b68b68cff` for P5roots.
The registry disposition waits for the maintainer. The
[P5t ledger](../P5t/review.md), `results.tsv` and `work.tsv` are unchanged.
The [limits](#limits) still apply.
