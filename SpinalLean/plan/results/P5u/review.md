# P5u external function parameters

Base `cbeade0336405c92e082f5e248777a0142b2cfa3`. This experiment uses the two
[reviewed imports](../P5a/review.md). It changes no generated source,
approved export, axiom policy or processor claim.

## Question

Can the Lean kernel check ADD dispatch for every implementation of the
external operations? A parameter of the correct type in the wrong position
must fail the binding check. Reattaching even one original operation must
fail the dependency audit.

## Construction

[Parameters.lean](../../../profiles/add/parameters/Parameters.lean) reads
the elaborated `execute` and `ext_decode` definitions and their transitive
dependencies. It takes the external operations from the axiom sets. Each
must come from `LeanRV64D.RiscvExtras`. Only `plat_term_write` needs a
universe argument. The check requires level 1 at every affected use.
The quantifier for this operation covers functions over `Type` at that
level. When composing the roots, use the same argument for
`sys_enable_experimental_extensions` in both.

The code builds 434 definitions in a new namespace. It takes dependencies
first. Each definition receives its external operations in name order.
All uses of one operation refer to the same parameter. All other constants
stay unchanged. An affected type, unsupported declaration, cycle, changed
count or unexpected universe stops the run.

For each external type, Lean proves `Nonempty` without external axioms.
The default witnesses serve only this purpose. No default enters a model.
The kernel checks both original functions against the copies applied to the
original external operations by reflexivity. Each equality has the original
constant on the right. A separate check reconstructs the exact application
on the left from the original dependency list.

[Tests.lean](../../../profiles/add/parameters/Tests.lean) also proves
`CheckParameters.add`. For **every** assignment of the 73 parameters and
all register indices, the new dispatcher applied to
`.RTYPE (rs2, rs1, rd, .ADD)` equals the generated
`execute_RTYPE rs2 rs1 rd .ADD`. This is an equality of computations
before interpretation. The proof imposes no condition on the register file.

## Evidence

| Object checked | External operations as inputs | External axioms retained |
|---|---:|---:|
| Open dispatcher | 73 | 0 |
| Open decoder | 1 | 0 |
| Universal ADD dispatch proof | 73 | 0 |
| Equality with original dispatcher | 0 | 73 |
| Equality with original decoder | 0 | 1 |

The open functions and the ADD theorem use only `propext`,
`Classical.choice` and `Quot.sound`. Specialization to the original
functions retains **all** original dependencies. The script compares the
complete printed lists with [P5a](../../../profiles/add/import/evidence/axioms.txt).
This is a separate check from the proof of the universal statement.

- Swapping `riscv_f16Add` and `riscv_f16Sub` still gives a well-typed
  application of the expected type. The kernel distinguishes the two
  constants. The same exact binding check used for the positive case
  rejects this application. No claim of differing ADD results is needed.
- Supplying `sys_enable_experimental_extensions` directly to the open
  decoder makes the audit fail with that exact unapproved dependency.
  The test requires the diagnostic.

An earlier trial tried to reduce the entire dispatcher after a parameter
swap. I stopped that comparison after more than six minutes. It gave
no verdict. The final test compares the binding directly.

## Reproduce

Use Bash at the fork root with the [P5a tools](../P5a/review.md).
Start without `SpinalLean/profiles/add/import/.build` for a clean run.
The first run needs network access. No random seed is used.

```sh
scripts/with-lock.sh boom SpinalLean/profiles/add/parameters/check.sh
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope P5u --base cbeade0336405c92e082f5e248777a0142b2cfa3
git diff --check cbeade0336405c92e082f5e248777a0142b2cfa3
```

[The script](../../../profiles/add/parameters/check.sh) runs P5a first.
It compiles the new declarations in a fresh directory for each Lean
version. It checks the proofs, negative controls and axiom lists and
compares the two result logs. It removes its temporary directory on exit.
Remove the private import build after all dependent jobs stop.

The first local run used a private copy of the rebuilt P5a projects on
macOS arm64. It rechecked the toolchains, source pins and import evidence.
Both Lean 4.29.0 and 4.36.0 passed with identical P5u output. The original
Sail suite is separate. An independent run from the committed sources rebuilt
both P5a projects without Lake caches. It reproduced the checks on both Lean
versions, including the two negative controls. This check does not compare 4.29 and 4.36 terms
for equivalence. It does not establish the actual decode, NTL hint effects,
PC update, RTL correspondence or a processor proof. No new trust root
or export is approved by this experiment.

## Proof-only decomposition of the specializations

Candidate on base `48ee0c9764756523c177c092f50d455caf789069`, which includes the
P5e merge `7c74254b1`. Not reviewed, merged or registered. The text above is the
reviewed record of the first construction. It stays unchanged.

### Reason

P5e found that nanoda gives no verdict on the link export. It stopped after
600 s in the final run and after 5400 s in an earlier run. A prototype
removed declarations from that link export. Without the two specialization
theorems and `original_word`, nanoda accepted the rest in 9.1 s. Without
only `Specialize.…execute` and `original_word`, it accepted the rest in
8.7 s. This points to the `Eq.refl` proof of the `execute` link, which asks
for one definitional equality across the whole dispatcher. The prototype
times are in [prototype.txt](evidence/prototype.txt).

### Change

Only [Parameters.lean](../../../profiles/add/parameters/Parameters.lean)
changes. The open definitions, their parameters, the binding check, the
inhabitation witnesses and all audits are unchanged.

`proveStep` emits one theorem `SpinalLean.Add.Specialize.n` for each of the
434 rebuilt definitions `n`, children first:

`open n (original operations of n) = n`

