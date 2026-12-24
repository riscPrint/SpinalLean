# SL-A7 equal-width RVFI binding swaps

Base `8f95b549c89d7c3d38912acf5a9e01073483b08b` on
`t3/spinallean-contract-regressions`. SL-A7 is an audit finding, not a row
in the task graph. Only this directory changes. The change does not touch
the checker, the P0 profile, V0, the graph, the trackers or the completion
registry. It gives no closure credit to any row.

## Finding

The [structural checker](../../../rvfi/check.py) checks completeness,
uniqueness, direction and width. It cannot see which equal-width port
carries which field. Its README says so. These tests fix that limit as
regressions and show what the [P0 relation](../../../profiles/add/README.md)
and the [V0 contract](../../../rvfi/refinement/interface/AddInterface.lean)
catch, on which observations, and what remains for V4, V4a, RV3 and V5.

* Three named swaps of the example binding pass with `STRUCTURE_ONLY`,
  `accepted: false` and a new binding digest. The manifest digest stays
  the same. A swap of fields with different widths is refused.

| Binding | Exit | Result | Binding SHA-256 |
|---|---|---|---|
| original | 0 | STRUCTURE_ONLY | `44dcd4aaacac00b096af9f60dc95ecaec2240a1f9eabd7597971723dba0a9bd6` |
| pc_rdata ↔ pc_wdata | 0 | STRUCTURE_ONLY | `c8587b122deb771dd0d2143f10cad1adf234a303465b4b7192acd33f6408e8c4` |
| rs1_rdata ↔ rs2_rdata | 0 | STRUCTURE_ONLY | `e081b77a4cd35962ce2743ae9d80511fc6abb8d5aba3f55c3a11cf7e92f88e80` |
| valid ↔ trap | 0 | STRUCTURE_ONLY | `e9b843fef46f849be611993fb49619ecbe039bfee0a3391af67e5b3b2c07ecd6` |
| valid ↔ order | 2 | `channel 0 valid: expected 1-bit output` | none |

The manifest digest is `5abde109e04a7b2d6ccb18cd67d8124ed998717fd51e9c8380f207da68737cc7`
in all four accepted runs. Of the 210 transpositions of the 21 fields, 47
have equal widths and pass. The other 163 fail on the first moved field.
A digest identifies the submitted bytes. It does not identify a correct map.

The structure tests assert this limit as it is today. If a later change
strengthens the checker, for example with an expected field-to-port map,
`test_named_swaps_are_structure_only_with_new_digest` and
`test_every_transposition_by_width` fail on purpose. That failure is not a
regression. Update the tests in the same review, so that they assert the
new refusal.

### Seven swaps that no P0 observation can see

Seven of the 47 equal-width swaps give the same P0 verdict as the correct
binding on every observation stream:

* trap ↔ halt, trap ↔ intr and halt ↔ intr;
* mem_rmask ↔ mem_wmask;
* mem_addr ↔ mem_rdata, mem_addr ↔ mem_wdata and mem_rdata ↔ mem_wdata.

