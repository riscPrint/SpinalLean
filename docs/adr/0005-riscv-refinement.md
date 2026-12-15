# Certify RISC-V processors against a pinned Sail model

Use a processor-independent contract and a pinned configuration of the official Sail RISC-V model. The Lean certificate must cover every permitted program without requiring an ELF. Require every observable hardware execution to match a permitted architectural execution under the same external conditions, with separate progress obligations.

For a unique specified result, require equality. When several results are legal, requiring the processor to exhibit every alternative would reject valid implementations. Record any additional rules needed for architectural requirements outside the pinned model.
