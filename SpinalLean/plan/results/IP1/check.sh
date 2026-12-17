#!/usr/bin/env bash
# Run from the fork root under scripts/with-lock.sh boom. Needs JDK 21, sbt, elan and Icarus Verilog.
# RVW_SPINAL_SOURCE selects the source axis, see SpinalLean/README.md.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
box=SpinalLean/proposals/blackbox
temp="$(mktemp -d)"
trap 'rm -rf "$temp" SpinalLean/backend/target/ip1' EXIT

# Leaf tables. The example sources must match. The decoy with the same name must not.
lean +"$(cat SpinalLean/plan/lean/lean-toolchain)" --run "$box/BlackBox.lean" | grep -E '^(div|slot) ' > "$temp/expected"
test "$(wc -l < "$temp/expected")" -eq 3824
leaf() {
  iverilog -g2005 -o "$temp/tb" "$box/example/tb.v" "$1" "$box/example/ExtSlot.v"
  vvp -n "$temp/tb" > "$temp/actual"
}
leaf "$box/example/ExtDiv.v"
diff -u "$temp/expected" "$temp/actual"
leaf "$box/example/name_only/ExtDiv.v"
test "$(diff "$temp/expected" "$temp/actual" | grep -c '^> div ')" -eq 182
test "$(diff "$temp/expected" "$temp/actual" | grep -c '^> ')" -eq 182
echo "3824 leaf rows matched. The same-name decoy failed on 182 divider rows."

# Compiler facts and the site list of the example, from real elaborations.
(
  cd SpinalLean/backend
  sbt -batch '++2.13.14!' "set Test / unmanagedSources += file(\"$here/BlackBoxProbe.scala\")" \
    'Test/runMain spinallean.BlackBoxProbe'
)
diff -u "$here/facts.txt" SpinalLean/backend/target/ip1/facts.txt
python3 -B - "$box/example/sites.json" SpinalLean/backend/target/ip1/sites.json <<'PY'
import json, sys
a, b = (json.dumps(json.load(open(p)), sort_keys=True) for p in sys.argv[1:])
sys.exit(a != b and f"site lists differ\n{a}\n{b}")
PY
echo "Compiler facts and the extracted site list matched."