The reason is in the contract text, not in a trace.
The [P0 event relation](../../../profiles/add/README.md#event-relation-v2)
and V0 `Effect` require trap, halt and intr to be 0 (NORMAL) and both
masks to be 0 (MEMORY). The constraint is the same on both fields of each
pair, so the swap cannot change an accept or a reject. Only the failing
field name in the message can change. MEMORY leaves mem_addr, mem_rdata
and mem_wdata unconstrained. Neither the Python relation nor `Effect`
reads them. On stutter and reset edges, `observe` and `replay` ignore the
whole report. The progress rules use only ready, valid and the grant.

This differs from the equal-operand cases below. An rs1_rdata ↔
rs2_rdata swap is blind only when the two source values are equal on that
trace. START allows distinct values, so another legal input or a proof
over all legal starts finds it. For the seven swaps, no legal input,
finite run or proof over P0 observations can find them. Only a check of
the exact map can refuse them: the V4a per-field adapter proof and the V5
map comparison. A swap of a constrained 64-bit field with one of the
three free memory buses is different again. It is found only when the
free wire carries a different value, and the contract does not fix that
value.

The committed tests do not contain a dedicated test for the seven. A
throwaway probe, not committed, replayed the P0 trace and 300 random
one-event epochs, some with a corrupted field. Exactly these seven of the
47 swaps kept every accept and every reject.

## Tests

[test_contract.py](test_contract.py) imports the unchanged checker, the
[P0 relation](../../../profiles/add/slice.py) and the
[P0 examples](../../../profiles/add/examples.py). It models a swap as the
same hardware wires read through another binding. `observe` takes the
port values that the original `example.json` names and reads them under
the swapped names. No fixture is emitted. The examples remain synthetic.

| Class | Test | Result |
|---|---|---|
| Structure | named swaps through the CLI | pass, new digest, `STRUCTURE_ONLY` |
| Structure | all 210 transpositions | 47 pass, 163 refused with the width message |
| Structure | three width mismatches through the CLI | exit 2, specific message |
| Semantics | PC swap on the P0 trace at PC `2^64-4` | `pc_rdata` on the first event |
| Semantics | PC swap on a prefix with no event | passes, `([], 1, 2)` |
| Semantics | PC swap at PCs 0, 4, `2^64-8`, `2^64-4`, `0x80000000` | `pc_rdata` at each event |
| Semantics | source data and address swaps, x1 = 7, x2 = 9 | `rs1_rdata`, `rs1_addr` |
| Semantics | `add x1,x1,x1`, `add x5,x0,x0`, `add x0,x0,x0` | both swaps blind |
| Semantics | `add x3,x1,x2` with x1 = x2 | data swap blind, address swap fails |
| Semantics | x0 destination, `add x0,x1,x2` | `rs1_addr`, `rs2_rdata` |
| Semantics | four NTL words `add x0,x0,xj`, j = 2..5, xj = j | data swap `rs1_rdata`, address swap `rs1_addr` |
| Semantics | same four words, xj = 0 | data swap blind, address swap `rs1_addr` |
| Semantics | every equal-width swap on the two reset edges | ignored, trace passes |
| Semantics | every equal-width swap on the two stutter edges | ignored, except valid ↔ trap gives `order` |
| Valid/trap | unchanged P0 trace | `order`: junk trap high becomes an event |
| Valid/trap | trap held low, prefix through acceptance | passes, same result as unswapped, `([], 1, 2)` |
| Valid/trap | same prefix, fair silent tail | `lost pending request` |
| Valid/trap | full trace with the independent projection | `architectural state` at the real retirement |
| Valid/trap | projection held, ready low, 0 to 100 extra granted edges | every prefix passes. Tail: `lost pending request` |
| Valid/trap | projection held, another handshake | `second acceptance` |
| Timing | two extra stutters after service | passes, events (1,0) and (1,1) |
| Timing | duplicate report | `order` |
| Timing | dropped report, independent projection | `architectural state` |
| Timing | dropped report, held projection | prefix passes. Tail: `lost pending request` |
| Timing | report with no grant | `unserviced event` |

On an event, the relation first checks `order` against the retirement
count. It then checks the fields that `expected()` returns, in this order:
valid, order, insn, trap, halt, intr, mode, ixl, rs1_addr, rs2_addr,
rd_addr, rs1_rdata, rs2_rdata, rd_wdata, pc_rdata, pc_wdata, mem_rmask,
mem_wmask. This omits mem_addr, mem_rdata and mem_wdata. For the fields it
checks, the order is the same as in `WIDTHS`. A swap of two checked fields
with different values therefore fails on the earlier field. The tests
assert the exact message.

[Permutation.lean](Permutation.lean) states the same facts for the V0
`Effect` and `observe` definitions, for all states and reports.

| Theorem | Statement |
|---|---|
| `pc_swap_detected` | `Effect old new w r → ¬ Effect old new w (swapPc r)` |
| `src_swap_blind` | equal source values: `Effect … (swapSrc r) ↔ Effect … r` |
| `src_swap_detected` | correct report and distinct source values: the swap fails `Effect` |
| `x1_x2_detected`, `wrap_pc_detected` | the P0 values at PC `0xfffffffffffffffc` |
| `ntl_detected` | all four NTL words `add x0,x0,xj`, j = 2..5, with x2 = 9 and xj = j for j = 3..5 |
| `alias_blind` | `add x1,x1,x1` and `add x0,x0,x0` |
| `trap_low_stutters` | trap low and no reset: the swapped edge is `.stutter` |
| `junk_trap_is_event` | trap high and no reset: the swapped edge is `.event` |
| `reset_ignores` | reset gives `.reset` for every output |

## Finite prefixes, liveness and assumptions

The valid ↔ trap swap on a trap-low stream gives valid low on every active
edge. Every such edge is a stutter. The swap moves hardware valid into the
trap field, which a stutter ignores. Three results follow.

1. **Finite safety.** A prefix that ends before the real retirement passes.
   Its result equals the unswapped result. No finite check on that prefix
   can see the swap.
2. **Independent projection.** The recipient fixes the projection before
   search. At the real retirement the projection shows PC 0 and x1 = 16.
   The reference saw a stutter and keeps the boot state. Safety fails with
   `architectural state`. This needs a projection that does not come from
   RVFI. A projection rebuilt from reported events stays at boot.
3. **Liveness.** With a held projection and ready low after acceptance, every
   checked prefix passes, up to 100 extra granted edges. Each result is
   `([], 1, 2)`, the same as a correct prefix that ends with the request
   still pending. No finite prefix separates the two. `fair_silent_tail`
   fails on both, with `lost pending request`, as explained below. A second
   handshake while the slot is full fails safety with `second acceptance`.

Not every stutter is unchanged by this swap. RVFI leaves trap undefined
when valid is low. The P0 examples drive junk trap high on stutters.
After the swap that junk is a valid event and fails with `order`. Halt and
intr are low on those edges, so valid ↔ halt and valid ↔ intr keep the
stutters. The trap-low result applies only to a stream whose trap wire is
low on every active edge. That is a property of the hardware, not of RVFI.

`fair_silent_tail` does not observe a tail. It assumes one: an infinite
fair suffix with no reset, grant high, ready and valid low, and state held.
Given that suffix, a pending request never retires. So a correct prefix
that ends with a pending request also fails. In
`test_trap_low_prefix_passes_and_tail_fails`, the swapped prefix and the
unswapped `ex.TRACE[:4]` give the same result, and the tail fails on that
one result. The failure says only that this prefix followed by that
assumed suffix violates RETIRE. It says nothing about the hardware until a
proof shows that the hardware produces that suffix. A finite delay alone
gives no verdict: `test_permitted_delay` passes with two extra stutters.
The function is not a general liveness decision. P0 progress needs the V3 and
V3a obligations under `Schedule.FairFrom`. The two processor assumptions,
**RVFI fidelity** and **translation fidelity**, do not imply a correct map,
a correct result or progress.

## Gates for later rows

These are requirements for review. They change no policy and give no credit.

* **V4.** Emit the actual ADD fixture. Run its positive trace and these
  mutants on the emitted RTL: pc_rdata ↔ pc_wdata, rs1_rdata ↔ rs2_rdata
  with distinct values, rs1_addr ↔ rs2_addr with distinct indices, and
  valid ↔ trap with junk trap high on a stutter. Include x1 = 7, x2 = 9 at
  PC `2^64-4`, an x0 destination and all four NTL words with nonzero
  encoded sources. Report the encoded operand reads for NTL. Record which
  mutants a finite run cannot see on its inputs: equal source values,
  aliases and x0 sources. These are trace-specific. Record separately the
  seven swaps that no P0 observation can see: trap ↔ halt, trap ↔ intr,
  halt ↔ intr, mem_rmask ↔ mem_wmask, mem_addr ↔ mem_rdata, mem_addr ↔
  mem_wdata and mem_rdata ↔ mem_wdata. No V4 run can find them, with any
  input. Do not report them as covered by the mutant runs. Hand them to the
  exact map checks in V4a and V5.
* **V4a.** Derive the adapter from the exact checked binding bytes and
  their digest. Prove that each V0 `Output` field equals the named
  generated port, through the translated model. Do not use **RVFI
  fidelity** to discharge the map. That assumption is about the wires,
  not about which wire the adapter reads. Fix the projection before
  search, from hardware state only, never from a report.
* **RV3.** Prove progress as well as safety. The held-projection case
  passes every finite prefix. Only READY, RETIRE and REPEAT refute it.
* **V5.** Fix the expected field-to-port map independently. Compare the
  full map exactly, field by field, not only the digest of the submitted
  file. Refuse a mismatch, even when the structural checker accepts it.
  This is the only check that refuses the seven P0-invisible swaps. A
  passing trace, mutant run or P0 proof is not a substitute. Recheck that
  the projection and the progress goals are present.

## Replay

Run in Bash from the fork root with Python 3.11 or later and the pinned
Lean toolchain. The Lean step uses the V0 package and its RV2 dependency.

```sh
set -e
base=8f95b549c89d7c3d38912acf5a9e01073483b08b
python3 -B -m unittest discover -s SpinalLean/plan/results/SL-A7 -v
python3 -B SpinalLean/plan/results/SL-A7/test_contract.py --report
(
  cd SpinalLean/rvfi/refinement/interface
  test ! -e .lake && test ! -e ../../trace/basic/.lake || exit 1
  ../../../../scripts/with-lock.sh boom bash -ec '
    set -o pipefail
    lake build
    lake env lean -DwarningAsError=true ../../../plan/results/SL-A7/Permutation.lean |
      diff -u ../../../plan/results/SL-A7/axioms.txt -
  '
  rm -rf .lake ../../trace/basic/.lake
)
python3 -B -m SpinalLean.profiles.add.examples
python3 -B scripts/spinallean-smoke.py
git diff --check "$base"
git diff --name-only "$base" | grep -v '^SpinalLean/plan/results/SL-A7/' && exit 1 || true
```

## Evidence

Run on 23 December 2026 on macOS (arm64) at base `8f95b549c`, with the
files of this directory as committed.

* `unittest`: 21 tests passed on Python 3.11.18 and on Python 3.15.2.
* `--report`: one line per run. Its labels, exit codes, statuses, binding
  digests, manifest digest and refusal message match the values in the
  table under **Finding**. The output is not the table's bytes.
* Lean 4.36.0 (`611c117bf`), from a clean `.lake` in both packages, under
  the `boom` lock: `lake build` passed, and `Permutation.lean` checked with
  `-DwarningAsError=true` and no diagnostics. Its output equals
  [axioms.txt](axioms.txt). The theorems use only `propext` and
  `Quot.sound`. Two use none: `src_swap_detected` and `x1_x2_detected`.
  No `sorry` and no new axiom.
* `SpinalLean.profiles.add.examples`: 11 tests passed.
  `spinallean-smoke.py`: `Repository checks passed. No proof replayed.`
* `git diff --check` is clean. Only this directory changes.

The `.lake` directories were removed after the run.

## Limits

* The tests use the synthetic `example.json`, `example.manifest.json` and
  P0 example traces. No fixture, RTL, Verilator run or hardware ran.
* The semantic tests use the Python example relation. The Lean theorems
  use V0 `Effect` and `observe`. Neither runs Sail or a processor.
* Only single transpositions are tested. Longer permutations, multiple
  lanes and packed buses are not covered.
* Blind cases are blind for the stated finite inputs. A proof over all
  legal starts can still separate them, because START allows distinct
  values. A finite test suite cannot.
* Seven swaps are blind for every P0 observation, not only for the stated
  inputs: trap ↔ halt, trap ↔ intr, halt ↔ intr, mem_rmask ↔ mem_wmask,
  mem_addr ↔ mem_rdata, mem_addr ↔ mem_wdata and mem_rdata ↔ mem_wdata.
  P0 requires equal values for the first four pairs and leaves the three
  memory buses unconstrained. No test, run or proof over P0 observations
  can separate them. Only the exact map check in V5, with the per-field
  adapter proof in V4a, can. No committed test or theorem covers them.
* The existing structural checker and P0 examples stay unchanged. These
  results do not close V4, V4a, RV3 or V5.

## Integration

The reviewed commit `2d2975462` (base `8f95b549c`) was merged with `--no-ff`
as `3a43348d8c29d5055bf215fd90bcd71da85c261e` on `3aee158e1`. The diff from
`3aee158e1` to the merge is byte-identical to the reviewed diff from
`8f95b549c` to `2d2975462`. It changes only this directory. Between
`8f95b549c` and `3aee158e1`, no file changed under `rvfi/`, in
`profiles/add/slice.py` or `profiles/add/examples.py`, or in this directory.
Before the merge, a fetch showed that `origin/spinallean` was `3aee158e1` and
contained `8f95b549c`. An independent review accepted the work with its
corrections. SL-A7 is an audit ID: no planner task closes, and
`completed.json` does not change.

The integrator ran the [replay](#replay) on a `git archive` of the merge
(tree `8e08a4802`):

| Check | Result |
|---|---|
| `unittest`, Python 3.15.2 and 3.11.18 | 21 tests OK on each |
| `test_contract.py --report`, both versions | Exit 0. The same output on both. Labels, exit codes, statuses, the four binding digests, the manifest digest `5abde109…` and the `valid ↔ order` refusal message match the [Finding](#finding) table |
| `SpinalLean.profiles.add.examples`, both versions | 11 tests OK on each |
| Lean 4.36.0 (`611c117bf`), clean `.lake` in both packages, one `scripts/with-lock.sh boom` job | `lake build` passed. `Permutation.lean` checked with `-DwarningAsError=true`, and its output is byte-identical to [axioms.txt](axioms.txt). No `sorry`, `admit` or new axiom. The `.lake` directories were removed |
| Smoke on Python 3.15.2 and 3.11.18, planner check, `git diff --check` | Passed |

Logs are in the workspace directory
`.spinallean-paused-20261216/evidence/sla7-merged/`. They are not in this
fork.

SL-A7 stays OPEN. It closes only when V4, V4a, RV3 and V5 meet the
[gates](#gates-for-later-rows). In particular, V4a must prove that the
adapter reads the ports of the exact submitted and checked binding map, and
V5 must refuse each of the seven P0-invisible swaps (trap ↔ halt,
trap ↔ intr, halt ↔ intr, mem_rmask ↔ mem_wmask, mem_addr ↔ mem_rdata,
mem_addr ↔ mem_wdata and mem_rdata ↔ mem_wdata) by an exact field-to-port
comparison. These results give no hardware credit and close no row.
