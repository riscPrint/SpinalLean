#!/usr/bin/env bash
# Run under scripts/with-lock.sh boom after ../import/run.sh in this checkout.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
imports="$here/../import"
"$imports/check.sh"
source "$imports/.build/riscv/scripts/common.sh"
source "$here/../../../compat/pins.env"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

check() (
  cd "$imports/.build/$1"
  export PATH="$BUILD/lean-$2-$LEAN_PLATFORM/bin:/usr/bin:/bin"
  [[ $(lean --short-version) == "$2" ]]
  echo "$1: Lean $2, commit $(lean --githash)"
  out="$tmp/$1"
  mkdir "$out"
  cp "$here/../decode/P5b.lean" SpinalLeanRiscv/
  lake env bash -euc '
    here=$1
    out=$2
    export LEAN_PATH="$out:$LEAN_PATH"
    flags=(-s131072 -DwarningAsError=true)
    lean "${flags[@]}" --root="$here/../parameters" -o "$out/Parameters.olean" "$here/../parameters/Parameters.lean"
    lean "${flags[@]}" -o .lake/build/lib/lean/SpinalLeanRiscv/P5b.olean SpinalLeanRiscv/P5b.lean
    lean "${flags[@]}" --root="$here" -o "$out/P5d.olean" "$here/P5d.lean"
    lean "${flags[@]}" "$here/Audit.lean"
  ' bash "$here" "$out" | tee "$out/result.txt"
  grep -Fxq 'REJECTED: fixed experimental setting' "$out/result.txt"
  grep -Fxq 'REJECTED: restricted rs1' "$out/result.txt"
  echo "PASS $1 P5d open decode and both type faults"
)
check base "$LEAN_VERSION"
check target "$TARGET_VERSION"
