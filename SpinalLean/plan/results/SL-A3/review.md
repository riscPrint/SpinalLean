# SL-A3 wrappers in the local HardwareEq check

SL-A3 is an audit ID, not a planner task. Base
`c4689bdb94d8bced4f44c31e8754bc49ac9adf7a`. The implementation commit is `c0016bc08bae0e3c9574fde1d65ac1ea8d0b7389`.
It changes only
[HardwareEq.lean](../../../automation/goals/HardwareEq.lean) and
[Tests.lean](../../../automation/goals/Tests.lean). This record is the only
other change. It does not change the offline checker, the Rocket pins,
the approved axioms, the T1 or T2 packages or any registry.

## Report

The audit reported that the local check in `automation/goals/HardwareEq.lean`
accepts a model that wraps the reference and a theorem closed by `rfl`.

## Two different claims

- **Local** (`SpinalLean.HardwareEq.check`, T0). It compares the type of a
  theorem in the current, trusted Lean environment with a goal built from
  the recipient's binding. It refused only the case where the model and the
  reference had the same name. The [T0 record](../T0/review.md#limits) says
  that "different names alone cannot establish independent definitions".
  The error text "must be distinct definitions" and the test comment
  "a reflexive proof must not certify a reference against itself" state the
  aim of that rule. A wrapper defeats that aim with a new name.
- **Offline** (`checker/SpinalLeanChecker/Check.lean`). It loads the
  reference and the model as separate exports. `addProtected` refuses a
  model declaration that directly uses a declaration of the reference
  export, but only when the model export does not carry its own identical
  declaration (`!ds.contains u`). `dependenciesMatching` refuses a model
  that uses a requirement reference or a pinned semantics name at any
  depth. For the two fixture profiles these names cover all the pinned
  reference's own new declarations. For the Rocket profile they do not;
  that profile also pins the model export digest (`modelSha`). This is the
  claim of independence.

T2 also uses the local check to certify a bridge from the model to a slice
of the model's own body. So the local check cannot require that the two
sides share no user definition. The slice inlines the model, so the slice
does not use the model's name.

## Reproduction on the base

[Repro.lean](#reproduction-file) has five cases with zero or one control.
On the base all five pass:

```text
ACCEPTED directOk        model := difference x y
ACCEPTED transitiveOk    model := direct x y, direct := difference x y
ACCEPTED ctrlOk          one control, body := difference x y
ACCEPTED reverseOk       reference := hw x y, the model is hw
ACCEPTED sharedOk        both sides call common x y
```

The issue is confirmed for the local check: the first four cases certify
an equality that holds by definition, not by any hardware fact.

## Change

`reconstruct` now calls `requireSeparate` after the two type checks.
`dependsOn` follows `getUsedConstantsAsSet` (types and values) through the
checked kernel environment, transitively. Inductive types add their
constructors, and constructors add their type. The check refuses:

- `the hardware model M depends on the reference R`
- `the reference R depends on the hardware model M`

The earlier same-name refusal stays first and keeps its message. All
earlier messages are unchanged. Library operators that both sides use,
for example `BitVec.sub`, do not cause a refusal.

## Tests

[Tests.lean](../../../automation/goals/Tests.lean) adds:

| Case | Expected |
|---|---|
| `wrapper`, no controls, `rfl` | refused, model depends on reference |
| `outer` calls `wrapper`, `rfl` | refused, transitive |
| `gated`, both controls, calls `outer` on the selected arm, `rfl` | refused |
| reference `copied` calls the model `result`, `rfl` | refused, reverse direction |
| `helped` uses its own helper `negated` | accepted (control) |
| `sharedModel` and `sharedReference` call `common`, `rfl` | accepted (known limit) |

The existing `correct` and `packCorrect` acceptances and all 18 earlier
`#guard_msgs` checks are unchanged.

## Observed results

Tools: Lean 4.36.0 at `611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9`,
Lake 5.0.0-src+611c117, Python 3.15.2, macOS arm64. Every Lean job ran under
`with-lock.sh boom`. No seeds are used.

Fault check. The committed `Tests.lean` against the base `HardwareEq.lean`
fails at exactly the four new refusal checks, with no message produced:

```text
NewTests.lean:64:0: error: ❌️ Docstring on `#guard_msgs` does not match generated message:
- error: the hardware model SpinalLean.HardwareEq.Tests.wrapper depends on the reference SpinalLean.HardwareEq.Tests.difference
NewTests.lean:72:0: ... outer depends on the reference ... difference
NewTests.lean:82:0: ... gated depends on the reference ... difference
NewTests.lean:90:0: ... the reference ... copied depends on the hardware model ... result
```

On `c0016bc08`:

```text
REFUSED directOk: the hardware model SLA3.Repro.direct depends on the reference SLA3.Repro.difference
REFUSED transitiveOk: the hardware model SLA3.Repro.transitive depends on the reference SLA3.Repro.difference
REFUSED ctrlOk: the hardware model SLA3.Repro.ctrl depends on the reference SLA3.Repro.difference
REFUSED reverseOk: the reference SLA3.Repro.spec depends on the hardware model SLA3.Repro.hw
ACCEPTED sharedOk
```

- `goals`: `lake build`, `HardwareEq.lean` and `Tests.lean` with warnings
  as errors passed. The five `#print axioms` lines match the T0 record.
- T1 `arithmetic`: `lake build`, `Arithmetic.lean` and
  `--run Examples.lean` passed. The axiom lines and the printed
  `ADD 0x0000000080000000#64, ADDW 0xffffffff80000000#64, zero-extended ADDW 0x0000000080000000#64`
  are unchanged.
- T2 `slice`: `lake build`, `MuxSlice.lean` passed, and the output of
  `Tests.lean` has no diff against [checks.txt](../T2/checks.txt).
- T2 Rocket: [rocket.sh](../T2/rocket.sh) printed
  `PASS Rocket v1 ADD and ADDW hardware slice equalities`. Its input was a
  copy of an existing emitted `RocketALU.lean`. The script checks the
  pinned digest
  `1799df1a79218d3ab6b8dd66018a6e69fad14d7770e109d82a8f1a986c6664f4`
  before use. The model was not emitted again.
- `python3 -B scripts/spinallean-smoke.py` and `git diff --check c4689bdb9`
  passed. `spinallean_tasks.py scope` does not apply, because SL-A3 is not
  a planner ID.

Offline control, not committed. A scratch test module reused the
`test_checker.py` fixtures. It gave a model export with
`aluOut → outer → inner → refAdd`, and a model export that calls `specAdd`.
`specAdd` is not a requirement reference, but it is a pinned semantics
name, so `dependenciesMatching` refuses it by name.
Both gave `MODEL_INVALID` / `INVALID_MODEL` with the reference
declarations kept in the model export and with them removed. The existing
`test_model_must_not_read_the_reference` and the honest acceptance test
also passed (4 tests, OK). `Check.lean` is unchanged.

## Limits

- The local check does not establish independence. A helper that both
  sides call (`viaCommon`) passes, and so does a second copy of the same
  body under a new name. Only the offline checker separates the two
  sides. Use it for any claim of independent evidence.
- The local check still trusts the Lean environment, the imports and the
  recipient's binding, as in the T0 record.
- The dependency walk visits the whole closure in the checked environment,
  including the library. It has no time limit of its own.
- The Rocket check used an existing model file with the pinned digest.
  The Scala emitter was not run.

## Disposition

Confirmed for the local check. Fixed for dependencies in either direction,
direct and transitive. The shared-helper case is a documented limit of the
local claim. The offline checker already enforced independence; no change.
Open: independent review and a merged replay.

## Replay

From the fork root in Bash, after `source spinal-boom/env.sh` from the
saviour root. Set `WS` to the saviour root and `OUT` to a scratch directory.

```sh
set -e
base=c4689bdb94d8bced4f44c31e8754bc49ac9adf7a
lock="$WS/risc-v-workstation/scripts/with-lock.sh"
"$lock" boom bash -ec '
  cd SpinalLean/automation/goals
  lake build
  lake env lean -DwarningAsError=true HardwareEq.lean
  lake env lean -DwarningAsError=true Tests.lean
  cd ../arithmetic
  lake build
  lake env lean -DwarningAsError=true Arithmetic.lean
  lake env lean -DwarningAsError=true --run Examples.lean
  cd ../slice
  lake build
  lake env lean -DwarningAsError=true MuxSlice.lean
  lake env lean -DwarningAsError=true Tests.lean > "$1/slice-checks.txt"
  diff -u ../../plan/results/T2/checks.txt "$1/slice-checks.txt"
' bash "$OUT"
# Fault: the new tests against the base checker must fail at the four new refusals only.
mkdir -p "$OUT/base"
for f in lakefile.toml lean-toolchain lake-manifest.json HardwareEq.lean; do
  git show "$base:SpinalLean/automation/goals/$f" > "$OUT/base/$f"
done
cp SpinalLean/automation/goals/Tests.lean "$OUT/base/NewTests.lean"
"$lock" boom bash -c 'cd "$1" && lake build && lake env lean -DwarningAsError=true NewTests.lean' \
  bash "$OUT/base" || true
python3 -B scripts/spinallean-smoke.py
git diff --check "$base"
```

For the Rocket check, follow the [T2 replay](../T2/review.md#replay).
Remove `.lake` under `automation/goals`, `automation/arithmetic`,
`automation/slice` and `$OUT` afterwards.

## Reproduction file

This is the exact file of the recorded runs. Run it as
`lake env lean Repro.lean` in `automation/goals`.

```lean
import HardwareEq
namespace SLA3.Repro
open Lean Elab.Command SpinalLean.HardwareEq

def difference (x y : BitVec 4) := x - y
def req : Request := { left := "x", right := "y", output := "z", controls := [], reference := ``difference }
def bind (m : Name) : Binding :=
  { model := m, controls := [], left := ⟨"x", 4⟩, right := ⟨"y", 4⟩, output := ⟨"z", 4⟩ }

-- Direct wrapper.
def direct (x y : BitVec 4) := difference x y
theorem directOk (x y : BitVec 4) : direct x y = difference x y := rfl
run_cmd liftCoreM do
  try check (bind ``direct) req ``directOk; logInfo "ACCEPTED directOk"
  catch e => logInfo m!"REFUSED directOk: {e.toMessageData}"
-- Transitive wrapper.
def transitive (x y : BitVec 4) := direct x y
theorem transitiveOk (x y : BitVec 4) : transitive x y = difference x y := rfl
run_cmd liftCoreM do
  try check (bind ``transitive) req ``transitiveOk; logInfo "ACCEPTED transitiveOk"
  catch e => logInfo m!"REFUSED transitiveOk: {e.toMessageData}"
-- Wrapper with a control.
def ctrl (_ : BitVec 1) (x y : BitVec 4) := difference x y
theorem ctrlOk (x y : BitVec 4) : ctrl 1#1 x y = difference x y := rfl
run_cmd liftCoreM do
  try check { bind ``ctrl with controls := [⟨"en", 1⟩] } { req with controls := [("en", 1)] } ``ctrlOk; logInfo "ACCEPTED ctrlOk"
  catch e => logInfo m!"REFUSED ctrlOk: {e.toMessageData}"
-- Reverse: reference defined from the model.
def hw (x y : BitVec 4) := x + y
def spec (x y : BitVec 4) := hw x y
theorem reverseOk (x y : BitVec 4) : hw x y = spec x y := rfl
run_cmd liftCoreM do
  try check (bind ``hw) { req with reference := ``spec } ``reverseOk; logInfo "ACCEPTED reverseOk"
  catch e => logInfo m!"REFUSED reverseOk: {e.toMessageData}"
-- Common helper (both call it).
def common (x y : BitVec 4) := x * y
def hw2 (x y : BitVec 4) := common x y
def spec2 (x y : BitVec 4) := common x y
theorem sharedOk (x y : BitVec 4) : hw2 x y = spec2 x y := rfl
run_cmd liftCoreM do
  try check (bind ``hw2) { req with reference := ``spec2 } ``sharedOk; logInfo "ACCEPTED sharedOk"
  catch e => logInfo m!"REFUSED sharedOk: {e.toMessageData}"
end SLA3.Repro
```

## Integration

SL-A3 is an audit ID. It has no planner row and no entry in
[completed.json](../../completed.json). The integration closes no planner
task.

The reviewed commit `76b61064d` (base `c4689bdb9`) was merged with
`--no-ff` as `349a71134856756e8a0fea48762cc96b02a713c2` on `49772d25b`.
The diff from `49772d25b` to the merge is byte-identical to the reviewed
diff from `c4689bdb9` to `76b61064d`. The merge changes only
`automation/goals/HardwareEq.lean`, `automation/goals/Tests.lean` and this
record. Before the merge, a fetch showed that `origin/spinallean` was
`49772d25b` and contained `8f95b549c`, so the merge is a fast-forward of
`origin`.

An independent review accepted the change, including a recheck of the
Rocket wording at `76b61064d`. That commit changes only the comment of
`check` and the matching sentence in [Two different claims](#two-different-claims):
the names that the offline checker refuses cover all the pinned reference's
own new declarations for the two fixture profiles only. The Rocket profile
also pins the model export digest (`modelSha`).

The integrator ran the [replay](#replay) on a `git archive` of the merge
(tree `0f499028e`), in a directory that is not below a Git checkout, in one
`scripts/with-lock.sh boom` job with `spinal-boom/env.sh`. Lean 4.36.0,
Python 3.15.2 and OpenJDK 21.0.13 were used.

| Step | Result |
|---|---|
| T0 goals: `lake build`, `HardwareEq.lean`, `Tests.lean` | exit 0; the five `#print axioms` lines equal the [T0 record](../T0/review.md) |
| T1 arithmetic: `lake build`, `Arithmetic.lean`, `--run Examples.lean` | exit 0; each axiom line lists only `propext` |
| T2 slice: `lake build`, `MuxSlice.lean`, `Tests.lean` | exit 0; the output equals `T2/checks.txt` |
| Fault: the new `Tests.lean` against the base `HardwareEq.lean` | the build exits 0 and the check exits 1 with exactly four errors, at lines 64, 72, 82 and 90: the four new refusals |
| Rocket: emit from the pinned `spinal-boom` `24c1ddd6` with the merged backend | exit 0; 11 `ok:` checks; `RocketALU.v` `3e7ebffd…` |
| Rocket model digest | `RocketALU.lean` `1799df1a…`, the pinned `modelSha` |
| T2 `rocket.sh` | `PASS Rocket v1 ADD and ADDW hardware slice equalities` |

The pinned Rocket sources were prepared with the steps of
`scripts/prepare-rocket.sh`, but fetched from the local `spinal-boom` clone.
The emitted digests equal those of the earlier combined replay on
`8f95b549c`. Smoke on Python 3.15.2 and 3.11.18, the planner check
(190 tasks, 71 closed, unchanged) and `git diff --check` passed on the merge.
Logs are in the workspace directory
`.spinallean-paused-20261216/evidence/sla3-merged/`. They are not in this fork.

The [limits](#limits) still apply. The local check does not establish
independence: a shared helper or a copy of the same body passes. Only the
offline checker separates the two sides, and for Rocket that rests on the
`modelSha` pin, not on the refused names. The offline checker, the Rocket
pins, the approved axioms and the trust base are unchanged.
