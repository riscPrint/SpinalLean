# RVA23S64.Svade, P2 version 1

The [P1 row](../index/index.tsv#L73) is mandatory and **open**. For each
applicable translation that reaches the leaf A/D check under Svade, require
the right fault if A is clear or a write needs D set. The translation must
not set those bits. A load with A=1 and D=0 must pass this check. A store
to the same leaf must fault. A trap flag alone cannot distinguish that
fault from a permission failure. Reject a claim of proof in either case.

The [inventory](svade.tsv) uses the P1 ID and a local obligation as its
key. Each tab-separated row gives the available evidence, a review link
relative to this folder and the inventory status. `unobserved` means
there is no evidence from a bound target. The only structural example
is synthetic. No row can close here. See the [replay record](../../../plan/results/P2/review.md).

## Configuration

Use [RVA23 Profiles 1.0, section 3.1.2.2](https://github.com/riscv/riscv-profiles/blob/0273f3c921b6342634923f67c33bb8ca48df8138/src/rva23-profile.adoc#L208-L329),
especially lines 250 to 251. Require little-endian RV64I, Ss1p13, S and U,
Svbare, Sv39 and Sha including H. Cover every supported page size, including
superpages and Svnapot. Include each selected [option](https://github.com/riscv/riscv-profiles/blob/0273f3c921b6342634923f67c33bb8ca48df8138/src/rva23-profile.adoc#L343-L355).
Sv57 requires Sv48, which requires Sv39. Bind the supported modes separately
from the active mode. For each satp mode require the corresponding vsatp
mode and for each paged mode the hgatp x4 variant. Require hgatp Bare too.
These are host obligations. A guest profile needs its own request.

Use the [P1 source editions and hashes](../index/README.md#source-editions).
The following ISA references use snapshot 20250508. Keep the profile list
fixed. Use effective readbacks of bit 61 in menvcfg (M) and henvcfg (H bit
in this table). Check writes, reset and transitions. Do not infer a value
from extension support.

| Svadu | M | H bit | S and G | VS |
|---|---|---|---|---|
| absent | 0 | 0 | Svade | Svade |
| present | 0 | 0 | Svade | Svade |
| present | 1 | 0 | hardware update | Svade |
| present | 1 | 1 | hardware update | hardware update |
| any other effective values or unknown inputs | | | reject | reject |

[Svadu 1.0](https://github.com/riscv/riscv-isa-manual/blob/584390d9d872835b1bc45ab9ea946b56db3ad485/src/supervisor.adoc#L2246-L2259)
provides writable controls. Both read zero without it.
[Machine rules](https://github.com/riscv/riscv-isa-manual/blob/584390d9d872835b1bc45ab9ea946b56db3ad485/src/machine.adoc#L2172-L2189)
force henvcfg.ADUE read-only zero while menvcfg.ADUE is zero.
[Hypervisor rules](https://github.com/riscv/riscv-isa-manual/blob/584390d9d872835b1bc45ab9ea946b56db3ad485/src/hypervisor.adoc#L677-L684)
assign the effective henvcfg bit to VS. An always-on update scheme cannot
supply the mandatory fault behavior.

## Leaf decision

Resolve effective privilege and virtualization for this access, including
MPRV, MPV and hypervisor accesses. Use satp for S translation and vsatp
then hgatp for virtual accesses. Bare skips only its own stage. A physical
access with no translation has no leaf check. Retain all earlier failures.
[Translation steps 1 to 10](https://github.com/riscv/riscv-isa-manual/blob/584390d9d872835b1bc45ab9ea946b56db3ad485/src/supervisor.adoc#L1531-L1573)
apply to [Sv39](https://github.com/riscv/riscv-isa-manual/blob/584390d9d872835b1bc45ab9ea946b56db3ad485/src/supervisor.adoc#L1747-L1751)
with three levels and 8-byte PTEs. Check address validity, PMP/PMA on
the PTE read, valid encoding, leaf level, alignment and permissions first.
For example, a denied PTE read gives an access fault. An invalid PTE can
give the same page fault as Svade. Neither tests step 9.

For an otherwise permitted demand access, use this table. F means a required
Svade fault. C means continue this translation. A later stage or physical
access can still fail. With hardware updates enabled, replace F with an
update obligation. It can require a retry or raise an access fault.
An implicit VS PTE write can also incur a G-stage guest-page fault for
the original access class. See [the address check](https://github.com/riscv/sail-riscv/blob/a83603b6995428b9df2c464f98e18a7b0ae488fe/model/sys/vmem.sail#L108-L111).

Handle shadow-stack instructions separately if Zicfiss is selected.
Their [faults use store/AMO causes](https://github.com/riscv/sail-riscv/blob/a83603b6995428b9df2c464f98e18a7b0ae488fe/model/sys/vmem_ptw.sail#L101-L112)
even for a shadow-stack load. The ordinary load row does not apply.

| Access | A,D=00 | 01 | 10 | 11 | S or VS cause | G cause |
|---|---|---|---|---|---|---|
| Instruction fetch | F | F | C | C | 12 | 20 |
| Load, LR, HLV, HLVX | F | F | C | C | 13 | 21 |
| Store, HSV, AMO, successful SC path | F | F | F | C | 15 | 23 |
| Cache-block management | F | F | C | C | 15 | 23 |
| Cache-block zero | F | F | F | C | 15 | 23 |
| Cache-block prefetch | skip | skip | skip | skip | none | none |

Use the [cause table](https://github.com/riscv/riscv-isa-manual/blob/584390d9d872835b1bc45ab9ea946b56db3ad485/src/hypervisor.adoc#L1959-L2004),
[AMO rule](https://github.com/riscv/riscv-isa-manual/blob/584390d9d872835b1bc45ab9ea946b56db3ad485/src/supervisor.adoc#L1372-L1377)
and [cache-block rules](https://github.com/riscv/riscv-isa-manual/blob/584390d9d872835b1bc45ab9ea946b56db3ad485/src/cmo.adoc#L353-L388).
Keep [failed SC](https://github.com/riscv/riscv-isa-manual/blob/584390d9d872835b1bc45ab9ea946b56db3ad485/src/a-st-ext.adoc#L70-L75)
permission checks and unspecified translation side effects separate.

For [G translation of a VS page-table access](https://github.com/riscv/riscv-isa-manual/blob/584390d9d872835b1bc45ab9ea946b56db3ad485/src/hypervisor.adoc#L1755-L1770),
check U as for user mode. Test A/D as for the implicit load or store.
Report the original access class. A VS PTE read for a store with G leaf
A=1,D=0 passes this check. A=0 gives cause 23. An implicit VS A/D write
requires VS hardware updates, so G updates are also enabled in that case.
Never turn a physical access fault into a guest-page fault.

## Sail reference

Use [pins.env](../../../riscv/pins.env), [generation steps](../../../riscv/scripts/generate.sh)
and [member hashes](../../../riscv/model/SHA256SUMS). The linked sources
are from sail-riscv `a83603b6995428b9df2c464f98e18a7b0ae488fe`.
The stored [archive](../../../riscv/model/lean-rv64d.tar.gz) contains
`config.json` from `rv64d_v256_e64.json`. Lines 265 to 311 select privileged
1.13, 56 physical address bits, ASIDLEN 16 and VMIDLEN 14. Lines 731 to
796 and 1151 to 1262 enable S, U, H, Sha, Svade **and** Svadu, Bare and
Sv39/48/57 with VS and G counterparts. An implicit VS PTE read does not
request the optional G dirty update in this configuration. The absent
Svadu case is a profile example outside this generated configuration.
No target match or proof of configuration equivalence exists here.

| Pinned Sail sources under model/ | Generated files under model/LeanRV64D/ and review point |
|---|---|
| [core/extensions.sail 593 to 599](https://github.com/riscv/sail-riscv/blob/a83603b6995428b9df2c464f98e18a7b0ae488fe/model/core/extensions.sail#L593-L599), [core/sys_regs.sail 441 to 575](https://github.com/riscv/sail-riscv/blob/a83603b6995428b9df2c464f98e18a7b0ae488fe/model/core/sys_regs.sail#L441-L575) | PlatformConfig.lean 1389 to 1390, 5943 to 5950, 6124 to 6125, 6338 to 6355 and 6436 to 6438. Check support, masked read and legal writes. |
| [sys/vmem_pte.sail 291 to 361](https://github.com/riscv/sail-riscv/blob/a83603b6995428b9df2c464f98e18a7b0ae488fe/model/sys/vmem_pte.sail#L291-L361) | VmemPte.lean 425 to 463. `hw_updates_pte` selects the stage control. Its fallback with neither extension is outside RVA23S64. `update_PTE_Bits` computes a candidate, including D for SC before success is known. |
| [sys/vmem.sail 56 to 119](https://github.com/riscv/sail-riscv/blob/a83603b6995428b9df2c464f98e18a7b0ae488fe/model/sys/vmem.sail#L56-L119), [walk and TLB paths 175 to 451](https://github.com/riscv/sail-riscv/blob/a83603b6995428b9df2c464f98e18a7b0ae488fe/model/sys/vmem.sail#L175-L451) | Vmem.lean 324 to 372 and 641 to 670 for specialized G code, 732 to 942 for the general path. Both hit and miss call `update_and_write_pte`. A needed update with hardware disabled yields `PTW_PTE_Needs_Update` before any PTE write. |
| [sys/vmem_ptw.sail 53 to 134](https://github.com/riscv/sail-riscv/blob/a83603b6995428b9df2c464f98e18a7b0ae488fe/model/sys/vmem_ptw.sail#L53-L134), [sys/vmem.sail 547 to 756](https://github.com/riscv/sail-riscv/blob/a83603b6995428b9df2c464f98e18a7b0ae488fe/model/sys/vmem.sail#L547-L756) | VmemPtw.lean from 247 and Vmem.lean 1082 to 1213. Trace `translationException`, `convertToGuestException`, `build_exception_context` and `translateAddr`. Preserve implicit fault context. |

**Open reference gap.** With hardware updates enabled for that stage,
Sail can use a cached PTE on a TLB hit to construct a full store. The visible update path lacks the step 9 memory
comparison and retry. For example, check a cached writable leaf with
A=1,D=0 after software changes the PPN in memory before a store. A stale
whole-PTE write could restore the old PPN. The [cache rule](https://github.com/riscv/riscv-isa-manual/blob/584390d9d872835b1bc45ab9ea946b56db3ad485/src/supervisor.adoc#L1584-L1596)
allows cached translation reads but requires direct updates in memory.
With Svade active, consider a load that caches a writable leaf with
A=1 and D=0. Software then sets D in memory without a fence. A later store
can still fault on the cached entry. A fresh read can permit the store.
Sail fixes a particular [TLB lookup and replacement policy](https://github.com/riscv/sail-riscv/blob/a83603b6995428b9df2c464f98e18a7b0ae488fe/model/sys/vmem_tlb.sail#L170-L223).
The cache rule permits different choices for step 2. A legal core can
therefore differ from that Sail run. Require a reviewed relation that
accounts for legal cached translations and fence history.

These are source-level concerns. No execution witness was checked. Require
a reviewed rule or a proof covering races, ordering and retry. Also review
the [interpreter limits](../../../riscv/README.md#dependencies-and-trust)
on choices, barriers and exceptions before relying on any generated path.

## Observations

Require [explicit bindings](../../../rvfi/README.md). Retain **RVFI fidelity**
and **translation fidelity** from the [processor contract](../../../contracts/processor.md).
Use an approved observation extension or an independently proved continuing
state relation for missing information. Never infer a walk from a trap.

| Obligation | Required information |
|---|---|
| event | Hart, clock, reset epoch, lane, valid, order, PC, instruction when available, privilege, trap, interrupt, register and memory effects. Correlate fetch faults even without a decoded instruction. |
| controls | Effective privilege and virtualization, active modes, roots, ASID, VMID, extension and ADUE state, active pointer-masking length, PBMTE per stage, SUM, MXR, relevant status and protection settings before each access. |
| leaf | Original access, subaccess, VA, GPA, physical address, stage, explicit or implicit operation, walk or legal cached entry, PTE address, level, full bytes, permissions, A/D and preceding checks. Reconstruct from independent memory and ordered changes. |
| trap | Destination after delegation, cause, EPC, vector PC, privilege and status transitions, faulting address and trap instruction CSRs. Check Sstvala and Shvstvala. Apply Shtvala to the [faulting GPA shifted right by two](https://github.com/riscv/riscv-isa-manual/blob/584390d9d872835b1bc45ab9ea946b56db3ad485/src/hypervisor.adoc#L779-L795), including implicit accesses. Check [required pseudoinstructions](https://github.com/riscv/riscv-isa-manual/blob/584390d9d872835b1bc45ab9ea946b56db3ad485/src/hypervisor.adoc#L2492-L2498). |
| effects | Observe ordered PTE reads and writes, masks, data, origin, RAM and device effects between reports. Exclude a hardware A/D write from the faulting Svade check and the failed subaccess's normal effect. Distinguish other stages, earlier subaccesses and software writes. |

## Platform obligations

* Bind memory maps, page-table access PMAs, PMP, device rules and responses.
  Check Ssccptr for cacheable coherent main memory. Cover all permitted
  address spaces, aliases, invalidations, ASID and VMID reuse, SFENCE.VMA,
  HFENCE and Svinval. Account for [speculation](https://github.com/riscv/riscv-isa-manual/blob/584390d9d872835b1bc45ab9ea946b56db3ad485/src/supervisor.adoc#L1612-L1623)
  without spurious traps. Check [split accesses](https://github.com/riscv/riscv-isa-manual/blob/584390d9d872835b1bc45ab9ea946b56db3ad485/src/supervisor.adoc#L1522-L1528),
  vector element effects and special access classes separately.
* Check [system-wide A/D rules](https://github.com/riscv/riscv-isa-manual/blob/584390d9d872835b1bc45ab9ea946b56db3ad485/src/supervisor.adoc#L1414-L1470).
  Require the same scheme across harts. For updates require hardware PTE
  write access and RsrvEventual, atomic full-width checks and updates,
  global visibility and applicable RVWMO ordering. Separate speculative A,
  exact explicit-store D and permitted implicit G effects.
* For progress, cover reset, both fault and continue paths, hits, misses,
  control changes and retry after software repair and fences. Prove repeated
  progress under approved fairness. Match all legal executions to one
  continuing reference execution. No one trace closes this obligation.

## Offline examples

From the fork root use Python 3.11 or later.

```sh
p=SpinalLean/profiles/rva23/requirements
python3 -B "$p/svade.py"
python3 -B -m unittest discover -s "$p" -v
(cd "$p" && python3 -B - <<'PY'
from svade import leaf
for op in ("load", "store"):
    print(op, leaf("S", "Sv39", op, svadu=True, m_adue=False, h_adue=False, a=True, d=False))
PY
)
sed '/leaf-decision/s/open$/PROVED/' "$p/svade.tsv" | python3 -B "$p/svade.py" /dev/stdin
```

Expect `load continue` and `store fault 15`. The last command must exit 1
for the unobserved leaf. The [tests](test_svade.py) also attempt to promote
the actual demo's STRUCTURE_ONLY result. The helper only classifies a
single stage at the A/D check. It cannot choose a legal configuration,
validate a trace, execute Sail or issue a proof verdict.
