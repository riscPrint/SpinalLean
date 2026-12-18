# V10 masked store and external RAM

Base `8abf6b1943ad14f61223da6d09775ec6924cd337` on
`t3/rvfi-store-frame-condition`. The two write paths are
[store](../../../rvfi/refinement/store/) and [this directory](./).
The package imports the reviewed [V9 package](../../../rvfi/refinement/memory/)
through a local Lake dependency. It reuses the V9 byte model (`Byte`,
`Memory`, `size`, `rs1`, `base`, `lane`, `byte`) and the V9 lemmas
`fits`, `size_cases`, `base_toNat`, `base_add`, `lane_add` and `mask_exact`.
Through V9 it uses the V0 register, request, output and payload types and
the RV2 ordering. V9 and V0 are not changed.

## Slice spinallean.rv64.store.v1

This is a proposal for review. It changes no approved target.

| ID | Rule |
|---|---|
| INPUT | A program of 1 to 2^64 RV64I stores per reset epoch. Major opcode 0x23 with funct3 0 to 3 gives SB, SH, SW and SD. Any rs1, any rs2 and any 12-bit split offset. funct3 4 to 7 is outside. |
| ENV | One hart in M mode with little-endian data, no translation, no pointer masking, no access fault, interrupt, debug or trigger. The same assumptions as V9. |
| START | Any 4-byte aligned PC, any x1 to x31 and x0 = 0. The epoch fixes them before reset. A store does not change x, so the boot registers fix every address. |
| RAM | The external RAM is part of the environment. Reset loads it with the epoch memory. After reset, only a command on the write port changes it, and only on a granted edge outside reset. A command writes lane i of the addressed eight-byte word when mask bit i is set. The RAM ignores the low three address bits. |
| ALIGN | The address is old x[rs1] plus the sign-extended offset, modulo 2^64. It must be a multiple of the access size. This condition uses epoch inputs only. |
| REFERENCE | `stored` writes byte k of x[rs2] to address + k for each k below the size. It uses addresses only. It has no lane, mask or report argument. `Epoch.memAt k` applies the first k stores of the program to the epoch memory. |
| DRIVE | The environment offers store k after k stores were accepted, until demand is reached. A store is accepted when the core is ready for an offered word. |
| ACCEPT | A second store is not accepted before the first one retires. `Accept` takes a store only when no store is pending. Acceptance comes before the report in `Advance`, so the next store is refused on every edge up to and including the report edge of the prior store. It can be accepted from the edge after that report. |
| SEND | Each RAM effect must have the exact effect of the pending store on **every** memory (`Carries`). Only one effect is allowed per accepted store. There is no rule for any other effect. On a granted edge outside reset, `write` must be `none` when the core does not write. Each `some` command is an effect, also a command with a zero mask. A zero mask does not carry a store, so such a command fails `Send`. |
| REPORT | The report edge comes after or with the effect. mem_addr is the containing word. Bit i of mem_wmask is set exactly when that lane is a stored byte. Selected lanes of mem_wdata hold the bytes of old x[rs2]. mem_rmask is zero. Other lanes and mem_rdata are free. |
| META | No trap, halt or intr. Mode 3 and ixl 2. rs1 and rs2 report their indices and old values. rd_addr and rd_wdata are zero. PC advances by 4. Order counts from 0 in each epoch. |
| COUNT | One report for each accepted store. Silence is safe. A reset cancels a pending store, even after its write, and starts a new epoch. |

ADDRESS and MASK follow the RVFI aligned memory mode, as in V9.

## Claim

[StoreMemory.lean](../../../rvfi/refinement/store/StoreMemory.lean) defines
the rule. `Advance` checks one edge in this order: acceptance, RAM effect,
report. `Matches` requires one continuing reference over the whole run. It
does not mention the RAM. The RAM contents are a result.

* `drive_causal` shows that no drive depends on a current or future output.
* [Bytes.lean](../../../rvfi/refinement/store/StoreMemory/Bytes.lean):
  `carries_exact` proves that `Carries` fixes the address word, the
  whole mask `(2^size - 1) << lane` and every selected data lane. It leaves
  only unselected lanes free. `put_frame` is the frame condition of the
  reference store. `Effect.carries` proves that the report fields, read as
  a command, have the store effect. The reference does not read them.
