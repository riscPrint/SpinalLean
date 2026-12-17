# One RV64 CSR privilege trap, version 1

`spinallean.rv64.csr-trap.v1` covers one synchronous exception. A CSR
instruction runs in U or S mode and names an M-mode CSR. The hart must
take an illegal-instruction exception into M mode. The instruction must
not write rd or the named CSR.

For example, U mode runs `csrrw x5,mscratch,x6` at `0x80000004` with
`mtvec = 0x80001001`. The hart must enter M mode at `0x80001000` with
`mcause = 2`, `mepc = 0x80000004` and `mtval = 0x340312f3`. It must keep
x5 and `mscratch`. A core without the privilege check copies `mscratch`
to x5 and continues in U mode. That run has no matching reference run.

This slice is separate from [spinallean.rv64.add.v1](../../../profiles/add/README.md),
where every trap is an error. It changes no rule of that slice. It has
no approval as a processor request. The first draft of this version
permitted starts that no hart can hold. This text replaces that draft
before approval. After approval, a change to the input domain,
conventions or guarantees needs a new version.

## Files

| File | Contents |
|---|---|
| [CsrTrap.lean](CsrTrap.lean) | Reference, legal CSR values, observation extension, environment, machine type, required relation and target obligation |
| [CsrTrap/Witness.lean](CsrTrap/Witness.lean) | A CSR datapath, its safety and progress proofs and the removable privilege check |
| [Tests.lean](Tests.lean) | Exact values, the fault from U and S mode, excluded starts, field faults and the axiom reports |

The package imports [V0](../interface/AddInterface.lean) for the lane
fields, `Request` and `Pending`, and RV2 for the trace. V0 fixes an image
of ADD words, a GPR and PC state and a lane without CSRs. Thus this slice
has its own `Epoch`, `Arch`, `Observed` and `Machine`.

## Input domain

