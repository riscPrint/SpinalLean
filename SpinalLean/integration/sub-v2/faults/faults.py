"""Build and check the two negative RTL targets of spinallean.rocket.sub.v2.

The inputs are the stored production RTL, the stored zero-extension RTL, the S1 request and the S1
pins. Each run lowers the RTL again. It accepts no netlist, digest or verdict from elsewhere.
"""

import argparse
import json
import re
import sys
import tempfile
from hashlib import sha256
from pathlib import Path

HERE = Path(__file__).resolve().parent
SL = HERE.parents[2]
S1 = SL / "proposals/sub-v2"
EVIDENCE = SL / "rocket/formal/spinallean/evidence"
sys.path[:0] = [str(S1), str(SL / "rtl/tests"), str(SL / "rtl")]
import examples
import support
from spinallean_rtl import cli
from spinallean_rtl.errors import Reject, invalid
from spinallean_rtl.lean import Lean

REQUEST = S1 / "request.json"
BINDING = SL / "rtl/rocket-v1.binding.json"
PINS_SHA = "5e36fed43d515bc03186693428216a4e459e50073f4e278fe757ca98d2e4c34d"
# The v1 report records the compiled module, so check the file that Lean loads.
SEMANTICS = SL / "rtl/.lake/build/lib/lean/SpinalLeanRtl/Semantics.olean"
MODULE = "RocketRtl"
OUT = "io_out"

# Stored RTL and its pinned Yosys netlist. A name never comes from the candidate.
PAIRS = {
    "production": ("3e7ebffd687e767a9dca5b6debe801ba7effb47c6d5c9b1ab5ed86c0c1f4819b",
                   "f2d666066eea675c7c4d097341525798573722cea5187ea2ee6f68ebea47608d"),
    "input-swap": ("81d82b80a37540f3a3305a05e7facb7855fe60054ad0e0f0771d32dbe906cd2e",
                   "2be81490caf94ada926a3f6e5de699b1420a0c6fb2dd6c4d420dd7d2c03ab7a7"),
    "zero-extension": ("c904ca80c578e1f34d0bdf5dd94e652041d70bec99ed80cbdc4b943954f04f71",
                       "8c58ac7f23198306a24c5c15dd124ed24c1043302e95ee1e005d2b5850e95104"),
}
RTL = {
    "production": EVIDENCE / "correct/RocketALU.v",
    "input-swap": HERE / "input-swap/RocketALU.v",
    "zero-extension": EVIDENCE / "mutant/RocketALU.v",
}
# Lean file, requirement and wrong io_out at the S1 fault operands in1 = 0, in2 = 1.
FAULTS = {
    "input-swap": ("InputSwap", {"RV64.SUB": 1, "RV64.SUBW": 1}),
    "zero-extension": ("ZeroExtension", {"RV64.SUBW": 0xffffffff}),
}
OPERANDS = (0, 1)
THEOREMS = {
    "input-swap": ["sub", "subw", "sub_refuted", "subw_refuted"],
    "zero-extension": ["sub", "subw", "subw_refuted"],
}


def digest(path):
    return sha256(Path(path).read_bytes()).hexdigest()


def relative(path):
    return str(Path(path).relative_to(SL))


def inputs():
    """Check every S1 pin, including the physical port map, before any lowering."""
    if digest(S1 / "pins.json") != PINS_SHA:
        raise invalid("input.pins", "the S1 pin list changed")
    if digest(BINDING) != examples.PINS["fileSha256"]["rtl/rocket-v1.binding.json"]:
        raise invalid("input.map", "the physical port map is not the S1 map")
    examples.check_inputs(None)


def swap_inputs(rtl):
    """Exchange each use of io_in1 and io_in2 after the port list. Keep the ports and their order."""
    ports, end, body = rtl.partition(b"\n);\n")
    if not end or ports.count(b"module ") != 1:
        raise invalid("swap.source", "expected one module with a closed port list")
    other = {b"io_in1": b"io_in2", b"io_in2": b"io_in1"}
    body, uses = re.subn(rb"\bio_in[12]\b", lambda m: other[m.group()], body)
    if not uses:
        raise invalid("swap.source", "the body does not use the operands")
    return ports + end + body


