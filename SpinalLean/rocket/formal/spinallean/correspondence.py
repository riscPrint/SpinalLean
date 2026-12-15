#!/usr/bin/env python3
"""Compare two views of the pinned Rocket ALU. Run only with reviewed tool sources."""

import argparse
import json
import os
import shutil
import sys
from pathlib import Path

from run import HERE, REFERENCE, REQUEST, run, sha256, write_json


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--backend", required=True, type=Path)
    parser.add_argument("--rtl", required=True, type=Path, help="SpinalLean/rtl project")
    parser.add_argument("--out", required=True, type=Path, help="new output directory")
    args = parser.parse_args()
    backend, rtl, out = (p.resolve() for p in (args.backend, args.rtl, args.out))
    contract = rtl.parent / "contracts/rocket-v1.json"
    if sha256(contract) != "c3a197c9ff92f401273e63d2f5f14cfe7926dd5a4cb4c661bfc15c9641e2b46e":
        sys.exit("Expected the frozen Rocket v1 request")
    if (backend / "lean-toolchain").read_text() != (rtl / "lean-toolchain").read_text():
        sys.exit("Lean toolchains differ")
    out.mkdir(parents=True, exist_ok=False)
    run(sys.executable, "-B", HERE / "run.py", "emit", out, "--backend", backend)
    os.chdir(rtl)
    sys.path.insert(0, str(rtl))
    from spinallean_rtl import cli
    from spinallean_rtl.lean import Lean

    lean = Lean()
    manifest = cli.lower(out / "RocketALU.v", rtl / "rocket-v1.binding.json", "RocketRtl", out, contract, "yosys")
    cli.check(out, manifest, lean.timeout)
    emitted = json.loads((out / "provenance.json").read_bytes())
    if (manifest["artifacts"]["rtl"] != REFERENCE or sha256(out / "RocketALU.v") != REFERENCE
            or sha256(out / "RocketALU.lean") != emitted["leanSha256"]):
        sys.exit("Shared artifacts changed")
    for module in ("RocketModel", "RocketCorrespondence"):
        shutil.copyfile(HERE / f"{module}.lean", out / f"{module}.lean")
    for module in ("RocketALU", "RocketModel", "RocketCorrespondence"):
        lean.compile(out / f"{module}.lean")
    claims = {}
    for req in json.loads(contract.read_bytes())["requirements"]:
        name = f"SpinalLean.Cert.{req['id']}.rtlCorrespondence"
        claims[name] = lean.axioms(out, "RocketCorrespondence", name)
    files = ["provenance.json", "manifest.json", "RocketALU.v", "RocketALU.lean",
             "RocketRtl.lean", "RocketModel.lean", "RocketCorrespondence.lean"]
    write_json(out / "comparison.json", {
        "requestId": REQUEST, "scope": "direct model versus independently lowered RTL only",
        "lean": lean.version, "claimAxioms": claims,
        "artifacts": {name: sha256(out / name) for name in files},
        "sailChecked": False, "independentCertificateReplay": False,
    })
    print(f"Checked {len(claims)} correspondence theorems. See {out / 'comparison.json'}")


if __name__ == "__main__":
    main()
