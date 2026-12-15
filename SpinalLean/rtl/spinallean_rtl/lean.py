"""Compile a generated file, check its axioms and run the second netlist reader."""

from __future__ import annotations

import os
import re
import shutil
import subprocess
from pathlib import Path

from .errors import Reject

PROJECT = Path(__file__).resolve().parent.parent
AXIOMS = {"propext", "Classical.choice", "Quot.sound"}


def _run(cmd: list[str], cwd: Path, timeout: int, stdin: str | None = None, **env: str) -> str:
    try:
        run = subprocess.run(
            cmd, cwd=cwd, input=stdin, capture_output=True, text=True, timeout=timeout, env={**os.environ, **env}
        )
    except subprocess.TimeoutExpired as e:
        raise Reject("TIMEOUT", "lean.timeout", f"{cmd[0]} did not finish in {timeout} s") from e
    except OSError as e:
        raise Reject("UNKNOWN", "tool.lean", f"cannot run {cmd[0]}: {e}") from e
    if run.returncode != 0:
        raise Reject("UNKNOWN", "lean.failed", (run.stdout + run.stderr).strip()[-4000:])
    return run.stdout


class Lean:
    """The pinned toolchain with this project's library on its path."""

    def __init__(self, timeout: int = 1800):
        self.timeout = timeout
        _run(["lake", "build", "--quiet"], PROJECT, timeout)
        self.lean = _run(["lake", "env", "printenv", "LEAN_SYSROOT"], PROJECT, 60).strip() + "/bin/lean"
        self.path = str(PROJECT / ".lake/build/lib/lean")
        self.version = _run([self.lean, "--version"], PROJECT, 60).strip()

    def _lean(self, args: list[str], cwd: Path, stdin: str | None = None) -> str:
        return _run([self.lean, *args], cwd, self.timeout, stdin, LEAN_PATH=f"{self.path}:{cwd}")

    def compile(self, file: Path) -> str:
        out = self._lean(["-o", f"{file.stem}.olean", file.name], file.parent)
        if "declaration uses" in out:
            raise Reject("UNKNOWN", "lean.sorry", out)
        return out

    def check_statement(self, directory: Path, module: str, ports: dict, order: list[str]) -> None:
        """Reconstruct the required theorem type from the binding and Yosys port order."""
        inputs = ports["inputs"]
        outputs = {p["port"]: p for p in ports["outputs"] + ports["unobserved"]}
        args = " ".join(f"x{i}" for i in range(len(inputs)))
        params = " ".join(f'(x{i} : BitVec {p["width"]})' for i, p in enumerate(inputs))
        ins = ", ".join(f'("{p["port"]}", ⟨{p["width"]}, x{i}⟩)' for i, p in enumerate(inputs))
        outs = ", ".join(
            f'("{name}", ⟨{outputs[name]["width"]}, {module}.{outputs[name]["name"]} {args}⟩)'
            for name in order
        )
        probe = f"""import {module}
set_option maxRecDepth 100000
example {params} (ys : List (String × SpinalLean.Rtl.Val)) :
    {module}.netlist.Runs [{ins}] ys ↔ ys = [{outs}] :=
  {module}.correspondence {args} ys
"""
        try:
            self._lean(["--stdin"], directory, probe)
        except Reject as e:
            if e.code != "lean.failed":
                raise
            raise Reject("INVALID_MODEL", "binding.statement", e.message) from e

    def axioms(self, directory: Path, module: str, theorem: str) -> list[str]:
        """The axioms of a theorem. Reject any axiom outside the Lean foundations."""
        probe = directory / "AxiomProbe.lean"
        probe.write_text(f"import {module}\n#print axioms {theorem}\n")
        try:
            out = " ".join(self._lean([probe.name], directory).split())
        finally:
            probe.unlink()
        if out == f"'{theorem}' does not depend on any axioms":
            return []
        found = re.fullmatch(rf"'{re.escape(theorem)}' depends on axioms: \[(.*)\]", out)
        if not found:
            raise Reject("UNKNOWN", "lean.axioms", out)
        names = sorted(n.strip() for n in found.group(1).split(","))
        if not set(names) <= AXIOMS:
            raise Reject("UNKNOWN", "lean.axioms", f"{theorem} depends on {names}")
        return names

    def _main(self, directory: Path, module: str, body: str, args: list[str], stdin: str | None = None) -> str:
        probe = directory / "RunProbe.lean"
        probe.write_text(f"import {module}\nimport SpinalLeanRtl.Audit\n{body}\n")
        try:
            return self._lean(["--run", probe.name, *args], directory, stdin)
        finally:
            probe.unlink()

    def audit(self, directory: Path, module: str, netlist: Path) -> str:
        try:
            body = f"def main := SpinalLean.Rtl.Audit.main {module}.netlist"
            return self._main(directory, module, body, [str(netlist.resolve())]).strip()
        except Reject as e:
            raise Reject("INVALID_MODEL", "audit.failed", e.message) from e

    def simulate(self, directory: Path, module: str, vectors: list[tuple[int, ...]]) -> list[tuple[int, ...]]:
        """Run the netlist semantics on concrete inputs. Tests use this, proofs do not."""
        stdin = "".join(" ".join(map(str, v)) + "\n" for v in vectors)
        body = f"def main := SpinalLean.Rtl.simulateMain {module}.netlist"
        out = self._main(directory, module, body, [], stdin)
        return [tuple(map(int, line.split())) for line in out.splitlines()]


def have_lean() -> bool:
    return shutil.which("lake") is not None
