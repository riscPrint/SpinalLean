# P5t change audit for the ADD reference

Base `0dacd51b53476c629e31824b59fcdb64e47ea173`. The [P5a import](../P5a/review.md) supplies the roots, patches, toolchain pins and model term dumps. The audit must account for each model change once. It must refuse a missing entry and a recursion failure.

**Transport remains UNKNOWN.** The [results](../../../profiles/add/transport/results.tsv) cover every row of the [model difference list](../../../profiles/add/import/evidence/changes-model.txt). A local equality uses the target definitions of other model constants. That equality alone cannot establish agreement of the full roots. This audit approves no export, external axiom or new version of the Rocket reference.

## What the kernel checked

[Check.lean](../../../profiles/add/transport/Check.lean) checks the Lean 4.29.0 terms in the Lean 4.36.0 environment. It runs [Transport.lean](../../../compat/lean/Transport.lean) with a [local patch](../../../profiles/add/transport/search.patch) in a temporary directory. The original stays unchanged. Each trial starts with the current checked environment. An unsuccessful trial restores the saved state. The driver checks the declaration kind and collects the axiom dependencies of each new result.

| Model entries | Result |
|---|---|
| 5,211 equal dumps | Same declaration header and terms under the comparison rules. The tool ignores metadata. |
| 704 changed definitions | 611 by `rfl`. One by a case split and the monad laws for `execute_RTYPE`. 92 open. |
| Six changed theorem statements | A target theorem proves each rebuilt statement. |
| Four declarations in the base closure only | Rebuilt in the target. This includes helpers that exist outside the target closure. |
| 13 declarations in the target closure only | Checked for safe kind and use by a changed target. No separate equality claim. |

Four helper names in `encdec_backwards` have reversed numeric suffixes. The driver compares their full dumped statements without the names. It pairs suffixes 1 and 4, and 2 and 3. The kernel then checks that the actual matched target theorem inhabits each corresponding rebuilt statement. This pairing applies only after the original inventory comparison.

For a definition, the first attempt is an equality by reflexivity. Only `execute_RTYPE` also gets a search by the monad laws. Each declaration gets a separate Lean task and a limit of 3,500,000 raw kernel heartbeats. The driver gives the Lean process 600 seconds after import and compilation of the comparison module. A timeout cannot supply a proof. Two earlier searches without this per-declaration policy exceeded wall limits of 430 and 395 seconds. Neither supplied evidence.

## What stays open

Of the 92 open definitions, 51 have no proof from the bounded search and 34 hit the kernel budget. Five rebuilt terms produced a type mismatch. Two require absent constants, `Option.instBEq` and `instLawfulBEqChar`. These outcomes show no inequivalence. The decoder helper `encdec_backwards` is open even though all six changed theorem statements passed.

The [work table](../../../profiles/add/transport/work.tsv) assigns every open definition once. The [driver](../../../profiles/add/transport/run.py) checks that this table and the open results name exactly the same declarations. The groups identify work to do. They do not assert that each function runs on ADD or that it is safe to drop any proof.

The dependency column lists the actual transitive axiom names. 283 local results use at least one of the 73 original external operations. The audit rejects any other axiom outside `propext`, `Classical.choice` and `Quot.sound`. Presence in this inventory grants no permission to assume an operation. The open reference proofs and specialization links have separate audits.

The [toolchain list](../../../profiles/add/import/evidence/changes-core.txt) has 1,194 identical declarations, 94 changed, 64 in the base only and 242 in the target only. For example, `Decidable.isTrue` and `Decidable.isFalse` change from constructors to definitions. The audit uses the target kernel and standard library. It does not prove equivalence of these libraries, code generation, the metaprogram or the original Sail sources.

## Replay

Use Bash from a clean fork root. Use the [P5a prerequisites](../P5a/review.md#reproduce), the normal Lean task manager and Python 3.11 or later. Use a fresh private import directory for a clean rebuild. Do not use `-j0`. There is no random seed.

```sh
set -e
d=SpinalLean/profiles/add/transport
test ! -e "$d/../import/.build"
status=0
scripts/with-lock.sh boom "$d/check.sh" || status=$?
test "$status" = 2
cmp "$d/results.tsv" "$d/../import/.build/transport.tsv"
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope P5t --base 0dacd51b53476c629e31824b59fcdb64e47ea173
git diff --check 0dacd51b53476c629e31824b59fcdb64e47ea173
```

Check the six `REJECTED` messages, the exact ledger comparison and the final two lines. The controls remove a checked definition, duplicate a result, insert a recursion-limit error, truncate the log, simulate exit 124 and introduce `sorryAx`. They operate on the actual Lean report. A failure of the build, dependencies or ledger comparison is an error. Exit 2 is reserved for the reproduced open result.

```text
ACCOUNTED 727 entries: {'CHECKED': 618, 'OPEN': 92, 'REBUILT': 4, 'TARGET': 13}
UNKNOWN: local proofs remain open
```

The recorded run on macOS arm64 used a private copy of the P5a build. The script checked the complete toolchain trees, sources and import evidence again. Remove `SpinalLean/profiles/add/import/.build` after all local users finish. No approved checker input or pilot evidence changed.
