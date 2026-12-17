# V9 one aligned load

Base `58ec02bb51d179013d23739eca5194054fc85632` on
`t3/prove-v9-aligned-load`. The two write paths are
[memory](../../../rvfi/refinement/memory/) and [this directory](./).
The package imports the unchanged [V0 interface](../../../rvfi/refinement/interface/AddInterface.lean)
and RV2 through local Lake dependencies. It reuses the V0 register, request,
output and report types and RV2 ordering. It restates the V1 reset rule
for a new drive. V0 and V1 images admit only ADD words, so they cannot
hold a load. V9 does not import V1.

## Slice spinallean.rv64.load.v1

This is a proposal for review. It changes no approved target.

| ID | Rule |
|---|---|
| INPUT | One RV64I load per reset epoch. Major opcode 3 with funct3 0 to 6 gives LB, LH, LW, LD, LBU, LHU and LWU. Any rd, any rs1 and any 12-bit offset. funct3 7 is outside. |
| ENV | One hart in M mode with little-endian data (`mstatus.MBE = 0`), `mstatus.MPRV = 0` and pointer masking off (`mseccfg.PMM = 0`). No translation, access fault, interrupt, debug or trigger. |
| START | Any 4-byte aligned PC, any x1 to x31 and x0 = 0. The epoch fixes them before reset. |
| MEMORY | The epoch supplies a total map from 64-bit addresses to bytes. It cannot change within the epoch. The fetched word is a separate input. |
| ALIGN | The address is old x[rs1] plus the sign-extended offset, modulo 2^64. It must be a multiple of the access size. This condition uses epoch inputs only. |
| DRIVE | The environment offers the word once. It answers a read request only on a later granted edge. The answer is the eight bytes around the requested address. Grants without a request have no effect. At most one read is outstanding. A new request replaces an unanswered read. Reset discards it. |
| ADDRESS | `mem_addr` is the address with its low three bits clear. |
| MASK | Bit i of `mem_rmask` is set exactly when `mem_addr + i` is one of the loaded addresses. `mem_wmask` is zero. |
| DATA | Every selected lane of `mem_rdata` equals the independent byte at its address. Other lanes and `mem_wdata` are free. |
| WRITE | rd gets the little-endian bytes with sign or zero extension. x0 stays zero and its report is zero. Other registers keep their values. PC advances by 4. |
| META | Order 0 in each epoch, no trap, halt or intr, mode 3 and ixl 2. `rs1` reports the old value. `rs2` can report any index with its old value. |
| COUNT | One report for each accepted load. Silence is safe. A reset cancels a pending load and starts a new epoch. |

