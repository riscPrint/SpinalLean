#!/usr/bin/env bash
# Run from the fork root under scripts/with-lock.sh boom. Needs JDK 21, sbt, elan and Icarus Verilog.
# RVW_SPINAL_SOURCE selects the source axis, see SpinalLean/README.md.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
box=SpinalLean/proposals/blackbox
temp="$(mktemp -d)"
trap 'rm -rf "$temp" SpinalLean/backend/target/ip1' EXIT

# Leaf tables. The example sources must match. The decoys with the same names must not.
lean +"$(cat SpinalLean/plan/lean/lean-toolchain)" --run "$box/BlackBox.lean" | grep -E '^(div|slot|late) ' > "$temp/expected"
test "$(wc -l < "$temp/expected")" -eq 4368
leaf() {
  iverilog -g2005 -o "$temp/tb" "$box/example/tb.v" "$1" "$2"
  vvp -n "$temp/tb" > "$temp/actual"
}
leaf "$box/example/ExtDiv.v" "$box/example/ExtSlot.v"
diff -u "$temp/expected" "$temp/actual"
# Compare row by row. Count the rows that match a pattern in the decoy output.
changed() { paste -d '|' "$temp/expected" "$temp/actual" | awk -F '|' -v want="$1" '$1 != $2 && $2 ~ want { n++ } END { print n + 0 }'; }
leaf "$box/example/name_only/ExtDiv.v" "$box/example/ExtSlot.v"
test "$(changed '^div ')" -eq 180
test "$(changed .)" -eq 180
# Each failing slot row must be illegal: full, no reset, push. Only the 4096-row check finds it.
leaf "$box/example/ExtDiv.v" "$box/example/full_drops/ExtSlot.v"
test "$(changed '^slot 1 [0-9]+ 0 1 ')" -eq 480
test "$(changed '^late 1 [0-9]+ 30$')" -eq 16
test "$(changed .)" -eq 496
# This decoy differs only while the slot is empty. 120 of 128 inputs change q. No slot row shows it.
leaf "$box/example/ExtDiv.v" "$box/example/empty_bypass/ExtSlot.v"
test "$(changed '^late 0 [0-9]+ 120$')" -eq 16
test "$(changed .)" -eq 16
echo "4368 leaf rows matched. The decoys failed on 180 divider rows, 480 illegal slot rows with 16 late rows, and 16 late rows."

# The recipient checks compiled statements, vocabulary and axioms, then replays the kernel.
PYTHONPATH=. python3 -B "$here/replay.py"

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
# The checker must refuse each faulty caller as extracted, with the unchanged binding.
PYTHONPATH=. python3 -B - "$box" SpinalLean/backend/target/ip1 <<'PY'
import json, sys
from pathlib import Path
from SpinalLean.proposals.blackbox.check import check, digest
box, sites = map(Path, sys.argv[1:])
binding = (box / "example/binding.json").read_bytes()
def run(data):
    return check(binding, data, lambda n: (box / n).read_bytes(), top="Top", binding_sha256=digest(binding))
run((sites / "sites.json").read_bytes())
for fault, message in {
        "inline": "Top/div: v1 refuses inline RTL", "boot": "Top/slot: v1 refuses a boot reset",
        "soft": "Top/slot: v1 refuses a soft reset", "async": "Top/slot: v1 supports only a synchronous caller reset",
        "gated": "Top/slot: the box clock is not a direct top-level input",
        "boxclock": "Top/slot: the box clock is not a direct top-level input",
        "component": "Top/div: the compiler also emits a module ExtDiv"}.items():
    data = (sites / f"sites{fault}.json").read_bytes()
    try:
        run(data)
    except ValueError as exc:
        assert str(exc) == message, f"{fault}: {exc}"
    else:
        sys.exit(f"{fault}: accepted")
    to_clock = any(p["to"] == ["Top/slot", "clk"] for p in json.loads(data)["paths"])
    assert to_clock == (fault == "boxclock"), f"{fault}: wrong clock path"
    print(f"{fault}: refused. {message}")
PY
echo "Compiler facts and the extracted site list matched."
