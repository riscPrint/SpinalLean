# V8 one CSR privilege trap

Base `58ec02bb51d179013d23739eca5194054fc85632` on
`t3/spinallean-v8-csr-proofs`. The changes are in
[trap](../../../rvfi/refinement/trap/) and this result directory. The
package imports the unchanged [V0 interface](../../../rvfi/refinement/interface/AddInterface.lean)
and RV2. It follows the V1 method of an independent start. V0 cannot
hold privilege, CSRs or a word other than ADD, so V8 adds its own types.

This is the second revision. The first one is
`851213172993ba94025eb22992f21792a1bbe898`. Its independent review found
two blockers in the input domain. See [Revision](#revision).

## Revision

| Finding | Change |
|---|---|
| STATUS permitted UXL = 1, but `Event` requires ixl = 2 | `Legal` requires UXL = SXL = 2. `Epoch.xlen` proves that the report value is the XLEN of the origin. |
| Both tests had FS = 3 with SD = 0 | `Legal` requires SD to be the summary of FS, VS and XS. Both tests now start with `0x8000000a0000780a`. The trap results and field faults have SD = 1. |
| MPP = 2 was permitted | `Legal` excludes it. |

An audit of the other CSR fields found more starts to exclude. `Legal`
excludes them too. No hart in the slice can hold the mstatus, medeleg and
mepc values below. The mcause values are different. mcause is a WLRL
field. WLRL guarantees a supported code only after a legal write. The ISA
does not rule out other patterns after an illegal write or a reset. Thus
the mcause exclusion is a choice of this slice.

| Field | Excluded values |
|---|---|
| mstatus | MPRV = 1 below M mode, nonzero reserved fields, SPELP and SDT |
| medeleg | Bits 11 and 16, which are read-only zero. Hypervisor, reserved and custom causes. |
| mepc | Bit 0 set |
| mcause | Reserved, hypervisor, double trap, platform and custom codes. The first tests used the reserved code `0x22`. They now use `0x8000000000000007`, so the trap must also clear the interrupt bit. |

mtvec, mscratch and mtval did not change. The [table](../../../rvfi/refinement/trap/README.md#legal-csr-values)
gives each reason.

A real hart can hold fewer values than `Legal`. The first text required
each target to hold every start or to reject the version. `Supports` now
states the target claim for a fixed set of PC and CSR values in `Held`.
The set must contain a legal start. It cannot restrict the origin, GPRs
or instruction. The reference, `Event`, `Advance`, `Matches` and the
witness datapath did not change.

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
| `final_legal` | The trap result is legal for each legal start |
| `supports` | The checked machine meets safety and progress for each `Held` set |
| `fault_unsupported`, `not_supports` | No `Held` set hides the fault. This holds for U and S mode separately. |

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
| mstatus | 0x8000000a00006082 | 0x8000000a0000780a |
| mepc, mcause | 0x80000004, 2 | 0x10, 0x8000000000000007 |

`reject_fault` proves that no reference matches the faulty run. A forged
trap bit does not help, as `reject_forged` shows. Another run cancels
this trap with a reset and traps `csrrci x7,mstatus,8` from S mode. On
the same schedule the fault copies mstatus to x7, clears MIE and stays in
S mode. `reject_leak` rejects that run.

The executable also changes one report field at a time. It rejects 34
changes and accepts four variants of fields that the slice leaves open.
In M mode the same word is a normal write on the checked machine. This
shows that the rejection depends on privilege.

## Results

`no_impossible_start` proves that no `Epoch` has any of 22 bad CSR
values. No hart in the slice can hold 18 of them. The four mcause values
are slice choices, as [Revision](#revision) explains. `status_bits` and
`medeleg_bits` change each single bit of a legal value. They compare the legal results with lists written from the manual.
`narrow` is an example of a smaller hart. It has no V, is little-endian,
keeps FS at Off or Dirty and has 39-bit virtual addresses. It holds both
test starts.

Nine changes to `Legal` were tried on a temporary copy. Each one relaxed
one rule: UXL, SXL, MPP, MPRV, the XS part of SD, bits 23 and 24,
medeleg[11], mepc[0] or the causes. Each change broke a proof or a test.

[checks.txt](checks.txt) holds the output of [Tests.lean](../../../rvfi/refinement/trap/Tests.lean):
44 axiom reports, five `PASS` lines and two `REJECT` lines. `REJECT`
means that the test detected the fault. Any failed check stops the
program with an error.

| Axioms | Theorems |
|---|---|
| None | 3: `level_three`, `machine_allowed` and `outside` |
| `propext`, `Quot.sound` | 17, including `Epoch.xlen`, `advance_unique`, `fault_rejected` and `not_supports` |
| `propext`, `Classical.choice`, `Quot.sound` | 24, including `final_legal`, `safe`, `traps`, `supports` and the tests that contain an `Epoch` |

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
* `Legal` is handwritten. It was compared with the manual and the pinned
  Sail source by inspection. No proof connects it to the Sail
  `legalize` functions.
* `Held` depends on the target. Lean checks only that it contains a legal
  start. A reviewer must check that it contains every legal value that the
  target can hold. No real core has a reviewed `Held` set yet.
* The slice excludes Ssdbltrp, platform interrupt codes and custom causes.
  Some harts can hold these values. They need a new version.
* The slice excludes every boot mcause that is not a supported code. A
  ISA does not rule out such a pattern after an illegal write or a reset.
  The claim says nothing about those starts.
* `Legal` checks values. It does not prove that software can reach each
  value or combination in U or S mode.
* The witness is a Lean model. No emitted design, RTL, simulation or
  RVFI binding was checked. The binding format has no CSR or `nextMode`
  fields. A target must prove `Matches` and progress for itself.
* A processor claim also requires **RVFI fidelity** and **translation
  fidelity**. Independent review, combined runs and the registry remain
  with the integrator.

## Integration

An independent Claude Opus 5.5 reviewer accepted commit
`21cfd4da27037fc90f5f93b9241b532c29b1fe51` after one text correction. The
reviewer reproduced 44 axiom reports with only the three approved axioms,
22 excluded starts, 34 rejected field faults, the privilege rejection in U
and S mode and an output identical to [checks.txt](checks.txt).

The required correction concerned mcause. WLRL guarantees a supported code
only after a legal write. The ISA does not rule out other patterns after an
illegal write or a reset. Thus 4 of the 22 excluded boot values are slice
choices, not values that no hart can hold. The integrator corrected the
README table, the comment on `impossible` in `Tests.lean`, this record and
the comments on `LegalCause` and the section in `CsrTrap.lean`
in `d1f17578c`. No definition, theorem or test changed. The program still
prints `22 impossible starts rejected`, because a change to that text
would change `checks.txt`.

The integrator verified that the diff from `58ec02bb5` stays inside the
paths of `show V8`, and that the row did not change on main. The
integrator merged it as `eb25c054e67afe6593704aa6af219cd479b0d8aa` on
`475a44ae3`. The trap package and this record in the merge are
byte-identical to the reviewed commit.

After the correction, the integrator ran the [replay](#replay) commands
inside the subshell on a `git archive` of main at `d1f17578c`, Git tree
`3125ab0cc68ffb4ce5e233c6a67f5d475bbebdd9`, with no `.lake` directories.
The Lake build and the three direct checks with warnings as errors passed.
The output was identical to `checks.txt`: 44 axiom reports, 3 with no
axiom, 17 with `propext` and `Quot.sound` and 24 with the three approved
axioms. The log is `v8.log` in the workspace directory
`.spinallean-paused-20261216/evidence/p5j-v8-mem1-merged/`. It is not in
this fork.

`Held` remains a per-target obligation. Each target needs its own review
that its `Held` set contains every value that the target can hold. The
[limits](#limits) remain.
