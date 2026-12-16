"""Spot checks for the S1 proposal. No Lean terms or proof packages are checked."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import re
import subprocess
import sys

HERE = Path(__file__).resolve().parent
SL = HERE.parents[1]
ROCKET = SL / "rocket/formal/spinallean"
sys.path.insert(0, str(SL / "rtl"))
from spinallean_rtl.binding import check_contract, read_binding

PINS = json.loads((HERE / "pins.json").read_bytes())
REQUEST = json.loads((HERE / "request.json").read_bytes())
REPORT = json.loads((SL / "integration/evidence/rocket-accepted.json").read_bytes())

# in1, in2, SUB, SUBW. Include a borrow into the high word and both signs of bit 31.
CASES = [
    (0, 1, 0xffffffffffffffff, 0xffffffffffffffff),
    (0x100000000, 1, 0x00000000ffffffff, 0xffffffffffffffff),
    (0x1234567880000000, 0, 0x1234567880000000, 0xffffffff80000000),
    (0x80000000, 1, 0x7fffffff, 0x7fffffff),
    (7, 7, 0, 0),
]


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def goals(request):
    """Render the expected signatures for review. S2 must construct Lean terms independently."""
    ports = request["ports"]
    for op in request["requirements"]:
        name = op["id"]
        controls = f"{op['fn']}#{ports['fn']} {op['dw']}#{ports['dw']}"
        ref = op["reference"] + " a b"
        sem = PINS["semantics"][name] + " a b"
        model = f"{PINS['model']} {controls} a b"
        rtl = f"{PINS['rtl']} {controls} a b"
        domain = " : ∀ a b : BitVec 64, "
        cert = f"SpinalLean.Cert.{name}."
        yield f"{cert}sailSemantics{domain}some ({ref}) = {sem}"
        yield f"{cert}modelResult{domain}{model} = {ref}"
        yield f"{cert}rtlCorrespondence{domain}{rtl} = {model}"
        yield f"SpinalLean.Checker.{name}{domain}some ({rtl}) = {sem}"


def check_inputs(boom):
    for name, digest in PINS["fileSha256"].items():
        require(sha256((SL / name).read_bytes()).hexdigest() == digest, f"changed input: {name}")
    comparison = json.loads((ROCKET / "comparison.json").read_bytes())
    require(PINS["recordedSha256"] == {
        "RocketALU.lean": comparison["artifacts"]["RocketALU.lean"],
        "modelExport": REPORT["identities"]["model"],
        "netlist": REPORT["rtlView"]["netlistSha256"],
    }, "historical identities differ")
    require(REQUEST["id"] == PINS["proposal"] and REQUEST["id"] != REPORT["contract"]["id"],
            "wrong request")
    require(REQUEST["universal"] == ["in1", "in2"] and REQUEST["operandRestrictions"] == [],
            "restricted domain")
    require(list(goals(REQUEST)) == (HERE / "goals.txt").read_text().splitlines(),
            "request and expected signatures disagree")
    binding = read_binding(json.loads((SL / "rtl/rocket-v1.binding.json").read_bytes()))
    check_contract(binding, REQUEST)
    elab = json.loads((ROCKET / "evidence/correct/elaboration.json").read_bytes())
    require(elab["module"] == binding.top and elab["class"] == REQUEST["source"]["class"],
            "wrong ALU top")
    ports = sorted((p["rtl"], p["direction"], p["width"]) for p in elab["ports"])
    expected = [(p.port, "in", p.width) for p in binding.inputs]
    expected += [(p.port, "out", p.width) for p in (*binding.outputs, *binding.unobserved)]
    require(ports == sorted(expected), "elaborated port map differs")
    provenance = json.loads((ROCKET / "evidence/provenance.json").read_bytes())
    rev = REQUEST["source"]["revision"]
    require(rev == provenance["hardwareRevision"], "wrong hardware revision")
    if boom:
        git = ["git", "-C", boom]
        tree = subprocess.check_output(git + ["rev-parse", rev + ":src/main"]).decode().strip()
        require(tree == provenance["hardwareTree"], "wrong src/main tree")
        source = provenance["aluSource"]
        alu = subprocess.check_output(git + ["show", rev + ":" + source["path"]])
        require(sha256(alu).hexdigest() == source["sha256"], "wrong ALU source")
        print("Pinned src/main tree and ALU source match.")


def evaluate(yosys, variant, vectors):
    # No output files. Use the recorded lowering prefix, then evaluate named ports.
    commands = REPORT["rtlView"]["yosys"]["script"]
    script = [commands[0].replace("rtl.v", "RocketALU.v"), *commands[1:-1]]
    for fn, dw, a, b in vectors:
        script.append(f"eval -set io_fn {fn} -set io_dw {dw} "
                      f"-set io_in1 64'h{a:x} -set io_in2 64'h{b:x} -show io_out")
    log = subprocess.check_output([yosys, "-Q", "-T", "-p", "; ".join(script)],
                                  cwd=ROCKET / "evidence" / variant, text=True)
    values = re.findall(r"Eval result: \\io_out = 64'([01]{64})\.", log)
    require(len(values) == len(vectors), "missing or undefined RTL result")
    return [int(v, 2) for v in values]


def examples(yosys):
    if yosys:
        tools = REPORT["rtlView"]["yosys"]
        for path, key in [(yosys, "launcherSha256"), (yosys.parent.parent / "libexec/yosys", "binarySha256")]:
            require(sha256(path.read_bytes()).hexdigest() == tools[key], f"wrong Yosys {key}")
        print(subprocess.check_output([yosys, "-V"], text=True).strip())

    vectors, expected = [], []
    controls = []
    for requirement in REQUEST["requirements"]:
        op = requirement["id"]
        index = {"RV64.SUB": 2, "RV64.SUBW": 3}[op]
        fn, dw = requirement["fn"], requirement["dw"]
        controls.append((fn, dw))
        for row in CASES:
            a, b = row[:2]
            width = 64 if dw else 32
            low = (a - b) % (1 << width)
            value = low - (1 << width) if low >> (width - 1) else low
            require(value % (1 << 64) == row[index], f"{op} example mismatch")
            vectors.append((fn, dw, a, b))
            expected.append(row[index])
        print(f"{op}: {len(CASES)} arithmetic examples match")

    # The same logical pair (0, 1) must expose each fault independently.
    swapped = [(fn, dw, 1, 0) for fn, dw in controls]
    original = [(fn, dw, 0, 1) for fn, dw in controls]
    if yosys:
        results = evaluate(yosys, "correct", vectors + swapped)
        require(results[:-2] == expected, "production io_out disagrees with table")
        swap = results[-2:]
        zero = evaluate(yosys, "mutant", original)
        print(f"Production RTL: {len(expected)} results match")
    else:
        swap = [(1 - 0) % (1 << w) for w in (64, 32)]
        zero = [(0 - 1) % (1 << w) for w in (64, 32)]
    sub, subw = CASES[0][2:]
    require(zero[0] == sub, "zero extension also changed SUB")
    for fault, got, want, witness in [
        ("SUB swap", swap[0], sub, 1),
        ("SUBW swap", swap[1], subw, 1),
        ("SUBW zero extension", zero[1], subw, 0xffffffff),
    ]:
        require(got == witness and got != want, f"wrong fault result: {fault}")
        print(f"Reject {fault} at (0, 1): got {got:#018x}, expected {want:#018x}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--boom", type=Path, help="Git repository containing the pinned spinal-boom commit")
    parser.add_argument("--yosys", type=Path, help="pinned OSS CAD Suite bin/yosys launcher")
    args = parser.parse_args()
    check_inputs(args.boom)
    examples(args.yosys.resolve() if args.yosys else None)
    print("Examples only. No proof replayed.")
