# P5j ADD decode and dispatch

Base `12d27203d5608b296b459badec61eb6070d04b8a` on
`t3/compose-add-hints`. The changes cover [composition](../../../profiles/add/composition/)
and this result directory.

## Statement

[SpinalLean.P5j.open_word](../../../profiles/add/composition/P5j.lean) quantifies
over the 73 arguments of the [P5u](../P5u/review.md) open dispatcher in
their original order. Let `D` be the open decoder applied to the same
`sys_enable_experimental_extensions` function as the dispatcher. Let `E`
be the open dispatcher applied to all 73 functions. The conclusion is
`Composes D E selected`.

Take any sequential interpreter state `s` with machine privilege and a
defined `mseccfg` of any value. Take any 32-bit word `w` from the independent
[P0 image](../../../profiles/add/README.md) with `w &&& 0xfe00707f = 0x33`.
Set `d = w[11:7]`, `i = w[19:15]`, `j = w[24:20]` and
`inst = P5b.addResult d i j`. All 32,768 triples are in scope.
The theorem gives all three equalities together.

```lean
run (D w) s = .ok inst s
E inst = selected d i j
run (D w >>= fun x => P5a.preparePC >>= fun _ => E x) s =
  run (P5a.preparePC >>= fun _ => selected d i j) s
```

| Word | Instruction | Selected Sail computation |
|---|---|---|
| `0x00200033` | `.NTL .NTL_P1` | `pure (execute_NTL .NTL_P1)` |
| `0x00300033` | `.NTL .NTL_PALL` | `pure (execute_NTL .NTL_PALL)` |
| `0x00400033` | `.NTL .NTL_S1` | `pure (execute_NTL .NTL_S1)` |
| `0x00500033` | `.NTL .NTL_ALL` | `pure (execute_NTL .NTL_ALL)` |
| Other masked words | `.RTYPE (.Regidx j, .Regidx i, .Regidx d, .ADD)` | `execute_RTYPE (.Regidx j) (.Regidx i) (.Regidx d) .ADD` |

[P5d](../P5d/review.md) proves decode. Lean checks both open dispatch
branches by reflexivity. This proves the [P5c](../P5c/review.md) clause
equalities for arbitrary external operations. `Riscv.run_bind_ok` removes
only the successful decode. The [pinned interpreter](../../../riscv/SpinalLeanRiscv/Execution.lean)
runs the same nextPC setup and clause with the same state on both sides.
Errors propagate. There is no premise that execution succeeds.

The separate theorem `SpinalLean.P5j.original_word` has type
`Composes LeanRV64D.Functions.ext_decode LeanRV64D.Functions.execute selected`.
It rewrites with both P5u specialization equalities and applies
`open_word` to the original operations.

## Reproduction

Run in Bash at the fork root with the [P5a prerequisites](../P5a/review.md).
A clean checkout needs network access for the first import. No seed is used.

```sh
set -e
base=12d27203d5608b296b459badec61eb6070d04b8a
d=SpinalLean/profiles/add
python3 -B scripts/spinallean_tasks.py show P5j
scripts/with-lock.sh boom "$d/import/run.sh"
scripts/with-lock.sh boom "$d/composition/check.sh"
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope P5j --base "$base"
git diff --check "$base"
```

The [runner](../../../profiles/add/composition/check.sh) checks the import
inventory and compiles P5u, P5b, P5d, P5j and the audit under each pinned
Lake environment. It removes its temporary modules on exit. The private
`SpinalLean/profiles/add/import/.build` contains the P5a projects and P5b
outputs. Remove it after all dependent jobs stop.

## Checks

The [audit](../../../profiles/add/composition/Audit.lean) checks the argument
order against the original external names. It compares the decoder input
with the exact dispatcher variable. It checks the selected clause body
before unfolding the four calls to `execute_NTL`. Each call returns success.
Comparing final values would miss a swap.
The kernel compares the body of `Composes` with a restated goal while the
clause is still a bound variable. The bodies differ only in the names of
generated `LawfulBEq Register` proofs. They do not differ in bounds proofs. Every other comparison is structural.

