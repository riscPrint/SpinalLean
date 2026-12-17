# IR1 and SuffixExpression

Base `24033444ef79294f677493d030c97ee9a0dea47f`. The test is [SuffixSpec.scala](../../../backend/src/test/scala/spinallean/SuffixSpec.scala).

## Claim and fault

I found no ordinary compiler path that constructs a `SuffixExpression` on either build axis. A custom phase can place one in the graph immediately before translation. The Lean backend must refuse the expression. Treating it as an identity on its target would invent a meaning for an unsupported node.

[The factory](../../../../core/src/main/scala/spinal/core/internals/Expression.scala#L1886) constructs the node from a `BaseType`. The node stores a target and reports `TypeStruct`. Its traversal and remapping methods visit no children. The five source matches at the base revision are all in that file, in the comment, class and companion. The constructor call is in the companion. No other Scala or Java code in the checkout calls the factory or constructor by name.

I also searched the class bytes in the SpinalHDL 1.15.0 core and lib jars. The only hits were the class and its companion in each core jar. This excludes an ordinary direct JVM reference in the other classes. It cannot exclude reflection, unexamined plugins, external code or a future compiler change. The inventory lists concrete classes, including ones the usual phases do not construct.

## Experiment

A one-bit design copies its input to its output. The [comparison](../../../backend/src/test/scala/spinallean/Equivalence.scala) checks both inputs in Lean and Verilator. Seed 1 is unused for this exhaustive case. The second run uses the same paths. An extra phase runs after `PhaseGetInfoRTL` and directly before the v1 translation phase. It replaces the assignment source with a suffix of the original input. The phase checks the target identity and type. This is a deliberately injected node after the compiler checks. It is not evidence of a valid user design that naturally reaches this state.

The [translator](../../../../core/src/main/scala/spinal/core/internals/lean/Translator.scala#L108) checks the class against the support list. The test requires the exact refusal and the assignment as the first source frame. It checks that the old Lean and Verilog files are gone and the only manifest is an `UNSUPPORTED` diagnostic with the correct construct. This checks the final state of the directory. Both invalidation and translation can remove files. The test assigns no semantics to the suffix.

## Replay

The host was macOS 27.2.1 on arm64. The runs used Temurin 21.0.13, Lean 4.36.0 and Verilator 5.049 devel (v5.048-26-g25d4827bd, modified). Use the [backend setup](../../../backend/README.md) and Bash at the fork root.

```sh
set -e
base=24033444ef79294f677493d030c97ee9a0dea47f
git grep -n -F SuffixExpression "$base" -- '*.scala' '*.sbt' '*.java' '*.sc'
root="$PWD"
(
  cd SpinalLean/backend
  for axis in release source; do
    unset RVW_SPINAL_SOURCE
    if [ "$axis" = source ]; then export RVW_SPINAL_SOURCE="$root"; fi
    "$root/scripts/with-lock.sh" boom sbt -batch '++2.13.14!' 'testOnly spinallean.SuffixSpec' '++2.12.18!' 'testOnly spinallean.SuffixSpec'
  done
)
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope IR1 --base "$base"
git diff --check "$base"
```

One test passed for each combination of SpinalHDL 1.15.0 and the fork with Scala 2.13.14 and 2.12.18. Both input rows matched on each run. The injected node produced `no exact Lean meaning is defined` at the assignment. The prior files were removed. The four-jar scan gave the table below. The scanner also rejected an empty argument list.

The optional jar check takes the four release files as arguments. Set `jars` to the directory that contains the four files. Use the Maven artifacts `com.github.spinalhdl` for `spinalhdl-core` and `spinalhdl-lib` on both Scala 2.12 and 2.13. The test build needs only core. The separate scan uses lib to check for callers.

```sh
python3 -B SpinalLean/plan/results/IR1/scan.py "$jars"/spinalhdl-{core,lib}_2.{12,13}-1.15.0.jar
```

| Release jar | SHA-256 | Classes with the symbol |
|---|---|---:|
| core 2.12 | `17444c4d0a86126191eda9935b2a4a250585911f9fd3cad3c927f2d84ad70aab` | 2 |
| core 2.13 | `34672990e6fc0bdf80341acacefef9e1a015d9769003989f6516c118a5b6192f` | 2 |
| lib 2.12 | `409e1695d5e2862907f59575e4a9dfaec89bb2b5b1f52a1247378e8973cc146c` | 0 |
| lib 2.13 | `edc4cd1d45494927c79db76cee6affd3bf21f79b6112693ca037e7549abbdf07` | 0 |

See the [combined backend replay](../IR3/review.md#combined-replay).