* [Reference.lean](../../../rvfi/refinement/store/StoreMemory/Reference.lean):
  * `Advance.unique` and `Matches.unique`: at most one reference.
  * `Matches.arch_mem`: registers and reference memory depend only on the
    epoch and the number of reports.
  * `Matches.ram`: on **every** edge, the RAM equals the reference memory,
    with the pending store added from its write on. `Matches.ram_two`: on
    each edge between two reports the RAM holds one of exactly two memories.
  * `Matches.count`: RAM effects since reset equal the reports plus the
    pending write. `Matches.one_write`: two effects need a report between
    them. This covers a second write to any byte, a write that is undone
    later and a repeated identical write.
  * FRAME. `memAt_frame` and `Matches.frame`: a byte outside the stores so
    far keeps its epoch value in the RAM on every edge.
    `Matches.frame_interval`: from a boundary to any later edge without a
    report or reset, every byte outside the pending store is unchanged.
  * `Matches.event`: each report has the next order number, satisfies
    `Effect` for program store k, and after that edge the RAM is exactly
    `memAt (k+1)`. `Matches.reported`: the reported lanes are the bytes now
    in the RAM. `Matches.bounded`: no report passes the program.
  * `FinalOnly` is the weaker rule that checks the reports and the RAM after
    each report edge only. `Matches.final` proves that `Matches` implies it.

## Reachability

[Witness.lean](../../../rvfi/refinement/store/StoreMemory/Witness.lean) has a
small total machine. It reaches the RAM only through its write port. Its
data path uses shifts and bit masks. The rule uses bytes and addresses.
`command_carries` and `report_effect` prove that they agree for every legal
store.

* `ok_run` ties the core and the environment on every run of the correct
  and the faulty machine.
* `safe` proves `Matches` for every run on every legal schedule, including
  later resets, withheld grants, arbitrary power-on states and arbitrary
  free outputs.
* `retires` reports store k on edge held + 3 + 3k with grants on each edge.
* `reachable` gives a matching run that reports **every** store of
  **every** legal epoch for every reset length, power-on state and free
  output. After report k the RAM holds `memAt (k+1)`.

## Fault

The named fault hides a second write between retirements.
[Fault.lean](../../../rvfi/refinement/store/StoreMemory/Fault.lean) uses the
same machine with a decoy phase. Before each real write it writes the same
lanes with data xor f. The real write then covers the decoy bytes. Every
report and the RAM after every report are correct.

* `escapes` proves that the faulty machine passes `FinalOnly` on every
  schedule for every f.
* `rejects` proves that no reference matches any faulty run with grants on
  each edge, for every f. The proof uses `one_write`: the decoy write and
  the real write have no report between them.
* `between` shows that the RAM holds the decoy bytes on the edge between
  the two writes.
* `repeated` uses f = 0. The decoy write equals the real one, so the RAM
  never leaves the memories allowed for the interval. The edge rule still
  rejects the run, because it counts effects.

## Tests

[Tests.lean](../../../rvfi/refinement/store/Tests.lean) uses x5 = 0x1008,
x6 = 0x8877665544332211, x31 = -1 and the V9 bytes 88 77 66 55 c4 33 22 f1
from 0x1000. Every other byte is 0xee.

* `table` checks 10 vectors with hand-written addresses, masks and the
  eight bytes after the store. It also checks the bytes just below and
  just above the word, and the command address and mask of the example
  core. The vectors cover SB in lanes 0, 3 and 7, SH, SW in both halves,
  SD, rs2 = rs1, rs2 = x0 and an address sum that wraps to
  0xfffffffffffffffc. GNU as 2.45 supplied the words.
* `outside` excludes a misaligned SW, funct3 4 and a load.
* `rejects` changes one field of a correct `sw x6,-4(x5)` report
  (0xfe62ae23) at a time. It covers two addresses, four masks, a read mask,
  one data bit in lane 4, a stale rs2 value, a register write, a wrong next
  PC and a trap. Each change fails for every next state.
