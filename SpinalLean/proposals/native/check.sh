#!/usr/bin/env bash
# Compile just the fake API and clients. No Spinal, lib, ISA or compiler plugin.
set -euo pipefail
cd "$(dirname "$0")"
tmp=$(mktemp -d ./probe.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
for v in 2.12.18 2.13.12 2.13.14; do
  echo "Scala $v"
  cp=$(cs fetch --classpath "org.scala-lang:scala-compiler:$v")
  for stage in release N5 N6; do
    case $stage in
      release) filter='/^    \/\/ N5/,/^    \/\/ end members/d; /\/\/ native calls/,/\/\/ end calls/d' ;;
      N5) filter='/^    \/\/ N6/,/^    \/\/ end members/d; /\/\/ legacy calls/,/\/\/ native calls/d' ;;
      N6) filter='/\/\/ legacy calls/,/\/\/ native calls/d' ;;
    esac
    out=$tmp/$stage-$v
    mkdir "$out"
    sed "$filter" Probe.scala > "$out/Probe.scala"
    java -cp "$cp" scala.tools.nsc.Main -classpath "$cp" -d "$out" "$out/Probe.scala"
    java -cp "$out:$cp" Probe "$stage"
  done
  cat > "$out/Bad.scala" <<'SCALA'
import spinal.core._
import spinallean.SpinalLean._
object Bad {
  val lost = SpinalConfig().generateLean(new Probe.Top).rtl
}
package spinal.core.internals.lean {
  object BadCore {
    val isa = _root_.spinal.lib.misc.lean.riscv.RiscV.RV64G
  }
}
SCALA
  if java -cp "$cp" scala.tools.nsc.Main -classpath "$out:$cp" -d "$out" "$out/Bad.scala" > "$out/errors" 2>&1; then
    echo "accepted invalid client" >&2
    exit 1
  fi
  cat "$out/errors"
  grep -Eq 'value rtl is not a member of .*LeanOnlyReport' "$out/errors"
  grep -Fq 'object lib is not a member of package spinal' "$out/errors"
  test "$(grep -c 'error:' "$out/errors")" = 2
done
