"""Check the BO1 pin, netlist evidence and claim record. This command cannot issue a proof.

bo1.py [RECORD]               check a record (default record.json) against the stored pin and evidence
bo1.py static ARCHIVE         check the quoted source lines in an extracted BOOM archive
bo1.py collect OUT EMITTER    condense one survey run. EMITTER is the Git tree of the emitter sources
"""
import hashlib
import json
from pathlib import Path
import sys

here = Path(__file__).resolve().parent
root = here.parents[2]
sys.path.insert(0, str(root / "SpinalLean/rvfi"))
from check import WIDTHS  # noqa: E402  the reviewed RV64 field list


def load(path):
    return json.loads(Path(path).read_bytes())


def require(value, message):
    if not value:
        raise ValueError(message)


def static(pin, archive):
    for s in pin["static"]:
        lines = (Path(archive) / s["file"]).read_text().splitlines()
        require(len(lines) >= s["line"] and lines[s["line"] - 1].strip() == s["text"],
                f"{s['file']}:{s['line']} differs: {s['claim']}")


def collect(pin, out, emitter):
    """Keep the survey. Condense the refusals, which number one entry per distinct source and signal."""
    survey = load(Path(out) / "survey.json")
    data = (Path(out) / f"{pin['top']}.spinallean.json").read_bytes()
    manifest = json.loads(data)
    problems = manifest.get("unsupported", [])
    require(manifest["status"] == survey["result"] and len(problems) == survey["problems"]
            and manifest["top"] == survey["top"], "the manifest and the survey disagree")
    kinds = {}
    for p in problems:
        entry = kinds.setdefault(p["construct"], {"construct": p["construct"], "count": 0, "first": place(p)})
        entry["count"] += 1
    return {"schema": "spinallean.bo1.evidence.v1", "commit": pin["commit"], "emitterTree": emitter, "tool": manifest["tool"],
            "manifest": {"schema": manifest["schema"], "status": manifest["status"], "sha256": hashlib.sha256(data).hexdigest()},
            "firstRefusal": problems[0] if problems else None, "refusals": list(kinds.values()), **survey}


def place(problem):
    frame = problem["source"][0] if problem["source"] else None
    return {"where": problem["where"], "detail": problem["detail"],
            "source": f"{frame['file']}:{frame['line']}" if frame else None}


def render(evidence):
    """One list entry per line, for reviewable diffs."""
    def value(v):
        if isinstance(v, list) and v:
            return "[\n" + ",\n".join("    " + json.dumps(x) for x in v) + "\n  ]"
        return json.dumps(v)
    return "{\n" + ",\n".join(f"  {json.dumps(k)}: {value(v)}" for k, v in evidence.items()) + "\n}\n"


def check_evidence(pin, e):
    require(e["schema"] == "spinallean.bo1.evidence.v1" and e["commit"] == pin["commit"] and e["top"] == pin["top"]
            and e["tool"]["spinalhdl"] == pin["spinalhdl"] and e["elaborations"] == 1, "the evidence is not for the pin")
    require(e["manifest"]["status"] == e["result"] == "UNSUPPORTED" and e["problems"] == sum(r["count"] for r in e["refusals"]) > 0
            and e["refusals"][0]["first"] == place(e["firstRefusal"])
            and e["refusals"][0]["construct"] == e["firstRefusal"]["construct"], "inconsistent refusal")
    ports = {p["rtl"]: p for p in e["ports"]}
    require(len(ports) == len(e["ports"]), "repeated top port")
    domains = e["clockDomains"]
    require(domains and {d["clock"] for d in domains} <= ports.keys(), "a clock does not reach a top port")
    require(e["clockUse"]["clocks"] == sorted({d["clock"] for d in domains}) and not e["clockUse"]["readsAsData"],
            "logic reads a clock")
    for m in e["memories"]:
        for p in m["ports"]:
            require("clock" not in p or p["clock"] in ports, f"{m['component']}/{m['name']}: unknown clock")
    lanes = e["retirement"]
    require(len(lanes) == e["parameters"]["core"]["decodeWidth"], "lane count differs from the retirement width")
    expected, seen = {**WIDTHS, "mem_fault": 1}, set()
    for i, lane in enumerate(lanes):
        require({f["field"]: f["width"] for f in lane} == expected and len(lane) == len(expected), f"lane {i}: unexpected fields")
        for f in lane:
            require(f["rtl"] not in seen and ports.get(f["rtl"]) == {k: f[k] for k in ("rtl", "direction", "width")}
                    and f["direction"] == "out", f"lane {i} {f['field']}: not a distinct top output")
            seen.add(f["rtl"])


def check_record(pin, e, record):
    require(set(record) == {"schema", "commit", "top", "result", "processorCoverage"}
            and record["schema"] == "spinallean.bo1.record.v1", "unexpected record keys or schema")
    require(record["commit"] == pin["commit"] and record["top"] == pin["top"], "the record names another target")
    require(record["result"] == e["result"], "the record changes the observed result")
    rocket = root / "SpinalLean/contracts/rocket-v1.json"
    for claim in record["processorCoverage"]:
        report = load(root / claim["report"])
        # The contract digest decides the scope. A renamed top or file does not.
        if report.get("contract", {}).get("sha256") == hashlib.sha256(rocket.read_bytes()).hexdigest():
            scope = load(rocket)["scope"]
            raise ValueError(f"{claim['requirement']}: component evidence under scope {scope} for standalone "
                             f"{report['observed']['top']} is not processor coverage of {pin['top']}")
        raise ValueError(f"{claim['requirement']}: no approved processor contract covers {pin['top']}")


def main(args):
    pin = load(here / "pin.json")
    if args[:1] == ["static"]:
        static(pin, args[1])
        print(f"{len(pin['static'])} source lines match")
    elif args[:1] == ["collect"]:
        evidence = collect(pin, args[1], args[2])
        check_evidence(pin, evidence)
        sys.stdout.write(render(evidence))
    else:
        evidence = load(here / "evidence.json")
        check_evidence(pin, evidence)
        check_record(pin, evidence, load(args[0] if args else here / "record.json"))
        print(json.dumps({"status": evidence["result"], "accepted": False, "processorCoverage": [], "top": pin["top"]}))


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except (ValueError, KeyError, OSError) as exc:
        sys.exit(f"BO1: {exc}")
