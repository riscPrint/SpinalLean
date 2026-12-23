# P5e replay of the open ADD terms

Base `c4689bdb94d8bced4f44c31e8754bc49ac9adf7a` on
`t3/p5e-replay-trust-validation`. The changes cover [replay](../../../profiles/add/replay/)
and this result directory. Prerequisites: [P5j](../P5j/review.md), merged as
`475a44ae3184bd8805278dbc099d53e786d80d16`, and its inputs
[P5u](../P5u/review.md), [P5d](../P5d/review.md), [P5b](../P5b/review.md) and
[P5a](../P5a/review.md). The runner reads their sources at the base. It changes none of them.

## Goal

Replay the P5j open terms from a clean export in a kernel that never loads
a model or proof `.olean` file. Check every dependency and the exact
statement of each root. Check the links to the original Sail roots in a
separate export. The open export must not contain a link.

## Construction

[check.sh](../../../profiles/add/replay/check.sh) rechecks the P5a import.
It compiles P5u, P5b, P5d and P5j in a fresh directory, as the P5j runner
does. Then `leanexport` writes three exports.

| Export | Roots |
|---|---|
| Open | `SpinalLean.Add.Open.LeanRV64D.Functions.ext_decode`, `…execute`, `SpinalLean.P5j.selected`, `SpinalLean.P5j.Composes`, `SpinalLean.P5j.open_word` |
| Link | `SpinalLean.Add.Specialize.LeanRV64D.Functions.ext_decode`, `…execute`, `SpinalLean.P5j.original_word` |
| Required | `SpinalLean.P5e.Required.addResult`, `selected`, `Composes` |

[Required.lean](../../../profiles/add/replay/Required.lean) restates the
P5j claim from the P5j review table and the P0 contract. It imports only
`SpinalLeanRiscv.P5a`. It does not import P5u, P5b, P5d or P5j. The submitted
terms cannot choose the required statement.

[Replay.lean](../../../profiles/add/replay/Replay.lean) is built from its two
source files with the toolchain alone and runs without `LEAN_PATH`. It loads
`Init` and `Std` of its own toolchain and reads each export as data. It
runs every check and prints `OK` or `FAIL` for each, then `ACCEPTED` or
`REJECTED` with the failure codes.

### Open export

* The header names export format 3.1.0 and the commit of the toolchain.
* No name is a specialization theorem, `original_word`, an original root or one of the 73 reviewed external operations.
* Each copy of an `Init` or `Std` name equals the toolchain declaration. Unsafe and partial declarations are refused, because `replay` skips them.
* `Kernel.Environment.replay` accepts all new declarations.
* For each root, the closure in the replayed environment uses only `propext`, `Classical.choice` and `Quot.sound`. Every new declaration is in the closure of a root.
* `selected` and `P5b.addResult` are structurally equal to the restatements. A definitional comparison would miss a swap of two hints, because all four hint computations return the same value.
* `Composes` is compared with the restatement. Generated `LawfulBEq Register` proofs differ in name only, so the kernel decides definitional equality. The P5j audit found the same difference.
* The open decoder has one parameter `sys_enable_experimental_extensions` and returns the decoder type of `Composes`. The open dispatcher has the 73 parameters of the P5a report in name order and returns the dispatcher type.
* `open_word` has exactly the type `∀ xs, Composes (open ext_decode x_flag) (open execute xs) selected`, which the program builds from those names.

### Link export

* Every declaration also in the open export is identical to it. The four open roots are present.
* The new axioms are exactly the 73 distinct reviewed external operations. The one decoder external, `sys_enable_experimental_extensions`, is also one of the 73 dispatcher externals. Only `plat_term_write` has a universe parameter. It is used at level 1.
* The two specialization theorems, `original_word`, `execute` and `ext_decode` each depend on exactly the reviewed externals of their root. The original roots use no `SpinalLean` declaration.
* `Specialize.execute` has the type `@Eq.{1} T (open execute a₁ … a₇₃) execute`. The program computes the arguments from the P5a report in name order. `Specialize.ext_decode` is checked in the same way.
* Each parameter of each open root has the name and the type of its original operation.
* `original_word` has exactly the type `Composes ext_decode execute selected`.
* The required statements are checked again in this environment.

[faults.py](../../../profiles/add/replay/faults.py) reads the 73 and 1
external names from the tracked [P5a axiom report](../../../profiles/add/import/evidence/axioms.txt).

[Deps.lean](../../../profiles/add/replay/Deps.lean) lists the same closures in
the elaborated P5j environment with the same [walk](../../../profiles/add/replay/Walk.lean).
The runner requires the replay lists to be byte-identical. So the exporter
dropped and added nothing.

`leanchecker --from-export` and nanoda also replay the exports from an
empty environment. They check terms only. They do not check a statement
or a link.

## Negative controls

Each control is a valid kernel input. A broken build is not a control.

| Control | Construction | Required result | Observed |
|---|---|---|---|
| F1 hidden external axiom | A copy of P5u keeps the original `riscv_f16Add` in the open bodies. Its parameter stays, so the names, the binding and the specialization are unchanged. The patch also removes the P5u leak check. P5d and P5j are rebuilt on it. | All statement checks pass. Only the dependency checks fail. | `REJECTED open: [LINK_IN_OPEN_EXPORT, EXTERNAL_AXIOM]`. `riscv_f16Add` is in the export. The open dispatcher and `open_word` depend on it. `open_word has exactly the required statement` passes. `leanchecker --from-export` accepts. nanoda refuses the axiom. |
| F3 axiom under a correct name | The open export declares `SpinalLean.Add.Open.LeanRV64D.Functions.execute_F_BIN_RM_TYPE_H` as an axiom of the same name and type. | The kernel accepts. The dependency check fails. | `REJECTED open: [EXTERNAL_AXIOM, EXTRA]`. The dispatcher and `open_word` depend on the axiom. Two helpers of the removed body have no user. `leanchecker --from-export` accepts. |
| F2 changed link | A copy of P5j proves `original_word : Composes (open ext_decode fun u => !sys_enable_experimental_extensions u) execute selected`. | The name, the identity of the open terms and the dependencies pass. The statement check fails. | `REJECTED link: [STATEMENT]` with `SpinalLean.P5j.original_word does not have the required statement`. |

