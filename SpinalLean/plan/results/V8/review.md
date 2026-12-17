# V8 one CSR privilege trap

Base `58ec02bb51d179013d23739eca5194054fc85632` on
`t3/spinallean-v8-csr-proofs`. The changes are in
[trap](../../../rvfi/refinement/trap/) and this result directory. The
package imports the unchanged [V0 interface](../../../rvfi/refinement/interface/AddInterface.lean)
and RV2. It follows the V1 method of an independent start. V0 cannot
hold privilege, CSRs or a word other than ADD, so V8 adds its own types.

## Claim

[spinallean.rv64.csr-trap.v1](../../../rvfi/refinement/trap/README.md)
takes one CSR instruction that names an M-mode CSR and runs it in U or S
mode. The only permitted event is an illegal-instruction trap into M
mode. The report has no destination register. It shows the old and new
privilege and seven CSR channels. After every edge the projected PC,
GPRs, privilege and CSRs must equal the reference.

The reference uses the boot state and the external word. `follow`
computes it from the schedule, ready, valid and the RV2 order. It reads
no other report field. `advance_unique` proves that each step permits
only this result. A proof cannot pick a different reference for a run.

| Theorem | Result |
|---|---|
| `entered_bits`, `final_state` | State every mstatus bit, the privilege, the CSRs, the PC alignment and the GPR frame for each legal start |
| `only_trap`, `at_most_one` | On any machine that meets `Matches`, each report is the full trap and an epoch has at most one |
| `reject_write` | On any machine, one report with trap low or a nonzero rd refutes every reference |
| `safe` | The checked machine meets `Matches` on every run |
| `traps` | After a reset, fair service leads that machine to the trap and to the exact final state |
| `fault_rejected` | The same machine without the privilege check fails on every fair run |

`safe` covers every legal start, word, schedule, later reset, power-on
state and unused payload. `simulate` builds a run for each schedule,
power-on state and choice of unused outputs. Thus `safe` and `traps` are
not vacuous. The machine uses shifts and masks for decode and mstatus.
`status_exact`, `vector_exact` and `level_exact` connect them to the
field layout of the reference.

## Fault

`machine false` omits the comparison of csr[9:8] with the privilege. It
then treats the denied access as a normal write. Both machines use the
same schedule, power-on state and noise in
[Tests.lean](../../../rvfi/refinement/trap/Tests.lean). U mode runs
`csrrw x5,mscratch,x6`. The boot state has `mscratch = 0x5ec2e7` and
x5 = 0x55.

| After edge 5 | Checked | Fault |
|---|---|---|
| trap, rd address | 1, 0 | 0, 5 |
| x5, mscratch | 0x55, 0x5ec2e7 | 0x5ec2e7, 0xbad |
| Privilege, PC | M, 0x80001000 | U, 0x80000008 |
| mepc, mcause | 0x80000004, 2 | 0x10, 0x22 |

`reject_fault` proves that no reference matches the faulty run. A forged
trap bit does not help, as `reject_forged` shows. Another run cancels
this trap with a reset and traps `csrrci x7,mstatus,8` from S mode. The
executable also changes one report field at a time. It rejects 32
changes and accepts four variants of fields that the slice leaves open.
In M mode the same word is a normal write on the checked machine. This
shows that the rejection depends on privilege.

## Results

[checks.txt](checks.txt) holds the output of [Tests.lean](../../../rvfi/refinement/trap/Tests.lean):
24 axiom reports, four `PASS` lines and one `REJECT` line. `REJECT`
means that the test detected the fault. Any failed check stops the
program with an error.

| Axioms | Theorems |
|---|---|
| None | 4, including `Epoch.denied` and `machine_allowed` |
| `propext`, `Quot.sound` | 14, including `advance_unique`, `fault_rejected` and `reject_fault` |
| `propext`, `Classical.choice`, `Quot.sound` | 6: `entered_bits`, `final_state`, `status_exact`, `safe`, `traps` and `accept_trap` |

The [checker policy](../../../checker/README.md) approves these three
axioms and no others. There is no `sorry`, `native_decide` or
`bv_decide`. There is no random seed.

The clean Lake build and the direct checks with warnings as errors
passed. The tools were Lean 4.36.0
`611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9`, Lake 5.0.0-src+611c117,
Python 3.15.2 and macOS 27.2.1 arm64. The smoke, scope and whitespace
checks passed. Smoke does not replay Lean.

All 180 hashes of the pinned Sail archive match. The line ranges in the
README table were read again in that archive.

## Replay

Run in Bash at the fork root in a clean checkout with the toolchain installed.

```sh
set -e
base=58ec02bb51d179013d23739eca5194054fc85632
python3 -B scripts/spinallean_tasks.py show V8
(
  cd SpinalLean/rvfi/refinement/trap
  dirs=(.lake ../interface/.lake ../../trace/basic/.lake)
  for dir in "${dirs[@]}"; do test ! -e "$dir" || exit 1; done
  ../../../../scripts/with-lock.sh boom bash -ec '
    set -o pipefail
    lake --version
    lake env lean --version
    lake build
    lake env lean -DwarningAsError=true CsrTrap.lean
    lake env lean -DwarningAsError=true CsrTrap/Witness.lean
    lake env lean -DwarningAsError=true --run Tests.lean | diff -u ../../../plan/results/V8/checks.txt -
  '
  rm -rf "${dirs[@]}"
)
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope V8 --base "$base"
git diff --check "$base"
```

## Limits

* The reference is handwritten. The README lists the manual sections and
  the pinned Sail lines used for inspection. No proof connects this
  reference to Sail decode, dispatch or trap entry.
* The slice has one trap and no handler, MRET, delegation, interrupt,
  nested trap, page fault or other exception. V11 covers an interrupt.
* Seven CSRs are observed. Effects on other CSRs are open, including
  minstret, mcycle, mtval2, mtinst and tcontrol.
* `mtval` must hold the word. A core that writes zero is legal under the
  ISA and fails this version.
* START quantifies over raw CSR and PC values. It includes values that no
  hart can hold, such as a reserved MPP or an SD bit that disagrees with
  FS. The test mstatus has FS = 3 and SD = 0. A real core with narrower
  WARL fields needs a reviewed change to the domain.
* The witness is a Lean model. No emitted design, RTL, simulation or
  RVFI binding was checked. The binding format has no CSR or `nextMode`
  fields. A target must prove `Matches` and progress for itself.
* A processor claim also requires **RVFI fidelity** and **translation
  fidelity**. Independent review, combined runs and the registry remain
  with the integrator.
