# One RV64 ADD retirement, version 1

**Scope of the required theorem.** For every legal start, image and schedule, every
execution must match one continuing reference execution. Each serviced
ADD must retire exactly once unless reset intervenes. Demand must also
reach acceptance. For example, with x1 = 7 and x2 = 9, `add x1,x1,x2`
reads 7 and 9, writes 16 and advances PC by 4. Reporting 15 fails on
the same legal input. With rd = x0, reporting 16 also fails. Permanent
silence with fair service fails even if the first ADD was correct.

`spinallean.rv64.add.v1` defines a slice under the
[processor contract](../../contracts/processor.md) at
`b1e1cbc42c027e924a198a140bcf97f69a86af4b`. The IDs below are mandatory
within this version. Changes to the input domain, conventions or guarantees
need a new review. No processor is accepted. The recipient must independently
fix the version, real target and configuration, clocks, reset and adapter,
model identity, reference inputs, theorem types and trust policy before
search. A submitted proof cannot choose them.

* **RVFI fidelity** assumes that instrumentation preserves the design and
  reports all relevant actual events and effects exactly once in order.
* **Translation fidelity** assumes that the Lean transition system represents
  the selected hardware under the specified digital semantics.

Neither assumption implies ISA correctness, readiness or retirement.
Both must appear in any processor report. Require a total hardware step for
every reachable state and legal drive. Include every possible successor.
An empty initial relation, dead end or missing observation leaves the claim open.

## Reference inputs and decisions

The [example types](slice.py) describe finite inputs. The contract also
quantifies over infinite schedules. Each example epoch supplies a positive
reset length and a nonempty tuple of grants, ending at the next reset or
the end of the prefix. The reset seed, image and demand can change only
on entry to reset. All bit vectors are unsigned. The ISA
profile, boot data, image and external schedule belong to the reference.
Define legality before running the hardware. It has no argument for ready,
valid, RVFI payload, hardware state or a future observation.

