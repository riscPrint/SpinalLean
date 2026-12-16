# T4 invariant proof budget

Base `aa7ccf1b1b062fc73aadaf28eec62ed5482cebce`. The change covers
[automation/unknown](../../../automation/unknown/) and this review.
It uses [T3](../../../automation/invariants/Invariants.lean) unchanged.

## Claim and fault

The [fixture](../../../automation/unknown/Tests.lean) is an eight-bit
counter. Reset sets it to zero. Each other edge adds two modulo 256.
All starting states and both input values are legal. The claim is
`SpinalLean.Invariants.Obligations SpinalLean.EvenCounter.request`.
For `s : BitVec 8` and `r : Bool`, its three fields require these proofs.

| Goal | Proposition |
|---|---|
| Reset | `∀ s r, r = true → step s r &&& 1 = 0` |
| Preservation | `∀ s r, s &&& 1 = 0 → step s r &&& 1 = 0` |
| Consequence | `∀ s, s &&& 1 = 0 → s.toNat % 2 = 0` |

A finite decision procedure must reduce the quantified expressions in the
kernel. Preservation ranges over 512 state and input pairs. The low budget
must exhaust the kernel limit on preservation and consequence. Treating
either timeout as success must fail the test.

## Method

[Budget.lean](../../../automation/unknown/Budget.lean) constructs each
goal from the T3 request and uses `mkDecideProof` to build a candidate.
Each theorem gets its own Lean task. It calls `Environment.addDeclCore`
and waits for that result before it checks the next theorem. The kernel
counts calls to its [heartbeat check](https://github.com/leanprover/lean4/blob/611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9/src/runtime/interrupt.cpp).
Changing the limit does not clear the counter. The
[task manager](https://github.com/leanprover/lean4/blob/611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9/src/runtime/object.cpp)
clears it at task entry. Use the default task manager or at least one
worker. The elaborator counts allocations separately. The kernel scales
the recursion input of 1,000 by 16 in this build.

Only `Kernel.Exception.deterministicTimeout` adds the goal to the open
list. The runner continues to the next goal. Any open goal makes the
request `UNKNOWN`. Other errors propagate. A failed attempt supplies no
counterexample. This runner issues no `DISPROVED` verdict.

The runner rejects existing claim names. It installs the new environment
only after kernel success and a transitive axiom audit. The test checks
the two open names and verifies that both declarations are absent before
it discards the low-budget environment. The second run uses the same
names, request and procedure. It must supply all three fields of the
T3 theorem.

## Replay

Use Bash at the fork root with Python 3.11 or later and the pinned Lean
toolchain available through elan. Start with a clean checkout. No seed,
external packages or hardware are required.

```sh
set -e
base=aa7ccf1b1b062fc73aadaf28eec62ed5482cebce
(
  cd SpinalLean/automation/unknown
  test ! -e .lake
  test ! -e ../invariants/.lake
  ../../../scripts/with-lock.sh boom bash -ec '
    lake --version
    lake env lean --version
    lake build
    lake env lean -DwarningAsError=true Budget.lean
    lake env lean -DwarningAsError=true Tests.lean
    lake env lean -j1 -DwarningAsError=true Tests.lean
    lake env lean -j4 -DwarningAsError=true Tests.lean
    lake env lean -DwarningAsError=true --run Tests.lean
    bash faults.sh
  '
)
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope T4 --base "$base"
git diff --check "$base"
```

Lake writes disposable build outputs in `SpinalLean/automation/unknown/.lake/`
and `SpinalLean/automation/invariants/.lake/`. Remove these after replay
when all jobs have stopped.

## Observed results

Lake 5.0.0-src+611c117 built all 10 jobs from clean inputs on macOS arm64
with Lean 4.36.0 (`611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9`).
Both direct Lean checks passed with warnings treated as errors.
The limits below apply separately to each goal.

| Run | Reset | Preservation | Consequence | Request |
|---|---|---|---|---|
| Limited | PROVED at 100000000 | UNKNOWN at 1000 | UNKNOWN at 1000 | UNKNOWN |
| Retry | PROVED at 100000000 | PROVED at 100000000 | PROVED at 100000000 | PROVED |

Immediately after the limited run the kernel also proved `True` with
a budget of 1,000. The original direct call failed this control because
previous work had used the available budget. With separate tasks the
control passed with both one and four workers. The two hard goals still
timed out.

Both UNKNOWN results reported `kernel timeout`. No timed-out declaration
remained. The test command succeeds only when the limited run leaves
exactly those two obligations open and the retry closes all three.
`#print axioms` reported `[propext, Quot.sound]` for each of `Reset`,
`Preservation`, `Consequence` and `proofs`. The audit also permits
`Classical.choice`, as in T3. The executable printed
`Checked 512 transitions, including 254 + 2 = 0.`

[The fault script](../../../automation/unknown/faults.sh) runs three
separate Lean inputs through standard input. Each exited with status 1.
The first changes the timeout branch to return success. The mutant
printed PROVED for the request, then the test rejected it with
`expected UNKNOWN for preservation and consequence, got []`.
The second reinstates the direct call. The control rejected it with
`small proof did not get a fresh budget`.
The third passes a proof through an intermediate theorem that uses
an extra axiom. The audit rejected it with `unapproved axiom extra in bad`.
The script checks the exit status and diagnostic for each fault.

Smoke, T4 scope and whitespace checks passed. The scripts used Python 3.15.2.

## Limits

The budget covers kernel reduction and type checking of each candidate.
It excludes elaboration, instance search, audit and wall time. The fixture
uses trusted local inputs. It proves a finite example only. It makes no
claim about RTL, processor correctness or independent certificate replay.
