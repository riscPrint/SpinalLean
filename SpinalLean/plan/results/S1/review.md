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
- At `0 - 1`, exchanging the two input connections gave
  `0x0000000000000001` for each operation. The stored zero-extension
  mutant gave `0x00000000ffffffff` for SUBW. SUB still returned
  `0xffffffffffffffff`. Each faulty value differed from the required
  `0xffffffffffffffff`. These are directed evaluations only.
- Smoke, S1 scope and whitespace checks passed. Independent review is pending.
