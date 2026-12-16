# P5b ADD decode

Base `faac59a16bbd0608f9bb1bd8bf55ac7362d72c87` on
`t3/prove-add-decode-patterns`. Only [decode](../../../profiles/add/decode/)
and this record change. This is a reference proof under [P0](../../../profiles/add/README.md)
and the [P5a import procedure](../P5a/review.md). No random seed is used.

## Result and limits

[The proof](../../../profiles/add/decode/P5b.lean) uses
`SpinalLean.Riscv.run` and the generated `LeanRV64D.Functions.ext_decode`.
For every interpreter state `s` whose register map contains
`cur_privilege = Machine` and `mseccfg = cfg` for any 64-bit `cfg`,
`SpinalLean.P5b.decode_word` proves the following for every 32-bit word.

```lean
w &&& 0xfe00707f = 0x33 →
  run (ext_decode w) s =
    .ok (addResult (w.extractLsb 11 7) (w.extractLsb 19 15) (w.extractLsb 24 20)) s
```

The word comes from independent FETCH. The theorem returns the same
state. It does not require a correct decode, GPR contents or a particular
value of the MLPE bit. The generated Zicfilp test reads the current
privilege and in M mode reads bit 10 of `mseccfg`. A missing register
causes an interpreter error. See `PlatformConfig.lean:6112-6115,6267-6269`
in the stored model and `Sail/ArchSemSequential.lean:50-55` in lean-sail.
`lpad_read` derives the result of the check from both map entries.
A later state invariant must supply those entries.

`mask_encode` and `reconstruct` connect the P0 mask to the register
fields in both directions. `decode_add` quantifies over three independent
`BitVec 5` arguments. All 32,768 triples are covered. The proof unfolds
the generated decoder and follows its branches in order. See
`DecodeExt.lean:238`, `InstsEnd.lean:303-886` and
`ZihintntlTypes.lean:283-307` under `model/LeanRV64D/`.
Lean 4.36 places some binds inside conditionals. The lemmas `step` and
`branch` apply the same interpreter law to the two generated forms.

| Condition | Generated result |
|---|---|
| rd = rs1 = 0, rs2 = 2 | NTL NTL_P1 |
| rd = rs1 = 0, rs2 = 3 | NTL NTL_PALL |
| rd = rs1 = 0, rs2 = 4 | NTL NTL_S1 |
| rd = rs1 = 0, rs2 = 5 | NTL NTL_ALL |
| All other ADD triples | RTYPE (Regidx rs2, Regidx rs1, Regidx rd, ADD) |

`decode_sub` proves RTYPE with SUB for every triple when funct7 is 32.
`sub_not_add` proves that this result differs from `addResult`, including
the four triples that would give NTL with funct7 zero.
[The fault](../../../profiles/add/decode/SubAsAdd.lean) keeps the SUB word
and indices and tries to prove RTYPE with ADD. Both toolchains rejected
`rfl` after rewriting the actual decoder result. The left operation was
`rop.SUB` and the right operation was `rop.ADD`.

## Replay

Use a clean fork and the [P5a prerequisites](../P5a/review.md). Run at
the fork root in Bash. The first build needs the pinned toolchains and
lean-sail. Keep the generated projects private to this checkout.

```sh
set -e
base=faac59a16bbd0608f9bb1bd8bf55ac7362d72c87
d=SpinalLean/profiles/add
python3 -B scripts/spinallean_tasks.py show P5b
scripts/with-lock.sh boom "$d/import/run.sh"
scripts/with-lock.sh boom "$d/decode/check.sh"
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope P5b --base "$base"
git diff --check "$base"
```

[The runner](../../../profiles/add/decode/check.sh) first checks the P5a
snapshot and controls. It uses each project's matching private toolchain
and `lake env lean` for the proof, [audit](../../../profiles/add/decode/Audit.lean)
and fault. The proof uses a 65536 KiB thread stack, 8,000,000 heartbeats
and recursion depth 8192. The audit constructs a state with both registers
for arbitrary `cfg`. It checks `0x002081b3` as ADD x3,x1,x2, all four
`addResult` hint cases, the ADD mask and exclusion of SUB. The general
`decode_word` proof covers the actual decoder on hint words. The
integration test also requires the full theorem for every word,
Machine state and defined `mseccfg` value.

The local macOS arm64 run used an APFS copy of the clean P5a
`profiles/add/import/.build`. Only this private copy was used for the
checks. The import runner above rebuilds it from clean inputs.
The temporary directory `SpinalLean/profiles/add/import/.build` contains
the toolchains, generated sources, Lake projects and logs. Remove it
once the jobs stop.

```text
PASS P5a import inventory and negative controls only
PASS base P5b decode and SUB rejection
PASS target P5b decode and SUB rejection
```

## Axiom report

Lean 4.29.0 at `98dc76e3c0a9b856c9b98726b713fb04fab16740` and
4.36.0 at `611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9` checked the same
proof source. For each of `decode_word`, `decode_add`, `decode_sub`
and `sub_not_add`, both `#print axioms` and the reference dependency
audit reported `propext`, `Quot.sound`, `Classical.choice` and
`sys_enable_experimental_extensions`. The runner compares those lists
with [P5a's decoder inventory](../../../profiles/add/import/evidence/axioms.txt).
The external axiom enters through `hartSupports` at `PlatformConfig.lean` lines 1276, 1290, 1347 and 1395. Its presence in the
transitive dependencies grants no approval. Acceptance under a policy
that excludes it remains open.

The field and mask lemmas pass the foundations-only audit. Both versions
report all three Lean foundations for `mask_encode` and `reconstruct`.
`fields`
uses `propext` and `Quot.sound` on 4.29 and also `Classical.choice`
on 4.36. An earlier local `bv_decide` attempt added a native axiom.
The submitted proofs use bit-vector extraction and concatenation lemmas.

Smoke, task scope and whitespace checks passed. Smoke is structural.
This run did not rebuild the P5a imports from scratch, run the full
reference suite, transport proofs across toolchains or replay an export.
The independent replay checked both versions with the full statement
above. The [separate reference suite](../P5c/review.md) also passed.
The original decoder still needs its external operation.
No dispatch, execution, platform fetch, hardware, retirement or progress
claim follows. The processor assumptions of RVFI fidelity and translation
fidelity remain unchanged. Neither is needed by this decoder theorem.