* `free` accepts changed unselected lanes of mem_wdata and any mem_rdata.
* `commands` accepts two commands and rejects an extra lane, a missing lane,
  one wrong data bit and the next word.
* `right_run` runs `sd x6,-8(x5)`, `sb x31,-5(x5)` and `sh x0,-2(x5)` from
  a power-on state that claims a store in flight. It reports on edges 4, 7
  and 10. The bytes from 0x1000 become 11 22 33 44 55 66 77 88, then
  11 22 33 ff 55 66 77 88, then 11 22 33 ff 55 66 00 00. Byte 0x1008 keeps
  0xee on every edge by `Matches.frame`.
* `right_count` finds one write by edge 5 and three by edge 11.
* `reject_hidden` uses f = 0x0f0f0f0f0f0f0f0f. Edge 3 writes the decoy and
  edge 4 writes the real bytes. The report comes on edge 5 after two
  effects. On edge 4 byte 0x1000 is 0x1e. The reference allows 0x88 before
  the store and 0x11 after it. `FinalOnly` accepts the run. No reference
  matches it.
* `reject_repeat` uses f = 0. The RAM on edge 4 already equals `memAt 1`.
  `FinalOnly` accepts the run. No reference matches it.
* `second_reset` writes a store on edge 2 and resets on edge 3 before its
  report. The reset reloads the RAM from the second epoch and clears the
  write count. The second epoch reports order 0 on edge 6 in trace epoch 2.

The `main` function runs each vector on the example core. It checks the
report edge, the single write, the address, both masks, the bytes and the
registers. It prints 11 PASS lines and one REJECT line.

## Replay

Run in Bash from the fork root in a clean checkout with the pinned
toolchain installed. The four disposable Lake directories hold V10, V9, V0
and RV2 builds. No seed is needed.

```sh
set -e
base=8abf6b1943ad14f61223da6d09775ec6924cd337
python3 -B scripts/spinallean_tasks.py show V10
(
  cd SpinalLean/rvfi/refinement/store
  dirs=(.lake ../memory/.lake ../interface/.lake ../../trace/basic/.lake)
  for dir in "${dirs[@]}"; do test ! -e "$dir" || exit 1; done
  ../../../../scripts/with-lock.sh boom bash -ec '
    set -o pipefail
    lake --version
    lake env lean --version
    lake build
    for file in StoreMemory.lean StoreMemory/*.lean; do
      lake env lean -DwarningAsError=true "$file"
    done
    lake env lean -DwarningAsError=true --run Tests.lean | diff -u ../../../plan/results/V10/checks.txt -
  '
  rm -rf "${dirs[@]}"
)
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope V10 --base "$base"
git diff --check "$base"
```

## Observed results

The replay passed from clean Lake directories under the boom lock on macOS
arm64. Lake was 5.0.0-src+611c117. Lean was 4.36.0 at
`611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9`. `lake build` built 23 jobs in
about 5 seconds. All source files and the tests passed with warnings as
errors. The output matched [checks.txt](checks.txt) byte for byte. It has
41 axiom reports, 11 PASS lines and one REJECT line.

The proofs use only standard Lean axioms, as V9 does. Twenty reports list
`propext` and `Quot.sound`. Twenty-one list `propext`, `Classical.choice`
and `Quot.sound`. There is no `sorryAx` and no compiler trust axiom
(`Lean.ofReduceBool` or `Lean.trustCompiler`). The tests use
`decide +kernel`, which the kernel checks.

Smoke passed its 9, 5, 40, 6 and 11 tests with Python 3.15.2. Smoke does
not replay Lean. The scope check reported that all changes fall within the
declared paths. `git diff --check` against the base passed. The four Lake
directories were removed after the replay.

## Limits

* The reference is a handwritten rule. It is **not** proved against Sail.
  The [pinned model](../../../riscv/model/lean-rv64d.tar.gz) has the store
  clause at `model/LeanRV64D/InstsEnd.lean:69701` (`execute_STORE`). That
  line was read. No theorem links it to this rule.
  Sail also has pointer masking, translation, PMA, PMP, reservations and
  trigger paths. They are outside.
