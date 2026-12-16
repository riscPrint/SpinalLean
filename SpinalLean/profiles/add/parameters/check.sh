#!/usr/bin/env bash
# Recheck P5a before reading its built model. Compile P5u in a fresh directory.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
imports="$here/../import"
"$imports/run.sh"
source "$imports/.build/riscv/scripts/common.sh"
source "$here/../../../compat/pins.env"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
for side in base target; do
  version=$LEAN_VERSION
  if [[ $side == target ]]; then version=$TARGET_VERSION; fi
  out="$tmp/$side"
  mkdir "$out"
  (
    cd "$imports/.build/$side"
    export PATH="$BUILD/lean-$version-$LEAN_PLATFORM/bin:/usr/bin:/bin"
    [[ $(lean --short-version) == "$version" ]]
    echo "Checking $side with Lean $version"
    lake env bash -euc '
      here=$1
      out=$2
      lean -s131072 -DwarningAsError=true --root="$here" -o "$out/Parameters.olean" "$here/Parameters.lean"
      LEAN_PATH="$out:$LEAN_PATH" lean -s131072 -DwarningAsError=true --root="$here" "$here/Tests.lean"
    ' bash "$here" "$out" | tee "$out/result.txt"
  )
done
diff -u "$tmp/base/result.txt" "$tmp/target/result.txt"
# Compare identities as well as counts with the reviewed import snapshot.
sed -n '/^LeanRV64D\.Functions\.ext_decode$/,/^LeanRV64D\.Functions\.execute_RTYPE$/p' \
  "$imports/evidence/axioms.txt" | sed '$d' > "$tmp/expected"
sed -n '/^SpinalLean\.Add\.Specialize\./,$p' "$tmp/base/result.txt" \
  | sed 's/^SpinalLean\.Add\.Specialize\.//' > "$tmp/actual"
test -s "$tmp/expected"
diff -u "$tmp/expected" "$tmp/actual"
grep -Fxq 'REJECTED: swapped riscv_f16Add and riscv_f16Sub' "$tmp/base/result.txt"
grep -Fxq "'CheckParameters.add' depends on axioms: [propext, Classical.choice, Quot.sound]" "$tmp/base/result.txt"
echo 'PASS parameter and specialization checks only'