def check_label(name, rtl, netlist):
    """Both digests must belong to the named target."""
    owner = [{pair[k]: n for n, pair in PAIRS.items()}.get(d, "unknown") for k, d in enumerate((rtl, netlist))]
    if owner != [name, name]:
        raise invalid("fault.label", f"expected {name}, found {owner[0]} RTL and {owner[1]} netlist")


def lower(name, directory, rtl=None):
    """Lower fresh bytes, then check both digests against the name. Call `Lean()` first to build the library."""
    inputs()
    rtl = RTL[name].read_bytes() if rtl is None else rtl
    directory.mkdir(parents=True, exist_ok=True)
    (directory / "rtl.v").write_bytes(rtl)
    manifest = cli.lower(directory / "rtl.v", BINDING, MODULE, directory, REQUEST, "yosys")
    check_label(name, manifest["artifacts"]["rtl"], digest(directory / "netlist.json"))
    view = examples.REPORT["rtlView"]
    frontend = {p.name: digest(p) for p in (SL / "rtl/spinallean_rtl").glob("*.py")}
    if (manifest["yosys"] != view["yosys"] or frontend != view["frontendSha256"]
            or digest(SEMANTICS) != view["semanticsSha256"]):
        raise invalid("input.frontend", "the RTL frontend differs from the version pinned by S1")
    return support.Design(directory, json.loads(BINDING.read_bytes()), manifest)


def vectors():
    """The S1 table, as (requirement, (fn, dw, in1, in2), expected io_out)."""
    return [(r["id"], (r["fn"], r["dw"], a, b), want[k])
            for k, r in enumerate(examples.REQUEST["requirements"]) for a, b, *want in examples.CASES]


def evaluate(design, lean):
    """io_out of the Verilog in Verilator. The lowered netlist must give the same value on every output."""
    rows = [v for _, v, _ in vectors()]
    source = support.verilate(design, rows)
    netlist = lean.simulate(design.directory, MODULE, rows)
    if source != netlist or len(source) != len(rows):
        raise invalid("fault.pair", "the RTL and its netlist give different outputs")
    column = support.output_order(design).index(OUT)
    return [row[column] for row in source]


def check_operands(name, results):
    """Each affected requirement must fail at the fault operands. Each other one must match the table."""
    wrong = FAULTS[name][1] if name in FAULTS else {}
    operands = []
    for (requirement, (fn, dw, a, b), want), got in zip(vectors(), results, strict=True):
        if requirement not in wrong:
            if got != want:
                raise invalid("fault.operands", f"{name} also changes {requirement}")
        elif (a, b) == OPERANDS:
            if got == want or got != wrong[requirement]:
                raise invalid("fault.operands", f"{name} gives {got:#018x} for {requirement}, table has {want:#018x}")
            operands.append({"requirement": requirement, "fn": fn, "dw": dw, "in1": f"{a:#018x}", "in2": f"{b:#018x}",
                             "expected": f"{want:#018x}", "actual": f"{got:#018x}"})
    return operands


def refute(name, design, lean):
    """Compile the universal results and refutations against this lowering."""
    stem = FAULTS[name][0]
    target = design.directory / f"{stem}.lean"
    target.write_bytes((HERE / target.name).read_bytes())
    lean.compile(target)
    return {t: lean.axioms(design.directory, stem, f"SpinalLean.SubFault.{t}") for t in THEOREMS[name]}


def check_elaboration(path, name):
    """The stored elaboration must have written this RTL."""
    found = json.loads(path.read_bytes())["rtl"]["sha256"]
    if found != PAIRS[name][0]:
        raise invalid("fault.origin", f"{relative(path)} does not describe the {name} RTL")