* The RAM is a model of the environment. Its port semantics (lane writes,
  ignored low address bits, effect only on a granted edge outside reset,
  reload at reset) are assumptions. A write during a reset edge has no
  effect in this model and is not counted. Memory that persists across
  reset is outside.
* The write port is a separate observation beside RVFI. A recipient must
  bind it to the real memory interface. A core with a second path to the
  RAM, a cache, a write buffer or a device is outside. Such a path would
  need its own observation.
* Misaligned stores, faults, loads, AMOs, other harts and memory changes by
  the environment are outside. One store is in flight at a time. V10 does
  not compose stores with V9 loads or with ADD.
* The slice gives no general progress rule. `retires` applies to the
  example machine. A silent machine satisfies `Matches`.
* No real hardware, RTL, binding or processor was checked. A processor claim
  needs **RVFI fidelity**, **write port fidelity** and **translation
  fidelity**. The integrator must arrange an independent review and update
  the registry.

## Integration

An independent Claude Opus 5.5 adversarial review accepted
`74b6eb6a5fb5290acb6689d5fd146eb89a11df21`. The reviewer built the package
from clean Lake directories (23 jobs). The output matched
[checks.txt](checks.txt) byte for byte, with 41 axiom reports that use only
approved axioms. The hidden write and repeated write controls were
rejected.

The integrator confirmed that the diff from `8abf6b194` stays inside the
paths of `show V10`. Main changed no file of these paths after `8abf6b194`.
The integrator merged the commit as
`0eb9a59d924ddee363f5fe5e05ba55cb51cf0b77` on `51876feb8`, with no
conflict. Its Git tree is `ef856ab385b1c363d764e0c23a4ae544e97b6f3d`. The paths of `show V10` in the
merge are byte-identical to the reviewed commit. The merge changes no
other file.

The text corrections at `c76ad189e` state that no store is accepted up to
and including the prior report edge, and that a command with a zero mask
fails `Send`, so no write is `none`.

Before the P5tConfig merge, the integrator replayed the package on a `git
archive` of `c76ad189e` under the boom lock, from absent Lake directories.
Lean 4.36.0 at `611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9` built 23 jobs.
All source files passed with warnings as errors. The test output matched
`checks.txt` with `diff`. The Lake directories were removed after the run.
P5tConfig changes no input of the package.

The runs below used a `git archive` of main at
`5b5e5cf234b388ac70887d306e9c3e9671efed32`, in a directory that is not
below a Git checkout. That tree contains the B0, IP1, V10, IR7 and P5tConfig
merges and the text corrections at `c76ad189e`.

| Build | Scala | Tests | Passed | Failed |
|---|---|---|---:|---:|
| SpinalHDL 1.15.0 | 2.13.14 | all suites | 208 | 0 |
| This fork, no Git | 2.13.14 | all suites | 208 | 0 |
| SpinalHDL 1.15.0 | 2.12.18 | all suites | 208 | 0 |
| This fork, no Git | 2.12.18 | all suites | 208 | 0 |

Each run completed 28 suites and skipped no test. The 208 tests are the
207 tests of the N5m integration plus the IR7 PrioritySpec test. Each run
printed the IR7 mutant lines `part with a=1 b=1 c=0: Lean and RTL 0x95,
mutant 0xa9` and `part with a=1 b=1 c=1: Lean and RTL 0x9c, mutant 0xa8`.
Each run reported 768 and 2048 differing vectors for the two N5m capture
mutants. The B0 unit tests ran on the same archive with `B0_BORB` set to a
bare fetch of the pin: 36 of 36 passed on Python 3.15.2 and on Python
3.11.18.

Smoke, the planner check and `git diff --check` passed on the merged tree.
Logs and XML reports are in the workspace directory
`.spinallean-paused-20261216/evidence/b0-ip1-v10-ir7-p5tconfig-merged/`. They are not in this fork.

The integrator did not repeat the faults. The [limits](#limits) still
apply. The store rule is handwritten and not proved against Sail. The RAM
is a model of the environment. No hardware, RTL or binding was checked.
