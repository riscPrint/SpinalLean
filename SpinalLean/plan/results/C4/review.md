# C4 counter agreement

Base `1ba1da34b79bad35ead8075320669515bb29798a`. The change covers
[rtl/sequential/counter](../../../rtl/sequential/counter/) and this record.

## Claim

[CounterAgreement.lean](../../../rtl/sequential/counter/CounterAgreement.lean)
imports the [backend Counter](../../../automation/invariants/Counter.lean)
and the [C1s RTL bank](../../../rtl/sequential/lower/CounterRtl.lean).
One step is one rising edge of `clk`. Inputs are stable two-state values.
Both models report settled outputs before the edge and update the register
at the edge. In this circuit `up` selects data. There is no clock enable.
Synchronous reset has priority over `up`.

* `Related s q` means `s.count = q ()`. The theorem `initial` gives a matching
  initial state in each direction for every four-bit value, including 10 to 15.
* `encode` maps each of `up` and `reset` from `Bool` to `BitVec 1` with
  `BitVec.ofBool`. The theorem `encode_decode` covers every RTL input pair.
* `Agree` requires equal four-bit output counts and equality of the encoded
  backend `last` with the one-bit RTL `last`.
* `step_agrees` uses `decide` on all 16 counts and four input pairs after
  identifying the single RTL cell with the backend count. There is no
  bound on the count and no reset premise.
* `trace` uses induction on the edge index. It starts with any related
  states and uses the two imported trace functions throughout.

The step and trace conclusions for related `s` and `q` are

```lean
-- For every i : Inputs
Agree (eval s i) (bank.eval q (encode i)) ∧
Related (next s i) (bank.next q (encode i))

-- For every i : Nat → Inputs and n : Nat
Related (stateAt s i n) (bank.stateAt q (encode ∘ i) n) ∧
Agree (observe s i n) (bank.observe q (encode ∘ i) n)
```

## Fault

[PriorityFault.lean](../../../rtl/sequential/counter/PriorityFault.lean)
changes only the reset seen by the RTL register data function when `up`
is high. The theorem `priority` checks the resulting enable-first rule on
all 64 transitions. The theorem `rejects_fault` refutes the step claim for
that bank. The theorem `witness` checks the following observations from
every starting count `c`.

| Edge | up | reset | Backend count before edge | RTL count before edge | Faulty count before edge |
|---|---|---|---|---|---|
| 0 | 0 | 1 | c | c | c |
| 1 | 1 | 1 | 0 | 0 | 0 |
| 2 | 0 | 0 | 0 | 0 | 1 |

The reset at edge 0 makes the conflict at edge 1 reachable from every
initial state. The difference first appears at the next observation.

## Replay

Use Bash in a clean fork checkout. Install Lean 4.36.0 with elan.
Put JDK 21, sbt, Python 3.11 or later and Yosys 0.64+174
(`18b832247-dirty`) on PATH. Use the SpinalHDL 1.15.0 release dependencies.
No seed is needed.

For independent replay, regenerate both artifacts from the same release test. Check that
exactly one test passed. As in [C1s](../C1s/review.md), the Git ceiling
keeps the changing checkout revision out of the Verilog header.
Compare both files without editing either one.

```sh
set -e
(
  unset RVW_SPINAL_SOURCE
  export GIT_CEILING_DIRECTORIES="$PWD/SpinalLean"
  cd SpinalLean/backend
  ../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' \
    'testOnly spinallean.SequentialProofSpec -- -z "a counter invariant holds"'
  cmp target/lean-tests/proof-counter/Counter.lean ../automation/invariants/Counter.lean
  cmp target/lean-tests/proof-counter/Counter.v ../rtl/sequential/lower/Counter.v
)
```

For the focused checks, start at the fork root with the tracked inputs.
The default lowering compares fresh Lean bytes with the imported
`CounterRtl.lean`. Then build and check both proof modules.

