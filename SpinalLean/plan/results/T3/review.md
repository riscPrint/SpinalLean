# T3 counter induction

Base `52bc247fad51c307666ba988ff413d7ff3d5d8b2`. The proof establishes the
[original bound](../../../backend/src/test/scala/spinallean/SequentialProofSpec.scala)
for the generated four-bit [Counter](../../../backend/src/test/scala/spinallean/SequentialDesigns.scala).

```lean
∀ (s : State) (i : Nat → Inputs) (k : Nat), (i k).reset = true →
  ∀ n : Nat, (stateAt s i (k + 1 + n)).count ≤ 9
```

All initial states are legal. Omitting the base proof must leave a reset
obligation. Removing the reset premise makes the bound false. With count 12,
reset false and up false, the count after one edge is still 12.

## Proof

[Invariants.lean](../../../automation/invariants/Invariants.lean) takes a step
function, a reset predicate on inputs, a proposed invariant and a target
property. The request defines three propositions before any proofs are given.
[CounterProof.lean](../../../automation/invariants/CounterProof.lean) checks
the following types by definitional equality with `change`.

| Goal | Counter instance |
|---|---|
| Reset | For all `s i`, if `i.reset = true` then `(next s i).count < 10`. |
| Preservation | For all `s i`, if `s.count < 10` then `(next s i).count < 10`. |
| Consequence | For all `s`, if `s.count < 10` then `s.count ≤ 9`. |

The counter proofs use kernel reduction with `decide` on the finite fields.
The generic theorem `afterReset` requires all three proofs and a step equation
for the supplied trace. The emitted `stateAt` satisfies this equation by
`rfl`. Induction on `n` starts at state `k + 1`. No condition restricts inputs
before or after edge `k`. The synchronous reset can coincide with `up`.
The theorem `reached` shows that a reset and nine increments reach 9 from
any starting state.

## Replay

Use Bash from a clean fork checkout. Install Lean 4.36.0 with elan. The
Lake package has no external dependencies. To regenerate the model, also
use JDK 21 and sbt with the release dependencies available. No seed is used.

```sh
set -e
base=52bc247fad51c307666ba988ff413d7ff3d5d8b2
(
  unset RVW_SPINAL_SOURCE
  cd SpinalLean/backend
  ../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' \
    'testOnly spinallean.SequentialProofSpec -- -z "a counter invariant holds"'
  cmp target/lean-tests/proof-counter/Counter.lean ../automation/invariants/Counter.lean
)
(
  cd SpinalLean/automation/invariants
  ../../../scripts/with-lock.sh boom bash -ec '
    lake --version
    lake env lean --version
    lake build
    lake env lean -DwarningAsError=true Invariants.lean
    lake env lean -DwarningAsError=true Counter.lean
    lake env lean -DwarningAsError=true CounterProof.lean
    lake env lean -DwarningAsError=true --run Tests.lean
  '
)
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope T3 --base "$base"
git diff --check "$base"
```

The backend command selects the original positive test. Check that exactly
one test passed. The comparison uses the generated module only. The Lake
package does not import the backend test's hand-written `Proof.lean`.

## Fault replay

The [tests](../../../automation/invariants/Tests.lean) require the missing
base case to leave exactly `request.Reset` open. The theorem `withoutReset`
refutes the universal bound with the reset premise removed. It uses
`witness` at `k = 0` and `n = 0`. To see the two rejection diagnostics,
run this block after the build. Each Lean command must exit with status 1.

```sh
(
  cd SpinalLean/automation/invariants
  ../../../scripts/with-lock.sh boom bash <<'FAULTS'
sed '/^-- Omit only/,/^#guard_msgs in/d' Tests.lean | lake env lean -DwarningAsError=true --stdin
echo "missing base exit $?"
lake env lean -DwarningAsError=true --stdin <<'EOF'
import CounterProof
open SpinalLean.Generated.Counter SpinalLean.CounterProof
example : (stateAt { count := 12 } idle 1).count ≤ 9 := by decide
EOF
echo "false bound exit $?"
FAULTS
)
```

## Evidence

The release build used SpinalHDL 1.15.0, Scala 2.13.14, sbt 1.10.7 and
Temurin 21.0.13 on macOS arm64. The selected Scala test passed (1 of 1).
The [saved Counter.lean](../../../automation/invariants/Counter.lean)
matched the fresh emission byte for byte. Its SHA-256 was
`4170f8aff43b3c51e2bdeb543d918ae32de1dd604d9606328052e5814d6bd237`.

Lake 5.0.0-src+611c117 built all nine jobs from an absent `.lake` directory
with Lean 4.36.0 (`611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9`). All four
source checks passed with warnings treated as errors. The executable checked
all 16 counts and four input pairs for reset and preservation. It printed

```text
64 transitions checked. Reset at edge 2 gives [12, 12, 12, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 0]. Without reset, 12 holds at 12.
```

`#print axioms` reported no axioms for `afterReset`. It reported exactly
`[propext, Classical.choice, Quot.sound]` for each of `reset`,
`preservation`, `consequence`, `bounded`, `reached`, `witness` and
`withoutReset`. The test module checks this allowlist transitively at elaboration.

Both unguarded Lean commands exited with status 1. The first reported
`unsolved goals` with only `⊢ request.Reset`. The second reported that
`decide` proved `(stateAt { count := 12 } idle 1).count ≤ 9` false.
The kernel proof of the negated universal claim is independent of these
diagnostics. Smoke, scope and whitespace checks passed with Python 3.15.2
for the repository scripts.

The disposable sbt directories were `SpinalLean/backend/target/`,
`SpinalLean/backend/project/target/` and `SpinalLean/backend/project/project/`.
The disposable Lake directory was `SpinalLean/automation/invariants/.lake/`.
These can be removed after replay in a clean checkout.

## Limits

The result covers the emitted deterministic counter under the
[sequential contract](../../../backend/SEQUENTIAL.md). The inputs and state
are two-state values sampled at one rising edge per step. The proof does
not establish the bound at the reset edge itself. It does not prove RTL
correspondence, general compiler correctness or automatic invariant discovery.
No processor package or reference model is involved.