def derivation(name):
    production = {"path": relative(RTL["production"]), "sha256": PAIRS["production"][0]}
    if name == "input-swap":
        return {"input": production, "elaborated": False,
                "change": "exchange every io_in1 and io_in2 token after the port list"}
    elaboration = EVIDENCE / "mutant/elaboration.json"
    check_elaboration(elaboration, name)
    patch = SL / "rocket/formal/spinallean/addw-zero-extend.patch"
    return {"input": production, "elaborated": True, "change": "fill the upper result word with zero when io_dw is 0",
            "patch": {"path": relative(patch), "sha256": digest(patch)},
            "elaboration": {"path": relative(elaboration), "sha256": digest(elaboration)}}


def provenance(name, design, operands, axioms):
    view, artifacts = examples.REPORT["rtlView"], design.manifest["artifacts"]
    return {
        "schema": "spinallean.rtl-fault.v2",
        "requestId": examples.REQUEST["id"],
        "requestSha256": artifacts["contract"],
        "pinsSha256": PINS_SHA,
        "fault": name,
        "use": "negative control only",
        "source": examples.REQUEST["source"],
        "derivation": derivation(name),
        "rtl": {"path": relative(RTL[name]), "top": design.manifest["top"], "sha256": artifacts["rtl"]},
        "netlistSha256": artifacts["netlist"],
        "loweredLeanSha256": artifacts["lean"],
        "portMapSha256": artifacts["binding"],
        "semanticsSha256": view["semanticsSha256"],
        "frontendSha256": view["frontendSha256"],
        "yosys": design.manifest["yosys"],
        "operands": operands,
        "preserved": [r["id"] for r in examples.REQUEST["requirements"] if r["id"] not in FAULTS[name][1]],
        "lean": {"version": design.manifest["lean"]["version"], "proofSha256": digest(HERE / f"{FAULTS[name][0]}.lean"),
                 "axioms": axioms},
    }


def check_record(name, record, fresh):
    """Compare a stored record with the fresh one. Report a wrong target before any other change."""
    if (record.get("schema"), record.get("requestId")) != (fresh["schema"], fresh["requestId"]):
        raise invalid("record.request", "the record does not belong to the v2 request")
    check_label(name, record["rtl"]["sha256"], record["netlistSha256"])
    changed = sorted(k for k in record.keys() | fresh.keys() if record.get(k) != fresh.get(k))
    if changed:
        raise invalid("record.stale", f"{name} differs from the fresh run in {', '.join(changed)}")


def prove(design, lean):
    design.manifest = cli.check(design.directory, design.manifest, lean.timeout)
    return design


def run(work, lean):
    """Check the production control and both faults. Return a fresh record for each fault."""
    if swap_inputs(RTL["production"].read_bytes()) != RTL["input-swap"].read_bytes():
        raise invalid("swap.stale", "the stored input-swap RTL differs from a fresh exchange")
    records = {}
    for name in PAIRS:
        design = prove(lower(name, work / name), lean)
        operands = check_operands(name, evaluate(design, lean))
        if name in FAULTS:
            records[name] = provenance(name, design, operands, refute(name, design, lean))
        print(f"{name}: rtl {PAIRS[name][0][:12]}, netlist {PAIRS[name][1][:12]}, "
              f"{len(vectors())} table rows, {len(operands)} requirements fail")
        for o in operands:
            print(f"  {o['requirement']} at ({o['in1']}, {o['in2']}): got {o['actual']}, expected {o['expected']}")
    return records


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true", help="replace the stored fault RTL and both records")
    args = parser.parse_args()
    if args.write:
        RTL["input-swap"].parent.mkdir(exist_ok=True)
        RTL["input-swap"].write_bytes(swap_inputs(RTL["production"].read_bytes()))
    with tempfile.TemporaryDirectory(prefix="spinallean-s1f-") as work:
        records = run(Path(work), Lean())
    for name, fresh in records.items():
        target = HERE / name / "provenance.json"
        if args.write:
            target.parent.mkdir(exist_ok=True)
            target.write_text(json.dumps(fresh, indent=2) + "\n")
        check_record(name, json.loads(target.read_bytes()), fresh)
    print("Both negative pairs match their v2 records. No requirement is proved.")


if __name__ == "__main__":
    try:
        main()
    except Reject as e:
        sys.exit(f"{e.code}: {e}")
