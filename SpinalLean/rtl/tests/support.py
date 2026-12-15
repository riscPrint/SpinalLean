"""Shared helpers: lowering into a temporary directory and Verilator runs."""

from __future__ import annotations

import json
import subprocess
from dataclasses import dataclass
from pathlib import Path

from spinallean_rtl import cli
from spinallean_rtl.lean import Lean

FIXTURES = Path(__file__).parent / "fixtures"
CONTRACT = Path(__file__).resolve().parents[2] / "contracts" / "rocket-v1.json"
MINI = (FIXTURES / "mini_alu.v").read_text()
MINI_BINDING = json.loads((FIXTURES / "mini_alu.binding.json").read_text())


@dataclass
class Design:
    directory: Path
    binding: dict
    manifest: dict

    @property
    def rtl(self) -> Path:
        return self.directory / "rtl.v"


def binding(top: str, inputs: dict[str, int], outputs: dict[str, int]) -> dict:
    """Bind ports named `io_<name>`."""

    def rows(ports):
        return [{"name": n, "port": f"io_{n}", "width": w} for n, w in ports.items()]

    return {
        "schema": "spinallean.rtl-binding.v1",
        "top": top,
        "inputs": rows(inputs),
        "outputs": rows(outputs),
        "unobserved": [],
    }


def lower(directory: Path, text: str, bind: dict, contract: Path | None = None) -> Design:
    directory.mkdir(parents=True, exist_ok=True)
    (directory / "rtl.v").write_text(text)
    (directory / "binding.json").write_text(json.dumps(bind))
    manifest = cli.lower(directory / "rtl.v", directory / "binding.json", "DUT", directory, contract, "yosys")
    return Design(directory, bind, manifest)


def prove(design: Design, lean: Lean) -> Design:
    design.manifest = cli.check(design.directory, design.manifest, lean.timeout)
    return design


def output_order(design: Design) -> list[str]:
    """Output ports in netlist order, which is also the order of `Lean.simulate`."""
    ports = json.loads((design.directory / "netlist.json").read_text())["modules"][design.binding["top"]]["ports"]
    return [n for n, p in ports.items() if p["direction"] == "output"]


def verilate(design: Design, vectors: list[tuple[int, ...]]) -> list[tuple[int, ...]]:
    """Run the original Verilog in Verilator. Every port must have at most 64 bits."""
    ins = [p["port"] for p in design.binding["inputs"]]
    sets = "\n".join(f"    if (!(std::cin >> v)) return 0;\n    top->{p} = v;" for p in ins)
    gets = ' << " " '.join(f"<< (unsigned long long)top->{p}" for p in output_order(design))
    main = f"""#include <iostream>
#include "VDUT.h"
int main() {{
  auto* top = new VDUT;
  unsigned long long v;
  for (;;) {{
{sets}
    top->eval();
    std::cout {gets} << "\\n";
  }}
}}
"""
    (design.directory / "main.cpp").write_text(main)
    top = design.binding["top"]
    cmd = ["verilator", "--cc", "--exe", "--build", "-Wno-fatal", "-Wno-lint", "-CFLAGS", "-O0", "-MAKEFLAGS", "OPT_FAST=-O0 OPT_GLOBAL=-O0", "--top-module", top, "--prefix", "VDUT"]
    build = subprocess.run([*cmd, "rtl.v", "main.cpp"], cwd=design.directory, capture_output=True, text=True, timeout=600)
    assert build.returncode == 0, build.stderr
    stdin = "\n".join(" ".join(map(str, v)) for v in vectors) + "\n"
    run = subprocess.run(
        [str(design.directory / "obj_dir/VDUT")], input=stdin, capture_output=True, text=True, timeout=600, check=True
    )
    return [tuple(map(int, line.split())) for line in run.stdout.splitlines()]


def assert_same_as_verilator(design: Design, lean: Lean, vectors: list[tuple[int, ...]]) -> None:
    rtl = verilate(design, vectors)
    model = lean.simulate(design.directory, "DUT", vectors)
    assert len(rtl) == len(model) == len(vectors)
    for vector, want, got in zip(vectors, rtl, model):
        assert got == want, f"inputs {vector}: {dict(zip(output_order(design), zip(want, got)))}"
