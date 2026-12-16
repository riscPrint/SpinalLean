# RV32 binding proposal v1

[RV1b](../../plan/verification.md#library-front-end-and-profile) checks the
structure of an explicit RV32 map. A complete map for the synthetic
`Pair32` must give `STRUCTURE_ONLY` and `accepted: false`. A 32-bit
`order` or 64-bit `rd_wdata` must fail. This proposal leaves the
[RV64 format and validator](../../rvfi/README.md) unchanged.

## Run the examples

Use Python 3.11 or later from the fork root. Both commands run offline.
The first checks [two channels](example.json) against a separate
[synthetic port list](example.manifest.json). The second makes each of
the two faults in a temporary copy of the port list. The test passes
only if the CLI rejects each fault with the expected diagnostic.

```sh
python3 -B -m SpinalLean.proposals.rv32.check --top Pair32 --lanes 2 --xlen 32 \
  --binding-sha256 ccc8a8e03d462036d6d56dfc88815cfa62173d32a452a5181b18f9059d9f9166 \
  --binding SpinalLean/proposals/rv32/example.json \
  --manifest SpinalLean/proposals/rv32/example.manifest.json
python3 -B -m unittest SpinalLean.proposals.rv32.test_rv32.Rv32Test.test_cli_faults
```

## Select the binding

The recipient supplies the reviewed top, retirement width `NRET`, XLEN
and binding SHA-256 independently of the submitted files. Use the RV32
command above and select `--xlen 32`. Never choose a format from signal
names, port widths or the value of `ixl`. Never retry with another schema.

The binding is a JSON object with exactly four keys.

| Key | Required value |
|---|---|
| `schema` | `"spinallean.rvfi.rv32.v1"` |
| `xlen` | JSON integer `32`, equal to the caller's selection |
| `top` | Exact reviewed nonblank top name |
| `channels` | Array of exactly `NRET` complete objects, with `NRET` a positive integer |

Array position identifies the retirement channel, starting at zero.
Channel 0 in the example maps to the `b_` outputs. Channel 1 maps to
`a_`. The manifest lists `a_` first. Each field value is the exact
nonblank RTL output name. The adapter must expose separate outputs for
packed lanes. No sorting, slicing, extension, truncation or defaults apply.
The reviewed digest covers the original binding bytes, including whitespace
and lane order. A changed digest requires review. A manifest port list
can have a different order.

Use a `spinallean.generated.sequential.v1` manifest with status
`GENERATED`, the reviewed top and a `ports` array. Each `rtl` name must
be unique. Each bound port must have `direction` equal to `"out"` and an
integer `width` in bits. Other ports may exist. The check reads only
these manifest fields and reports the SHA-256 of both inputs.

## Widths per channel

These are the complete keys for each channel. The
[RVFI specification](https://github.com/YosysHQ/riscv-formal/blob/c992aa61fdfe0846c5ed90324c596202a1c69b76/docs/source/rvfi.rst#L7-L133)
defines the output widths per channel before concatenation over `NRET`.
This format selects `ILEN = 32` independently of `XLEN = 32`.

| Keys | RVFI rule | Bits each |
|---|---|---:|
| `valid`, `trap`, `halt`, `intr` | One flag | 1 |
| `order` | Fixed counter width | 64 |
| `insn` | ILEN | 32 |
| `mode`, `ixl` | Fixed encoding width | 2 |
| `rs1_addr`, `rs2_addr`, `rd_addr` | Register index | 5 |
| `rs1_rdata`, `rs2_rdata`, `rd_wdata` | XLEN | 32 |
| `pc_rdata`, `pc_wdata` | XLEN | 32 |
| `mem_addr` | XLEN | 32 |
| `mem_rmask`, `mem_wmask` | XLEN / 8, one bit per byte | 4 |
| `mem_rdata`, `mem_wdata` | XLEN | 32 |

A shorter instruction still uses the 32-bit container. The checker
does not inspect padding, encoding or the value of any signal.
`mem_addr` is the base RVFI address. The optional physical address
`mem_paddr` has a separate [64-bit definition](https://github.com/YosysHQ/riscv-formal/blob/c992aa61fdfe0846c5ed90324c596202a1c69b76/docs/source/rvfi.rst#L428).
The separate [RVFI_BUS extension](https://github.com/YosysHQ/riscv-formal/blob/c992aa61fdfe0846c5ed90324c596202a1c69b76/docs/source/rvfi.rst#L305-L324)
uses `NBUS` channels, `XLEN` address bits, `BUSLEN` data bits and
`BUSLEN / 8` bits for each bus mask. A 64-bit bus can have 8-bit
bus masks on RV32. Both retirement masks still have 4 bits.
This format excludes all optional extension fields.

## Rejection table

The [tests](test_rv32.py) use the fixed example target. The CLI exits
with code 2 on these errors. It issues no success report.

| Change | Reason for rejection |
|---|---|
| Omit XLEN, supply `64`, or put `"32"` or `32.0` in the map | Both selections must specify integer 32 |
| Change binding version, top, root keys, manifest version or status | The two input contracts must match the reviewed target |
| Drop a channel, change the count or select zero lanes | Exactly the reviewed positive number of lanes is required |
| Drop a field, change its case or add a bus or physical address field | Each lane requires exactly the 21 listed keys |
| Repeat a JSON key in either file or repeat a manifest RTL name | Each lookup must have a single result |
| Use an unknown, empty or non-string name, or reuse a port within or across lanes | Each binding needs a distinct existing port |
| Reverse the lanes or exchange equal-width source ports | The reviewed binding digest changes |
| Bind an input, a Boolean width or a floating-point width | Each field needs an output of integer width |
| Set `a_index` to 32 bits | `channel 1 order: expected 64-bit output` |
| Set `a_result` to 64 bits | `channel 1 rd_wdata: expected 32-bit output` |
| Use 16 or 64 instruction bits, a wider memory address, 8-bit retirement masks or any other wrong width | The per-channel width table applies to every lane |

A digest identifies a map. It cannot detect bad wiring in that map or
authenticate the manifest. [RVFI fidelity and translation fidelity](../../contracts/processor.md)
remain assumptions. No claim follows about a core, event order, reset,
memory behavior, progress, ISA conformance or a profile. This proposal
does not change a trusted target. See the [review record](../../plan/results/RV1b/review.md).