An example derives the four hint rows and the word `0x002081b3` from
`Composes` for any decoder and dispatcher. Both theorems have that type.

The three controls are valid theorems that the audit must reject.

- `different` gives the decoder the negated experimental function.
- `swapped` exchanges NTL_P1 and NTL_PALL in the selected computation only.
  The kernel accepts the original proof at this type.
- `dropped` adds the premise `w ≠ 0x00500033`, which removes NTL_ALL.

The audit requires the dependencies of `original_word` to equal those of
the original `execute`.

## Local evidence

On macOS arm64 I rebuilt P5a in this checkout with no initial Lake cache.
I downloaded both Lean archives from the pinned release URLs. The installer
matched each archive digest and the complete tree, 13313 files for 4.29.0
and 18224 files for 4.36.0. The import evidence matched the tracked snapshot.
The limits were a 131072 KiB thread stack and 20,000,000 heartbeats.

| Lean | Commit | Result |
|---|---|---|
| 4.29.0 | `98dc76e3c0a9b856c9b98726b713fb04fab16740` | PASS base P5j composition, original specialization and all three controls |
| 4.36.0 | `611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9` | PASS target P5j composition, original specialization and all three controls |

The two result logs are identical. Both contain

```text
REJECTED: different experimental input
REJECTED: swapped NTL hints
REJECTED: dropped NTL hint
'SpinalLean.P5j.open_word' depends on axioms: [propext, Classical.choice, Quot.sound]
```

`open_word` has no external axiom. `original_word` has the same three
foundations and all 73 external axioms of the original dispatcher. This
grants no approval for them. Smoke, scope and whitespace checks passed.
Smoke checks structure only. Linux was not tested. No independent
review or export replay has run.

Full logs are in the ignored directory `SpinalLean/plan/results/P5j/.evidence`
of the implementation checkout. The built `SpinalLean/profiles/add/import/.build`
stays there for an independent replay only. Remove both at integration,
after the reviewer's jobs stop. A clean replay needs neither.

## Limits

V2 must establish and preserve the two register entries, prove normal
execution, apply `tick_pc ()` and relate the continuing PC and GPRs to
the observed events. P5j proves no hardware result. RVFI fidelity and
translation fidelity remain processor assumptions. P5e owns independent
replay. No export, external axiom, reference pin or policy change is approved.

## Integration

An independent Claude Opus 5.5 reviewer accepted commit
`171560e0fa12479ce4107190e18091ff398e5112`. The reviewer used a clean
clone with no hard links and no caches. Both Lean archives were downloaded
again from the pinned URLs. The reviewer compiled 137 modules on Lean
4.29.0 and on 4.36.0 and got identical result logs. Each run rejected the
three controls. The reviewer confirmed the scope of 32,768 words, the
four hint identities and one shared experimental flag for decode and
dispatch. `open_word` depends only on the three foundations.
`original_word` keeps the 73 external axioms of the original dispatcher.
No export and no external axiom is approved.

The reviewer found one wording error. The kernel comparison in the audit
is needed because generated `LawfulBEq Register` proofs have different
names. The first text said bounds proofs. The integrator corrected
[Checks](#checks) in `d1f17578c`. The comment in `Audit.lean` keeps the
old wording, so that the replay inputs stay byte-identical to the reviewed
commit.

The integrator verified that the diff from `12d27203d` stays inside the
paths of `show P5j`, and that the row did not change on main. The
integrator merged it as `475a44ae3184bd8805278dbc099d53e786d80d16` on
`8675f9973`. The composition directory and this record in the merge are
byte-identical to the reviewed commit. Between `12d27203d` and the merge,
main did not change the import, parameters, decode, openDecode, compat or
riscv inputs of the runner. The integrator therefore did not repeat the
Lean replay. The reviewer's run is the only independent replay.

The author's logs and the small text logs of `import/.build` are in the
workspace directory
`.spinallean-paused-20261216/evidence/p5j-v8-mem1-merged/`. They are not
in this fork. The 7.1 GB `import/.build` and the `.evidence` directory
were removed with the implementation checkout. The [limits](#limits)
remain.
