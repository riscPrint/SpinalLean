"""Prove the SUB and SUBW rtlCorrespondence goals of spinallean.rocket.sub.v2 (S1b).

The inputs are the S1 pins, the stored production RTL, a generated model from one checked elaboration
and the lost-borrow RTL in this directory. Each run checks the physical port map digest, then lowers
the RTL again with the pinned frontend. It accepts no netlist, lowered Lean file or verdict from
elsewhere.
"""

import argparse
import json
import re
import shutil
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
SL = HERE.parents[2]
S1 = SL / "proposals/sub-v2"
ROCKET = SL / "rocket/formal/spinallean"
EVIDENCE = ROCKET / "evidence"
sys.path[:0] = [str(S1), str(SL / "rtl/tests"), str(SL / "rtl"), str(HERE.parent / "faults")]
import examples
import faults
import support
from faults import MODULE, OUT, PINS_SHA, SEMANTICS, digest, relative
from spinallean_rtl import cli
from spinallean_rtl.errors import Reject, invalid
from spinallean_rtl.lean import Lean

REQUEST = S1 / "request.json"
BINDING = SL / "rtl/rocket-v1.binding.json"
GOALS = S1 / "goals.txt"
ADAPTER = ROCKET / "RocketModel.lean"

# Stored RTL and its pinned Yosys netlist. A name never comes from the candidate.
PAIRS = {
    "production": faults.PAIRS["production"],
    "lost-borrow": ("4843b70a276a2077294d7515a900e4bc7c586b8173b1fde3f6942bebd7e7f8c2",
                    "0cd1c8bdfbab2a2d5dedf7980129978e100cef38d4a5d023219541cbdeb5b7aa"),
}
RTL = {
    "production": EVIDENCE / "correct/RocketALU.v",
    "lost-borrow": HERE / "lost-borrow/RocketALU.v",
}
# The one production line that adds across bit 32, and its replacement with two independent words.
ADDER = b"  assign io_adder_out = (_zz_io_adder_out + _zz_io_adder_out_1);\n"
SPLIT = (b"  assign io_adder_out = {((io_in1[63 : 32] + in2_inv[63 : 32]) + _zz_io_adder_out_1[31 : 0]),"
         b"((io_in1[31 : 0] + in2_inv[31 : 0]) + _zz_io_adder_out_1[31 : 0])};\n")
CLAIMS = {r["id"]: f"SpinalLean.Cert.{r['id']}.rtlCorrespondence" for r in examples.REQUEST["requirements"]}
PROOF = "SubCorrespondence"
STEPS = "SubModelSteps"
LOST = "SubLostBorrow"
LOST_THEOREMS = ["sub", "sub_refuted", "subw"]
BORROW = (0x100000000, 1)


def inputs():
    """Check every S1 pin, including the physical port map, before any lowering."""
    if digest(S1 / "pins.json") != PINS_SHA:
        raise invalid("input.pins", "the S1 pin list changed")
    if digest(BINDING) != examples.PINS["fileSha256"]["rtl/rocket-v1.binding.json"]:
        raise invalid("input.map", "the physical port map is not the S1 map")
    examples.check_inputs(None)


def lose_borrow(rtl):
    """Replace the 64-bit adder by two 32-bit adders. Each word gets the carry-in of io_fn[3]."""
    if rtl.count(ADDER) != 1:
        raise invalid("borrow.source", "expected the production adder line once")
    return rtl.replace(ADDER, SPLIT)


def check_label(name, rtl, netlist):
    """Both digests must belong to the named target."""
    owner = [{pair[k]: n for n, pair in PAIRS.items()}.get(d, "unknown") for k, d in enumerate((rtl, netlist))]
    if owner != [name, name]:
        raise invalid("rtl.label", f"expected {name}, found {owner[0]} RTL and {owner[1]} netlist")


def lower(name, directory, rtl=None):
    """Check the map digest, lower fresh bytes, then check both digests against the name."""
    inputs()
    rtl = RTL[name].read_bytes() if rtl is None else rtl
    directory.mkdir(parents=True, exist_ok=True)
    (directory / "rtl.v").write_bytes(rtl)
    manifest = cli.lower(directory / "rtl.v", BINDING, MODULE, directory, REQUEST, "yosys")
    check_label(name, manifest["artifacts"]["rtl"], digest(directory / "netlist.json"))
    check_frontend(manifest)
    return support.Design(directory, json.loads(BINDING.read_bytes()), manifest)


