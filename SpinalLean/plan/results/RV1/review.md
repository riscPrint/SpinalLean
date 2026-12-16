# RV1 explicit RV64 binding

Base `5708f48746ac44e031bd59672ffc87888b96ef7f`.

## Claim and fault

`Rv64Binding.toJson(top, lanes, channels)` serializes the caller's ordered
sequence of field maps as `spinallean.rvfi.rv64.v1`. Each map supplies all
21 field names and their distinct RTL outputs. The caller must supply the
reviewed top and channel count separately. Removing channel 1 or its
`order` key must fail even if the missing name is available as a map default.

The serializer uses only the Scala and Java standard libraries. The Python
checker checks the manifest, directions and widths. RVFI fidelity and
translation fidelity remain assumptions. This test covers no real Bundle,
instruction semantics, progress or profile. It establishes no proof.

## Inputs

- `lib/src/main/scala/spinal/lib/misc/lean/riscv/binding/Rv64Binding.scala`
  contains the serializer.
- `lib/src/test/scala/spinal/lib/misc/lean/riscv/RV1Spec.scala` supplies two
  explicit maps for `SyntheticPair`. It passes the UTF-8 result to
  `SpinalLean/plan/results/RV1/roundtrip.py` on standard input.
- The test script builds a synthetic manifest and an independent expected
  map from `SpinalLean/rvfi/example.manifest.json` and `SpinalLean/rvfi/example.json`.
  It prefixes the Demo names with `B_` for channel 0 and `A_` for channel 1.
  The first valid name contains a quote, backslash and newline to test JSON
  escaping. This synthetic string does not represent a Verilog identifier.
  The script compares all 42 names and the channel order. It passes the
  original Scala bytes to `SpinalLean/rvfi/check.py` with the fixed top and
  two lanes. Each negative case removes one item from a fresh copy and
  keeps the manifest and expected count fixed. There is no random seed.

## Reproduction

Run from the fork root with a JDK 21 environment and Python 3.11 or later.

```sh
scripts/with-lock.sh boom bash -ec 'sbt -batch lib/compile lib/Test/compile && sbt -batch "lib/Test/runMain spinal.lib.misc.lean.riscv.RV1Spec"'
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope RV1 --base 5708f48746ac44e031bd59672ffc87888b96ef7f
git diff --check 5708f48746ac44e031bd59672ffc87888b96ef7f
```

## Results

The local run used Temurin 21.0.13, sbt 1.10.0, Scala 2.12.18 and
Python 3.15.2. Both compile tasks and the forked main passed. The build
reported warnings in existing sources. No warning named either RV1 file.

The checker reported `STRUCTURE_ONLY`, `accepted: false`, top
`SyntheticPair` and 2 lanes. The test checked both SHA-256 digests.

| Input | SHA-256 |
|---|---|
| Scala binding | `b025acdfdd8cb387355456ea1ebde5d829f3824be354d74e8531dafeeeafa07b` |
| Synthetic manifest | `93dabf15afd6bdfd1c54c44f9e18846037bbe92af39689efd565e94a29615902` |

Scala rejected both omissions. The checker exited with code 2 for each
mutated binding and reported these errors.

- Missing `order` gave `channel 1 must bind exactly the RV64 fields`.
- Missing channel 1 gave `channel count differs from reviewed retirement width`.

Scala also rejected an extra field, a repeated port, an empty port, an
empty top and zero lanes. Smoke, task scope and whitespace checks passed.
Independent review accepted this scope. See the integration checks below.

The local sbt run created `target`, `project/target`, `project/project/target`,
`idslpayload/target`, `idslplugin/target`, `sim/target`, `core/target` and
`lib/target` for build metadata and classes. These outputs and the local
build log are disposable after sbt exits. Keep the isolated checkout on
`t3/rvfi-explicit-adapter` until integration.

## Integration checks

The integrator ran the following command in a clean source snapshot.

```sh
scripts/with-lock.sh boom sbt -batch '++2.12.18!' lib/compile lib/Test/compile 'lib/Test/runMain spinal.lib.misc.lean.riscv.RV1Spec' '++2.13.12!' lib/compile lib/Test/compile 'lib/Test/runMain spinal.lib.misc.lean.riscv.RV1Spec'
```

Both versions gave the same two digests and refused the missing field
and channel. As an extra check, the integrator swapped the two lanes,
then swapped `rs1_rdata` and `rs2_rdata` in lane zero in a separate run.
Both variants passed the width check. The full comparison of the 42
port bindings in [roundtrip.py](roundtrip.py) rejected them. A real
binding needs independent review. Matching widths cannot detect wiring
mistakes.
