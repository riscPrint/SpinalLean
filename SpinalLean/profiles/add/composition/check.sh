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
  lake env bash -euc '
    here=$1
    out=$2
    export LEAN_PATH="$out:$LEAN_PATH"
    flags=(-s131072 -DwarningAsError=true)
    lean "${flags[@]}" --root="$here/../parameters" -o "$out/Parameters.olean" "$here/../parameters/Parameters.lean"
    cp "$here/../decode/P5b.lean" SpinalLeanRiscv/
    lean "${flags[@]}" -o .lake/build/lib/lean/SpinalLeanRiscv/P5b.olean SpinalLeanRiscv/P5b.lean
    lean "${flags[@]}" --root="$here/../openDecode" -o "$out/P5d.olean" "$here/../openDecode/P5d.lean"
    lean "${flags[@]}" --root="$here" -o "$out/P5j.olean" "$here/P5j.lean"
    lean "${flags[@]}" "$here/Audit.lean"
  ' bash "$here" "$out" | tee "$out/result.txt"
  grep -Fxq 'REJECTED: different experimental input' "$out/result.txt"
  grep -Fxq 'REJECTED: swapped NTL hints' "$out/result.txt"
  grep -Fxq 'REJECTED: dropped NTL hint' "$out/result.txt"
  echo "PASS $1 P5j composition, original specialization and all three controls"
)
check base "$LEAN_VERSION"
check target "$TARGET_VERSION"
diff -u "$tmp/base/result.txt" "$tmp/target/result.txt"
