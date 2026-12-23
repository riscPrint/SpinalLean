# N2 review record

Base `5708f48746ac44e031bd59672ffc87888b96ef7f`.

[ManifestWriter.scala](../../../../core/src/main/scala/spinal/core/internals/lean/ManifestWriter.scala)
owns v1 serialization, SHA-256 and early invalidation.
[SpinalLean.scala](../../../../core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala)
still controls phase order, final path cleanup and file writes.
[N2Spec.scala](../../../backend/src/test/scala/spinallean/N2Spec.scala)
checks the public generation calls and uses ujson 3.3.1 as a test oracle.
These files and this record were the initial change. N2 cannot edit the
backend build. It still declares ujson. The compile check below removes
that dependency for the session.

## Claim and limits

For the same graph, provenance, tool metadata and artifact bytes, v1 must
produce the same UTF-8 bytes, including field order, one-space indentation
and the final newline. Swapping `fn` with `dw` must change the bytes.
Replacing literal `λ` with `\u03bb` must change the bytes even though
the filename decodes to the same string.

Invalidation runs before width checks. A matching success loses its
manifest first. The code checks only the configured Lean and RTL paths.
Each file must exist and match both basename and digest before deletion.
A width fault stops the run here. Later translation still clears all three
output paths as in v1. Do not rely on these checks to protect unrelated
files through a successful translation.

The reader parses the complete document before it deletes anything.
It rejects malformed Unicode escapes and a stray leading `r` even when
the previous library accepted them. It retains the v1 rejection of a
leading carriage return. Duplicate keys use the last value. Missing
or mistyped fields can still fail when first used. A bad RTL digest
type can therefore leave just the RTL. Exceptions no longer carry
ujson types or messages. This reader only handles legacy manifests.
Native output requires a separate, strict ownership check.

## Reproduce from the fork root

The source replacement below applies at N2 revision `92f3cf2ba`.
The code moved into core at N4. For later revisions, use
`python3 -B SpinalLean/plan/results/N2/compare.py HEAD` instead.
The [comparison script](compare.py) selects the source layout for each revision.
Run it standalone, not under `scripts/with-lock.sh`.

Use Bash, Temurin 21.0.13, sbt 1.10.7, Lean 4.36.0, Verilator 5.049
devel and a C++ compiler. Python 3.15.2 ran the repository checks.
Use a clean checkout. The backend defaults exercise seeds 1 through 8
with 40 nodes, seed 3 for reduction and fixture name hashes for the
construct tests. The N2 fixtures are deterministic.

```sh
set -eu
base=5708f48746ac44e031bd59672ffc87888b96ef7f
root=$PWD
python3 -B scripts/spinallean_tasks.py show N2
python3 -B scripts/spinallean_tasks.py scope N2 --base "$base"
python3 -B scripts/spinallean-smoke.py
git diff --check "$base"
unset RVW_SPINAL_SOURCE SPINALLEAN_SEEDS SPINALLEAN_SIZE
cd SpinalLean/backend
mkdir -p target/n2
git show "$base:SpinalLean/backend/src/main/scala/spinallean/SpinalLean.scala" > target/n2/SpinalLean.scala
for axis in release source; do
  if [ "$axis" = source ]; then export RVW_SPINAL_SOURCE="$root"; fi
  ../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' 'set Compile / unmanagedSources := (Compile / unmanagedSources).value.filterNot(_.getName == "SpinalLean.scala") :+ file("target/n2/SpinalLean.scala").getCanonicalFile' 'testOnly spinallean.N2Spec -- -z "v1 bytes"' > target/n2/"$axis-parent.log" 2>&1
  mkdir -p target/n2/"$axis-parent"
  cp -R target/lean-tests/n2-{ports,state,refusal} target/n2/"$axis-parent/"
  ../../scripts/with-lock.sh boom sbt -batch '++2.13.14!' test > target/n2/"$axis-suite.log" 2>&1
  for d in n2-ports n2-state n2-refusal; do
    diff -r "target/n2/$axis-parent/$d" "target/lean-tests/$d"
  done
  tail -7 "target/n2/$axis-suite.log"
done
```

The first sbt invocation substitutes the exact base emitter for the new
facade. Only the three byte tests run against it. Each axis uses
the same core for the two calls so that `Info.gitHash` stays fixed.
The second invocation uses the normal source set. Compare each axis
to its own baseline. The source revision changes after a commit.

From the same backend shell, compile main into separate target directories.
Check the resolved classpaths as well as the compile exit status.

