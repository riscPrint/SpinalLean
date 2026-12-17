# P5t change audit for the ADD reference

Base `0dacd51b53476c629e31824b59fcdb64e47ea173`. The [P5a import](../P5a/review.md) supplies the roots, patches, toolchain pins and model term dumps. The audit must account for each model change once. It must refuse a missing entry and a recursion failure.

**Transport remains UNKNOWN.** The [results](../../../profiles/add/transport/results.tsv) cover every row of the [model difference list](../../../profiles/add/import/evidence/changes-model.txt). A local equality uses the target definitions of other model constants. That equality alone cannot establish agreement of the full roots. This audit approves no export, external axiom or new version of the Rocket reference.

## What the kernel checked

[Check.lean](../../../profiles/add/transport/Check.lean) checks the Lean 4.29.0 terms in the Lean 4.36.0 environment. It runs [Transport.lean](../../../compat/lean/Transport.lean) with a [local patch](../../../profiles/add/transport/search.patch) in a temporary directory. The original stays unchanged. Each trial starts with the current checked environment. An unsuccessful trial restores the saved state. The driver checks the declaration kind and collects the axiom dependencies of each new result.

| Model entries | Result |
|---|---|
| 5,211 equal dumps | Same declaration header and terms under the comparison rules. The tool ignores metadata. |
| 704 changed definitions | 615 by `rfl`. One by a case split and the monad laws for `execute_RTYPE`. 88 open. |
| Six changed theorem statements | A target theorem proves each rebuilt statement. |
| Four declarations in the base closure only | Rebuilt in the target. This includes helpers that exist outside the target closure. |
| 13 declarations in the target closure only | Checked for safe kind and use by a changed target. No separate equality claim. |

Four helper names in `encdec_backwards` have reversed numeric suffixes. The driver compares their full dumped statements without the names. It pairs suffixes 1 and 4, and 2 and 3. The kernel then checks that the actual matched target theorem inhabits each corresponding rebuilt statement. The driver also checks three renamed vector matchers. For `execute_VFNUNARY0` the old matcher 1 is matcher 3. For `execute_VFUNARY1` the old matchers 1 and 3 are 3 and 5. Their dumped types and bodies must agree after ignoring just the name in the header. Apply all seven pairs simultaneously after the original inventory comparison. The last ledger column names each target. The original name-based inventory stays unchanged.

For a definition, the first attempt is an equality by reflexivity. Only a kernel declaration-type mismatch on the reflexivity proof can lead to another method. Only `execute_RTYPE` also gets a search by the monad laws. A kernel application type mismatch is a separate open case. Any unexpected error, including a kernel recursion failure, stops the audit. Each declaration gets a separate Lean task and a limit of 3,500,000 raw kernel heartbeats. The driver gives the Lean process 600 seconds after import and compilation of the comparison module. A timeout cannot supply a proof. Two earlier searches without this per-declaration policy exceeded wall limits of 430 and 395 seconds. Neither supplied evidence.

## What stays open

Of the 88 open definitions, 48 have no proof from the bounded search and 37 hit the kernel budget. Rebuilt terms produced one application type mismatch. Two require absent constants, `Option.instBEq` and `instLawfulBEqChar`. These outcomes show no inequivalence. The decoder helper `encdec_backwards` is open even though all six changed theorem statements passed.

In each version, 277 locally checked definitions depend on open definitions. Following references in the model dumps from `execute` reaches 87 open definitions. The `ext_decode` closure has four, namely `architecture`, `check_stateen_bit._mutual`, `encdec_backwards` and `read_senvcfg`. The five other roots reach none. These are syntactic dependencies. A branch can mention a definition even when that branch never executes for an ADD.

The [work table](../../../profiles/add/transport/work.tsv) assigns every open definition once. The [driver](../../../profiles/add/transport/run.py) checks that this table and the open results name exactly the same declarations. The groups identify work to do. They do not assert that each function runs on ADD or that it is safe to drop any proof.

The dependency column lists the actual transitive axiom names. 284 local results use at least one of the 73 original external operations. The audit rejects any other axiom outside `propext`, `Classical.choice` and `Quot.sound`. Presence in this inventory grants no permission to assume an operation. The open reference proofs and specialization links have separate audits.

The [toolchain list](../../../profiles/add/import/evidence/changes-core.txt) has 1,194 identical declarations, 94 changed, 64 in the base only and 242 in the target only. For example, `Decidable.isTrue` and `Decidable.isFalse` change from constructors to definitions. The audit uses the target kernel and standard library. It does not prove equivalence of these libraries, code generation, the metaprogram or the original Sail sources.

## Replay

Use Bash from a clean fork root. Use the [P5a prerequisites](../P5a/review.md#reproduce), the normal Lean task manager and Python 3.11 or later. Use a fresh private import directory for a clean rebuild. Do not use `-j0`. There is no random seed.

```sh
set -e
d=SpinalLean/profiles/add/transport
test ! -e "$d/../import/.build"
status=0
log=$(mktemp)
trap 'rm -f "$log"' EXIT
scripts/with-lock.sh boom "$d/check.sh" > "$log" 2>&1 || status=$?
test "$status" = 2
test "$(grep -c '^REJECTED ' "$log")" = 8
tail -2 "$log"
grep -Fx 'UNKNOWN: local proofs remain open' "$log"
cmp "$d/results.tsv" "$d/../import/.build/transport.tsv"
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope P5t --base 0dacd51b53476c629e31824b59fcdb64e47ea173
git diff --check 0dacd51b53476c629e31824b59fcdb64e47ea173
```

Check the eight `REJECTED` messages, the exact ledger comparison and the final two lines. The controls remove a checked definition, duplicate a result, inject both frontend and kernel recursion errors, drop a helper mapping, truncate the log, simulate exit 124 and introduce `sorryAx`. They operate on the actual Lean report. A failure of the build, dependencies or ledger comparison is an error. Exit 2 alone cannot distinguish the expected result from a failing build tool. Require the final message, all eight controls and a byte match against a newly written ledger.

```text
ACCOUNTED 727 entries: {'CHECKED': 622, 'OPEN': 88, 'REBUILT': 4, 'TARGET': 13}
UNKNOWN: local proofs remain open
```

The first macOS arm64 replay started without a Lake cache. It used
local copies of both pinned Lean archives. The installer verified their
hashes and the full toolchain trees. The second replay reused those
rebuilt imports and repeated the source, toolchain and evidence checks.
Each run rejected all eight faults and returned exit 2 with the message
above. Both ledgers matched the tracked file byte for byte.

The independent reference suite used the unchanged Sail and compatibility
sources. The regenerated reference matched the approved digest. Nanoda
reported zero type errors and one known pretty-printer error. The Lean
4.36 checker replayed 1,917 declarations. This checks the existing
reference only. It grants no approval for the transport or the new roots.