| ID | Rule | Reject or leave open | Basis |
|---|---|---|---|
| ISA | One hart, M mode, XLEN 64, 32 GPRs, little-endian 32-bit RV64I ADD encoding only. Require `(word & 0xfe00707f) == 0x00000033`. | SUB, ADDW, compressed and other words are outside the input domain. An unexpected reported word fails. | [Integer arithmetic](https://docs.riscv.org/reference/isa/v20260120/unpriv/rv32.html#_integer_computational_instructions), generated clauses below |
| START | Supply any 4-byte aligned 64-bit PC and any 31 independent 64-bit values for x1 through x31. Architectural x0 is constant zero. | No fixed operands, distinct-index rule, sum filter or initialization from a report. | [V1](../../plan/verification.md), generated Regs |
| FETCH | Supply an immutable map from aligned 64-bit byte addresses to four bytes per word. Missing entries have bytes `33 00 00 00`. All entries must satisfy ISA. Fetch at the reference PC, low byte first. | Reject duplicate addresses, partial words or misalignment. Never index by reported PC or source the image from RVFI. | Slice choice for [independent fetch](../../contracts/processor.md) |
| ENV | Flat executable memory. No translation, access faults, interrupts, debug, triggers, pending landing pad check, other agents, device input or external halt. No data transactions. | Trap-producing environments are outside this slice. A reported trap on legal input fails. | Slice choice, generated Step and [V8/V9](../../plan/verification.md) |
| CLOCK | One two-state rising clock. Drive stable inputs before the edge. Sample ready and RVFI from settled old state. Commit simultaneous updates. Relate the new state after the edge. | No combinational cycle or feedback from current or future observations to the current drive. | [K1](../../proposals/events/README.md), V0 |
| RESET | Start with one or more active-high synchronous reset edges. Hold the same boot inputs throughout. Each later assertion starts a new epoch. | No stale request, response or event after reset. | [RV2 step](../../rvfi/trace/basic/RvfiTrace.lean), slice boot policy |
| DEMAND | Each epoch supplies a natural count N in `1..2^64`. Request one instruction at a time, starting on release. External grant is an arbitrary bit per active edge. | Neither number of requests nor grant depends on DUT success. | V0, V3, V3a, RV2 order bound |

START is a logical boot interface. Prove that reset establishes that image
from every allowed power-on state, for every seed, including a held reset.
Show at least one reachable release and acceptance. An adapter that cannot
realize the domain is unsupported. Do not assume the desired post-reset
state. The recipient fixes the architectural projection before proof search.
Compare it to the reference PC and all GPRs on every active boundary.
For a registered report, the projection may account for the reporting
delay. Prove this alignment. Never choose the projection from a payload. Relate any buffered instruction
to its request and epoch. This invariant is a proof obligation. Synthetic
post-state snapshots in the examples are separate from RVFI.

## Transition and progress

Use a causal transition `step(H, drive) → (ready, sample, H')` with a
separate reference state `(pc, X, image)`. The environment keeps an
acceptance count a. The trace keeps an event count r. Both start at zero
in each epoch. Keep at most one pending request. The invariant is
`0 ≤ r ≤ a ≤ N` and `a - r ≤ 1`. The drive offers request a whenever
`a < N`, even if an older request is pending. Its address is
`(bootPC + 4*a) mod 2^64`. The word comes from the image at that address.
Hold the offer until handshake. When idle, drive zero address and word.
The driver can advance a using past handshakes only. It never waits for
an RVFI value to decide which instruction to supply. The active drive
contains only the offer bit, address, word and grant. Boot values stay
fixed. The reference keeps the remaining image, N, future grants and
all expected results private.

Apply the following rules in order at each edge.

| ID | Condition | Required transition |
|---|---|---|
| EPOCH | Reset | Suppress offer and service. Ignore ready and the entire lane, even valid. Clear pending and both counts. Reload START. Keep prior trace history. RV2 starts at epoch 0 outside reset. Increment the epoch only on entry to reset. |
| ACCEPT | Active offer and ready | Require no pending request at edge entry, even if the old one retires now. Latch the offered address and word with its epoch. Increment a. Ready without offer has no effect. |
| SERVICE | Grant high with an outstanding request, including one just accepted | The external response authorizes completion. Remember service until retirement or reset. Ignore grants without a request. There is no second response or response backpressure. |
| STUTTER | Active and valid low | Ignore the entire report. Preserve architectural state, r and all unretired work, including any acceptance or service on this edge. |
| EVENT | Active and valid high | Apply RV2 order and append, including for traps. Require a serviced request, matching epoch, address and word. Check every effect below. Consume the request and increment r. Same-edge acceptance, service and retirement are allowed. |
| END | r = N | Demand is over until reset. Require stutter on further active edges. This boundary is external and does not signal a CPU halt. Never wrap RV2 order. |

Safety holds on every prefix, including with no grants. Reset may cancel
outstanding work. It cannot erase a preceding fault. The environment may
assert reset at any edge. Liveness applies from **every** reachable active
boundary on a continuing reset-free suffix with infinitely many grant edges
and a running clock. No bound on grant spacing is assumed.

* **READY (V3a).** With r = a < N, a handshake must occur in finite time.
* **RETIRE (V3).** Every accepted request must produce its matching EVENT
  in finite time, including a request pending at the start of the suffix.
* **REPEAT (V3a).** Reapply both rules after each retirement while r < N.
  Thus any finite demand up to the order limit must finish. A new epoch
  permits more work. This makes no infinite no-wrap counter claim.

Fairness is entirely external. Never assume a responsive DUT, an event,
a correct result or eventual terminal state. A truncated wait gives no
liveness verdict. An infinite suffix with grant high, ready low and valid
low refutes READY when idle with demand and RETIRE when pending.

## Event relation (V2)

Require one explicitly mapped lane with every [RV64 field and width](../../rvfi/check.py).
Use the [RVFI field meanings](https://yosyshq.readthedocs.io/projects/riscv-formal/en/latest/rvfi.html)
and the stricter ordered [RV2 convention](../../rvfi/trace/basic/RvfiTrace.lean).
No rollback, reordering, gaps, duplicates or multi-lane observations.

Let w be FETCH at the old reference PC. Take i = w[19:15], j = w[24:20]
and d = w[11:7]. Read u = X[i] and v = X[j] before any write. All 32³
triples are legal, including all equal, either source zero and d = 0.
Compute s = (u + v) mod 2^64. For each k, X'[k] is s if k = d ≠ 0,
otherwise X[k]. PC' = (PC + 4) mod 2^64. Preserve image and privilege.
No data memory read or write occurs. Carry this state to the next step.

| ID | Fields | Required values |
|---|---|---|
| META | valid, order, insn | 1, r before increment as a 64-bit number, w |
| NORMAL | trap, halt, intr, mode, ixl | 0, 0, 0, 3, 2. Never filter an unexpected trap. |
| SOURCES | rs1_addr, rs2_addr, rs1_rdata, rs2_rdata | i, j, u, v, even for aliased indices |
| WRITE | rd_addr, rd_wdata | d, X'[d]. A discarded sum must report zero. |
| PC | pc_rdata, pc_wdata | PC, PC' |
| MEMORY | mem_rmask, mem_wmask, mem_addr, mem_rdata, mem_wdata | Both masks zero. Address and both data buses are unconstrained 64-bit values. |

## Reference boundary

Use the [Sail pins](../../riscv/pins.env) and [member hashes](../../riscv/model/SHA256SUMS)
at the base above. The [generated archive](../../riscv/model/lean-rv64d.tar.gz)
uses sail-riscv `a83603b6995428b9df2c464f98e18a7b0ae488fe` with
`rv64d_v256_e64.json`. This broader generator configuration is a reference
input. It confers no hardware extension coverage. Paths below are relative
to `model/LeanRV64D/` in that archive.

Use an instruction step with the independent FETCH rule. Start in M mode
with every GPR defined and no pending landing pad check. Read w at PC
from the slice image. Run the pinned `ext_decode w`, set `nextPC` to
`PC + 4` modulo 2^64, run `execute` on that instruction, require normal
success and run `tick_pc ()`. Carry the reference state through the steps.
Prove this sequence projects to the event relation above, including HINT.

This boundary excludes the generated `fetch`, PMA, PMP, trigger,
interrupt, `run_hart_active` and `try_step` paths. The pinned platform
has executable memory only at 0x80000000 through 0xffffffff. See
`model/LeanRV64D.lean:472-534` and `Step.lean:390`. A full platform
fetch would fault at some legal START addresses, including zero.
Keep all START addresses and the pinned `pma_regions` unchanged.

* `DecodeExt.lean:238` calls `encdec_backwards`. See
  `InstsEnd.lean:303,557-582,74623-74635` for the R-type path and
  `RTYPE (rs2, rs1, rd, ADD)` argument order. See lines 70187-70210 for
  addition and success. `Regs.lean:654-738` covers x0 and the GPR accessors.
  `Step.lean:462-501,618-624` and `PcAccess.lean:248-250` show the
  normal 32-bit next PC path.
* **HINT.** Include `add x0,x0,x2` through `add x0,x0,x5`.
  [Zihintntl](https://docs.riscv.org/reference/isa/v20260120/unpriv/zihintntl.html)
  overlaps these four words. See `ZihintntlTypes.lean:301-307`,
  `PlatformConfig.lean:1287,6131` and `InstsEnd.lean:328-340,70739-70740,74626`.
  The enabled NTL branch precedes RTYPE and returns success without a
  GPR write. This slice requires the encoded ADD operand observations
  even here. That is an explicit adapter convention. It does not imply
  that NTL reads those registers internally. Hint timing is outside scope.
  Require a separate proof of the projected effects for these words.
  An unconditional RTYPE decode theorem cannot cover this domain.
* [Execution](../../riscv/SpinalLeanRiscv/Execution.lean) proves a clause
  result given source reads. [Reference](../../riscv/SpinalLeanRiscv/Reference.lean)
  uses x1, x2 and x3. [Dispatch](../../riscv/SpinalLeanRiscv/Dispatch.lean)
  starts from an instruction constructor. The [pilot export](../../riscv/README.md)
  cannot close FETCH, HINT, decode, dispatch or state and progress obligations.

P5a through P5 must review the imports, interpreter effects, toolchain
compatibility, decode and dispatch evidence separately. V0 through V3a
must establish the transition and relation on real executions. This
proposal does not check CSR counters, buses, devices, timing, independent
RTL correspondence or profile completeness. No full RV64I claim follows.

## Run the examples

From the fork root with Python 3.11 or later, run
`python3 -B -m SpinalLean.profiles.add.examples`.
The examples use synthetic traces and a handwritten arithmetic relation.
They issue no proof verdict. See the [review record](../../plan/results/P0/review.md).
