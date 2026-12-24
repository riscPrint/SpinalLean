#!/usr/bin/env bash
# P5tConfig. Run under scripts/with-lock.sh boom after ../../import/run.sh in this checkout.
# It reads the P5a dumps and both Lean projects. It writes only to a temporary directory.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
imports=$(cd "$here/../../import" && pwd)
compat=$(cd "$here/../../../../compat" && pwd)
"$imports/check.sh"
source "$imports/.build/riscv/scripts/common.sh"
source "$compat/pins.env"
source "$compat/checks.sh"

# check.sh compares the replayed summary only. Hash the dumps again here.
for side in base target; do
  want=$(sed -n "s|^$side \([0-9a-f]*\)  dump/model.txt\$|\1|p" "$imports/evidence/summary.txt")
  got=$(sha256 "$imports/.build/$side/dump/model.txt" | cut -d' ' -f1)
  [[ -n $want && $got == "$want" ]] || die "$side dump/model.txt is $got, P5a recorded $want"
done

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
flags=(-s131072 -DwarningAsError=true)

# Each report must have every expected line, in order, and no other line.
compare() {
  local missing=0 line
  while IFS= read -r line; do
    [[ -z $line || $line == '#'* ]] && continue
    grep -Fxq -- "$line" "$2" || { echo "MISSING: $line"; missing=1; }
  done < "$1"
  grep -v '^#' "$1" | grep -v '^$' | diff -u - "$2" > /dev/null || { echo 'EXTRA or reordered lines'; missing=1; }
  return "$missing"
}

# 1. Lean 4.29.0: the statements of ConfigNative.lean about its own compiled constants.
(
  cd "$imports/.build/base"
  export PATH="$LEAN_HOME/bin:/usr/bin:/bin"
  [[ $(lean --short-version) == "$LEAN_VERSION" ]]
  echo "base: Lean $LEAN_VERSION, commit $(lean --githash)" >&2
  lake env lean "${flags[@]}" "$here/ConfigNative.lean"
) | tee "$tmp/native-base.txt"
compare "$here/expected-base.txt" "$tmp/native-base.txt" || die 'the Lean 4.29.0 report differs from expected-base.txt'

# 2. Lean 4.36.0: the same file, compiled as a module for step 3.
export PATH="$BUILD/lean-$TARGET_VERSION-$LEAN_PLATFORM/bin:/usr/bin:/bin"
cd "$imports/.build/target"
[[ $(lean --short-version) == "$TARGET_VERSION" ]]
echo "target: Lean $TARGET_VERSION, commit $(lean --githash)"
# The unpatched dump reader from compat. The P5t search patch is not used.
cp "$compat/lean/Transport.lean" "$here/ConfigNative.lean" "$tmp/"
lake env lean "${flags[@]}" --root="$tmp" -o "$tmp/Transport.olean" "$tmp/Transport.lean"
lake env lean "${flags[@]}" --root="$tmp" -o "$tmp/ConfigNative.olean" "$tmp/ConfigNative.lean" |
  tee "$tmp/native-target.txt"
compare "$here/expected-target.txt" "$tmp/native-target.txt" ||
  die 'the Lean 4.36.0 report differs from expected-target.txt'
# The same statements on both versions. Only the axiom and support lines may differ.
diff -u <(grep -v '^  AXIOMS ' "$tmp/native-base.txt") <(grep -v '^  AXIOMS ' "$tmp/native-target.txt") ||
  die 'the two versions report different statements'

# 3. Lean 4.36.0: rebuild the Lean 4.29.0 terms from the base dump and relate them to the target constants.
report() {
  P5T_BASE="$1" P5T_TARGET="$imports/.build/target/dump" lake env bash -euc '
    export LEAN_PATH="$1:$LEAN_PATH"
    shift
    lean "$@"
  ' bash "$tmp" "${flags[@]}" "$here/Config.lean"
}
report "$imports/.build/base/dump" | tee "$tmp/result.txt"
compare "$here/expected.txt" "$tmp/result.txt" || die 'the Lean report differs from expected.txt'

# Controls of the harness. The comparison must notice each removed rejection.
for side in base target; do
  while IFS= read -r line; do
    grep -Fxv -- "$line" "$tmp/native-$side.txt" > "$tmp/fault.txt" || true
    if compare "$here/expected-$side.txt" "$tmp/fault.txt" > /dev/null; then die "accepted a report without: $line"; fi
    echo "REJECTED $side report without: $line"
  done < <(grep '^REJECTED ' "$here/expected-$side.txt")
done
# The base terms must come from the base dump. With the target dump as base, the rebuild must stop.
if report "$imports/.build/target/dump" > "$tmp/same.txt" 2>&1; then die 'accepted the target dump as base'; fi
grep -Fq 'the base value of LeanRV64D.Functions.architecture is the target value' "$tmp/same.txt" ||
  { tail -5 "$tmp/same.txt"; die 'the target dump as base failed for another reason'; }
echo 'REJECTED target dump as base: the base value is the target value'
echo 'PASS P5tConfig local transport of architecture and read_senvcfg, controls rejected'
echo 'OPEN P5tConfig full transport: toolchain constants and other P5t entries are not compared here'
