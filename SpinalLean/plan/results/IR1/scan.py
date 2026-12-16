"""Check binary references in local SpinalHDL release jars."""

import hashlib
import sys
import zipfile
from pathlib import Path

symbol = "spinal/core/internals/SuffixExpression"
jars = [Path(name) for name in sys.argv[1:]]
expected = {f"spinalhdl-{kind}_2.{scala}-1.15.0.jar"
            for kind in ("core", "lib") for scala in (12, 13)}
if len(jars) != 4 or {jar.name for jar in jars} != expected:
    sys.exit("supply the four core and lib jars for 1.15.0, Scala 2.12 and 2.13")

for path in sorted(jars):
    with zipfile.ZipFile(path) as jar:
        hits = sorted(name for name in jar.namelist()
                      if name.endswith(".class") and symbol.encode() in jar.read(name))
    want = [symbol + "$.class", symbol + ".class"] if "-core_" in path.name else []
    print(path.name, hashlib.sha256(path.read_bytes()).hexdigest(), len(hits))
    if hits != want:
        sys.exit(f"review {path.name} references: {hits}")
