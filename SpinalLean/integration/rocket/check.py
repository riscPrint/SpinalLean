#!/usr/bin/env python3
"""Check the RTL half of the Rocket request, for the production RTL and the zero-extension mutant.

This test deliberately omits the Sail export, so every report must stay
"not accepted". The script fails if any result differs from the expected one.
"""

from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))

from common import ROOT, RTL, Producer, Toolchain, bind_and_check, drop, names_in, sha256, statuses

CONTRACT = ROOT / "contracts/rocket-v1.json"
PORT_MAP = RTL / "rocket-v1.binding.json"
CLAIMS = {op: f"SpinalLean.Cert.RV64.{op}.rtlCorrespondence" for op in ("ADD", "ADDW")}
PROVED = ("PROVED", None)
MUTANT_SHA = "c904ca80c578e1f34d0bdf5dd94e652041d70bec99ed80cbdc4b943954f04f71"


def expect(condition: bool, message: str) -> None:
    if not condition:
        sys.exit(f"FAIL, not true: {message}")
    print(f"ok: {message}")


def read_inputs(evidence: Path, generated: Path) -> dict:
    """The RTL, its elaboration record and the generated model must come from one elaboration."""
    contract = json.loads(CONTRACT.read_text())
    provenance = json.loads((evidence / "provenance.json").read_text())
    expect(provenance["requestId"] == contract["id"]
           and provenance["hardwareRevision"] == contract["source"]["revision"], "the fixture has the pinned source")
    cases = {}
    for case in ("correct", "mutant"):
        record = json.loads((evidence / case / "elaboration.json").read_text())
        rtl = evidence / case / "RocketALU.v"
        expect(sha256(rtl) == record["rtl"]["sha256"], f"{case} RTL matches its elaboration record")
        cases[case] = {"rtl": rtl, "parameters": record["parameters"]}
    expect(sha256(cases["mutant"]["rtl"]) == MUTANT_SHA, "pinned zero-extension mutant")
    source = json.loads((generated / "provenance.json").read_text())
    top = json.loads((generated / "elaboration.json").read_text())
    expect(source["requestId"] == contract["id"]
           and source["hardwareRevision"] == contract["source"]["revision"]
           and source["hardwareTree"] == "26863e1fa50db027b2f8169ba0bedf09b1221921"
           and source["aluSource"]["sha256"] == "cdd66f128b4cb234c31972e98c88998521571f2ff45d99a70bab8029db26834e"
           and top["class"] == contract["source"]["class"]
           and top["parameters"] == cases["correct"]["parameters"], "recipient hardware provenance")
    for key, filename in (("elaborationSha256", "elaboration.json"),
                          ("backendManifestSha256", "RocketALU.spinallean.json"),
                          ("rtlSha256", "RocketALU.v"), ("leanSha256", "RocketALU.lean")):
        expect(source[key] == sha256(generated / filename), f"recipient provenance for {filename}")
    data = json.loads((generated / "RocketALU.spinallean.json").read_text())
    expect(data["status"] == "GENERATED" and data["lean"]["sha256"] == sha256(generated / "RocketALU.lean")
           and data["rtl"]["sha256"] == sha256(cases["correct"]["rtl"]),
           "the generated model and the production RTL have one elaboration")
    return cases


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--evidence", required=True, type=Path, help="formal/spinallean/evidence of the core fixture")
    parser.add_argument("--core", required=True, type=Path, help="directory with RocketModel.lean and RocketCorrespondence.lean")
    parser.add_argument("--generated", required=True, type=Path, help="directory with RocketALU.lean and its manifest")
    parser.add_argument("--out", required=True, type=Path, help="new disposable directory")
    parser.add_argument("--record", type=Path, help="write the summary to this file")
    args = parser.parse_args()
    out = args.out.resolve()
    out.mkdir(parents=True)
    cases = read_inputs(args.evidence.resolve(), args.generated.resolve())
    toolchain = Toolchain()

    def produce(case: str, proof: Path) -> tuple[Path, Path]:
        producer = Producer(toolchain, out / f"producer-{case}")
        producer.view(cases[case]["rtl"], PORT_MAP, CONTRACT, "RocketRtl")
        for source in (args.generated / "RocketALU.lean", args.core / "RocketModel.lean", proof):
            producer.compile(source.stem, source.read_text())
        return (producer.export("RocketModel", ["SpinalLean.rocketOut"]),
                producer.export(proof.stem, list(CLAIMS.values())))

    reports, summary = {}, {}

    def check(name: str, case: str, model: Path, proof: Path, **options) -> dict:
        started = time.monotonic()
        report = bind_and_check(toolchain, out / name, contract=CONTRACT, rtl=cases[case]["rtl"], top="RocketALU",
                                model=model, proof=proof, parameters=cases[case]["parameters"], **options)
        seconds = round(time.monotonic() - started, 1)
        (out / name / "report.json").write_text(json.dumps(report, indent=2) + "\n")
        reports[name], got = report, statuses(report)
        # No run may close a claim that needs Sail.
        expect(not report["accepted"] and not report["fixture"], f"{name}: not accepted")
        for op in CLAIMS:
            expect(got[f"RV64.{op}", "sail-semantics"] == ("UNKNOWN", "REFERENCE_MISSING")
                   and got[f"RV64.{op}", "model-result"] == ("UNKNOWN", "REFERENCE_MISSING"), f"{name}: {op} Sail evidence is open")
        expect(got["*", "independent-replay"] == ("UNKNOWN", None), f"{name}: the composition is open")
        summary[name] = {
            "rtl": case, "rtlSha256": report["identities"]["rtl"],
            "rtlCorrespondence": {op: got[f"RV64.{op}", "rtl-correspondence"] for op in CLAIMS},
            "rejections": sorted({r["code"] for r in report["rejections"]}), "accepted": report["accepted"]}
        print(f"   {name}: {seconds} s")
        return summary[name]

    model, proof = produce("correct", args.core / "RocketCorrespondence.lean")
    mutant_model, hidden = produce("mutant", HERE / "RocketMutant.lean")
    expect(sha256(model) == sha256(mutant_model), "both cases use one model export")

    got = check("correct", "correct", model, proof)
    expect(got["rejections"] == [] and got["rtlCorrespondence"] == {"ADD": PROVED, "ADDW": PROVED},
           "correct: the production RTL equals the generated model for ADD and ADDW")

    got = check("mutant-old-package", "mutant", model, proof)
    expect(got["rejections"] == ["REDEFINED"] and got["rtlCorrespondence"]["ADDW"] == ("UNKNOWN", "KERNEL_REJECTED"),
           "mutant: a package with the view of the production RTL is refused")

    # Without its own view, the old proof refers to the checker's view of the mutant.
    stripped = drop(proof, names_in(proof, "RocketRtl") | {"SpinalLean.rtlOut"}, out / "stripped.ndjson")
    got = check("correct-checker-view", "correct", model, stripped)
    expect(got["rejections"] == [] and got["rtlCorrespondence"] == {"ADD": PROVED, "ADDW": PROVED},
           "correct: the proof also holds for the checker's own view")
    got = check("mutant-checker-view", "mutant", model, stripped)
    expect(got["rejections"] == ["KERNEL_REJECTED"] and got["rtlCorrespondence"]["ADDW"] == ("UNKNOWN", "KERNEL_REJECTED"),
           "mutant: the kernel refuses the old ADDW proof")

    got = check("mutant-restricted-domain", "mutant", model, hidden)
    expect(got["rejections"] == [] and got["rtlCorrespondence"] == {"ADD": PROVED, "ADDW": ("UNKNOWN", "CLAIM_MISMATCH")},
           "mutant: a claim without the defective operands is refused")

    if args.record:
        view = reports["correct"]["rtlView"]
        args.record.write_text(json.dumps({
            "scope": "RTL correspondence of the Rocket request. No Sail evidence. Not a certificate.",
            "contractSha256": sha256(CONTRACT), "lean": reports["correct"]["lean"],
            "inputs": {"generatedModel": sha256(args.generated / "RocketALU.lean"),
                       "modelAdapter": sha256(args.core / "RocketModel.lean"),
                       "proof": sha256(args.core / "RocketCorrespondence.lean"),
                       "mutantProof": sha256(HERE / "RocketMutant.lean")},
            "view": {**view, "mutantNetlistSha256": reports["mutant-checker-view"]["rtlView"]["netlistSha256"]},
            "runs": summary}, indent=2) + "\n")
    print("All results are as expected. The RTL-only package stays open without Sail evidence.")


if __name__ == "__main__":
    main()
