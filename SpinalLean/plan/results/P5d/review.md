# P5d open ADD decode

Base `54e2adbe4f5cf06757e78ca6a2294c2369b67a65` on
`t3/open-decode-parameter-proof`. Changes are limited to
[openDecode](../../../profiles/add/openDecode/) and this record.

## Claim

[SpinalLean.P5d.decode_word](../../../profiles/add/openDecode/P5d.lean)
uses the [P5u decoder](../P5u/review.md) and the [P5b result](../P5b/review.md).
Here `ext_decode` is `SpinalLean.Add.Open.LeanRV64D.Functions.ext_decode`.
The statement is

```lean
∀ (experimental : Unit → Bool) {s : State} {cfg : BitVec 64},
  s.regs.get? Register.cur_privilege = some Privilege.Machine →
  s.regs.get? Register.mseccfg = some cfg →
  ∀ w : BitVec 32, w &&& 0xfe00707f = 0x33 →
    run (ext_decode experimental w) s =
      .ok (addResult (w.extractLsb 11 7) (w.extractLsb 19 15) (w.extractLsb 24 20)) s
```

The word comes from the independent [P0 image](../../../profiles/add/README.md).
The proof leaves `sys_enable_experimental_extensions` as a function argument.
The Zicfilp check reads the two register entries. The proof allows every
value of `mseccfg` and returns the same state. V2 must establish and
preserve those entries.

`decode_add` covers all 32,768 triples of 5-bit indices. It follows the
generated branches using the interpreter lemmas from P5b. When rd and rs1
are zero, rs2 values 2, 3, 4 and 5 select NTL_P1, NTL_PALL, NTL_S1 and
NTL_ALL respectively. Every other triple gives RTYPE with rs2, rs1, rd
and ADD in that order. P5b's `reconstruct` moves this result to any word
that satisfies the mask.

## Replay

Run in Bash at the fork root with the [P5a prerequisites](../P5a/review.md).
Use a private checkout. A clean import needs network access. No seed is used.

```sh
set -e
base=54e2adbe4f5cf06757e78ca6a2294c2369b67a65
d=SpinalLean/profiles/add
python3 -B scripts/spinallean_tasks.py show P5d
scripts/with-lock.sh boom "$d/import/run.sh"
scripts/with-lock.sh boom "$d/openDecode/check.sh"
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope P5d --base "$base"
git diff --check "$base"
```

[The runner](../../../profiles/add/openDecode/check.sh) checks the P5a
inventory and uses each project's own pinned Lean with `lake env`. It
compiles Parameters, P5b, P5d and [the audit](../../../profiles/add/openDecode/Audit.lean).
It removes the temporary Parameters and P5d modules on exit. P5b stays
in the private import build. Remove
`SpinalLean/profiles/add/import/.build` after all dependent jobs stop.

## Local evidence

On macOS arm64 I used a private APFS copy of the P5a build. I ran the
import command again to verify the pinned inputs, both toolchains, the
inventory and the negative controls. The import reused Lake caches.
The P5d limits were a 131072 KiB thread stack, 8,000,000 heartbeats and
recursion depth 8192. Both versions compiled the same proof source.

| Lean | Commit | Result |
|---|---|---|
| 4.29.0 | `98dc76e3c0a9b856c9b98726b713fb04fab16740` | PASS base P5d open decode and both type faults |
| 4.36.0 | `611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9` | PASS target P5d open decode and both type faults |

The audit prints the actual type with `#check`. It reads the theorem
declaration and checks its type against the statement above with
`Lean.Kernel.isDefEq`. It also applies the theorem to `0x002081b3`
and all four NTL words. Both versions reported

```text
'SpinalLean.P5d.decode_word' depends on axioms: [propext, Classical.choice, Quot.sound]
REJECTED: fixed experimental setting
REJECTED: restricted rs1
```

The two controls are valid proofs. The first fixes the function to
`fun _ => false`. The second requires rs1 to be nonzero, which excludes
all four hints. The same kernel comparison returned false for each
weaker type. An error during comparison fails the test.

The foundations-only audit reported no external axioms for
`P5d.decode_word` or `P5d.decode_add`. The separate audit reported the
same three foundations and `sys_enable_experimental_extensions` for each
of the P5u decoder specialization, the original generated decoder and
`P5b.decode_word`. This grants no approval for the external axiom.

Smoke, scope and whitespace checks passed. Smoke checks structure only.
The integrator repeated the import and these checks with no initial Lake
cache. Both toolchains reproduced the two rejection messages. All six
original or specialization reports named only
`sys_enable_experimental_extensions`. All four open reports had no
external axiom. The Lean 4.29.0 reference suite passed, including
`leanchecker` and all ten negative cases. P5e still owns independent
export replay.

## Limits

This is a local proof about decode. It does not compose dispatch, prove
execution effects, transport terms between Lean versions or replay an
export. P5j must use the same parameter for decode and dispatch. P5e owns
independent replay. No reference pin or trust policy changes. This work
makes no hardware claim. The processor assumptions of RVFI fidelity and
translation fidelity remain unchanged.