def check_frontend(manifest):
    view = examples.REPORT["rtlView"]
    frontend = {p.name: digest(p) for p in (SL / "rtl/spinallean_rtl").glob("*.py")}
    if (manifest["yosys"] != view["yosys"] or frontend != view["frontendSha256"]
            or digest(SEMANTICS) != view["semanticsSha256"]):
        raise invalid("input.frontend", "the RTL frontend differs from the version pinned by S1")


def prove(design, lean):
    """Kernel-check the netlist correspondence, run the audit and the statement probe."""
    design.manifest = cli.check(design.directory, design.manifest, lean.timeout)
    return design


def check_generated(generated):
    """The model and the production RTL must come from one elaboration of the pinned source."""
    lean_file = generated / "RocketALU.lean"
    want = examples.PINS["recordedSha256"]["RocketALU.lean"]
    if digest(lean_file) != want:
        raise invalid("model.pin", f"RocketALU.lean is not the recorded model {want[:12]}")
    record = json.loads((generated / "provenance.json").read_bytes())
    elaboration = json.loads((generated / "elaboration.json").read_bytes())
    stored = json.loads((EVIDENCE / "correct/elaboration.json").read_bytes())
    backend = json.loads((generated / "RocketALU.spinallean.json").read_bytes())
    source = examples.REQUEST["source"]
    checks = {
        "revision": record["hardwareRevision"] == source["revision"],
        "class": elaboration["class"] == source["class"],
        "parameters": elaboration["parameters"] == stored["parameters"],
        "ports": elaboration["ports"] == stored["ports"],
        "rtl": (digest(generated / "RocketALU.v") == record["rtlSha256"] == backend["rtl"]["sha256"]
                == PAIRS["production"][0]),
        "lean": record["leanSha256"] == backend["lean"]["sha256"] == want,
        "status": backend["status"] == "GENERATED",
        "elaboration": record["elaborationSha256"] == digest(generated / "elaboration.json"),
    }
    failed = [k for k, ok in checks.items() if not ok]
    if failed:
        raise invalid("model.elaboration", f"the generated model fails: {', '.join(failed)}")
    return {"RocketALU.lean": want, "elaborationSha256": record["elaborationSha256"],
            "backendManifestSha256": digest(generated / "RocketALU.spinallean.json")}


def model(generated, directory, lean):
    """Compile the pinned model, adapter and model steps once. Later compiles find them on the path."""
    identity = check_generated(generated)
    directory.mkdir(parents=True, exist_ok=True)
    for source in (generated / "RocketALU.lean", ADAPTER, HERE / f"{STEPS}.lean"):
        shutil.copyfile(source, directory / source.name)
        lean.compile(directory / source.name)
    lean.path += f":{directory}"
    return {**identity, "RocketModel.lean": digest(ADAPTER), f"{STEPS}.lean": digest(HERE / f"{STEPS}.lean")}


def statement_probe(goals):
    """Lean source that elaborates each required type from goals.txt and compares it with the theorem."""
    lines = [g.split(" : ", 1) for g in goals.splitlines() if ".rtlCorrespondence : " in g]
    if [name for name, _ in lines] != list(CLAIMS.values()):
        raise invalid("input.goals", "goals.txt does not list the two rtlCorrespondence goals")
    probe = [f"import {PROOF}", "open Lean Meta"]
    probe += [f"def probe{k} : Prop := {goal}" for k, (_, goal) in enumerate(lines)]
    pairs = ", ".join(f"(`probe{k}, `{name})" for k, (name, _) in enumerate(lines))
    probe += [
        "run_meta do",
        "  let env ← getEnv",
        f"  for (p, t) in [{pairs}] do",
        "    let some (.defnInfo a) := env.find? p | throwError \"missing probe\"",
        "    let some (.thmInfo b) := env.find? t | throwError m!\"statement.missing: {t} is not a theorem\"",
        "    unless a.value == b.type do throwError m!\"statement.type: {t}\"",
        "  let some (.defnInfo d) := env.find? `SpinalLean.rtlOut | throwError \"rtl.shared: rtlOut is not a definition\"",
        f"  unless d.value == .const `{MODULE}.out [] do",
        f"    throwError m!\"rtl.shared: rtlOut is {{d.value}}, not {MODULE}.out\"",
        "",
    ]
    return "\n".join(probe)


