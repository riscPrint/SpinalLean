#!/usr/bin/env bash
# Run under scripts/with-lock.sh boom with the emitted RocketALU.lean as argument.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
python3 -I - "${1:?pass the generated RocketALU.lean path}" "$tmp" <<'PY'
from hashlib import sha256
from pathlib import Path
from sys import argv

model = Path(argv[1]).read_bytes()
if sha256(model).hexdigest() != "1799df1a79218d3ab6b8dd66018a6e69fad14d7770e109d82a8f1a986c6664f4":
    raise SystemExit("wrong Rocket v1 model digest")
(Path(argv[2]) / "RocketALU.lean").write_bytes(model)
PY
cd "$here/../../../automation/slice"
lake build MuxSlice
lake env bash -euc '
  cd "$1"
  lean -DwarningAsError=true -o RocketALU.olean RocketALU.lean
  LEAN_PATH="$PWD:$LEAN_PATH" lean -DwarningAsError=true "$2/Rocket.lean"
' bash "$tmp" "$here" | diff -u "$here/rocket.txt" -
echo "PASS Rocket v1 ADD and ADDW hardware slice equalities"