## Reproduction

Run in Bash at the fork root with the [P5a prerequisites](../P5a/review.md),
Python 3.11+ and Perl. A clean checkout needs network access for the first
import. No seed is used.

```sh
set -e
base=c4689bdb94d8bced4f44c31e8754bc49ac9adf7a
d=SpinalLean/profiles/add
python3 -B scripts/spinallean_tasks.py show P5e
scripts/with-lock.sh boom "$d/import/run.sh"
scripts/with-lock.sh boom "$d/replay/check.sh"
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope P5e --base "$base"
git diff --check "$base"
```

`P5E_LOGS=DIR` keeps the text logs. `P5E_TMP=DIR` keeps all output,
about 600 MB. `P5E_NANODA_LINK=SECONDS` sets the limit for nanoda on the
link export. The default is 600. Remove the private
`SpinalLean/profiles/add/import/.build` (7.1 GB) after all dependent jobs stop.

## Local evidence

macOS arm64. The import was rebuilt in this checkout with no initial Lake
cache. Both Lean archives were downloaded into the new import directory.
The installer matched each complete tree with its pinned archive: 13313
files for 4.29.0 and 18224 for 4.36.0. The P5a evidence matched the
tracked snapshot. The final
locked run passed in 12 min 48 s. Logs are in [evidence](evidence/). The `.txt` files there are the `.log` files of the runner.

Lean 4.36.0, commit `611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9`:

| Export | Declarations | New | sha256 |
|---|---:|---:|---|
| Open | 12964 | 5944 | `bfec4321af8c52fa98296f01fe9d936a80638d316b892d174249aa657680c1e6` |
| Link | 13474 | 6454 | `62a39209a5e4cca7e787a047df2213e0cedd8d4231b7aeaf319ea3230cccdacc` |
| Required | 5665 | 4 | `824dc940f0cdcf1692671e75db8a501968de6a683143954a63aad76775e29712` |
| F1 open | | | `b3170ce31d03c2dbd327fe17b052156605fe99ecbf8f42390ed3969942ebf27e` |
| F2 link | | | `79c85bf99fc67ad0a2f17c20701133eb32081bc89a7a39e1a0bbd4e37a3a135f` |

Two separate locked runs gave the same digests. These digests are
observations. They are not pins.

| Root | Closure | Axioms |
|---|---:|---|
| open `ext_decode` | 5137 | three foundations |
| open `execute` | 11241 | three foundations |
| `selected` | 3341 | `propext`, `Quot.sound` |
| `Composes` | 5591 | three foundations |
| `open_word` | 12963 | three foundations |
| `Specialize.ext_decode` | 5159 | foundations and `sys_enable_experimental_extensions` |
| `Specialize.execute` | 11735 | foundations and 73 externals |
| `original_word` | 13473 | foundations and 73 externals |
| original `execute` | 11314 | foundations and 73 externals |
| original `ext_decode` | 5138 | foundations and `sys_enable_experimental_extensions` |

The dependency lists of the replay and of the elaborated environment were
identical: open sha256 `41f971660157df677f3e231a3210e2a8985419ee6e7bb582709abc06f212cdea`
(38278 lines), link sha256 `360951e14ed5301c0d6b097afd70aee3d2cf981792d14a44d151fde99f2e20e2`
(46824 lines).

`leanchecker --from-export` accepted both exports. nanoda 0.4.17 accepted
the open export with only the three foundations permitted. It checked 12964
declarations in 9 s. It also printed one pretty-printer error, `Unable to print axioms`.
nanoda gave **no verdict** on the link export. It was stopped after 600 s
in the final run and after 5400 s in an earlier run. Only the Lean kernel
and `leanchecker` checked the link export.

Smoke, scope and whitespace checks passed. Smoke checks structure only.
Linux was not tested.

## Limits

* Lean 4.29.0 ships no `leanexport`, no export parser and no nanoda. No export
  was written or replayed on the base toolchain. The runner checks that these
  tools are absent. P5j compiled the same sources on 4.29.0.
* The required statements fix `addResult`, `selected` and `Composes`. They
  refer to `SpinalLean.Riscv.run`, `SpinalLean.P5a.preparePC` and the generated
  Sail types by name. The replay requires identical copies of these. It does not
  check their meaning again. P5a and the interpreter review own them.
* The link check proves that the originals in the link export match the open
  terms. It does not prove that these originals equal the pinned Sail
  reference. P5 owns reference identity and the approved export.
* `Composes` matches its restatement only by kernel definitional equality.
* No new trust root, pin, policy, export approval or checker change is
  made. The 73 external axioms of the original dispatcher stay in the link
  results. P5e approves none of them.
* P5e proves no state effect and no hardware result. V2 owns the continuing
  PC and GPR relation. RVFI fidelity and translation fidelity remain processor
  assumptions.

## Temporary output

The runner writes to `mktemp -d` and removes it on exit. The author's
runs used scratch directories outside the fork and the private
`import/.build`. All were removed after the jobs stopped. A clean replay
needs none of them.
