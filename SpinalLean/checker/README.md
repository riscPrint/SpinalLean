# SpinalLean checker

This is work package C1 and C3 of the [SpinalLean plan](../../docs/FORMAL_VERIFICATION_PLAN.md). The checker decides whether a proof package closes the claims in an approved contract. It works offline. It treats the package as data.

The [Rocket contract](../contracts/rocket-v1.json) covers two combinational ALU results. The checker requires a pinned reference and the recipient's RTL. See [integration](../integration/README.md) for the complete run and the separate RTL-only test.

The unit tests use small hand-written ALUs and stand-in definitions. They show that the checker rejects bad evidence. They are not evidence for M0, M1, M2 or M3.

## What the checker does

1. It hashes the contract. Only a contract hash in `profiles` ([Check.lean](SpinalLeanChecker/Check.lean)) is approved. A fixture contract also needs `--fixture`.
2. It derives every obligation from the contract. The package is not an input to this step.
3. It checks the reference export against the approved profile digest when semantics are configured. It compares the RTL, model and reference files with the recipient's binding. Then it compares the package manifest with the same hashes.
4. It loads the `Init` and `Std` libraries of its own Lean toolchain. It replays the reference and the model through the Lean kernel. The Rocket profile requires the exact reviewed model export. The dependency check also rejects references to the named result functions. It does not detect every possible use of lower-level Sail definitions on its own.
5. It lowers the recipient's RTL itself and defines `rtlOut`. A package cannot define this name differently.
6. It reads the proof export and screens every declaration. Then it sends every new declaration to the kernel.
7. For each claim, it compares the full statement with the statement from step 2. It reads the result back from the kernel environment. It follows all dependencies and looks for axioms.
8. It composes the three claims of each requirement into one theorem: the RTL result equals the pinned semantics. `independent-replay` is `PROVED` only after this step.

The checker never runs package scripts, tactics or plugins. It never loads a `.olean` file from a package. A package with any file other than the two below is refused.

Stock `leanchecker --from-export` accepts an export that uses `sorry` or `native_decide`. It checks terms, not claims. Do not use it as a replacement.

## Build and test

Use the toolchain in `lean-toolchain`. The build also compiles the Lean library in [`../rtl`](../rtl/README.md). It needs no other dependency. The tests of the RTL view need Python 3.11 or later and the pinned Yosys.

`leanexport` starts `lean`. Outside this directory, `elan` can fail to select the toolchain. Put the toolchain on the path first.

```sh
cd SpinalLean/checker
lake build
export PATH="$(lake env lean --print-prefix)/bin:$PATH"
python3 -m unittest discover -s tests -v
```

The tests take four to six minutes. They compile small worker proofs in a temporary directory and remove it. One test runs the checker in a macOS sandbox that blocks the network, new processes and file writes. Other systems skip that test.

## Check a package

```sh
.lake/build/bin/spinallean-check \
  --contract ../contracts/rocket-v1.json --binding binding.json \
  --rtl rtl.v --model model.ndjson [--reference reference.ndjson] \
  --package package/ [--lower-rtl] [--yosys FILE] [--timeout 600] [--fixture]
```

| Input | Owner | Content |
|---|---|---|
| `--contract` | Maintainer | The approved request. |
| `--binding` | Recipient | The exact files, port names, source revision and Lean toolchain to check. |
| `--rtl` | Recipient | The emitted Verilog. |
| `--model` | Recipient, from A2 | Export of the hardware model, for example `SpinalLean.rocketOut`. |
| `--reference` | Protected library, from B1 | Export of `sailAdd`, `sailAddw` and the generated Sail definitions. |
| `--package` | Proof worker, untrusted | A directory with exactly `manifest.json` and `proof.ndjson`. |
| `--lower-rtl` | Recipient | Run the Yosys route. Without it, the checker starts no process and the Rocket RTL claims stay `NO_RTL_FRONTEND`. |
| `--yosys` | Recipient | The Yosys command. The default is `yosys` on the path. The version must match the pin. |

Omit `--reference` only for an RTL-only check. Then `referenceSha256` must be `null` in the binding and in the manifest. Only the RTL claims can close, and the package is never accepted. Do not write a stand-in for `sailAdd` or `sailAddw`.

The exports use Lean export format 3.1.0. Create them with the `leanexport` tool of the same toolchain. Name the declarations to export:

```sh
leanexport MyProof -- SpinalLean.Cert.RV64.ADD.modelResult ... > package/proof.ndjson
```

The binding has this shape. All keys are required. Other keys are refused. `parameters` is copied to the report and is not verified.

```json
{"schema": "spinallean.binding.v1", "contractSha256": "...",
 "source": {"repository": "...", "revision": "...", "class": "..."},
 "parameters": {"xLen": 64},
 "rtl": {"sha256": "...", "top": "RocketALU",
         "ports": {"in1": "io_in1", "in2": "io_in2", "fn": "io_fn", "dw": "io_dw", "out": "io_out"}},
 "modelSha256": "...", "referenceSha256": "...",
 "lean": {"version": "4.36.0", "githash": "..."}}
```

