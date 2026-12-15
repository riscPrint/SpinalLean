# Evidence, 2026-12-15

Host: Apple M-series, macOS arm64. Only this platform was tested. The base is workstation commit `8c43bf8c`. All runs use the stored Sail model. No run rebuilt the Sail compiler.

| Run | Result |
|---|---|
| `../scripts/check.sh`, the unchanged pilot with this package present | Passed. The audit report and the five negative tests did not change. |
| `scripts/check.sh`, Lean 4.29.0 | Build, `leanchecker --fresh` and [audit](audit.txt) passed. All 10 negative tests failed as expected. |
| `tests/mutate-model.sh`, exchanged operands | The SUB proof (`Execution.lean:21`) and the SUBW proof (`:33`) failed. The pilot passed. |
| `tests/mutate-model.sh`, SUBW zero extension | Only the SUBW proof failed. The pilot passed. |
| `scripts/compat.sh`, Lean 4.36.0 | Build, `leanchecker --fresh`, the same audit report and all 10 negative tests passed. See the [summary](compat/summary.txt). |

The term comparison found 10 changed model definitions. They are the same 10 as in the pilot's comparison. The 4.36 kernel proved all 10 equal. It did not accept base terms with exchanged operands or zero extension.

## Integration with the hardened checks

The integration run on workstation base `ef88cc85` repeated the SUB and SUBW builds, kernel replays, audits and 10 negative tests on each Lean version. The audit now checks the interpreter calls by definitional equality. Both toolchain trees matched the pinned archives. The comparison checked 1,737 base declarations and rejected both term defects. The source mutation results above are from the original branch run.

## Development notes

- The first `mutate-model.sh` zero-extended every word operation. The ADDW proof of the pilot failed first, so that run did not test SUBW. The mutation now changes SUBW only.
- The proofs use no `bv_decide` or `native_decide`.
