"""Join a fresh correspondence run with the Lean 4.36 Sail compatibility build."""
import argparse
import os
from pathlib import Path
import shutil
import subprocess
import sys

from run import HERE, REFERENCE, sha256, write_json


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rtl", type=Path, required=True)
    parser.add_argument("--compat", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    out, rtl, compat = (p.resolve() for p in (args.out, args.rtl, args.compat))
    report = out / "sail.json"
    report.unlink(missing_ok=True)
    proof = out / "sail-proof.ndjson"
    proof.unlink(missing_ok=True)
    build = compat / ".build"
    reference = build / "reference.ndjson"
    if sha256(reference) != "e4b29b644c499c25dce722f26e6a5bc0b5d2f31a83d37916ccdf374cc47298a3":
        sys.exit("Unexpected Sail export")
    if sha256(out / "RocketALU.v") != REFERENCE:
        sys.exit("Unexpected Rocket RTL")
    sys.path.insert(0, str(rtl))
    from spinallean_rtl.lean import Lean

    lean = Lean()
    sail_path = subprocess.check_output(["lake", "env", "printenv", "LEAN_PATH"],
                                        cwd=build / "target", text=True).strip()
    lean.path += os.pathsep + sail_path
    shutil.copyfile(HERE / "RocketSail.lean", out / "RocketSail.lean")
    for module in ("RocketALU", "RocketRtl", "RocketModel", "RocketCorrespondence", "RocketSail"):
        lean.compile(out / f"{module}.lean")
    claims = {}
    for op in ("ADD", "ADDW"):
        for claim in ("sailSemantics", "modelResult", "rtlResult"):
            name = f"SpinalLean.Cert.RV64.{op}.{claim}"
            claims[name] = lean.axioms(out, "RocketSail", name)
    with proof.open("wb") as stream:
        subprocess.run([str(Path(lean.lean).with_name("leanexport")), "RocketSail", "--", *claims],
                       cwd=out, env={**os.environ, "LEAN_PATH": lean.path + os.pathsep + str(out)},
                       stdout=stream, check=True)
    subprocess.run([str(Path(lean.lean).with_name("leanchecker")), "--from-export", proof],
                   cwd=out, check=True)
    write_json(report, {
        "scope": "Rocket ADD and ADDW combinational results against generated Sail",
        "lean": lean.version, "claimAxioms": claims, "independentCertificateReplay": False,
        "artifacts": {p.name: sha256(p) for p in [reference, proof, out / "RocketALU.v",
                                                *sorted(out.glob("Rocket*.lean"))]},
    })
    print(f"Checked {len(claims)} Sail results. See {report}")


if __name__ == "__main__":
    main()
