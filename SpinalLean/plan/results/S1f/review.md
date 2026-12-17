# S1f review record

Base `5d2cc4c92` on `t3/s1f-input-swap-fault`. Only
[integration/sub-v2/faults](../../../integration/sub-v2/faults/) and this
record change. Independent review accepted commit `b5e29d31e`.
See [integration](#integration).

## Claim

Two wrong RTL targets exist for the [S1 request](../../../proposals/sub-v2/request.json)
`spinallean.rocket.sub.v2`. Each RTL file gives the recorded netlist when
the pinned Yosys lowers it again. Each has a separate v2 provenance record
and operands that separate it from the required result. The production RTL
is the control for both.

| Target | RTL SHA-256 | Netlist SHA-256 |
|---|---|---|
| production (control) | `3e7ebffd687e767a9dca5b6debe801ba7effb47c6d5c9b1ab5ed86c0c1f4819b` | `f2d666066eea675c7c4d097341525798573722cea5187ea2ee6f68ebea47608d` |
| [input-swap](../../../integration/sub-v2/faults/input-swap/provenance.json) | `81d82b80a37540f3a3305a05e7facb7855fe60054ad0e0f0771d32dbe906cd2e` | `2be81490caf94ada926a3f6e5de699b1420a0c6fb2dd6c4d420dd7d2c03ab7a7` |
| [zero-extension](../../../integration/sub-v2/faults/zero-extension/provenance.json) | `c904ca80c578e1f34d0bdf5dd94e652041d70bec99ed80cbdc4b943954f04f71` | `8c58ac7f23198306a24c5c15dd124ed24c1043302e95ee1e005d2b5850e95104` |

The operands are `in1 = 0`, `in2 = 1` with `fn = 10`. Both operations
require `0xffffffffffffffff`.

| Target | SUB, `dw = 1` | SUBW, `dw = 0` |
|---|---|---|
| production | `0xffffffffffffffff` | `0xffffffffffffffff` |
| input-swap | **`0x0000000000000001`** | **`0x0000000000000001`** |
| zero-extension | `0xffffffffffffffff` | **`0x00000000ffffffff`** |

For every operand pair, [InputSwap.lean](../../../integration/sub-v2/faults/InputSwap.lean)
proves that the swap returns `in2 - in1` and its sign-extended word.
[ZeroExtension.lean](../../../integration/sub-v2/faults/ZeroExtension.lean)
proves that the other target keeps SUB and zero-extends SUBW. Both files
refute each affected requirement. The theorems use only `propext`,
`Classical.choice` and `Quot.sound`.

## Origin

- **Input swap.** A token exchange on the stored production RTL. All 102
  uses of `io_in1` and `io_in2` after the port list change, on 48 lines.
  The ports do not change. This is not a SpinalHDL elaboration.
- **Zero extension.** The stored v1 mutant RTL, unchanged. One line
  differs from production. The stored
  [patch](../../../rocket/formal/spinallean/addw-zero-extend.patch) was
  applied to `ALU.scala` at `24c1ddd6887cbe7310a72ec9b8a6468bd069519b`.
  The result has the `mutantSha256` in the
  [fixture provenance](../../../rocket/formal/spinallean/evidence/provenance.json).
  The elaboration was not run again.

## Reproduce from the fork root

The rtl suite used macOS arm64, Python 3.15.2, pytest 9.2.0, Lean 4.36.0,
Yosys 0.64+174 at `18b832247-dirty` and Verilator 5.049 devel from the
same OSS CAD Suite. Put Yosys and Verilator on PATH. `python3` must have pytest for the
RTL tests. Inputs are fixed. There is no random seed.

```bash
set -e
base=5d2cc4c92
python3 -B scripts/spinallean_tasks.py show S1f
scripts/with-lock.sh boom python3 -B SpinalLean/integration/sub-v2/faults/faults.py
(cd SpinalLean/integration/sub-v2/faults &&
  ../../../../scripts/with-lock.sh boom python3 -B -m unittest -v)
(cd SpinalLean/rtl && ../../scripts/with-lock.sh boom python3 -B -m pytest -p no:cacheprovider tests)
(cd SpinalLean/checker && ../../scripts/with-lock.sh boom bash -ec \
  'lake build; export PATH="$(lake env lean --print-prefix)/bin:$PATH"; python3 -B -m unittest discover -s tests')
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope S1f --base "$base"
git diff --check "$base"
```

## Observed results

- `faults.py` lowered all three targets and matched both records. Verilator
  and the lowered netlist agreed on every output for the ten S1 table rows.
- Nine fault tests, 100 RTL tests and 58 checker tests passed.
- As a separate check, Yosys `eval` on each stored RTL gave the table above.
  This route uses neither Lean nor Verilator. The S1 script
  `examples.py --yosys` also passed.
- Smoke, scope and whitespace checks passed on the committed files.

## Required fault

Lower the production RTL under the `input-swap` name.

```text
fault.label: expected input-swap, found production RTL and production netlist
```

`test_production_is_not_the_swap` repeats this. It also tries each half of
the production pair alone and a record with the production netlist. Two
further tests do not use the digests. At the operands above, production
gives the correct value, so it cannot pass as either fault. Lean also
rejects the refutations on the production lowering. It reports that
`decide` proved each instance false. No timeout or build error occurs.

Other tests reject exchanged faults, a v1 request ID, a changed operand
result, a different elaboration record and a second swap in the port map.

## Changes to the draft

The first run rejected the stored zero-extension record with `record.stale`
because its Lean proof hash was old. The new record changes only that hash.
The check now ties the stored elaboration to its RTL. The kernel test now
requires the false instance as the reason.

## Limits

These are negative controls. No SUB or SUBW requirement is proved. S1b must
prove the production RTL. S1p must review the digest pairs before a
recipient uses them. The results are two-state and combinational with
`fn = 10`. Trust Yosys, the RTL frontend, the cell semantics and the Lean
kernel. The v1 checker, pins, binding and reports did not change. The full
v1 Rocket replay was not run. The digests depend on the pinned Yosys build.

The runs wrote `SpinalLean/rtl/.lake`, `SpinalLean/checker/.lake` and
temporary directories. All were removed.

## Integration

An independent Claude Opus 5.5 reviewer accepted the exact commit
`b5e29d31e336707d83d7ca753b0e6cd510262335`. The items below are the
reviewer's report. No reviewer logs were kept.

- A clean clone reproduced `faults.py`, the nine fault tests, 100 RTL tests,
  58 checker tests, the S1 examples, smoke, scope and whitespace checks.
- 14,816 vectors per design and the v1 RTL-only check passed.
- The production and zero-extension RTL were elaborated again from
  spinal-boom `24c1ddd6` and the stored patch. The evidence was
  byte-identical.
- All 102 token exchanges were confirmed. A Yosys SAT check confirmed the swap
  and the zero fill.
- The seven Lean theorem types were checked. They use only the three stated
  foundations.
- Wrong faults, changed files and stale records were rejected.

The integrator merged it as `bbd8578bcee340d9ddc10943d8aba15831000f08`
on `62f6edf00`. The RTL frontend, checker, S1 proposal, Rocket evidence,
Sail package, contracts and scripts in the merge are byte-identical to the
reviewed commit. On the combined tree the integrator repeated `faults.py`,
the nine fault tests, 100 RTL tests, 58 checker tests, the S1 examples with
the pinned Yosys, smoke, planner, scope and whitespace checks. All passed.
A separate attempt to lower the production RTL as `input-swap` gave the
`fault.label` error above.

The integrator did not repeat the elaboration, the 14,816 vectors or the SAT
check. Neither the reviewer nor the integrator ran the full v1 Sail replay or
the backend suites. S1f gives two negative controls. It gives no positive SUB
or SUBW credit. S1b and S1p remain open.