def correspond(design, lean, source=None):
    """Compile the two correspondence theorems against this lowering. Check types, definition and axioms."""
    target = design.directory / f"{PROOF}.lean"
    target.write_text((HERE / target.name).read_text() if source is None else source)
    lean.compile(target)
    probe = design.directory / "StatementProbe.lean"
    probe.write_text(statement_probe(GOALS.read_text()))
    try:
        lean._lean([probe.name], design.directory)
    except Reject as e:
        found = re.search(r"(statement\.type|statement\.missing|rtl\.shared)[^\n]*", e.message)
        raise invalid(found.group(1) if found else "statement.failed", found.group(0) if found else e.message) from e
    finally:
        probe.unlink()
    return {r: lean.axioms(design.directory, PROOF, name) for r, name in CLAIMS.items()}


def lost_borrow(design, lean):
    """Compile the lost-borrow results against this lowering."""
    target = design.directory / f"{LOST}.lean"
    target.write_bytes((HERE / target.name).read_bytes())
    lean.compile(target)
    return {t: lean.axioms(design.directory, LOST, f"SpinalLean.SubRtl.LostBorrow.{t}") for t in LOST_THEOREMS}


def expected(name, requirement, a, b, want):
    """The table value, or the lost-borrow value: each word subtracted alone."""
    if name == "lost-borrow" and requirement == "RV64.SUB":
        word = lambda x, k: (x >> (32 * k)) & 0xffffffff
        return (((word(a, 1) - word(b, 1)) & 0xffffffff) << 32) | ((word(a, 0) - word(b, 0)) & 0xffffffff)
    return want


def check_operands(name, results):
    """Every table row must give the expected value. Return the rows where the target differs from the table."""
    differ = []
    for (requirement, (fn, dw, a, b), want), got in zip(faults.vectors(), results, strict=True):
        if got != expected(name, requirement, a, b, want):
            raise invalid("rtl.operands", f"{name} gives {got:#018x} for {requirement} at ({a:#x}, {b:#x})")
        if got != want:
            differ.append({"requirement": requirement, "fn": fn, "dw": dw, "in1": f"{a:#018x}", "in2": f"{b:#018x}",
                           "expected": f"{want:#018x}", "actual": f"{got:#018x}"})
    if name == "lost-borrow" and not any((int(d["in1"], 16), int(d["in2"], 16)) == BORROW for d in differ):
        raise invalid("rtl.operands", "the borrow pair does not separate the lost-borrow RTL")
    return differ


def check_rejected(message, source, theorems, reasons=None):
    """Lean must fail in exactly these theorems, for a proof reason and not a resource limit.

    `reasons` maps a theorem to the start of the error text that it must report.
    """
    if re.search(r"timeout|maxRecDepth|maximum recursion|unknown (identifier|constant)|unknown module", message):
        raise invalid("lean.reason", f"the failure is not a proof failure: {message[-400:]}")
    starts = [(i, m.group(1)) for i, line in enumerate(source.splitlines(), 1)
              if (m := re.match(r"theorem (\S+)", line))]
    found = {}
    for number, text in re.findall(r"\.lean:(\d+):\d+: error: ([^\n]*)", message):
        owner = [name for start, name in starts if start <= int(number)]
        found.setdefault(owner[-1] if owner else None, []).append(text)
    if set(found) != set(theorems):
        raise invalid("lean.reason", f"expected failures in {sorted(theorems)}, found {sorted(map(str, found))}")
    for theorem, reason in (reasons or {}).items():
        if not any(text.startswith(reason) for text in found[theorem]):
            raise invalid("lean.reason", f"{theorem} failed with {found[theorem]}, not {reason}")


def derivation():
    production = {"path": relative(RTL["production"]), "sha256": PAIRS["production"][0]}
    return {"input": production, "elaborated": False,
            "change": "split io_adder_out into two 32-bit adders that each take the carry-in io_fn[3]",
            "line": {"removed": ADDER.decode().strip(), "added": SPLIT.decode().strip()}}


