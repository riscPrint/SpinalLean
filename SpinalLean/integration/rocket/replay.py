#!/usr/bin/env python3
"""Replay a complete Rocket v1 proof against independently supplied inputs."""
import argparse
import json
from pathlib import Path

from check import CONTRACT, PROVED, expect, read_inputs
from common import BINARY, Producer, Toolchain, bind_and_check, sha256, statuses

# Freeze the model and adapter separately from the proof producer.
PINS = {
    "RocketALU.lean": "1799df1a79218d3ab6b8dd66018a6e69fad14d7770e109d82a8f1a986c6664f4",
    "RocketModel.lean": "8c8792b5d4704f5c5430fc17339fd39a8eb79e5ad6a5defb377498ff8f288e19",
    "RocketALU.v": "3e7ebffd687e767a9dca5b6debe801ba7effb47c6d5c9b1ab5ed86c0c1f4819b",
}

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("generated", "evidence", "reference", "proof", "out"):
        parser.add_argument("--" + name, required=True, type=Path)
    parser.add_argument("--deny-network", action="store_true", help="macOS sandbox for the checker and its children")
    args = parser.parse_args()
    out = args.out.resolve()
    out.mkdir(parents=True)
    cases = read_inputs(args.evidence.resolve(), args.generated.resolve())
    for name, digest in PINS.items():
        expect(sha256(args.generated / name) == digest, f"recipient pin for {name}")
    expect(sha256(cases["correct"]["rtl"]) == PINS["RocketALU.v"], "recipient RTL and elaboration agree")
    tools = Toolchain()
    (out / "execution.json").write_text(json.dumps({
        "checkerSha256": sha256(BINARY), "denyNetworkRequested": args.deny_network,
        "generatedProvenanceSha256": sha256(args.generated / "provenance.json"),
        "proofSha256": sha256(args.proof), "referenceSha256": sha256(args.reference),
    }, indent=2) + "\n")
    local = Producer(tools, out / "recipient-model")
    for stem in ("RocketALU", "RocketModel"):
        local.compile(stem, (args.generated / (stem + ".lean")).read_text())
    model = local.export("RocketModel", ["SpinalLean.rocketOut"])
    prefix = ("/usr/bin/sandbox-exec", "-p", "(version 1)(allow default)(deny network*)") if args.deny_network else ()
    required = {(f"RV64.{op}", claim): PROVED for op in ("ADD", "ADDW")
                for claim in ("sail-semantics", "model-result", "rtl-correspondence")}
    required["*", "independent-replay"] = PROVED
    for case, inputs in cases.items():
        report = bind_and_check(tools, out / case, contract=CONTRACT, rtl=inputs["rtl"], top="RocketALU",
                                model=model, reference=args.reference, proof=args.proof,
                                parameters=inputs["parameters"], prefix=prefix)
        (out / case / "report.json").write_text(json.dumps(report, indent=2) + "\n")
        expect(report["fixture"] is False and report["contract"]["sha256"] == sha256(CONTRACT),
               f"{case} uses the production contract")
        if case == "correct":
            expect(report["accepted"] and statuses(report) == required and not report["rejections"],
                   "all seven obligations proved")
        else:
            expect(not report["accepted"] and report["rtlView"]["netlistSha256"]
                   and statuses(report)["RV64.ADD", "rtl-correspondence"] == PROVED
                   and statuses(report)["RV64.ADDW", "rtl-correspondence"] == ("UNKNOWN", "KERNEL_REJECTED")
                   and any(r["code"] == "REDEFINED" for r in report["rejections"]),
                   "the same proof with an updated binding fails on the zero-extension mutant")


if __name__ == "__main__":
    main()