The manifest has `"schema": "spinallean.package.v1"` and the keys `contractSha256`, `rtlSha256`, `modelSha256` and `referenceSha256`. A wrong hash rejects the package. A correct hash proves nothing.

### Required theorems

State each theorem in exactly this form. Binder names do not matter. For the Rocket contract:

```lean
theorem SpinalLean.Cert.RV64.ADD.modelResult :
    ∀ a b : BitVec 64, SpinalLean.rocketOut 0#5 1#1 a b = SpinalLean.sailAdd a b
theorem SpinalLean.Cert.RV64.ADDW.modelResult :
    ∀ a b : BitVec 64, SpinalLean.rocketOut 0#5 0#1 a b = SpinalLean.sailAddw a b
theorem SpinalLean.Cert.RV64.ADD.rtlCorrespondence :
    ∀ a b : BitVec 64, SpinalLean.rtlOut 0#5 1#1 a b = SpinalLean.rocketOut 0#5 1#1 a b
theorem SpinalLean.Cert.RV64.ADDW.rtlCorrespondence :
    ∀ a b : BitVec 64, SpinalLean.rtlOut 0#5 0#1 a b = SpinalLean.rocketOut 0#5 0#1 a b
```

`rtlOut` has no source file. Define it in exactly this way. `RocketRtl` is the module that [`../rtl`](../rtl/README.md) generates from the same RTL file:

```lean
def SpinalLean.rtlOut := RocketRtl.out
```

The Rocket profile requires a successful result from each generated clause. A failure or missing register gives `none` and cannot satisfy this equality.

```lean
theorem SpinalLean.Cert.RV64.ADD.sailSemantics :
    ∀ a b : BitVec 64, some (SpinalLean.sailAdd a b) = SpinalLean.Riscv.sailAdd? a b
theorem SpinalLean.Cert.RV64.ADDW.sailSemantics :
    ∀ a b : BitVec 64, some (SpinalLean.sailAddw a b) = SpinalLean.Riscv.sailAddw? a b
```

A proof may use only `propext`, `Classical.choice` and `Quot.sound`. `bv_decide` and `native_decide` add an axiom when they use a solver or compiled code, so the checker rejects those proofs.

## RTL view

With `--lower-rtl`, the checker makes its own view of the Rocket RTL. No option accepts a view, a netlist or a `.olean` file from another person.