ADDRESS and MASK follow the RVFI aligned memory mode
([RISCV_FORMAL_ALIGNED_MEM](https://yosyshq.readthedocs.io/projects/riscv-formal/en/latest/rvfi.html)).
In the default mode `mem_addr` is the exact address and the mask starts at
bit 0. Such a report fails this slice unless the address is a multiple of
eight. The recipient must confirm the mode for each target.

## Claim

[LoadMemory.lean](../../../rvfi/refinement/memory/LoadMemory.lean) defines the
rule. `execute` takes memory, the old state and the word. It takes no report.
`Advance` passes it the memory of the epoch. `Matches` requires one
continuing reference over the whole run.

* `drive_causal` shows that no drive depends on a current or future output.
* `mask_exact` proves that the byte rule fixes all eight mask bits to
  `(2^size - 1) << lane`.
* `detects` proves that a report accepted with one memory fails with any
  memory that differs in a loaded byte, for every next state. `frame` proves
  that bytes outside the access have no effect.
* `Effect.bus_agrees` derives the rd value from the reported bus lanes.
  This is a result of the rule and not its definition.
* [Reference.lean](../../../rvfi/refinement/memory/LoadMemory/Reference.lean)
  proves `Matches.unique`. `Matches.event` applies to every machine, schedule
  and matching run. Each report has order 0 and satisfies `Effect` from the
  epoch boot registers, word and bytes.

## Reachability

[Witness.lean](../../../rvfi/refinement/memory/LoadMemory/Witness.lean) has a
small total machine. It sees memory only in bus answers. Its data path uses
shifts and bit masks. The rule uses bytes and addresses. `report_effect`
proves that they agree for every legal load and every memory.

* `safe` proves `Matches` for every run on every legal schedule, including
  later resets, arbitrary power-on states and arbitrary free outputs.
* `retires` gives the edge of the report after the first useful grant.
* `reachable` gives a matching run with a completed load for **every** legal
  epoch, reset length, response delay and power-on state.

## Fault

The named fault lets observed load data define memory. [Fault.lean](../../../rvfi/refinement/memory/LoadMemory/Fault.lean)
builds that memory with `observed` from `mem_rdata`. A faulty machine changes
the bus answer before it uses the answer. Both `mem_rdata` and rd carry the
changed value.

* `seeded_accepts` proves that memory seeded from the report accepts every
  edge of the faulty run, for any change to the answer.
* `memory_rejects` proves that no reference matches the same run with the
  independent memory if the change reaches a loaded byte.

[Tests.lean](../../../rvfi/refinement/memory/Tests.lean) uses `lw x6,-4(x5)`
(0xffc2a303) with x5 = 0x1008. The bytes from 0x1004 are c4, 33, 22 and f1.
The correct value is 0xfffffffff12233c4 with mask 0xf0. The fault flips one
bit and writes 0xfffffffff12233c5. `reject_seed` proves that this report
agrees with itself, that the seeded memory accepts the run and that the
independent memory rejects it. The contradiction is c4 = c5 at 0x1004.

The other tests are as follows.

* `table` checks 11 vectors with literal addresses, masks and values. They
  cover all seven loads, rd = rs1, rd = x0 and an address sum that wraps.
  GNU as 2.45 supplied the words.
* `rejects` changes one field of a correct report at a time. It covers two
  addresses, four masks, a write mask, one data bit, zero extension of a
  negative LW and a trap. Each change fails for every next state.
* `free` accepts changes to an unselected lane, `mem_wdata` and the rs2 fields.
* `outside` excludes a misaligned LW, funct3 7 and a store.
* `second_reset` resets a waiting load. The next epoch loads its own bytes.

## Replay

Run in Bash from the fork root in a clean checkout with the pinned
toolchain installed. The three disposable Lake directories hold V9, V0 and
RV2 builds. No seed is needed.

```sh
set -e
base=58ec02bb51d179013d23739eca5194054fc85632
python3 -B scripts/spinallean_tasks.py show V9
(
  cd SpinalLean/rvfi/refinement/memory
  dirs=(.lake ../interface/.lake ../../trace/basic/.lake)
  for dir in "${dirs[@]}"; do test ! -e "$dir" || exit 1; done
  ../../../../scripts/with-lock.sh boom bash -ec '
    set -o pipefail
    lake --version
    lake env lean --version
    lake build
    for file in LoadMemory.lean LoadMemory/*.lean; do
      lake env lean -DwarningAsError=true "$file"
    done
    lake env lean -DwarningAsError=true --run Tests.lean | diff -u ../../../plan/results/V9/checks.txt -
  '
  rm -rf "${dirs[@]}"
)
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope V9 --base "$base"
git diff --check "$base"
```

## Observed results

The replay passed from clean Lake directories under the boom lock on macOS
arm64. Lake was 5.0.0-src+611c117. Lean was 4.36.0 at
`611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9`. All source files and the tests
passed with warnings as errors. The output matched [checks.txt](checks.txt)
byte for byte. It has 28 axiom reports, 11 PASS lines and one REJECT line.

The proofs use only standard Lean axioms. V1 and V3 had none, so a reviewer
must accept this difference. Seven reports list `propext`. Five list
`propext` and `Quot.sound`. Sixteen list `propext`, `Classical.choice` and
`Quot.sound`. There is no `sorryAx` and no compiler trust axiom.

Smoke passed its 9, 5, 40, 6 and 11 tests with Python 3.15.2. Smoke does not
replay Lean. The scope and whitespace checks passed. The three Lake
directories were removed.

## Limits

* The reference is a handwritten rule. It is **not** proved against Sail.
  The [pinned model](../../../riscv/model/lean-rv64d.tar.gz) has the matching
  clauses under `model/LeanRV64D/`. See `InstsEnd.lean:71696-71704` for
  `execute_LOAD`, `PlatformConfig.lean:2251` for the legal widths,
  `BaseInsts.lean:519` for the extension and `PhysMemInterface.lean:381` for
  the little-endian value. Those lines were read. No theorem links them.
  Sail also has pointer masking, translation, PMA, PMP and trigger paths. They are outside.
* Misaligned loads, faults, stores, devices, other harts, reservations and
  memory changes are outside. There is one load per epoch. V9 does not
  compose it with ADD or with a later store.
* The slice gives no general progress rule. `retires` applies to the example
  machine. A silent machine satisfies `Matches`.
* The rule checks the report and the next state. It does not count bus
  reads. It does not require a bus answer before a report. A machine that
  guesses can pass on one memory. `detects` shows that the same report fails
  when a loaded byte differs. Prove `Matches` for every legal schedule.
* No real hardware, RTL, binding or processor was checked. A processor claim
  needs **RVFI fidelity** and **translation fidelity**. The integrator must
  arrange an independent review and update the registry.

The integrator built from clean Lake directories and checked the direct Lean runs with warnings as errors. The test output matched the tracked file, including all 28 axiom reports.
