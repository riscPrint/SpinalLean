#!/usr/bin/env bash
# Run from the fork root under scripts/with-lock.sh boom.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
toolchain="$(cat SpinalLean/plan/lean/lean-toolchain)"
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
cp SpinalLean/proposals/events/Events.lean "$here/Compare.lean" "$temp/"
(
  cd "$temp"
  export LEAN_PATH="$temp"
  lean +"$toolchain" -o Events.olean Events.lean
  lean +"$toolchain" --run Compare.lean > expected.txt
  test "$(wc -l < expected.txt)" -eq 448
)
(
  cd SpinalLean/backend
  sbt -batch '++2.13.14!' "set Test / unmanagedSources += file(\"$here/EventProbe.scala\")" 'Test/runMain spinallean.EmitEventProbe'
  verilator --cc --exe --build -j 2 --top-module EventProbe --Mdir "$temp/v" target/probe/EventProbe.v "$here/probe.cpp"
)
"$temp/v/VEventProbe" > "$temp/actual.txt"
diff -u "$temp/expected.txt" "$temp/actual.txt"
# Row 293 asserts reset on a falling edge. C must capture the old A.
"$temp/v/VEventProbe" --reset-first > "$temp/fault.txt"
grep -qx '293 7 3' "$temp/expected.txt"
grep -qx '293 7 2' "$temp/fault.txt"
echo "448 schedules matched. The reset-first fault failed on row 293."
