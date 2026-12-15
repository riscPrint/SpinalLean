# Backend evidence

Measured on 2026-12-15 with Lean 4.36.0 and Verilator 5.054 on macOS arm64. These results support packages A1 and A2. They do not close an acceptance milestone.

## Backend test suite

Command: `../../scripts/with-lock.sh boom sbt -batch test`, with the options shown.

| SpinalHDL | Scala | Options | Result |
|---|---|---|---|
| 1.15.0 release (`05a01af3`), the BOOM dependency | 2.13.14 | none | 59 of 59 pass |
| 1.15.0 release (`05a01af3`) | 2.12.18 | `'++2.12.18!'` | 59 of 59 pass |
| Upstream source `e386ec23c27a5d2244d0e4882cdc90373cf5fc2a` | 2.13.14 | `RVW_SPINAL_SOURCE`, `'++2.13.14!'` | 59 of 59 pass |

- All 107 supported constructs were compared with the emitted Verilog in each run.
- Random seeds 100 to 199 with 60 nodes and 400 vectors each gave no mismatch on the 1.15.0 release. This run preceded the last change, which only adds the refusal of a shifted signed literal.
- A deliberately wrong Lean model was detected and reduced.

## Rocket ALU

A temporary project compiled the backend with `spinal-boom` at `24c1ddd6887cbe7310a72ec9b8a6468bd069519b`, the revision in the [Rocket request](../contracts/rocket-v1.json). It elaborated `rocketchip.rocket.ALU` with `BoomConfigs.giga()` and `SpinalBoomConfig`, plus `headerWithRepoHash = false`. The project is not kept. The core adapter package owns the permanent fixture.

| Check | Result |
|---|---|
| Generation | 0.7 s, 116 driven signals, none without a source location, nothing refused |
| Lean against Verilator | 12800 vectors over all 32 values of `fn` and both values of `dw`, all three outputs, no mismatch |
| `fn = 0, dw = 1` equals `a + b` for all operands | Proved |
| `fn = 0, dw = 0` equals the sign extension of the low word of `a + b` for all operands | Proved |
| Axioms of both proofs | `propext`, `Classical.choice`, `Quot.sound` |
| Copy of the ALU with a zero-extended word result, 0x7fffffff + 1 | Lean and RTL both give 0x80000000. The original gives 0xffffffff80000000. |
| Word proof on that copy | Fails with the unsolved sign-extension goal |

SHA-256 of the original ALU artifacts:

```text
1799df1a79218d3ab6b8dd66018a6e69fad14d7770e109d82a8f1a986c6664f4  RocketALU.lean
3e7ebffd687e767a9dca5b6debe801ba7effb47c6d5c9b1ab5ed86c0c1f4819b  RocketALU.v
```

The two proofs use local formulas, not the Sail definitions. They show that the model is usable for package B2. They do not satisfy the Rocket request. No proof of RTL correspondence exists yet.

## Sequential slice

Measured on 2026-12-15 with the same tools. [SEQUENTIAL.md](SEQUENTIAL.md) states the claim and the expected results. These results do not close milestone M4. No independent RTL correspondence proof exists for a design with registers.

| SpinalHDL | Scala | Command after `with-lock.sh boom` | Result |
|---|---|---|---|
| 1.15.0 release | 2.13.14 | `sbt -batch test` | 102 of 102 pass |
| 1.15.0 release | 2.12.18 | `sbt -batch '++2.12.18!' test` | 102 of 102 pass |
| Upstream source `e386ec23c27a5d2244d0e4882cdc90373cf5fc2a` | 2.13.14 | `sbt -batch '++2.13.14!' test` with `RVW_SPINAL_SOURCE` | 102 of 102 pass |
| 1.15.0 release | 2.13.14 | `sbt -batch "testOnly spinallean.RandomSpec"` with `SPINALLEAN_SEEDS=100:50 SPINALLEAN_SIZE=60` | 101 of 101 pass: 50 combinational seeds, 50 sequential seeds and the tamper test |

- All 112 supported constructs were compared with the emitted Verilog.
- Each sequential design ran 100 traces of 20 cycles from arbitrary register values. Designs with at most 12 bits of state and input also ran every state and input once.
- Lean proves the counter bound for every initial state, every input sequence and every reset position. It also proves that the bound is false without a reset. The proofs use only `propext`, `Classical.choice` and `Quot.sound`.
- The proof fails for a counter that wraps at 12. Verilator shows the same defect: the count reaches 12 after a reset.
- Four tampered models are detected: sequential update, output from after the edge, reset that ignores the enable, and a wrong reset value.

### Combinational output

The baseline is commit `8c43bf8c`.

| Design set | Compared files | Result |
|---|---|---|
| 23 construct designs and random seeds 1 to 100 with 60 nodes | Lean, Verilog, manifest | 369 of 369 files byte-identical |
| Rocket ALU from spinal-boom `86bc27f` | Lean, Verilog, manifest | Byte-identical. The Lean and Verilog hashes equal those above. |

To repeat the Rocket check, run this from the BOOM directory prepared by the [integration guide](../integration/README.md). Run it once for each backend checkout and compare the three `RocketALU.*` files. `WS` is the fork root and `OUT` is a new directory.

```sh
"$WS/scripts/with-lock.sh" boom python3 -B formal/spinallean/run.py emit "$OUT" --backend "$WS/SpinalLean/backend"
```

The slice adds one refusal to combinational designs. SpinalHDL 1.15.0 omits the Verilog label of a `switch` arm that does not assign a signal, if the switch has no default. With overlapping masked keys the RTL then differs from the source. For `is(M"1--")` followed by `is(M"-1-")`, the value 110 takes the second arm. The baseline backend accepted such a design with a wrong Lean model.
