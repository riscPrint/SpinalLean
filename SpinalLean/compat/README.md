# Sail with Lean 4.36

This directory builds the Sail ADD and ADDW references with Lean 4.29.0 and Lean 4.36.0. It compares them and exports the reference that the [checker](../checker/README.md) approves.

```sh
../riscv/scripts/prepare.sh
./run.sh --keep
```

### CPU and memory limits

The launcher sets `LEAN_NUM_THREADS` to the allocated CPU count. The script
keeps only a positive decimal value of up to three digits. It still removes
untrusted Lean paths and options. Without an allocation, this script uses four
threads. Use `--threads N` to lower the limit. Lake inherits the count.
Direct Lean calls in this script also receive `-jN`.

With `SPINALLEAN_MEMORY=16Gi` and at least four threads, the initial builds
split the thread budget between their separate base and target directories.
The script waits for both before it runs the audits and the patched base build.
With less memory or no memory declaration, it runs the builds in sequence.
Only one run can own this checkout's `.build` at a time.

The transport tests use one Lean thread per case. The pool allows up to
eight cases at 16 GiB and four otherwise, capped at the thread count.
Use `--jobs N` to lower that limit. For example, on a 20-thread, 16 GiB
allocation use `./run.sh --keep --threads 20 --jobs 8`. These are scheduling
limits. They do not guarantee CPU use or enforce an operating system memory
limit. Timings go to stderr. All tracked evidence must still match.

You need Python 3.9 or later, rsync and `zstd`. The first run downloads Lean 4.36.0 to `../riscv/.build`. `elan` and its toolchains are not used and not changed. `--keep` retains the target project and the reference export in `.build/` for Rocket. Remove `.build/` after use. Pass the path of the riscv directory after `--keep` for separate checkouts.

`LEAN_BASE` and `LEAN_TARGET` can name other copies of the two toolchains, for example an `elan` toolchain. The script only reads them and gives them the same check.

## What the script enforces

Each item stops the run if it fails.

| Item | Rule |
|---|---|
| Toolchains | On every run, both complete Lean trees must equal their release archives file by file. The archives must have the pinned digests. The version that a binary reports is not evidence. |
| Sources | The generated model and `lean-sail` must have the digests in [pins.env](pins.env). |
| Guards | Every error of the unmodified model on 4.36 must come from the code generator, at one of the five declarations in `GUARD_SITES`. The patched model must differ only by one guard line before each of these declarations in `Defs.lean`. |
| Support patch | On 4.29, the two term dumps with and without the patch must be the same bytes. |
| Transport | The checker compares every model declaration with its counterpart. A changed definition needs an equality proof. A changed theorem must prove its original statement. Other unsupported changes fail. The 46 transport cases include altered constructors and a zero-extending ADDW. |
| Reference export | The digest must equal the approved digest. `leanchecker` and nanoda must accept the export. |
| Checker loader | The checker in this checkout must load the export with the production contract, profile and RTL library. There is no option to skip this step. |
| Evidence | The new evidence in `.build/evidence` must equal the tracked [evidence](evidence/summary.txt). |

The script never changes the tracked evidence. If a reviewed change alters a result, the run fails and prints the difference. Use `--keep`, or use the files that a failed run leaves in `.build/evidence`. Review each difference. Then copy the files by hand and run the script again.

Run the negative tests of these rules with `python3 -m unittest discover -s tests -v`. They take about 15 seconds and need no Lean.

## What the result means

The generated instruction type exceeds a Lean runtime constructor tag limit. The guards suppress errors on the listed declarations. They do not make the whole Sail interpreter executable on 4.36. The support patch marks the reference noncomputable and adjusts proofs. The original 4.29 project stays separate. Never use a successful build alone as evidence.

The results cover the dependency graph of ADD and ADDW. The comparison rebuilds changed model definitions in the target environment and checks their equality there. This test uses the target core library. It does not establish equivalence of the Lean toolchains or of the entire Sail model. The whole dispatch comparison reports text differences only. The comparison helper is outside the exported proof.

Nanoda reported one diagnostic when printing axioms and no type errors. The checker loader tests import only. It closes no claim and cannot accept a Rocket certificate.

The tracked evidence comes from macOS arm64. On 24 December 2026 an independent review ran the script on Linux x86_64 with GNU coreutils 8.32 `uniq` and GNU Awk 5.1.0, on a `git archive` of `711f4f9c2`. Its tree is the same as the merge `8b6ba8279`. The new evidence equalled the tracked evidence. That run had two harness differences. A one-line local edit set `--jobs 2` for the transport tests. The generated model and `lean-sail` came from an earlier restore and were checked against `pins.env`. Both toolchains were `elan` copies of 4.29.0 and 4.36.0, and the script checked each tree against its pinned Linux archive. The review evidence is outside this fork. The run starts with the stored model archive. It does not regenerate that archive from the Sail sources.
