"""Both sides of an RTL check. `Producer` is the untrusted proof author. `bind_and_check` is the recipient.

The recipient gives the checker only its own files and the package directory. The checker makes its
own RTL view. It never sees the view of the producer.
"""

from __future__ import annotations

import hashlib
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CHECKER, RTL = ROOT / "checker", ROOT / "rtl"
BINARY = CHECKER / ".lake/build/bin/spinallean-check"


def run(*command, **options) -> str:
    result = subprocess.run([str(c) for c in command], capture_output=True, text=True, **options)
    if result.returncode:
        raise RuntimeError(f"{command[0]} exited with status {result.returncode}\n{result.stdout}{result.stderr}")
    return result.stdout


def sha256(path) -> str:
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


class Toolchain:
    """Build the checker and find its Lean. `leanexport` needs `lean` from the same place on the path."""

    def __init__(self):
        run("lake", "build", cwd=CHECKER)
        self.bin = Path(run("lake", "env", "lean", "--print-prefix", cwd=CHECKER).strip()) / "bin"
        self.identity = {"version": run(self.bin / "lean", "--short-version").strip(),
                         "githash": run(self.bin / "lean", "--githash").strip()}

    def env(self, *libraries: Path) -> dict:
        return {**os.environ, "PATH": f"{self.bin}{os.pathsep}{os.environ['PATH']}",
                "LEAN_PATH": os.pathsep.join(map(str, libraries))}


class Producer:
    """A private workspace that compiles Lean files and exports proof terms."""

    def __init__(self, toolchain: Toolchain, work: Path):
        self.toolchain, self.work = toolchain, Path(work)
        self.work.mkdir(parents=True)
        self.env = toolchain.env(RTL / ".lake/build/lib/lean", self.work)

    def view(self, rtl: Path, port_map: Path, contract: Path, module: str) -> None:
        """Make the producer's own copy of the RTL view."""
        run(sys.executable, "-m", "spinallean_rtl", "check", "--rtl", rtl, "--binding", port_map,
            "--contract", contract, "--module", module, "--out", self.work, cwd=RTL)

    def compile(self, name: str, text: str) -> None:
        (self.work / f"{name}.lean").write_text(text)
        out = run(self.toolchain.bin / "lean", "-o", f"{name}.olean", f"{name}.lean", cwd=self.work, env=self.env)
        if "declaration uses" in out:
            raise RuntimeError(out)

    def export(self, module: str, names: list[str]) -> Path:
        target = self.work / f"{module}.ndjson"
        target.write_text(run(self.toolchain.bin / "leanexport", module, "--", *names, cwd=self.work, env=self.env))
        return target


def declarations(export: Path):
    """Each line with its JSON record and, for a definition or a theorem, its name."""
    known = {0: ""}
    for line in export.read_text().splitlines():
        record = json.loads(line)
        if "in" in record:
            part = record.get("str") or record["num"]
            leaf = str(part.get("str", part.get("i")))
            known[record["in"]] = f"{known[part['pre']]}.{leaf}" if part["pre"] else leaf
        body = record.get("def") or record.get("thm")
        yield line, record, known[body["name"]] if body else None


def drop(export: Path, names: set[str], target: Path) -> Path:
    """Remove definitions from an export. The terms then refer to the checker's definitions."""
    target.write_text("".join(line + "\n" for line, _, name in declarations(export) if name not in names))
    return target


def names_in(export: Path, prefix: str) -> set[str]:
    """Definitions and theorems below a namespace."""
    return {name for _, _, name in declarations(export) if name and name.startswith(prefix + ".")}


def bind_and_check(toolchain: Toolchain, work: Path, *, contract: Path, rtl: Path, top: str, model: Path,
                   proof: Path, reference: Path | None = None, parameters=None, ports=None,
                   manifest=None, arguments=("--lower-rtl",), prefix=()) -> dict:
    """Write the recipient's binding and the package, run the checker and return its report."""
    work = Path(work)
    package = work / "package"
    package.mkdir(parents=True)
    shutil.copyfile(proof, package / "proof.ndjson")
    ids = {"contractSha256": sha256(contract), "rtlSha256": sha256(rtl), "modelSha256": sha256(model),
           "referenceSha256": sha256(reference) if reference else None}
    ports = ports or {n: f"io_{n}" for n in ("in1", "in2", "fn", "dw", "out")}
    (work / "binding.json").write_text(json.dumps({
        "schema": "spinallean.binding.v1", "contractSha256": ids["contractSha256"],
        "source": json.loads(contract.read_text())["source"], "parameters": parameters or {},
        "rtl": {"sha256": ids["rtlSha256"], "top": top, "ports": ports},
        "modelSha256": ids["modelSha256"], "referenceSha256": ids["referenceSha256"],
        "lean": toolchain.identity}, indent=2))
    (package / "manifest.json").write_text(json.dumps({"schema": "spinallean.package.v1", **ids, **(manifest or {})}))
    command = [*prefix, BINARY, "--contract", contract, "--binding", work / "binding.json", "--rtl", rtl, "--model", model,
               "--package", package, *(["--reference", reference] if reference else []), *arguments]
    result = subprocess.run([str(c) for c in command], capture_output=True, text=True)
    if result.returncode not in (0, 1):
        raise RuntimeError(f"the check did not run: {result.stderr}")
    report = json.loads(result.stdout)
    if report["accepted"] != (result.returncode == 0):
        raise RuntimeError("the exit status and the report do not agree")
    return report


def statuses(report: dict) -> dict:
    """(requirement, evidence) to (status, code)."""
    return {(o["requirement"], o["evidence"]): (o["status"], o.get("code")) for o in report["obligations"]}