```sh
unset RVW_SPINAL_SOURCE
for axis in release source; do
  if [ "$axis" = source ]; then export RVW_SPINAL_SOURCE="$root"; fi
  log=target/n2/$axis-main.log
  ../../scripts/with-lock.sh boom sbt -batch \
    'set libraryDependencies := libraryDependencies.value.filterNot(_.name == "ujson")' \
    "set target := baseDirectory.value / \"target/n2/$axis-main\"" \
    '++2.13.14!' 'show Compile / dependencyClasspath' compile \
    '++2.12.18!' 'show Compile / dependencyClasspath' compile >"$log" 2>&1
  if grep -E 'Attributed\(.*(ujson|upickle|geny)[^/]*\.jar' "$log"; then exit 1; fi
  grep -E 'compiling .*Scala sources to .*main/scala-|\[success\]' "$log"
done
```

Run the focused suite on Scala 2.12.18 from the same shell.

```sh
unset RVW_SPINAL_SOURCE
for axis in release source; do
  if [ "$axis" = source ]; then export RVW_SPINAL_SOURCE="$root"; fi
  log=target/n2/$axis-212.log
  ../../scripts/with-lock.sh boom sbt -batch '++2.12.18!' 'testOnly spinallean.N2Spec' > "$log" 2>&1
  tail -7 "$log"
done
```

To locate each fault independently, use the saved parent files.

```sh
python3 - <<'PY'
import json
from pathlib import Path
for axis in ("release", "source"):
    raw = (Path("target/n2") / (axis + "-parent") / "n2-ports/AluShapes.spinallean.json").read_bytes()
    report = json.loads(raw)
    def encode():
        return (json.dumps(report, ensure_ascii=False, indent=1) + "\n").encode()
    assert encode() == raw
    ports = report["ports"]
    ports[0], ports[1] = ports[1], ports[0]
    changed = encode()
    alternate = raw.replace("λ".encode(), b"\\u03bb")
    assert json.loads(alternate) == json.loads(raw)
    for fault in (changed, alternate):
        assert raw != fault
        print(axis, next(i for i, pair in enumerate(zip(raw, fault)) if pair[0] != pair[1]))
PY
```

## Observations

The first run also tested the old reader on both axes. It passed all
seven public tests in the original implementation commit. The swapped
ports first differed at byte 756 on release and 753 on source. The
equivalent escape first differed at 609 and 606. Offsets start at zero.
The unsupported fixture reported `Operator.UInt.Div` and left just the
diagnostic. The diagnostic oracle covers all ASCII control characters,
quotes, backslash, non-ASCII text and a supplementary character.

All four separate main builds compiled seven backend sources. The
resolved classpaths contained no ujson, upickle or geny jars.

On each axis the full Scala 2.13.14 suite passed 113 tests in nine
suites. None failed, aborted, skipped or remained pending. The three
directory comparisons on each axis found no differences in manifests,
Lean or RTL. Both Scala 2.12.18 runs passed all eight N2 tests.
The full 2.12.18 suite was not run.

The following SHA-256 digests apply to the original run with the source
core at the base revision. Each pair lists release first and source second.

| Report | Manifest SHA-256 |
|---|---|
| AluShapes | `2e2ed940ca8cd014eba06983b9e81328f5a1c282404f8b2afbe7ba4a962826c5` |
| AluShapes | `5774a47963613dfe58f3a9afe80ca67d451544db8e39841a29d2a5413907f692` |
| Divide | `c4ae62b93b8f6b8a91b95eb037e79b9cd304cde60acd7047ddb07380ef6027a4` |
| Divide | `bb8a495ffddef1e30699912f3cac83831b84041b3291e23a25445907f5b7c26f` |
| StatefulHierarchy | `9ed726a0cf56dc3fc317cca7a3ae1e0ad003e47ca44f0c71e8000750d1aa78d6` |
| StatefulHierarchy | `c07b9ea90a78c3217822318e848cb43737544b4431c8e217f178d180fc413360` |

Scope passed. Smoke passed eight planner checks and five RVFI tests.
The example returned `STRUCTURE_ONLY` and `accepted=false`.
See the integration checks below.

Disposable sbt output included `target` under core, sim, idslpayload,
idslplugin, the backend and both sbt project directories, including
their nested project directories. The backend target held the comparison
inputs, logs, classes and simulation outputs. These were removed after
the jobs stopped.

## Independent checks

