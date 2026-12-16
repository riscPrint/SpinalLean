# RV1b structural example

Base `62dc0ac1c82dff41e2628c663322262e135946dc`, branch
`t3/rv32-structural-binding`. The only changes are this record and
[the proposal](../../../proposals/rv32/README.md) under
`SpinalLean/proposals/rv32/`.

## Claim and inputs

For `Pair32`, require two explicit channels, XLEN 32, ILEN 32 and the
fixed map digest below. The [checker](../../../proposals/rv32/check.py)
must match all 42 names to distinct outputs of the required widths.
Truncating `order` to 32 bits or reusing a 64-bit register result must
fail with a field-specific error.

- [RV1b](../../verification.md#library-front-end-and-profile) and the
  [work contract](../../../WORK.md#contract-for-each-row) require a spec,
  positive and negative examples and a decision table.
- The [processor contract](../../../contracts/processor.md),
  [decision 0010](../../../../docs/adr/0010-explicit-rvfi.md) and
  [existing RVFI rules](../../../rvfi/README.md) supply the explicit map,
  reviewed target, separate outputs and structural result policy.
  The only imported helper is [unique](../../../rvfi/check.py) for duplicate
  JSON keys. The RV64 checker is also a negative control in the tests.
- [RVFI](https://yosyshq.readthedocs.io/projects/riscv-formal/en/latest/rvfi.html)
  defines the wire sizes. I checked the [pinned source](https://github.com/YosysHQ/riscv-formal/blob/c992aa61fdfe0846c5ed90324c596202a1c69b76/docs/source/rvfi.rst)
  at lines 7 to 19 for channels, 26 to 33 for metadata, 82 to 101 for
  registers, 116 to 117 for PCs and 129 to 133 for memory. Lines 305 to
  324 and 428 distinguish the excluded bus and physical address fields.
  Source SHA-256 was `cd4dffb65822547b510ec8557234453fd7961cbad336469f364081f366de013b`.

| Synthetic input | SHA-256 |
|---|---|
| [Explicit map](../../../proposals/rv32/example.json) | `ccc8a8e03d462036d6d56dfc88815cfa62173d32a452a5181b18f9059d9f9166` |
| [Sequential v1 port list](../../../proposals/rv32/example.manifest.json) | `bb40083c371e32852838db33e14fd499d1c90ab4ee57316519950ae8ef1233b2` |

## Reproduction

Run from the fork root. The offline checks used Python 3.15.2 and
Python 3.11.18. No seed or build cache is required.

```sh
python3 -B scripts/spinallean_tasks.py show RV1b
python3 -B -m SpinalLean.proposals.rv32.check --top Pair32 --lanes 2 --xlen 32 \
  --binding-sha256 ccc8a8e03d462036d6d56dfc88815cfa62173d32a452a5181b18f9059d9f9166 \
  --binding SpinalLean/proposals/rv32/example.json \
  --manifest SpinalLean/proposals/rv32/example.manifest.json
python3 -B -m unittest SpinalLean.proposals.rv32.test_rv32.Rv32Test.test_cli_faults
python3 -B -m unittest discover -s SpinalLean/proposals/rv32 -v
python3.11 -B -m unittest discover -s SpinalLean/proposals/rv32
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope RV1b --base 62dc0ac1c82dff41e2628c663322262e135946dc
git diff --check 62dc0ac1c82dff41e2628c663322262e135946dc
```

The following source comparison needs network access. It reads the
declarations through the last base memory output. It removes the channel
factor and substitutes 32 for ILEN and XLEN.

```sh
ref=https://raw.githubusercontent.com/YosysHQ/riscv-formal/c992aa61fdfe0846c5ed90324c596202a1c69b76/docs/source/rvfi.rst
curl -fsSL "$ref" | python3 -B -c '
import hashlib, re, sys
from SpinalLean.proposals.rv32.check import WIDTHS
data = sys.stdin.buffer.read()
print(hashlib.sha256(data).hexdigest())
lines = data.decode().splitlines()
bits = {"": 1, "2": 2, "5": 5, "64": 64, "ILEN": 32, "XLEN": 32, "XLEN/8": 4}
fields = re.findall(r"output \[NRET\s*(?:\*\s*(\S+))?\s*- 1 : 0\] rvfi_(\w+)", "\n".join(lines[:133]))
assert len(fields) == 21 and {k: bits[w] for w, k in fields} == WIDTHS
print("21 RVFI widths match")
'
```

## Observed results

The comparison printed `21 RVFI widths match`. The CLI returned 0 with
`STRUCTURE_ONLY`, `accepted: false`, schema `spinallean.rvfi.rv32.v1`,
top `Pair32`, 2 lanes, XLEN 32 and the two digests above.

All nine [tests](../../../proposals/rv32/test_rv32.py) passed on both
Python versions. Each of 42 width changes and each of 42 field omissions
failed separately. Reordering manifest ports passed. Swapping channels or
equal-width operands failed the binding digest check. Each CLI fault
below changed one manifest width. Both returned 2 with empty stdout.

| Change | Observed diagnostic |
|---|---|
| `a_index` from 64 to 32 | `channel 1 order: expected 64-bit output` |
| `a_result` from 32 to 64 | `channel 1 rd_wdata: expected 32-bit output` |

Smoke, scope and whitespace checks passed. Smoke also exercised the
unchanged RV64 example. Temporary fault manifests were removed after
each test run. Keep this isolated checkout until integration.

## Limits and review

These fixtures are synthetic. No hardware, elaboration, proof replay,
ISA or progress check ran. RVFI fidelity and translation fidelity remain
assumptions. The digest checks byte identity against the supplied pin.
A wrong map can still be reviewed in error. The manifest digest is
reported only. This proposal supplies no approved binding, profile,
native v2 support or Scala API. Independent review is pending. Recheck
the widths and lane map against the cited inputs and repeat both faults
before integration.
