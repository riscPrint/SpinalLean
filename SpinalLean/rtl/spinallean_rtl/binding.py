"""Match the module ports with the names that the contract uses."""

from __future__ import annotations

import json
from pathlib import Path
from dataclasses import dataclass

from .errors import invalid

SCHEMA = "spinallean.rtl-binding.v1"


@dataclass(frozen=True)
class Port:
    name: str  # contract and Lean name
    port: str  # Verilog name
    width: int


@dataclass(frozen=True)
class Binding:
    top: str
    inputs: tuple[Port, ...]
    outputs: tuple[Port, ...]
    unobserved: tuple[Port, ...]


def _ports(rows, keys: set[str]) -> tuple[Port, ...]:
    out = []
    for row in rows:
        if set(row) != keys or not isinstance(row["width"], int) or isinstance(row["width"], bool):
            raise invalid("binding.schema", f"bad port entry {row}")
        out.append(Port(row.get("name", "unobserved_" + row["port"]), row["port"], row["width"]))
    return tuple(out)


def read_binding(data: dict) -> Binding:
    if set(data) != {"schema", "top", "inputs", "outputs", "unobserved"} or data["schema"] != SCHEMA:
        raise invalid("binding.schema", f"the binding must have schema {SCHEMA} and its exact fields")
    full = {"name", "port", "width"}
    binding = Binding(
        data["top"],
        _ports(data["inputs"], full),
        _ports(data["outputs"], full),
        _ports(data["unobserved"], {"port", "width"}),
    )
    ports = [p.port for p in (*binding.inputs, *binding.outputs, *binding.unobserved)]
    if len(set(ports)) != len(ports):
        raise invalid("binding.duplicate", "a module port occurs twice in the binding")
    if not binding.outputs:
        raise invalid("binding.outputs", "the binding observes no output")
    return binding


def check_contract(binding: Binding, contract: dict) -> None:
    """The bound ports must be exactly the contract ports, with equal widths and directions."""
    if contract.get("id") == "spinallean.rocket.results.v1":
        approved = Path(__file__).resolve().parents[1] / "rocket-v1.binding.json"
        if binding != read_binding(json.loads(approved.read_text())):
            raise invalid("binding.contract", "expected the approved RocketALU top and physical port map")
    want = contract["ports"]
    got = {p.name: p.width for p in (*binding.inputs, *binding.outputs)}
    if got != want:
        raise invalid("binding.contract", f"the binding has ports {got}, the contract has {want}")
    results = {r["result"] for r in contract["requirements"]}
    if {p.name for p in binding.outputs} != results:
        raise invalid("binding.contract", f"the observed outputs must be {sorted(results)}")


def check_ports(binding: Binding, inputs: list[tuple[str, int]], outputs: list[tuple[str, int]]) -> None:
    """Every module port must be in the binding. Hidden outputs must be listed as unobserved."""
    if [(p.port, p.width) for p in binding.inputs] != inputs:
        raise invalid("binding.inputs", f"the module inputs are {inputs}")
    bound = sorted((p.port, p.width) for p in (*binding.outputs, *binding.unobserved))
    if bound != sorted(outputs):
        raise invalid("binding.outputs", f"the module outputs are {sorted(outputs)}, the binding has {bound}")
