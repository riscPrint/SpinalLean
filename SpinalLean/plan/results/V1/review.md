# V1 reachable ADD start

Base `b8517dfa04509a0242e2a1fd1fd8ab686a37e10b` on `t3/spinallean-v1-add-proof`.
The two write paths are [state](../../../rvfi/refinement/state/) and
[this result directory](./). The package imports the unchanged [V0
interface](../../../rvfi/refinement/interface/AddInterface.lean) and RV2
through local Lake dependencies. It uses the [P0 domain](../../../profiles/add/README.md).

## Claim

[AddStart.lean](../../../rvfi/refinement/state/AddStart.lean) defines the
reference before reset from the schedule alone. On reset, `reload` uses
the external epoch and the old trace. It retains the event history,
increments the epoch only on entry, clears pending work and resets order.
The driver resets the acceptance count for any ready history.

For any fixed V0 machine, any post-edge hardware state `h`, any reset edge
`e`, old count `a`, old boundary `b`, output `o` and candidate `next`,
`reset_exact` proves

```lean
Advance e a b o next ∧ Related m h (e.nextCount a o.ready) next ↔
  next = reload e.epoch b ∧ m.project h = e.epoch.boot
```

Thus a machine must establish the projection equality. V0 totality alone
does not imply it. `release_drive` proves the first active edge offers the
boot PC and the word fetched there, for every ready history. `fetch_add`
uses the image legality proof or the default word `0x33`. There is no
reported PC, result or instruction in the reference inputs.

## Reachability

[Witness.lean](../../../rvfi/refinement/state/AddStart/Witness.lean) fixes
one total machine and its projection before any schedule or run. The
latch contains a PC, register file, optional request and service bit.
All power-on states are allowed. Reset loads the drive and clears the
request and service bit. Any output is possible during reset. The latch
accepts into an empty slot on an active edge. It keeps valid low on active
edges. These are behaviors of the example machine. No theorem assumes
ready, valid, a payload value, a hardware epoch tag or a correct reset.

* `reset_state` and `reset_edge` prove the update and V0 relations at
  every reset of every run of this machine, including held and later resets.
* `start_values` proves PC equality, alignment, equality at every GPR
  index, x0 = 0, the exact drive and ADD legality on each release.
  `release` proves the first handshake, count 1, captured request, service
  bit and both V0 relations. RV2 supplies the reference epoch.
* `simulate` constructs an infinite V0 run for any schedule, power-on
  state and sequence of ignored outputs. Its count agrees with V0 by
  induction. `reachable` connects `Initial`, each reset edge and the first
  acceptance on that run with one continuing reference prefix. It covers
  every legal epoch, one plus any natural number of reset edges, either
  first grant and arbitrary later grants. This includes all aligned PCs,
  independent x1 through x31, legal packed images and demands in 1..2^64.

## Fault and checks

[Tests.lean](../../../rvfi/refinement/state/Tests.lean) uses `add x1,x1,x2`
at `0xfffffffffffffffc`, x1 = 7, x2 = 9, x31 = 2^64 - 1 and maximum demand.
The power-on PC is 13 and every register, including x0, holds 99.
Two resets precede acceptance without a grant. A separate run resets
after a serviced acceptance, changes boot inputs and accepts the default
word at zero with demand 1. `hints` checks the four NTL words against
the V0 ADD predicate.

On the same legal run, the reset sample has valid high, rd = x1 and
rd_wdata = 16. The correct boundaries pass. `seedFromReport` changes only
the candidate register file. `reject_seed` proves that the seeded initial
boundary violates `Initial` and the seeded post-reset boundary violates
both `Advance` and `Related`. Each contradiction evaluates x1 and requires
7 = 16. The fault test compiles and exits successfully when it detects
this mismatch. Changing the ignored result to 15 still leaves x1 at 7.

The [captured output](checks.txt) contains 17 axiom reports and three
executable checks. All 17 declarations have no axiom dependencies.
The clean Lake build and direct checks passed with Lean 4.36.0
`611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9`, Lake 5.0.0-src+611c117,
Python 3.15.2 and macOS arm64. The proofs use the Lean kernel. There is
no random seed. Smoke passed its 8, 5 and 11 tests. Scope and whitespace
checks passed. Smoke alone does not replay Lean.

## Replay

Run in Bash at the fork root in a clean checkout with the toolchain installed.

```sh
set -e
base=b8517dfa04509a0242e2a1fd1fd8ab686a37e10b
python3 -B scripts/spinallean_tasks.py show V1
(
  cd SpinalLean/rvfi/refinement/state
  test ! -e .lake && test ! -e ../interface/.lake && test ! -e ../../trace/basic/.lake || exit 1
  ../../../../scripts/with-lock.sh boom bash -ec '
    set -o pipefail
    lake --version
    lake env lean --version
    lake build
    lake env lean -DwarningAsError=true AddStart.lean
    lake env lean -DwarningAsError=true AddStart/Witness.lean
    lake env lean -DwarningAsError=true --run Tests.lean | diff -u ../../../plan/results/V1/checks.txt -
  '
  rm -rf .lake ../interface/.lake ../../trace/basic/.lake
)
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope V1 --base "$base"
git diff --check "$base"
```

The three disposable Lake directories hold V1, V0 and RV2 builds in that
order. Remove them after the jobs stop. Keep the unmerged worktree for
independent review and integration.

## Limits

The latch never retires. This proof stops at first acceptance. It does
not prove `Matches` for all time, progress, Sail dispatch, ADD effects,
an RTL binding or processor correctness. A real adapter must prove reset
and projection alignment for its own transitions and account for any
buffered work. V0 does not expose boot wires on active drives. Hardware
must hold those inputs as specified or establish independence. A future
processor claim requires **RVFI fidelity** and **translation fidelity**.
Independent replay and registry updates remain with the integrator.