Let `d₁ … dₖ` be the rebuilt definitions that the body of `n` uses. `B` is the
original body of `n` abstracted over `d₁ … dₖ`. Both sides of the equality
unfold to `B` applied to the open children and to the original children. The
proof is `congrArg B` and `congr` with the children's theorems. A definition
with no rebuilt child gets `Eq.refl`. External operations stay in `B`. They
are the same constants on both sides.

The two root theorems keep their names, statements and level parameters. The
build now finds each root theorem and requires its type to equal the
statement that the first construction emitted. The binding check and the
dependency check of each root run as before. The specializations still
depend on all original external operations.

### Statements and gates

No statement, assumption, pin, approved axiom, checker, required statement,
gate or open export changes.

- Both P5u result logs are identical on Lean 4.29.0 and 4.36.0. The axiom
  lists equal the [P5a report](../../../profiles/add/import/evidence/axioms.txt).
  The swap control and the `leakyDecode` control fail as before.
  `CheckParameters.add` depends only on the three foundations.
- The open export is byte-identical: `bfec4321…`, 12964 declarations. Its
  dependency list is byte-identical: `41f97166…`, 38278 lines.
- The P5e F1 export digest (`b3170ce3…`) and the F1 and F3 replay logs are
  byte-identical to the [P5e evidence](../P5e/evidence/). The F1 patch sites
  in this file are unchanged.

### Comparison with the first construction

The same job compiled the HEAD version of `Parameters.lean` with the same P5d
and P5j and wrote the same exports. It gave the P5e digests on record: link
`62a39209…`, open `bfec4321…`, dependency lists `360951e1…` and `41f97166…`.

| Link export | First construction | Decomposition |
|---|---:|---:|
| sha256 | `62a39209a5e4cca7e787a047df2213e0cedd8d4231b7aeaf319ea3230cccdacc` | `7000593ceaaeed76d97defeb26ec3702ec7589185106a5633eb151040d7a332f` |
| Declarations (nanoda and replay count) | 13474 | 13906 |
| Declaration records in the file | 11094 | 11526 |
| New declarations in the replay | 6454 | 6886 |
| Dependency list | `360951e1…`, 46824 lines | `3300eccc60c4fe72d2b0de2de8f57256fc0cfe7883bf255a768ebc854bc7d10d`, 47694 lines |

A structural comparison of each declaration, with the reader of the P5
candidate `identity.py` at `f5930136a`, found:

- 13472 declarations identical, none removed.
- 2 changed: `Specialize.…execute` and `Specialize.…ext_decode`. Only the
  proof differs. Kind, level parameters and type digest are equal.
- 432 new, all theorems in `SpinalLean.Add.Specialize`. Each has an open copy
  and an original in the export. With the two roots, there are 434.

Dependency lists, per root:

| Root | First | Decomposition | Added |
|---|---:|---:|---|
| `Specialize.ext_decode` | 5159 | 5178 | 19 step theorems |
| `Specialize.execute` | 11735 | 12154 | 419 step theorems |
| `original_word` | 13473 | 13905 | 432 step theorems |
| original `execute` | 11314 | 11314 | none |
| original `ext_decode` | 5138 | 5138 | none |

Nothing was removed from any list.

### P5e replay of the new link

`replay/check.sh` passed unchanged on the new tree: `ACCEPTED open`,
`ACCEPTED link`, the replay dependency lists equal the elaborated lists, and
F1, F2 and F3 are rejected for the recorded reasons. The link log differs from
the P5e evidence only in the three declaration counts. The F2 export digest is
now `92ae9efd58774c95d0d0da3e0a297313cc1d3684b1236ffcba7833749437a53f`,
because it contains the new proofs.

### Independent kernels on the new link

| Check | Result |
|---|---|
| nanoda 0.4.17, foundations and the 73 externals permitted | Exit 0 after 11 s. `Checked 13906 declarations with no typechecker errors`, and the known pretty-printer error `Unable to print axioms` |
| nanoda, the three foundations only | Exit 1 after 0 s: `Error: export file declares unpermitted axiom "sys_enable_experimental_extensions"`. nanoda refuses the export when it reads the axiom, before it checks any proof |
| `leanchecker --from-export link.ndjson` | Exit 0 after 11 s: `Lean default kernel accepts the solution` |
| `leanchecker --from-export open.ndjson` | Exit 0 after 8 s: `Lean default kernel accepts the solution` |

`leanchecker` prints no declaration count, and `--help` prints nothing. The
count of 13906 comes from nanoda and from the P5e replay, which reports that
the Lean kernel accepts all 6886 new declarations.

The permitted externals are the 73 distinct names of the P5a report for
`execute`. The one decoder external, `sys_enable_experimental_extensions`,
is one of them. They are listed in [externals.txt](evidence/externals.txt). The kernel logs
are in [kernels.txt](evidence/kernels.txt). The foundation-only run is a separate check. It shows that nanoda does not
accept the link without the externals. It is not a proof of anything else.

### Limits

- Lean 4.29.0 has no `leanexport` or nanoda. The decomposition compiled and
  passed P5u there, but no export was written or replayed on that version.
- The 73 external axioms stay in the link results. Nothing approves them.
- This changes only the proofs of the two links. It does not change what
  P5e, P5j or P5 claim, and it does not approve P5e's UNKNOWN nanoda link
  result or P5.

### Reproduce

Run at the fork root under the lock, with `spinal-boom/env.sh` sourced.

```sh
scripts/with-lock.sh boom SpinalLean/profiles/add/parameters/check.sh
P5E_LOGS=DIR scripts/with-lock.sh boom SpinalLean/profiles/add/replay/check.sh
```

`replay/check.sh` runs nanoda on the link export with the 600 s default limit
and prints its result. The local run used macOS arm64, a fresh
`import/.build` with no Lake cache and one `boom` lock job. Logs are in
[evidence](evidence/).
