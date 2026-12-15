# Evidence, 2026-12-15

Host: Apple M-series, 10 cores, 32 GB, macOS. Only this platform was tested. The Linux Lean archives have pins but no test run.

Lean 4.29.0 built the model and proofs. The fresh kernel check and dependency
audit passed. All five negative tests failed for their expected reasons.
The mutation test built the changed Sail model. The proofs at lines 68 and
80 of Execution.lean failed for subtraction and zero extension respectively.

Run `scripts/check.sh` and then `tests/mutate-model.sh`. These results use
the stored model. This check did not rebuild the Sail compiler from source.