| ID | Rule | Outside the slice |
|---|---|---|
| ISA | One hart with M, S and U modes. MXLEN, SXLEN and UXLEN are 64. No hypervisor, Smdbltrp, Ssdbltrp, Zicfilp, debug, triggers or custom trap causes. | Other harts need a new version. |
| START | Any 4-byte aligned PC and any x1 through x31. x0 is zero. Any seven CSR values that meet STATUS, DELEG, VECTOR, EPC and CAUSE. | No value comes from a report. |
| HELD | The PC and CSR values that the target can hold. The [target obligation](#target-obligation) fixes this set. | The target has no duty on other starts. |
| ORIGIN | Boot privilege is U (0) or S (1). | M mode permits the access. |
| WORD | Opcode `0x73` and funct3 1, 2, 3, 5, 6 or 7. The CSR is mstatus `0x300`, medeleg `0x302`, mtvec `0x305`, mscratch `0x340`, mepc `0x341`, mcause `0x342` or mtval `0x343`. Any rd and any rs1 or immediate. | Access to an absent CSR is reserved. Other CSRs have no observation here. |
| STATUS | Boot mstatus has UXL = SXL = 2, MPP other than 2 and MPRV = 0. SD is the summary of FS, VS and XS. The fields in the [table](#legal-csr-values) are zero. | Other values are not possible on a hart that meets ISA. |
| DELEG | Boot medeleg has only delegable bits. Boot medeleg[2] is zero. | Delegation of cause 2 to S mode is legal but is not in this slice. |
| VECTOR | Boot mtvec[1] is zero. MODE is direct or vectored. | Reserved modes. |
| EPC | Boot mepc[0] is zero. | This bit is always zero. |
| CAUSE | Boot mcause has a standard code. | Reserved, platform, custom and excluded extension codes. |
| ENV | The external request supplies the boot PC and the word. No fetch fault, interrupt or other agent. | Platform fetch, PMP and translation. |

### Legal CSR values

`Legal` states STATUS, VECTOR, EPC, CAUSE and the delegable bits of DELEG.
It contains the CSR values that the ISA permits in U or S mode under the
ISA row. `Epoch` requires it for each start. Boot values are the
values after any WARL conversion. `final_legal` proves that the trap
result is also legal.

| CSR | Required | Reason |
|---|---|---|
| mstatus | UXL = SXL = 2 | These fields set the XLEN of U and S mode. The report has ixl = 2. `Epoch.xlen` connects the two for both origins. |
| mstatus | MPP is 0, 1 or 3 | Mode 2 is reserved. MPP = 3 remains possible because M mode can use SRET to enter U or S mode. SRET keeps MPP. |
| mstatus | MPRV = 0 | MRET and SRET clear it when they enter U or S mode. Only M mode can set it. |
| mstatus | SD = 1 exactly if FS, VS or XS is 3 | SD is a read-only summary. |
| mstatus | Bits 0, 2, 4, 23 to 31 and 38 to 62 are 0 | Reserved fields read as zero. SPELP, SDT, GVA, MPV, MPELP and MDT belong to extensions that the ISA row excludes. |
| medeleg | Only bits 0 to 9, 12, 13, 15, 18 and 19 can be 1 | Bits 11 and 16 are read-only zero. The other bits are for hypervisor, reserved or custom causes. DELEG also clears bit 2. |
| mtvec | Bit 1 is 0 | MODE is direct or vectored. BASE is open. |
| mepc | Bit 0 is 0 | Bit 1 can be 1 on a hart with compressed instructions. |
| mcause | Exceptions 0 to 9, 11, 12, 13, 15, 18 and 19, or interrupts 1, 3, 5, 7, 9, 11 and 13 | The code is a WLRL field. WLRL guarantees a supported code only after a legal write. The ISA does not rule out other patterns after an illegal write or a reset. This slice excludes them by choice. |
| mscratch, mtval | Open | They hold 64-bit data. |

SIE, MIE, SPIE, UBE, MPIE, SPP, SUM, MXR, TVM, TW, TSR, SBE and MBE are
open. FS, VS and XS are open except for the SD rule.

### Target obligation

A hart can implement fewer legal values. For example, FS can hold only
Off and Dirty, mtvec can need more alignment and mepc can hold only valid
virtual addresses. One hart cannot be forced to hold each legal start.
Thus each target supplies a `Held` value with two sets, one for the PC
and one for the CSRs. `Supports` is the full claim for that target. It
requires `Matches` and progress for each schedule whose starts are all in
these sets.

| Rule for `Held` | Check |
|---|---|
| It contains at least one legal start | Field `start` |
| It cannot restrict the origin, the GPRs or the instruction | `Held.every` gives a start for each of them |
| It contains every legal value that the hart can hold | Review against the WARL and WLRL rules of the target. Lean cannot check this rule. |
| It is fixed before the proof and stated with the claim | Review |

A small set gives a small claim. `fault_unsupported` proves that no
choice hides the missing privilege check. For each `Held` and each
origin there is a permitted schedule on which every run of the fault
fails. The final state must also fit in the hart, because `Related`
compares it exactly. Thus `mepc` must hold each supported PC and `mtval`
must hold the instruction word.

## Transition

The clock, reset, offer, handshake and service rules follow
[the ADD slice](../../../profiles/add/README.md#transition-and-progress)
with a demand of one. One active-high synchronous reset or more starts
the run. A later reset cancels all work and starts a new epoch. The
environment offers one request and holds it until the handshake. It then
offers nothing until reset. A grant with a request outstanding permits
the report. A cycle without a report keeps the architectural state.

`Advance` has one rule for a valid report. The request must have service
and `Denied` must hold for the current privilege. The report must meet
`Event`, and the next state must be `deliver` of the old state. There is
no rule for a normal retirement. The slice ends at the trap. It does not
execute the handler.

| State | Value after the trap |
|---|---|
| Privilege | M (3) |
| mstatus | MPP is the origin, MPIE is the old MIE and MIE is 0. All other bits stay. |
| mepc | PC of the instruction |
| mcause | 2, with the interrupt bit clear |
| mtval | The instruction word, zero-extended |
| PC | mtvec BASE. Vectored mode adds no offset for an exception. |
| GPRs, medeleg, mtvec, mscratch | No change |

The ISA also permits `mtval = 0`. This version selects the word because
the pinned Sail configuration selects it.

## Observation

The lane has all V0 fields plus one `nextMode` field and seven RVFI CSR
channels. The recipient must bind each field explicitly. The
[binding format](../../README.md) has no CSR fields yet.

| Fields | Required values |
|---|---|
| valid, trap, order | 1, 1, 0 |
| insn, halt, intr, ixl | The word, 0, 0, 2 |
| mode, nextMode | The origin, 3 |
| rs1, rs2 | Any address, with the old value of that register |
| rd_addr, rd_wdata | 0, 0 |
| pc_rdata, pc_wdata | Old PC, trap vector |
| mem_rmask, mem_wmask | 0, 0. The address and data buses are open. |
| mstatus, mepc, mcause, mtval channels | Both masks all ones, old value, new value |
| medeleg, mtvec, mscratch channels | Read mask all ones, write mask 0, old value. Write data is open. |

`intr` is for the first handler instruction. Thus it is 0 on this report.
Full masks are stricter than RVFI, which permits partial masks.
`Machine.project` also exposes privilege, the CSRs, PC and GPRs. `Related`
compares them with the reference after every edge, so a correct report
cannot hide a wrong hardware state.

## Basis

The rules come from the ratified manual, version 20260120, and the
[RVFI specification](https://yosyshq.readthedocs.io/projects/riscv-formal/en/latest/rvfi.html).

* [CSR address mapping](https://docs.riscv.org/reference/isa/v20260120/priv/priv-csrs.html)
  puts the lowest permitted privilege in csr[9:8]. An access below it
  raises an illegal-instruction exception. The same chapter defines the
  WPRI, WLRL and WARL fields.
* [Machine-level ISA](https://docs.riscv.org/reference/isa/v20260120/priv/machine.html)
  defines the mstatus stack, mtvec, medeleg, mepc, mcause and mtval. Its
  mstatus sections give the rules for MPP, MPRV, SXL, UXL, FS, VS, XS and
  SD. Its mcause table gives the standard codes.

The handwritten reference was compared by inspection with the
[pinned Sail archive](../../../riscv/model/SHA256SUMS). No Lean proof
connects them. Paths are relative to `model/LeanRV64D/`.

| Rule | Generated source |
|---|---|
| Privilege check and illegal result | `SysControl.lean:270-289,1285-1316`, `ZicsrInsts.lean:3550-3554` |
| No delegation when medeleg[2] is 0 | `SysControl.lean:1318-1334` |
| M-mode trap entry | `SysControl.lean:1502-1556` |
| Word in mtval | `Step.lean:580-582`, `PlatformConfig.lean:12008` |
| Trap vector | `SysRegs.lean:1725-1733`, `SysExceptions.lean:247-257` |
| Legal mstatus, including MPP, XS and SD | `SysRegs.lean:1130-1229` |
| XLEN from SXL or UXL | `PlatformConfig.lean:7247-7255` |
| MPRV cleared below M mode | `InstsEnd.lean:69905-69920,71306-71333` |
| Legal medeleg | `InterruptRegs.lean:649-682` |
| Legal mtvec, mcause and mepc | `SysRegs.lean:1601-1633,1662-1723,1735-1738`, `Types.lean:506-521,678-692` |

That configuration enables the hypervisor and Zicfilp extensions. Its
trap also writes mstatus bits 38, 39 and 41, plus mtval2, mtinst and
tcontrol. The three mstatus writes are zero only when V is 0 and no
landing pad is pending. The configuration also permits hypervisor causes
and SPELP, which `Legal` excludes. It keeps UXL, SXL, UBE, SBE and MBE on
a write of mstatus. It sets XS to zero. A future Sail proof must state
these conditions. It must also account for the registers outside this slice.
