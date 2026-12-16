# X1 review record

Base `92f3cf2ba3dcb7d419180febeb1ca0dd201273fd` on
`t3/spinallean-x1-witness-contract`.

[Digital choices v1](../../../proposals/choices/README.md) specifies two
instances on one rising clock, with arbitrary initial state, fresh Boolean
sources and a shared write enable. The [Lean fixture](../../../proposals/choices/Choices.lean)
must reject a change from 0 to 1 in a held bit. The proposal, Lean package
and this record are the only new inputs. No random seeds.

## Reproduce from the fork root

Python 3.15.2 and Lean 4.36.0 on macOS arm64. The package pins the same
toolchain as the backend.

```sh
python3 -B scripts/spinallean_tasks.py show X1
(cd SpinalLean/proposals/choices && lean --version && lean Choices.lean)
(cd SpinalLean/proposals/choices && ../../../scripts/with-lock.sh boom bash -ec 'lake build && lake env lean Choices.lean')
python3 -B scripts/spinallean_tasks.py scope X1 --base 92f3cf2ba3dcb7d419180febeb1ca0dd201273fd
python3 -B scripts/spinallean-smoke.py
git diff --check 92f3cf2ba3dcb7d419180febeb1ca0dd201273fd
```

For the negative run, assert the opposite of the two expected rejections.
Expect exit 1 and two expressions that did not evaluate to `true`.

```sh
(
  cd SpinalLean/proposals/choices
  (cat Choices.lean
   printf '\nopen SpinalLean.Choices.V1\n#guard permitted witnesses controls reselected\n#guard permitted [] controls good\n'
  ) | lean --stdin
)
```

## Observed results

- The locked Lake build passed. After it exited, I removed the generated
  `.lake/` build directory and `lake-manifest.json` under
  `SpinalLean/proposals/choices/`.
- Lean returned `(true, false, false)`. The independent update table passed
  for all four control pairs and 64 witnesses per pair. The guards rejected
  an empty list, a bad version, a non-bit, extra data, a mismatched initial
  state, a broken alias and a wrong final state.
- The faulty runner reproduced the forbidden trace with a new left bit of 1.
  The negative run exited 1 on exactly the resampled trace and empty domain.
- `hold` covers every edge of every input and fresh stream.
  `roundtrip` checks the codec. `complete`, `exactRelation` and `total`
  cover the two-edge witness domain, membership and existence for each
  initial state and control pair. The printed dependencies were limited
  to `propext` and `Quot.sound`. `impossible` used no axioms.
- Scope and whitespace passed. Smoke passed 8 planner and 5 RVFI tests.
  The RVFI example returned `STRUCTURE_ONLY` with `accepted=false`.

## Limits

This is the spec suite. Compiler and simulation evidence comes from the
linked source at the base revision. No Scala generation, Verilator run,
RTL proof or acceptance replay was performed. QA4 must compare emitted
results. X1a must preserve the site mapping in lowering.

## Integration check

An independent Opus review found no blocking issue. A clean Lake build
reproduced all 256 cases and the axiom report. Reversing the two negative
guards failed for the held bit and the empty witness list.
