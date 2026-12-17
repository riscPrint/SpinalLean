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
no approval as a processor request. A change to the input domain,
conventions or guarantees needs a new version.

## Files

| File | Contents |
|---|---|
| [CsrTrap.lean](CsrTrap.lean) | Reference, observation extension, environment, machine type and required relation |
| [CsrTrap/Witness.lean](CsrTrap/Witness.lean) | A CSR datapath, its safety and progress proofs and the removable privilege check |
| [Tests.lean](Tests.lean) | Exact values, the fault, 32 field faults and the axiom reports |

The package imports [V0](../interface/AddInterface.lean) for the lane
fields, `Request` and `Pending`, and RV2 for the trace. V0 fixes an image
of ADD words, a GPR and PC state and a lane without CSRs. Thus this slice
has its own `Epoch`, `Arch`, `Observed` and `Machine`.

## Input domain

| ID | Rule | Outside the slice |
|---|---|---|
| ISA | One hart with M, S and U modes and XLEN 64. No hypervisor, Smdbltrp, Zicfilp, debug or triggers. | Other harts need a new version. |
| START | Any 4-byte aligned PC and any x1 through x31. x0 is zero. Any value of the seven CSRs that meets STATUS, DELEG and VECTOR. | No value comes from a report. |
| ORIGIN | Boot privilege is U (0) or S (1). | M mode permits the access. |
| WORD | Opcode `0x73` and funct3 1, 2, 3, 5, 6 or 7. The CSR is mstatus `0x300`, medeleg `0x302`, mtvec `0x305`, mscratch `0x340`, mepc `0x341`, mcause `0x342` or mtval `0x343`. Any rd and any rs1 or immediate. | Access to an absent CSR is reserved. Other CSRs have no observation here. |
| STATUS | Boot mstatus[42:38] is zero. These are GVA, MPV, a reserved bit, MPELP and MDT. | Extensions that write these bits on a trap. |
| DELEG | Boot medeleg[2] is zero. | Delegation to S mode. |
| VECTOR | Boot mtvec[1] is zero. MODE is direct or vectored. | Reserved modes. |
| ENV | The external request supplies the boot PC and the word. No fetch fault, interrupt or other agent. | Platform fetch, PMP and translation. |

Boot values are the values after any WARL conversion. A target that
cannot hold one of them does not support this version.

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
  raises an illegal-instruction exception.
* [Machine-level ISA](https://docs.riscv.org/reference/isa/v20260120/priv/machine.html)
  defines the mstatus stack, mtvec, medeleg, mepc, mcause and mtval.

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

That configuration enables the hypervisor and Zicfilp extensions. Its
trap also writes mstatus bits 38, 39 and 41, plus mtval2, mtinst and
tcontrol. STATUS makes the three mstatus writes zero only when V is 0
and no landing pad is pending. A future Sail proof must state these
conditions. It must also account for the registers outside this slice.