def record(name, design, identity, operands, axioms, lost=None):
    artifacts, view = design.manifest["artifacts"], examples.REPORT["rtlView"]
    data = {
        "schema": "spinallean.rtl-correspondence.v2",
        "requestId": examples.REQUEST["id"],
        "requestSha256": artifacts["contract"],
        "pinsSha256": PINS_SHA,
        "target": name,
        "source": examples.REQUEST["source"],
        "rtl": {"path": relative(RTL[name]), "top": design.manifest["top"], "sha256": artifacts["rtl"]},
        "netlistSha256": artifacts["netlist"],
        "loweredLeanSha256": artifacts["lean"],
        "portMapSha256": artifacts["binding"],
        "semanticsSha256": view["semanticsSha256"],
        "frontendSha256": view["frontendSha256"],
        "yosys": design.manifest["yosys"],
        "model": identity,
        "operands": operands,
        "lean": {"version": design.manifest["lean"]["version"],
                 "proofSha256": {f"{PROOF}.lean": digest(HERE / f"{PROOF}.lean")}},
    }
    if name == "production":
        data["proved"] = {CLAIMS[r]: a for r, a in axioms.items()}
    else:
        data["derivation"] = derivation()
        data["use"] = "negative control only"
        data["lean"]["proofSha256"][f"{LOST}.lean"] = digest(HERE / f"{LOST}.lean")
        data["rejected"] = {CLAIMS["RV64.SUB"]: axioms, "refutedBy": "SpinalLean.SubRtl.LostBorrow.sub_refuted"}
        data["preserved"] = {CLAIMS["RV64.SUBW"]: "SpinalLean.SubRtl.LostBorrow.subw"}
        data["lostBorrow"] = lost
    return data


def check_record(name, stored, fresh):
    """Compare a stored record with the fresh one. Report a wrong target before any other change."""
    if (stored.get("schema"), stored.get("requestId")) != (fresh["schema"], fresh["requestId"]):
        raise invalid("record.request", "the record does not belong to the v2 request")
    check_label(name, stored["rtl"]["sha256"], stored["netlistSha256"])
    changed = sorted(k for k in stored.keys() | fresh.keys() if stored.get(k) != fresh.get(k))
    if changed:
        raise invalid("record.stale", f"{name} differs from the fresh run in {', '.join(changed)}")


def run(work, lean, generated):
    """Prove production, reject the lost borrow for SUB and keep it for SUBW. Return a fresh record of each."""
    if lose_borrow(RTL["production"].read_bytes()) != RTL["lost-borrow"].read_bytes():
        raise invalid("borrow.stale", "the stored lost-borrow RTL differs from a fresh split")
    identity = model(generated, work / "model", lean)
    records = {}
    for name in PAIRS:
        design = prove(lower(name, work / name), lean)
        operands = check_operands(name, faults.evaluate(design, lean))
        if name == "production":
            records[name] = record(name, design, identity, operands, correspond(design, lean))
        else:
            source = (HERE / f"{PROOF}.lean").read_text()
            try:
                correspond(design, lean)
            except Reject as e:
                if e.code != "lean.failed":
                    raise
                # SUB is false here (sub_refuted). The SUBW script fits only the production netlist;
                # SubLostBorrow.subw proves the SUBW correspondence for this lowering.
                sub, subw = (c.removeprefix("SpinalLean.") for c in CLAIMS.values())
                check_rejected(e.message, source, [sub, subw], {sub: "unsolved goals"})
                rejected = "KERNEL_REJECTED"
            else:
                raise invalid("rtl.accepted", "the faulty SUB was accepted")
            records[name] = record(name, design, identity, operands, rejected, lost_borrow(design, lean))
        print(f"{name}: rtl {PAIRS[name][0][:12]}, netlist {PAIRS[name][1][:12]}, "
              f"{len(faults.vectors())} table rows, {len(operands)} rows differ")
        for o in operands:
            print(f"  {o['requirement']} at ({o['in1']}, {o['in2']}): got {o['actual']}, table {o['expected']}")
    return records


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--generated", type=Path, required=True,
                        help="output of run.py emit --backend: RocketALU.lean and its records")
    parser.add_argument("--write", action="store_true", help="replace the lost-borrow RTL and both records")
    args = parser.parse_args()
    if args.write:
        RTL["lost-borrow"].parent.mkdir(exist_ok=True)
        RTL["lost-borrow"].write_bytes(lose_borrow(RTL["production"].read_bytes()))
    with tempfile.TemporaryDirectory(prefix="spinallean-s1b-") as work:
        records = run(Path(work), Lean(), args.generated.resolve())
    for name, fresh in records.items():
        target = HERE / ("correspondence.json" if name == "production" else f"{name}/record.json")
        if args.write:
            target.write_text(json.dumps(fresh, indent=2) + "\n")
        check_record(name, json.loads(target.read_bytes()), fresh)
    print("SUB and SUBW correspond on the production RTL. The lost borrow breaks SUB only.")


if __name__ == "__main__":
    try:
        main()
    except Reject as e:
        sys.exit(f"{e.code}: {e}")
