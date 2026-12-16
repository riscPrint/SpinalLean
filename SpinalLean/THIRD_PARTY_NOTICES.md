# Source and licensing

The [MIT license](LICENSE) covers original SpinalLean work, including its documentation and new support scripts. This includes the original [Lean emitter](../core/src/main/scala/spinal/core/internals/lean/) and [RVFI adapter](../lib/src/main/scala/spinal/lib/misc/lean/riscv/). Existing SpinalHDL code retains its [upstream terms](../LICENSE). No license change applies to upstream or third-party material.

- The [Rocket fixture](rocket/formal/spinallean/README.md) includes Verilog generated from the Spinal BOOM port of Rocket ALU, a modified version with a deliberate ADDW fault, a source patch and a diff. The source is [ALU.scala at the pinned hardware revision](https://github.com/riscPrint/spinal-boom/blob/24c1ddd6887cbe7310a72ec9b8a6468bd069519b/src/main/scala/rocketchip/rocket/ALU.scala). Retain the Rocket Chip [Berkeley](licenses/LICENSE.Berkeley) and [SiFive](licenses/LICENSE.SiFive) terms. The modified output is for negative tests.
- The [Sail RISC-V model](riscv/pins.env) is distributed in the generated archive with its [license](licenses/Sail-RISCV). The [compatibility patch](compat/patches/generated-model.patch) adds compiler diagnostic guards to a temporary copy. The stored model stays unchanged. Downloaded toolchains and dependencies retain their own terms.

## Import provenance

The fork starts from SpinalHDL dev at `e386ec23c27a5d2244d0e4882cdc90373cf5fc2a`. The SpinalLean snapshot comes from workstation `5ead9397621602f95e08d6e89574a0cde37b1d8a`. The fixture and Scala tests come from spinal-boom `86bc27fec6dc9f9adbc3829182b1c5f833fe64a9`. Older hashes in evidence refer to the source repositories. No private commit is needed to build this fork. The hardware preparation script fetches the public base and copies only the fixture directories.
