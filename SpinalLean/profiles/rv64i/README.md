# RV64I inventory, P4 version 1

This inventory covers the unprivileged RV64I base, ISA version 2.1. It
identifies instruction patterns and rules that need review. All entries
are open. The inventory selects no platform and accepts no proof.

Run the offline example from the fork root with Python 3.11 or later.

```sh
p=SpinalLean/profiles/rv64i
python3 -B "$p/check.py"
python3 -B -m unittest discover -s "$p" -v
```

For example, `0x02001013` matches SLLI with shift amount 32.
Changing bit 3 gives `0x0200101b`. That word is reserved in this base.
Requiring an illegal-instruction exception for every reserved word fails
the inventory check. See the [rejected example and source audit](../../plan/results/P4/review.md).

## Sources and keys

Use the [P1 manual pin](../rva23/index/README.md), tag `20250508`,
commit `584390d9d872835b1bc45ab9ea946b56db3ad485`.
[Source hashes](sources.sha256) cover the original bytes under
[`src/`](https://github.com/riscv/riscv-isa-manual/tree/584390d9d872835b1bc45ab9ea946b56db3ad485/src).
Read [RV32I](https://github.com/riscv/riscv-isa-manual/blob/584390d9d872835b1bc45ab9ea946b56db3ad485/src/rv32.adoc)
with the [RV64I changes](https://github.com/riscv/riscv-isa-manual/blob/584390d9d872835b1bc45ab9ea946b56db3ad485/src/rv64.adoc).
Machine-level details apply only with the corresponding privileged
architecture. They identify follow-up work. They add no base instructions.

Both TSV files have UTF-8 text, one header, literal tabs and no quoting.
Use each complete, case-sensitive ID as a key. For example, `RV64I.v1.ADD`
names a pattern and `RV64I.v1.ecall` names a trap rule. The `v1` identifies
this inventory. Review changed meanings under a new version.

* [instructions.tsv](instructions.tsv) uses the
  [base listings](https://github.com/riscv/riscv-isa-manual/blob/584390d9d872835b1bc45ab9ea946b56db3ad485/src/rv-32-64g.adoc#L63-L136).
  Each `line` points to one mnemonic. Lines 125 to 127 replace 88 to 90.
  For a 32-bit word, compare `word & mask == match` using hexadecimal fields.
  A dash in `parent` identifies one of 52 primary patterns. Two named words
  also match FENCE. Keep both IDs for those words. A match identifies fixed
  fields only. A missing match does not classify a word as illegal.
* [rules.tsv](rules.tsv) gives a decision per ID. Read `source` as one or
  more comma-separated `chapter:first-last` references to `chapter.adoc`.
  Line numbers start at 1 and include both ends. Apply base and encoding
  rules before any extra platform constraints. Exception rows identify
  conditions and possible causes. The execution environment interface
  (EEI) must resolve the environment rows. Option rows identify separate
  work even where encodings overlap the base. They do not list every extension.

## Family decision table

| Family | Check on normal execution or requested trap | Manual lines |
|---|---|---|
| upper | Sign-extend the 32-bit U value. AUIPC adds it to the instruction PC. | rv64 89-99 |
| jump | Link with PC+4. JAL uses a signed PC offset. JALR adds the signed offset to rs1 and clears bit 0. | rv32 431-439, 458-464 |
| branch | Compare for equality or signed or unsigned order. Apply the signed PC offset only if taken. | rv32 558-576, 655-659 |
| load | Add the signed offset to rs1. Extend LB, LH and LW with sign bits and LBU, LHU and LWU with zeros. LD reads 64 bits. | rv32 669-677, 706-710, rv64 143-153 |
| store | Use the same address rule. Write the low 8, 16, 32 or 64 bits of rs2. | rv32 706-710, rv64 151-153 |
| immediate | Sign-extend the 12-bit operand before addition, logic or comparison, including SLTIU. | rv32 304-320 |
| shift-immediate | Use six shift bits. Distinguish logical and arithmetic right shift. | rv64 57-64 |
| register | Use XLEN results, signed and unsigned comparisons and rs2[5:0] for shifts. | rv32 367-389, rv64 122-125 |
| word-immediate | Use a signed immediate for ADDIW. Use five shift bits for legal word shifts. Sign-extend the result. | rv64 46-51, 73-83 |
| word-register | Use the low word, rs2[4:0] for shifts and sign extension of bit 31. | rv64 115-129 |
| ordering | Order the indicated memory and device sets. Retain the specific FENCE.TSO and HINT rules. | rv32 795-808, 822-867, 967-996 |
| system | Handle ECALL and EBREAK as precise requests. Check origin mode and debug behavior where applicable. | rv32 904-913, machine 2361-2391 |

## Encoding and environment decisions

| Case | Treatment | Manual lines |
|---|---|---|
| Reserved instruction, including the three word shifts with imm[5]=1 | Leave behavior unspecified unless another rule applies. A platform may impose a trap. | rv32 156-163, rv64 73-83, intro 680-692 |
| Reserved FENCE fields | Ignore rs1 and rd. Use normal fence semantics for reserved mode and set combinations. For example, `0x1330808f` orders RW before RW. | rv32 842-867 |
| Low halfword zero or all ILEN bits one | Explicitly illegal after successful fetch. Revisit length if the extension set changes. | intro 505-509 |
| NOP, HINT or assembler alias | Keep the underlying pattern. Preserve PC advancement and applicable counters for NOP and HINT. Include both semihosting markers. | rv32 391-399, 967-996, rv64 169-260 |
| FENCE.TSO, PAUSE or NTL | Keep the base words even without Ztso, Zihintpause or Zihintntl. Never infer extension support from them. | rv32 846-858, rv64 188-195, 225-233, option rows |
| Misaligned data | Apply the EEI rule for the region. Account for invisible handling, visible faults and possible non-atomic completion. | rv32 719-745, 770-781 |
| Target fault | Distinguish misalignment at the transfer from access or page faults on the target. | rv32 134-148, 426-429 |
| Other instructions or external events | Keep CSR operations, FENCE.I, other extensions, privileged instructions, interrupts and debug inputs separate. Fix them for the actual environment. | rv-32-64g 4-10, 140-153, intro 118-131, 586-606 |

The [P0 ADD slice](../add/README.md) includes all four NTL words. Preserve
its independent fetch and operand conventions within that slice. Its
single hart, M mode, restricted image, no-trap environment and grant
schedule do not become RV64I defaults. Neither P0 nor a component result
closes an ID here.

The [processor contract](../../contracts/processor.md) still requires
**RVFI fidelity** and **translation fidelity**. A recipient must fix the
configuration, independent starting state, inputs, observations, reference
and required IDs. Check reset, continuous state, traps, memory and device
effects, ordering, reachability and repeated progress separately.
Missing observations and unselected choices stay open. No RVA23 or RV64G
result follows.
