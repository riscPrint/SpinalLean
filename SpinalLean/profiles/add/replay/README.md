# P5e export replay

This directory replays the P5j open terms from a clean export. It checks the
links to the original Sail roots in a separate export. See the
[review record](../../../plan/results/P5e/review.md).

| File | Purpose |
|---|---|
| `check.sh` | Builds P5u, P5b, P5d and P5j, writes the exports, builds the replay program and runs all checks on Lean 4.36.0 only. On Lean 4.29.0 it only checks that `leanexport` and `nanoda_bin` are absent. No 4.29.0 export is written or replayed. Run it under `scripts/with-lock.sh boom` after `../import/run.sh`. |
| `Replay.lean`, `Walk.lean` | The replay program. It loads `Init` and `Std` of its own toolchain and reads the exports as data. It loads no `.olean` file of the model or of a proof. |
| `Required.lean` | The required statements. They restate the P5j claim without an import of P5u, P5b, P5d or P5j. |
| `Deps.lean` | Lists the dependencies in the elaborated environment with the same walk. The replay must list the same closures. |
| `faults.py` | Extracts the reviewed external axioms from the P5a report and makes the three negative controls. |

The open export holds the open decoder, the open dispatcher, `selected`,
`Composes` and `open_word`. It must not contain a specialization theorem,
`original_word`, an original root or an external operation. The link export
holds the two specialization theorems and `original_word`. Its copies of the
open terms must equal those of the open export.

The replay program accepts an export only if all of these hold:

* The kernel accepts every new declaration. Copies of `Init` and `Std` are identical to the toolchain.
* No root of the open export depends on an axiom other than `propext`, `Classical.choice` and `Quot.sound`.
* Each link root depends on exactly the reviewed external axioms of P5a.
* Each statement is exactly the required statement. `selected` and the decode result are compared structurally. `Composes` is compared with the restatement by the kernel.
* The parameters of the open roots have the names, order and types of the original operations.

`leanchecker --from-export` and nanoda also replay both exports from an empty
environment. They check terms only. They do not check statements or links.
In the recorded runs, the Lean kernel and `leanchecker` accepted both exports
on Lean 4.36.0. nanoda accepted the open export and gave no verdict on the
link export, so that result is unknown. The 4.29.0 export replay is also unknown.
