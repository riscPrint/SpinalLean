"""Offline repository checks. No Lean proof is executed by this command."""
from pathlib import Path
import hashlib
import json
import re
import subprocess
import sys

root = Path(__file__).resolve().parents[1]
sl = root / "SpinalLean"


def require(value, message):
    if not value:
        raise SystemExit(message)


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


for folder in (sl, root / "docs"):
    for doc in folder.rglob("*.md"):
        if any(d.startswith(".") or d == "target" for d in doc.relative_to(root).parts):
            continue
        for link in re.findall(r'\]\(([^)]+)\)', doc.read_text()):
            if "://" in link or link.startswith("#"):
                continue
            dest = (doc.parent / link.split("#")[0]).resolve()
            require(dest.is_relative_to(root) and dest.exists(), f"{doc}: broken link {link}")

# The task table is the single source for the dependency graph.
tasks = {}
for line in (sl / "WORK.md").read_text().splitlines():
    if not line.startswith("| ") or line.startswith("| ID "):
        continue
    key, deps, area, goal = (part.strip() for part in line.strip("|").split("|"))
    require(key and key not in tasks and area and goal, f"incomplete or duplicate task {key}")
    tasks[key] = [] if deps == "Ready" else deps.split(", ")
require(bool(tasks), "empty task list")
def visit(key, path):
    require(key in tasks and key not in path, f"missing or cyclic task {key}")
    for dep in tasks[key]:
        visit(dep, path | {key})
for key in tasks:
    visit(key, set())
print("Ready:", ", ".join(key for key, deps in tasks.items() if not deps))

contract = digest(sl / "contracts/rocket-v1.json")
require(contract == "c3a197c9ff92f401273e63d2f5f14cfe7926dd5a4cb4c661bfc15c9641e2b46e", "Rocket v1 changed")
frontend = json.loads((sl / "integration/evidence/rocket-rtl.json").read_bytes())["view"]["frontendSha256"]
require(frontend == {p.name: digest(p) for p in (sl / "rtl/spinallean_rtl").glob("*.py")},
        "RTL frontend changed. Review the recipient pins and reproduce the RTL evidence.")
for result, case in (("accepted", "correct"), ("rejected", "mutant")):
    report = json.loads((sl / f"integration/evidence/rocket-{result}.json").read_bytes())
    rtl = sl / f"rocket/formal/spinallean/evidence/{case}/RocketALU.v"
    require(report["contract"]["sha256"] == contract and report["identities"]["rtl"] == digest(rtl), case)
    require(report["accepted"] is (case == "correct") and report["fixture"] is False, case)
    claims = report["obligations"]
    require(len(claims) == 7 and all(c["status"] == "PROVED" for c in claims) == report["accepted"], case)
    if case == "mutant":
        require(any(c["requirement"] == "RV64.ADDW" and c["evidence"] == "rtl-correspondence"
                    and c["status"] != "PROVED" for c in claims), "missing ADDW negative control")

for args in (["-m", "unittest", "discover"], ["check.py", "--top", "Demo", "--lanes", "1",
             "--binding", "example.json", "--manifest", "example.manifest.json"]):
    subprocess.run([sys.executable, "-B", *args], cwd=sl / "rvfi", check=True)
print("Repository checks passed. No proof replayed.")
