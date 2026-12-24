"""Offline repository checks. No Lean proof is executed by this command."""
from pathlib import Path
import functools
import hashlib
import json
import os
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


@functools.cache
def names(folder):
    return set(os.listdir(folder))


def exists(path):
    """Compare each name exactly, so that a case-insensitive file system also finds the links that fail on Linux."""
    parts = path.relative_to(root).parts
    return path.exists() and all(part in names(root.joinpath(*parts[:i])) for i, part in enumerate(parts))


for folder in (sl, root / "docs"):
    for doc in folder.rglob("*.md"):
        if any(d.startswith(".") or d == "target" for d in doc.relative_to(root).parts):
            continue
        for link in re.findall(r'\]\(([^)]+)\)', doc.read_text()):
            if "://" in link or link.startswith("#"):
                continue
            dest = (doc.parent / link.split("#")[0]).resolve()
            require(dest.is_relative_to(root) and exists(dest), f"{doc}: broken link {link}")

# Check the work contracts on every smoke run.
for command in (["spinallean_tasks.py", "check"], ["test_spinallean_tasks.py"]):
    subprocess.run([sys.executable, "-B", *command], cwd=root / "scripts", check=True)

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
subprocess.run([sys.executable, "-B", "-m", "unittest", "SpinalLean.proposals.rv32.test_rv32",
                "SpinalLean.profiles.rva23.index.test_index",
                "SpinalLean.profiles.rva23.requirements.test_svade",
                "SpinalLean.profiles.rva23.check.test_closure"],
               cwd=root, check=True)
subprocess.run([sys.executable, "-B", "-m", "unittest", "discover"],
               cwd=sl / "profiles/rv64i", check=True)
subprocess.run([sys.executable, "-B", "-m", "SpinalLean.profiles.add.examples"], cwd=root, check=True)
print("Repository checks passed. No proof replayed.")