```sh
set -e
base=1ba1da34b79bad35ead8075320669515bb29798a
(
  cd SpinalLean/rtl/sequential/lower
  ../../../../scripts/with-lock.sh boom bash -ec '
    python3 -B lower.py
    python3 -B -m unittest discover -v
  '
)
(
  cd SpinalLean/rtl/sequential/counter
  ../../../../scripts/with-lock.sh boom bash -ec '
    lake --version
    lake env lean --version
    lake build
    lake env lean -DwarningAsError=true CounterAgreement.lean
    lake env lean -DwarningAsError=true PriorityFault.lean
  '
)
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope C4 --base "$base"
git diff --check "$base"
```

To expose the diagnostic, run this separately after the build. It removes
the error guard from the input stream only. Expect exit 1 and a false
equality for the count at edge 2.

```sh
(
  cd SpinalLean/rtl/sequential/counter
  sed '/^\/--$/,/^#guard_msgs in$/d' PriorityFault.lean |
    ../../../../scripts/with-lock.sh boom lake env lean -DwarningAsError=true --stdin
)
```

For integration, also run the following suites from the root with
Verilator 5 and pytest installed.

```sh
scripts/with-lock.sh boom bash -ec '
  (cd SpinalLean/rtl && python3.11 -B -m pytest -q -p no:cacheprovider tests)
  (cd SpinalLean/checker && lake build && python3 -B -m unittest discover -s tests)
'
```

## Focused evidence

On macOS arm64, Python 3.15.2 and the pinned Yosys reproduced the saved lowering.
All 11 C1s Python tests passed. I checked these inputs with `shasum -a 256`.

| File | SHA-256 |
|---|---|
| Counter.lean | `4170f8aff43b3c51e2bdeb543d918ae32de1dd604d9606328052e5814d6bd237` |
| Counter.v | `bd774966b7a8cc8d0028dbbcb1bc473852ffdc827d7fa3a28573ebfe24ff1d8b` |
| CounterRtl.lean | `441cab0644b6de7b0043c8cea41210a678d7fc1ff918f38d0cdf9b75eed60f4e` |

Lake 5.0.0-src+611c117 completed all 19 jobs from a clean build.
Both direct Lean 4.36.0 checks passed with warnings treated as errors.
The `#print axioms` reports stayed within the
[permitted dependencies](../../../backend/SEQUENTIAL.md#permitted-dependencies).

| Theorem | Axioms |
|---|---|
| `initial` | None |
| `encode_decode` | `propext`, `Quot.sound` |
| `step_agrees`, `trace`, `priority`, `witness`, `rejects_fault` | `propext`, `Classical.choice`, `Quot.sound` |

The unguarded command exited with status 1. Lean reported that
`(upFirst.observe (fun x => 0) (encode ∘ stimulus) 2).count = 0`
is false. The guarded example passed. Smoke, C4 scope and
`git diff --check` passed.

## Independent replay

The integrator started from a clean archive of `5f8123d4a`. One release
test on Scala 2.13.14 generated both files in the same run. Both byte
comparisons passed. A fresh lowering matched the third digest above.
All 11 lowering tests and 19 Lake jobs passed. Both direct checks gave
the seven axiom lists above. Removing the guard gave exit 1 for the
false edge 2 equality. All 100 RTL tests and 58 checker tests passed.

## Trust and cleanup

Lean checks the relation between the two imported definitions. It relies on
the Lean kernel and the reported axioms. Applying the result to the release
circuit also relies on artifact identity, the port mapping, Yosys, the C1s
Python checks and register cut, the netlist reader and printer, the
[cell operations](../../../rtl/SpinalLeanRtl/Semantics.lean) and the
[C0 sampling rules](../../../rtl/sequential/semantics/Dff.lean).
The proof does not verify the Scala elaborator, Verilog generator or
lowering process. It covers this one synchronous counter. It changes no
checker policy or certificate and makes no processor claim.

After the jobs stop, the disposable Lake output is `.lake` under
`SpinalLean/automation/invariants`, `SpinalLean/rtl` and its
`sequential/{semantics,lower,counter}` directories. Release replay also
uses `target`, `project/target` and `project/project` under
`SpinalLean/backend`.
