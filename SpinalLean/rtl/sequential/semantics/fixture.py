"""Reproduce only Pair.v. Compare the checked-in Lean wiring with fresh Yosys cells."""

import hashlib
import json
from pathlib import Path
import subprocess
import sys


SCRIPT = (
    "read_verilog -nosynthesis -noautowire Pair.v; hierarchy -check -top Pair; "
    "proc -noopt -norom; flatten -noscopeinfo; check -assert; write_json"
)


def require(condition, message):
    if not condition:
        raise SystemExit(message)


def wiring(module):
    ports = module["ports"]
    require(ports == {
        "clk": {"direction": "input", "bits": [2]},
        "d": {"direction": "input", "bits": [3, 4]},
        "a": {"direction": "output", "bits": [5, 6, 7]},
        "b": {"direction": "output", "bits": [8, 9, 10]},
    }, "unexpected Pair ports")
    cells = module["cells"]
    require(set(cells) == {"$procdff$2", "$procdff$3"}, "unexpected Pair cells")
    sources = {bit: ("i", k) for k, bit in enumerate(ports["d"]["bits"])}
    outputs = {}
    for name, cell in sorted(cells.items()):
        pins = cell["connections"]
        require(cell["type"] == "$dff" and cell["parameters"] == {
            "WIDTH": f"{3:032b}", "CLK_POLARITY": "1"
        } and cell["port_directions"] == {"CLK": "input", "D": "input", "Q": "output"}
            and set(pins) == {"CLK", "D", "Q"} and pins["CLK"] == ports["clk"]["bits"]
            and len(pins["D"]) == 3, f"unexpected DFF shape at {name}")
        # Each entire Q bus drives one distinct output port in this fixture.
        for port in ("a", "b"):
            if pins["Q"] == ports[port]["bits"] and port not in outputs:
                outputs[port] = f"(s .«{name}»)"
                for k, bit in enumerate(pins["Q"]):
                    sources[bit] = (outputs[port], k)
                break
        else:
            raise SystemExit(f"unexpected Q at {name}")

    def read(bits):
        for port, expr in outputs.items():
            if bits == ports[port]["bits"]:
                return expr
        # Yosys lists bit zero first. BitVec.append takes the high part first.
        parts = []
        for bit in reversed(bits):
            expr, k = sources[bit]
            parts.append(f"({expr}.extractLsb' {k} 1)")
        return " ++ ".join(parts)

    lines = [
        "-- Generated from Pair.v by fixture.py. Each step is one rising edge of clk.",
        "import Dff", "", "namespace SpinalLean.Rtl.Dff.Pair", "",
        "inductive Cell where",
    ]
    for name in sorted(cells):
        lines.append(f"  | «{name}»")
    lines.extend([
        "", "abbrev Q := State Cell (fun _ => 3)", "",
        "def pair : Bank Cell (fun _ => 3) (BitVec 2) (BitVec 3 × BitVec 3) where",
        "  d c s i := match c with",
    ])
    for name, cell in sorted(cells.items()):
        expr = read(cell["connections"]["D"])
        lines.append(f'    | .«{name}» => {expr}')
    lines.extend([
        f'  eval s _ := ({outputs["a"]}, {outputs["b"]})',
        "", "end SpinalLean.Rtl.Dff.Pair", "",
    ])
    return "\n".join(lines)


if __name__ == "__main__":
    require(sys.argv[1:] in ([], ["--emit"]), "usage: python3 -B fixture.py [--emit]")
    run = subprocess.run(["yosys", "-q", "-p", SCRIPT], check=True, capture_output=True)
    require(not run.stderr, run.stderr.decode())
    net = json.loads(run.stdout)
    require(net["creator"].startswith("Yosys 0.64+174 (git sha1 18b832247"), "unexpected Yosys")
    require(set(net["modules"]) == {"Pair"}, "unexpected modules")
    source = wiring(net["modules"]["Pair"])
    if sys.argv[1:]:
        sys.stdout.write(source)
    else:
        require(source == Path("Pair.lean").read_text(), "Pair.lean differs from fresh Yosys wiring")
        print(net["creator"])
        print("Pair.v SHA256", hashlib.sha256(Path("Pair.v").read_bytes()).hexdigest())
        print("write_json SHA256", hashlib.sha256(run.stdout).hexdigest())
        print("Pair.lean matches both rising-edge $dff cells")