1. It compares the binding with the approved port map. The profile pins the hash of that file.
2. It checks each Python source file against the digests in `RtlView.frontendPins`. It runs only the verified copies in a fresh directory. It writes the RTL bytes that it hashed to that directory. It runs the frontend in `../rtl` on them, with isolated Python and without `LEAN_PATH` and similar settings. The frontend scans the source, runs Yosys, compiles the Lean view and runs its own audit.
3. For Rocket, the checker requires a reviewed pair of RTL and netlist JSON digests. The two allowed targets are the original fixture and its negative control. Different Yosys output requires review even if it is functionally equivalent. It runs `leanexport` on the view and replays every term in its own kernel. The cell semantics must equal the copy that the checker was built with. Only the three approved axioms are permitted.
4. It reads the netlist back from the kernel term. The kernel confirms that the value and the term are equal. Then it repeats the audit of that value against the Yosys JSON. The audit is `Audit.check` from `../rtl/SpinalLeanRtl/Audit.lean`. Besides the bit-by-bit comparison, it applies the reader rules of `netlist.py` that the Lean value cannot show: unsigned ports, widths from 1 to 128, no parameter defaults and only the attributes that Yosys adds itself. See [the RTL README](../rtl/README.md#trust-boundary).
5. It builds the exact statement of `correspondence` from the approved port map. The kernel compares it with the theorem in the view. This connects `io_out`, and no other port, to the function `out`.
6. It defines `rtlOut := RocketRtl.out` and removes the private directory.

After step 6, the function comes only from the recipient's Verilog. A package that defines `rtlOut` as a formula gets `REDEFINED`. The report lists the Yosys version, the script and the hashes under `rtlView`.

The fixture contract in `fixtures/yosys/` uses the same route with a hand-written ALU. It needs `--fixture`, and its report says that it is not evidence.

## Read the result

The exit status is 0 for accepted, 1 for not accepted and 2 when the check could not run. For hardware, require status 0, `"accepted": true`, `"fixture": false` and the expected contract hash. Check the binding digest, top, ports and target identities against the approved request. If Lean aborts on hostile input, there is no report and the status is not 0.

Each obligation has a status from the plan: `PROVED`, `UNKNOWN`, `UNSUPPORTED`, `TIMEOUT` or `INVALID_MODEL`. The checker does not search for counterexamples, so it never reports `DISPROVED`. It does not accept conditional claims, so it never reports `CONDITIONAL`. An obligation can be `PROVED` in a package that is rejected for another reason.

| Code | Meaning |
|---|---|
| `MODEL_UNAPPROVED` | The Rocket model export differs from the approved bytes. |
| `FRONTEND_UNAPPROVED` | A Python frontend file differs from the approved bytes. |
| `CONTRACT_UNAPPROVED`, `CONTRACT_INVALID` | The contract is not an approved revision. |
| `BINDING_INVALID`, `BINDING_MISMATCH`, `TOOLCHAIN_MISMATCH` | The binding is wrong for this contract or checker. |
| `TARGET_MISMATCH` | A recipient file differs from the binding. |
| `REFERENCE_INVALID`, `MODEL_INVALID`, `RTL_INVALID` | A recipient input failed its own checks. |
| `RTL_UNSUPPORTED` | The frontend does not support this RTL. |
| `NO_RTL_FRONTEND` | The run did not use `--lower-rtl`. |
| `RTL_FRONTEND_FAILED` | A tool is missing, has the wrong version or stopped. |
| `SEMANTICS_UNBOUND` | No reviewed Sail definition is pinned. |
| `REFERENCE_MISSING` | The run has no protected reference. |
| `UNEXPECTED_FILE`, `MISSING_FILE`, `MANIFEST_INVALID`, `MALFORMED` | The package is not in the required form. |
| `STALE_EVIDENCE` | The package was built for other inputs. |
| `MISSING_CLAIM`, `NOT_A_THEOREM`, `CLAIM_MISMATCH` | The required statement is absent or different. |
| `REDEFINED`, `RESERVED_NAME` | The package changes a trusted definition or uses a checker name. |
| `UNAPPROVED_AXIOM`, `UNSAFE_DECLARATION` | A dependency is not a checked proof. |
| `KERNEL_REJECTED`, `COMPOSITION_FAILED` | The Lean kernel refused a term. |
| `TIMEOUT` | The kernel or the RTL frontend did not finish in time. |

## Connect the real evidence

Each step changes a protected rule. Review it separately from any proof.

Use Lean 4.36.0 for the checker and all three exports. The Rocket profile in [Check.lean](SpinalLeanChecker/Check.lean) pins the SHA-256 digest of the Sail export. It also fixes both optional result functions. The checker composes the proofs into `some (rtlOut …) = Riscv.sailAdd? a b` and the corresponding ADDW statement. Only the fixture profiles use a plain bit vector for the reference side of that equality.

The recipient must review the generated reference, including the compatibility patches and the register mapping. The digest enforces identity after that choice. It cannot establish that the Sail compiler translated the ISA correctly.

The small frontend in [Rtl.lean](SpinalLeanChecker/Rtl.lean) is for fixtures only. It refuses registers, width extension, directives, hierarchy and uncovered inputs. Do not enable it for Rocket.

## What you must trust

- The Lean kernel, its `Init` and `Std` files, and the compiler that built this checker.
- The three approved axioms.
- The code in `SpinalLeanChecker/` and `Main.lean`, and the export parser and replay code in the toolchain.
- The contract, the binding, and the reference definitions behind their hashes. The [Sail trust assumptions](../riscv/README.md#limits) include cross-version elaboration, the selected clauses and the sequential interpreter. Replay checks the pinned clauses. The separate proofs about top-level Sail dispatch are outside the export.
- The RTL lowering. It uses two-state values, so it says nothing about X values. For Rocket, trust these parts: the source scan (`source.py`) and the command (`cli.py`) in `../rtl/spinallean_rtl`, Python, Yosys and its fixed script, `Semantics.lean`, `Audit.lean`, the approved port map, and [RtlView.lean](SpinalLeanChecker/RtlView.lean). The trusted path includes `netlist.py`, which selects the Verilog input and runs Yosys. The kernel checks the generated view against the resulting JSON. It cannot establish that Yosys read the correct Verilog. The `rtl` directory is a part of the checker distribution.

## Limits

- The checker cannot confirm that the RTL came from the named source revision. The common runner copies the requested revision into the binding. The Rocket runner separately compares the elaboration records with the expected inputs. Rebuilding from a clean source revision supplies stronger evidence.
- The time limit covers the kernel and the RTL frontend. It does not cover parsing. There is no memory limit. Run untrusted packages in a sandbox with resource limits.
- The checker pins the hash of the compiled cell semantics at build time. It pins the Python frontend sources and reports their hashes. It does not pin `Audit.lean`. A change to `Audit.lean` changes what the checker accepts after a rebuild, both in its own audit and in the frontend's audit, without a change to the checker source, `frontendPins` or the semantics hash. Review each change to `Audit.lean` as a checker change. Yosys and its launcher remain trusted. The report records their digests when available. The Rocket netlist pin limits the accepted output.
- The checker does not protect its own files. Keep the checker, contract and recipient inputs read-only for proof workers.
- Only one kernel checks the terms.