Review found a case where the first reader turned a malformed Unicode
escape into the name of the current top. For a top named `Width`, changing
the value to `"\u0p57idth"` removed all three files in `635ed568e` before a
width error. The earlier library read a different name. The integration
fix rejects non-hex digits and a stray leading `r` before deleting any
file. The regression checks all three original byte strings.

Both full Scala 2.13.14 suites passed 113 tests after this fix.
The release and source builds also passed all eight N2 tests on
Scala 2.12.18. Moving ujson to test scope in the verification builds
left both main classpaths free of ujson, upickle and geny.

For a separate comparison with the base, run this from the fork root
at the N2 integration revision. Use a POSIX filesystem that permits
control characters in filenames.

```sh
python3 -B SpinalLean/plan/results/N2/compare.py
```

Run the script standalone, not under `scripts/with-lock.sh`. It takes the
`boom` lock for each of its four sbt runs. Python closes inherited
descriptors in its children, so inside an outer `boom` lock those runs
would wait for the script itself (SL-A6). The script now stops with a
diagnostic before any work in that case. [The lock test](test_compare_lock.py)
checks both cases with isolated locks and a stub sbt:
`python3 -B -m unittest discover -s SpinalLean/plan/results/N2 -p 'test_compare_lock.py'`.

[The runner](compare.py) builds both committed source sets in temporary
directories against SpinalHDL 1.15.0. It checks the manifest bytes and
the digests of the files they name. It uses the baseline `ArtifactSpec`,
`StrictnessSpec`, `Designs` and `SequentialDesigns` files on both sides.
The call sites are inputs because the manifest records source locations.
Changing a test can move a call and change the recorded location. The
current backend suite also runs the current callers on both axes. [ByteSurvey](ByteSurvey.scala) adds
40 cases with varied frame depths and filenames. Its random designs
use seed `30300 + id` with 36 nodes. [OldSurvey](OldSurvey.scala) copies
those earlier files, changes either one artifact or neither and forces
a width error. It checks which files remain and their bytes.

On each Scala version, the 23 combinational, 25 sequential and 31
refusal manifests matched exactly. All 40 regeneration checks passed.
An earlier comparison inside a working checkout changed eight Verilog
hashes when the parent made a commit between builds. The default RTL
header includes that commit. The runner now prevents both temporary
trees from inheriting the enclosing repository. Both a stable checkout
and the isolated run produced matching bytes.

The [full replay](../../../integration/README.md#replay-the-full-contract)
used the committed hardware revision and the regenerated Sail reference.
The Lean, Verilog and manifest bytes matched the v1 baseline. The proof
digest was `8a7f465473d5e2cf369e990ad6df6a0169364e8a9c010f099bd697b3a5c93e87`.
The network-restricted checker reproduced both stored reports exactly.
All seven obligations passed on the production ALU. The zero-extension
mutant failed ADDW. This covers the fixed ADD and ADDW controls only.

## Lock guard integration

The lock guard `a8b3197b1` (base `6e28c490b`) was merged with `--no-ff` as
`63d815e8772a5cf7db328410a6dbce5a0cb102cb` on `c0be36171`. The diff from
`c0be36171` to the merge is byte-identical to the reviewed diff from
`6e28c490b` to `a8b3197b1`. No file under `plan/results/N2/` or `scripts/`
changed between `6e28c490b` and `c0be36171`. An independent review accepted
the guard. It changes only the start of `compare.py`. The comparison, its
pins and the N2 registration `92f3cf2ba` do not change.

On the merge:

| Check | Result |
|---|---|
| `test_compare_lock.py` with isolated locks and a stub sbt | 6 tests OK on Python 3.15.2 and 3.11.18 |
| `python3 -B SpinalLean/plan/results/N2/compare.py 63d815e87`, standalone from the fork root, outside any lock | Exit 0. Each of the four sbt runs took the `boom` lock itself. Scala 2.13.14 and 2.12.18 each matched all 79 manifests (23 combinational, 25 sequential, 31 refusals) and checked 40 failed regenerations |

Known limit, from the independent review: the guard can stop a standalone
run by mistake when it sees a stale lock descriptor or owner record as
live. The risk is low. Such a stop happens before any work, skips no lock
and accepts nothing. Run the script again standalone. Never run it under
`scripts/with-lock.sh`, and never nest it in another locked job.

Logs are in the workspace directory
`.spinallean-paused-20261216/evidence/n2guard-merged/`. They are not in
this fork.
