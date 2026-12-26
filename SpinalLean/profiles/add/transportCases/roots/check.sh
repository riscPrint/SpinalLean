#!/usr/bin/env bash
# P5roots. Run under scripts/with-lock.sh boom after ../../import/run.sh in this checkout.
# It reads the P5a projects and dumps. It writes only to a temporary directory, except that it compiles
# P5b into the private P5a projects as ../../composition/check.sh does.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
add=$(cd "$here/../.." && pwd)
imports=$add/import
compat=$(cd "$add/../../compat" && pwd)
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

tmp=${P5ROOTS_TMP:-$(mktemp -d)}
[[ -n ${P5ROOTS_TMP:-} ]] || trap 'rm -rf "$tmp"' EXIT
flags=(-s131072 -DwarningAsError=true)
roots=(SpinalLean.P5roots.obs SpinalLean.P5roots.obsP0 SpinalLean.P5roots.p0_sel
       SpinalLean.P5roots.obsOnlyAdd SpinalLean.P5roots.obsOnlyHint)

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

# 1. Each Lean version: P5u, P5b, P5d and P5j as in ../../composition/check.sh, then RootsNative.lean
# and a dump of the P5roots roots with the unpatched Dump.lean.
native() ( # side, Lean version
  cd "$imports/.build/$1"
  export PATH="$BUILD/lean-$2-$LEAN_PLATFORM/bin:/usr/bin:/bin"
  [[ $(lean --short-version) == "$2" ]]
  echo "$1: Lean $2, commit $(lean --githash)" >&2
  out=$tmp/$1
  mkdir -p "$out/dump"
  lake env bash -euc '
    add=$1 here=$2 out=$3 compat=$4
    shift 4
    export LEAN_PATH="$out:$LEAN_PATH"
    flags=(-s131072 -DwarningAsError=true)
    lean "${flags[@]}" --root="$add/parameters" -o "$out/Parameters.olean" "$add/parameters/Parameters.lean" >&2
    cp "$add/decode/P5b.lean" SpinalLeanRiscv/
    lean "${flags[@]}" -o .lake/build/lib/lean/SpinalLeanRiscv/P5b.olean SpinalLeanRiscv/P5b.lean >&2
    lean "${flags[@]}" --root="$add/openDecode" -o "$out/P5d.olean" "$add/openDecode/P5d.lean" >&2
    lean "${flags[@]}" --root="$add/composition" -o "$out/P5j.olean" "$add/composition/P5j.lean" >&2
    lean "${flags[@]}" --root="$here" -o "$out/RootsNative.olean" "$here/RootsNative.lean"
    lean --run "$compat/lean/Dump.lean" "$out/dump" RootsNative "$@" >&2
  ' bash "$add" "$here" "$out" "$compat" "${roots[@]}"
)
native base "$LEAN_VERSION" | tee "$tmp/native-base.txt"
compare "$here/expected-base.txt" "$tmp/native-base.txt" || die 'the Lean 4.29.0 report differs from expected-base.txt'
native target "$TARGET_VERSION" | tee "$tmp/native-target.txt"
compare "$here/expected-target.txt" "$tmp/native-target.txt" || die 'the Lean 4.36.0 report differs from expected-target.txt'
# The same statements on both versions. Only the axiom lines may differ.
diff -u <(grep -v '^  AXIOMS ' "$tmp/native-base.txt") <(grep -v '^  AXIOMS ' "$tmp/native-target.txt") ||
  die 'the two versions report different statements'

# 2. Each kernel rebuilds the other version's closure of obs from its dump and relates it to its own
# constants: forward in the Lean 4.36.0 kernel, reverse in the Lean 4.29.0 kernel.
cross() ( # kernel side, its Lean version, other side, its Lean version, rebuilt dump directory, facts file
  # The negative call captures the exit status, which disables implicit errexit.
  cd "$imports/.build/$1" || exit 2
  export PATH="$BUILD/lean-$2-$LEAN_PLATFORM/bin:/usr/bin:/bin"
  [[ $(lean --short-version) == "$2" ]] || exit 2
  cp "$compat/lean/Transport.lean" "$tmp/$1/" || exit 2
  P5ROOTS_KERNEL="$2" P5ROOTS_OTHER="$4" P5ROOTS_BASE="$5" P5ROOTS_TARGET="$tmp/$1/dump" P5ROOTS_FACTS="$6" \
  P5T_BASE="$imports/.build/$3/dump" P5T_TARGET="$imports/.build/$1/dump" lake env bash -euc '
    out=$1 roots=$2
    shift 2
    export LEAN_PATH="$out:$LEAN_PATH"
    lean "$@" --root="$out" -o "$out/Transport.olean" "$out/Transport.lean"
    lean "$@" "$roots"
  ' bash "$tmp/$1" "$here/Roots.lean" "${flags[@]}"
)
cross target "$TARGET_VERSION" base "$LEAN_VERSION" "$tmp/base/dump" "$tmp/forward.tsv" | tee "$tmp/forward.txt"
compare "$here/expected-forward.txt" "$tmp/forward.txt" || die 'the Lean 4.36.0 kernel report differs from expected-forward.txt'
cross base "$LEAN_VERSION" target "$TARGET_VERSION" "$tmp/target/dump" "$tmp/reverse.tsv" | tee "$tmp/reverse.txt"
compare "$here/expected-reverse.txt" "$tmp/reverse.txt" || die 'the Lean 4.29.0 kernel report differs from expected-reverse.txt'

