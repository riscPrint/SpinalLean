# S1 review record

Base `9e6810d26b25f0a44a3c1fea3232f4b9535243d0` on
`t3/spec-s1-sub-subw`. The isolated checkout holds the [proposal](../../../proposals/sub-v2/)
and this record only. Retain the unmerged checkout for independent review
and integration. Remove it after merge. No disposable build directory was needed.

## Claim and limits

The [request](../../../proposals/sub-v2/request.json) proposes two independent
RV64 results for all pairs of operands at the pinned Rocket ALU. Require
`io_out` at `fn = 10` with `dw = 1` for SUB and `dw = 0` for SUBW.
The [decision table and source trace](../../../proposals/sub-v2/README.md)
give the two-state assumptions, operand order, interpreter, exact pins,
trust boundary and exclusions. [goals.txt](../../../proposals/sub-v2/goals.txt)
contains six candidate types and two recipient compositions. The examples
check signature text only.

The [pin list](../../../proposals/sub-v2/pins.json) has SHA-256
`5e36fed43d515bc03186693428216a4e459e50073f4e278fe757ca98d2e4c34d`.
It distinguishes files present at review from recorded model and netlist
digests. It grants no approval. The old export and checker profile cover
ADD and ADDW. S1a still needs the target SUB sources and model proofs.
S1b needs the same model and independent RTL proofs. S2 needs a separately
reviewed SUB export and recipient profile, fresh binding, proof export and
offline replay with faults. No Lean build, new export, elaboration, hardware
test, v1 replay or processor verification ran. No proof status changed.

## Reproduce from the fork root

The spec suite used Python 3.15.2, Git 2.56.1 and macOS arm64. The RTL
examples used the recorded Yosys 0.64+174 build at `18b832247-dirty`.
Both the launcher and executable hashes matched. Inputs are fixed.
No random seed or network access is needed. Set the BOOM path to a Git
repository containing the pinned revision. Its working files are unused.

```sh
base=9e6810d26b25f0a44a3c1fea3232f4b9535243d0
rev=24c1ddd6887cbe7310a72ec9b8a6468bd069519b
boom=../spinal-boom
python3 -B scripts/spinallean_tasks.py show S1
for file in rocketchip/rocket/ALU.scala rocketchip/rocket/Consts.scala \
  boom/exu/decode.scala boom/exu/execution-units/functional-unit.scala
do
  git -C "$boom" show "${rev}:src/main/scala/$file" | cat -n
done
cat -n SpinalLean/rocket/formal/spinallean/evidence/correct/RocketALU.v | \
  sed -n '6,14p;318,320p;770,773p;883,891p'
tar -xOzf SpinalLean/riscv/model/lean-rv64d.tar.gz model/LeanRV64D/InstsEnd.lean | \
  sed -n '70174,70211p'
shasum -a 256 SpinalLean/proposals/sub-v2/pins.json
python3 -B SpinalLean/proposals/sub-v2/examples.py
python3 -B SpinalLean/proposals/sub-v2/examples.py --boom "$boom" \
  --yosys "$HOME/opt/oss-cad-suite/bin/yosys"
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope S1 --base "$base"
git diff --check "$base"
```

## Observed results

- The source tree and ALU hash matched the provenance record. The named
  map matched all seven elaborated ports. The generated Sail clauses take
  rs2 first and compute rs1 minus rs2. The archived `InstsEnd.lean` hash
  matched [SHA256SUMS](../../../riscv/model/SHA256SUMS).
- Five arithmetic examples per operation passed. Yosys evaluated the
  stored production RTL on all ten cases. At `0x100000000 - 1`, SUB gave
  `0x00000000ffffffff` and SUBW gave `0xffffffffffffffff`.
- At `0 - 1`, exchanging the two input values gave
  `0x0000000000000001` for each operation. The stored zero-extension
  mutant gave `0x00000000ffffffff` for SUBW. SUB still returned
  `0xffffffffffffffff`. Only the word operation failed on this mutant.
  These are directed evaluations only.
- Smoke, S1 scope and whitespace checks passed. Independent review is pending.

## Follow-up record, 26 December 2026

This section was added on 26 December 2026. It does not change the text
above, which is the record merged at `41f728a44`. It grants no approval,
proof credit or trust change. It does not change the registry entry.

**Historical review limits.** Merge `41f728a44` (16 December 2026,
05:04:00 UTC) added the proposal and this record. Line 74 says independent
review is pending. Six seconds later, `067731003` added only the S1 entry
in `plan/completed.json`, with the reviewer text "Claude Opus 5.5,
adversarial review". No review narrative, revision or reviewer analysis
for S1 was found in the fork or in the retained logs. The retained smoke
logs contain no S1 examples. This does not show that a review never
happened. It shows that the reviewer trail cannot be recovered from these
records. Do not treat the 16 December entry as evidence of an independent
review of the theorem types and pins.

**Fresh specification checks, 26 December 2026.** A separate local review
checked a clean archive of `41f728a44`. It ran no proof replay. It found:

- The request changes only the v1 ID and requirements. The map binds `a`
  to `io_in1` and `b` to `io_in2` and accounts for all seven ports.
  The source trace at BOOM `24c1ddd68`, the stored RTL and the generated
  Sail clauses agree with the README.
- The checker's own contract parser and type builders reproduced all six
  goal types and both recipient types in `goals.txt`. Lean 4.36 checked
  both compositions with abstract functions and six assumed claims.
  No real profile was installed. The production checker still selects
  only ADD and ADDW.
- The 24 file pins, the 180 Sail archive members, the port map, the nine
  frontend hashes, the Lake-built `Semantics.olean` and the four Yosys
  netlists matched. The netlists include the later S1f input-swap and S1b
  lost-borrow targets.
- All ten production cases, both examples commands and the smoke script
  passed. The swap, zero-extension and lost-borrow rows failed as
  expected. These are directed evaluations only.

It did not regenerate Sail, elaborate BOOM, reproduce the generated model
or its export, or replay a certificate. S1r, S1a, S1p and S2 still need
their own evidence. No v1 verdict transfers.

The original rerun at `1c4b3edfc` has no retained log. A second review
checked committed objects. All 24 pins matched at `41f728a44` and
`1c4b3edfc`. All 22 pre-existing files matched the base. The five
proposal files matched from author tip `805ab175b` to the merge and at
`350b44a7e`. Both archives checked at `41f728a44` and `1c4b3edfc`
matched all 180 entries in `SHA256SUMS`.

The second reviewer checked scope at the author tip and merge, traced
the operand wiring and repeated the offline and Yosys examples on
`41f728a44`. The wiring at functional-unit.scala lines 149 to 172 is
within the README range of 148 to 172. Only Yosys exercised the RTL.
The reviewer used the first review for the type probe, olean, netlists
and lost-borrow pins. The second check did not repeat those steps.

**Downstream.** S1b imports the S1f fault module. Commit `1c4b3edfc` adds
S1f to the S1b prerequisites in the graph. A change to S1f requires a new
S1b run. The S1b record reports a wrong failure label for the lost-borrow
case. That correction belongs to S1b and is not part of this record.

**Status.** The original review remains undocumented. The registry
names the merge, not the author tip. The maintainer must decide whether
the two later reviews satisfy the independent review requirement.
The graph and shared test need separate maintainer review. No choice
has been frozen. Any freeze requires separate approval.
