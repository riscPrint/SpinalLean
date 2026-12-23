#!/bin/bash
# native.sh ROOT REV EVIDENCE: the N5 native checks of REV. ROOT must be a clean checkout of REV.
# Run under the build lock with JDK 21, sbt and Mill on PATH or in MILL:
#   scripts/with-lock.sh boom bash SpinalLean/plan/results/N5/native.sh "$PWD" REV EVIDENCE_DIR
# Logs and summary.txt go to EVIDENCE_DIR. Root builds run in a disposable export. Mill writes out/ in ROOT.
set -u
root=$1 rev=$2 E=$3
base=f7d3d5414
mkdir -p "$E"
cd "$root"
note() { echo "$* $(date '+%F %T')" | tee -a "$E/summary.txt"; }
focused="testOnly spinallean.N5Spec spinallean.N5mSpec spinallean.N5sSpec spinallean.N5gSpec spinallean.N4bSpec spinallean.N4cSpec spinallean.N2Spec spinallean.N3Spec spinallean.N3aSpec spinallean.N4Spec spinallean.ArtifactSpec spinallean.StrictnessSpec spinallean.PhaseTraceSpec spinallean.ProvenanceSpec spinallean.OptionsSpec"

# 1. Backend: full suite on 2.13.14, focused suites on 2.12.18, both axes.
for axis in release source; do
  unset RVW_SPINAL_SOURCE
  if [ "$axis" = source ]; then export RVW_SPINAL_SOURCE="$root"; fi
  (cd SpinalLean/backend && sbt -batch '++2.13.14!' test > "$E/full-$axis-2.13.14.log" 2>&1)
  note "full $axis 2.13.14 exit=$?"
  (cd SpinalLean/backend && sbt -batch '++2.12.18!' "$focused" > "$E/focused-$axis-2.12.18.log" 2>&1)
  note "focused $axis 2.12.18 exit=$?"
done

# 2. N5Spec with no Lean, Lake, Verilator or Yosys on PATH.
export RVW_SPINAL_SOURCE="$root"
bare="$(dirname "$(command -v java)"):$(dirname "$(command -v sbt)"):/usr/bin:/bin:/usr/sbin:/sbin"
for tool in lean lake verilator yosys iverilog; do
  if PATH="$bare" command -v "$tool" >/dev/null; then note "bare PATH still has $tool"; fi
done
(cd SpinalLean/backend && PATH="$bare" sbt -batch '++2.13.14!' 'testOnly spinallean.N5Spec' > "$E/bare-path-n5.log" 2>&1)
note "bare PATH N5Spec exit=$?"
unset RVW_SPINAL_SOURCE

# 3. Root builds in exports of the base and this revision: core, lib, printers, and the N1 client on core alone.
tmp=$(mktemp -d "${TMPDIR:-/tmp}/n5-root.XXXXXX")
for r in "$base" "$rev"; do
  dest="$tmp/$r"
  mkdir "$dest"
  git archive "$r" | tar -x -C "$dest"
  mkdir -p "$dest/core/src/test/scala/printerregression" "$dest/core/src/test/scala/n5client"
  cp SpinalLean/plan/results/N4/EmitterRegression.scala "$dest/core/src/test/scala/printerregression/"
  client=()
  if [ "$r" = "$rev" ]; then
    cat > "$dest/core/src/test/scala/n5client/Generate.scala" <<'SCALA'
package n5client
import spinal.core._
import spinal.core.internals.lean.{LeanOptions, LeanOnlyReport}
class Top extends Component {
  val x = in Bool()
  val y = out Bool()
  y := !x
}
object Generate extends App {
  val a: LeanOnlyReport[Top] = SpinalConfig(targetDirectory = args(0)).generateLean(new Top)
  val b: LeanOnlyReport[Top] = SpinalConfig(targetDirectory = args(1)).generateLean(LeanOptions("Demo", 0))(new Top)
  println(s"N5 client: ${a.lean} ${a.manifest} ${b.design.top.module.namespace} ${a.spinal.generatedSourcesPaths.isEmpty}")
}
SCALA
  fi
  for scala in 2.12.18 2.13.12; do
    if [ "$r" = "$rev" ]; then client=("core/Test/runMain n5client.Generate $tmp/client-$scala/model $tmp/client-$scala/demo"); fi
    (cd "$dest" && sbt -batch "++$scala!" core/compile lib/compile core/package \
      "core/Test/runMain printerregression.GeneratePrinters $tmp/out-$r/$scala" ${client[@]+"${client[@]}"} > "$E/root-$r-$scala.log" 2>&1)
    note "root $r $scala exit=$?"
  done
done
diff -r "$tmp/out-$base" "$tmp/out-$rev" > "$E/printers.diff" 2>&1
note "printer diff exit=$? files=$(find "$tmp/out-$rev" -type f | wc -l | tr -d ' ')"
for scala in 2.12.18 2.13.12; do ls -R "$tmp/client-$scala" >> "$E/client-files.txt" 2>&1; done
rm -rf "$tmp"

# 4. Mill packaging from the Git checkout.
mill=${MILL:-$HOME/.cache/mill/download/1.1.0-native-mac-aarch64}
"$mill" --no-daemon 'core[2.12.18].jar' + 'core[2.13.12].jar' > "$E/mill.log" 2>&1
note "mill exit=$?"
for scala in 2.12.18 2.13.12; do
  jar=$(find out -path "*core*$scala*" -name "*.jar" -path "*jar.dest*" | head -1)
  note "mill jar path $jar"
  note "mill jar $scala total=$(unzip -Z1 "$jar" | grep -c '\.class$') lean=$(unzip -Z1 "$jar" | grep -c '^spinal/core/internals/lean/.*\.class$') native=$(unzip -Z1 "$jar" | grep -c 'NativeStandalone\|LeanOnlyReport\|SpinalLeanBoot')"
done

# 5. Faults in a disposable export.
python3 -B SpinalLean/plan/results/N5/faults.py "$rev" > "$E/faults.log" 2>&1
note "faults exit=$?"
note done