# 3. The classification of every P5t ledger entry and of the library changes.
python3 -I -B "$here/classify.py" "$add/transport/results.tsv" "$tmp/forward.tsv" "$tmp/reverse.tsv" \
  "$tmp/native-base.txt" "$tmp/native-target.txt" "$tmp/classification.tsv" | tee "$tmp/classify.txt"
compare "$here/expected-classify.txt" "$tmp/classify.txt" || die 'the class counts differ from expected-classify.txt'
cmp "$here/classification.tsv" "$tmp/classification.tsv" || die 'the classification differs from classification.tsv'
# 4. The scope facts again from the dumps, independently of Lean: the Dump.lean rule, the LIBRARY rows and
# the domain guard of p0_sel, with the scope controls.
python3 -I -B "$here/scope.py" "$tmp/base/dump" "$tmp/target/dump" "$tmp/forward.tsv" "$tmp/reverse.tsv" \
  "$tmp/classification.tsv" | tee "$tmp/scope.txt"
compare "$here/expected-scope.txt" "$tmp/scope.txt" || die 'the scope check differs from expected-scope.txt'

# Controls of the harness. The comparison must notice each removed rejection.
for side in base target; do
  while IFS= read -r line; do
    grep -Fxv -- "$line" "$tmp/native-$side.txt" > "$tmp/fault.txt" || true
    if compare "$here/expected-$side.txt" "$tmp/fault.txt" > /dev/null; then die "accepted a report without: $line"; fi
    echo "REJECTED $side report without: $line"
  done < <(grep '^REJECTED ' "$here/expected-$side.txt")
done
while IFS= read -r line; do
  grep -Fxv -- "$line" "$tmp/scope.txt" > "$tmp/fault.txt" || true
  if compare "$here/expected-scope.txt" "$tmp/fault.txt" > /dev/null; then die "accepted a scope report without: $line"; fi
done < <(grep -E '^(REJECTED|GUARD|ACCEPTED) |^KERNEL ' "$here/expected-scope.txt")
echo 'REJECTED a scope report without any one of its KERNEL, REJECTED or ACCEPTED lines'
# Controls of the classification. Each must change the tracked table for the stated reason.
python3 -I -B "$here/classify.py" --controls "$add/transport/results.tsv" "$tmp/forward.tsv" "$tmp/reverse.tsv" \
  "$tmp/native-base.txt" "$tmp/native-target.txt" "$here/classification.tsv"
# The rebuilt terms must come from the other version's dump. With the kernel's own dump in its place,
# the run must stop at the comparison with the P5a dump of the other version.
status=0
cross target "$TARGET_VERSION" base "$LEAN_VERSION" "$tmp/target/dump" "$tmp/same.tsv" > "$tmp/same.txt" 2>&1 || status=$?
[[ $status == 1 ]] || die "target dump as base expected exit 1, got $status"
# The pinned kernel traverses the model blocks in a deterministic order.
printf '%s\n' \
  "KERNEL Lean $TARGET_VERSION: rebuild the Lean $LEAN_VERSION terms, compare with the Lean $TARGET_VERSION constants" \
  "$here/Roots.lean:167:0: error: the Lean $LEAN_VERSION block LeanRV64D.Functions.check_CSR_access differs from P5a" |
  diff -u - "$tmp/same.txt" || die 'the target dump as base failed for another reason'
echo 'REJECTED the Lean 4.36.0 dump as the Lean 4.29.0 terms: its model blocks differ from the P5a base dump'
echo 'PASS P5roots classification of the P5t ledger for the selected P0 computation, controls rejected'
