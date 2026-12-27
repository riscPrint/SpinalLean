"""Attribute a Lake build failure to the expected changed register writes."""
from pathlib import Path
import re
import sys


# Locations of the proof bodies in the two Execution.lean files.
CASES = {
    "add": ("SpinalLeanRiscv", {
        68: "wX_bits rd (a - b)",
        80: "wX_bits rd (zero_extend (Sail.BitVec.extractLsb a 31 0 + Sail.BitVec.extractLsb b 31 0))",
    }),
    "swapped-operands": ("SpinalLeanRiscvSub", {
        21: "wX_bits rd (b - a)",
        33: "wX_bits rd (sign_extend (Sail.BitVec.extractLsb b 31 0 - Sail.BitVec.extractLsb a 31 0))",
    }),
    "zero-extension": ("SpinalLeanRiscvSub", {
        33: "wX_bits rd (zero_extend (Sail.BitVec.extractLsb a 31 0 - Sail.BitVec.extractLsb b 31 0))",
    }),
}


def goal_for(module, line, changed):
    op = "+" if module == "SpinalLeanRiscv" else "-"
    value = f"a {op} b" if line in (68, 21) else (
        f"sign_extend (Sail.BitVec.extractLsb a 31 0 {op} Sail.BitVec.extractLsb b 31 0)")
    return (f"run (do {changed} pure RETIRE_SUCCESS) s = "
            f"run (do wX_bits rd ({value}) pure RETIRE_SUCCESS) s")


def check(name, status, log):
    module, expected = CASES[name]
    if status != 1 or re.search(r"panic|segmentation fault|uncaught exception|timeout|out of memory|killed", log, re.I):
        sys.exit(f"FAIL {name}: expected normal proof failure, got exit {status}")
    errors = re.split(r"^error: ", log, flags=re.M)[1:]
    if [part.splitlines()[0] for part in errors[-2:]] != ["Lean exited with code 1", "build failed"]:
        sys.exit(f"FAIL {name}: missing Lake failure summary")
    found = {}
    for error in errors[:-2]:
        header, _, detail = error.partition("\n")
        match = re.fullmatch(rf"{module}/Execution\.lean:(\d+):\d+: unsolved goals", header)
        if not match or int(match[1]) in found or detail.count("⊢") != 1:
            sys.exit(f"FAIL {name}: unexpected diagnostic: {header}")
        line = int(match[1])
        goal = " ".join(detail.split("⊢")[1].split())
        if line not in expected or goal != goal_for(module, line, expected[line]):
            sys.exit(f"FAIL {name}: wrong write in {header}")
        found[line] = header
    if found.keys() != expected.keys():
        sys.exit(f"FAIL {name}: missing proof failure at {sorted(expected.keys() - found.keys())}")
    for header in found.values():
        print("error: " + header)


if __name__ == "__main__":
    check(sys.argv[1], int(sys.argv[2]), Path(sys.argv[3]).read_text())
