#!/usr/bin/env bash
# P5tDecode. Run under scripts/with-lock.sh boom after ../../import/run.sh in this checkout.
# It reads the P5a dumps and both Lean projects. It writes only to a temporary directory.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
imports=$(cd "$here/../../import" && pwd)
decode=$(cd "$here/../../decode" && pwd)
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
base_path="$LEAN_HOME/bin:/usr/bin:/bin"
target_path="$BUILD/lean-$TARGET_VERSION-$LEAN_PLATFORM/bin:/usr/bin:/bin"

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

# Lean with the side's project and the modules of this run in $tmp/<side>.
side_lean() { # side, arguments
  local side=$1 path=$base_path
  shift
  [[ $side == target ]] && path=$target_path
  (
    cd "$imports/.build/$side"
    export PATH="$path"
    lake env bash -euc 'export LEAN_PATH="$1:$LEAN_PATH"; shift; lean "$@"' bash "$tmp/$side" "$@"
  )
}

# The reviewed P5b lemmas (encode, fields, reconstruct, addResult) as the module P5b of this run. The P5a
# projects are not changed.
mkdir "$tmp/base" "$tmp/target"
for side in base target; do
  cp "$decode/P5b.lean" "$tmp/$side/P5b.lean"
  side_lean "$side" "${flags[@]}" --root="$tmp/$side" -o "$tmp/$side/P5b.olean" "$tmp/$side/P5b.lean"
done

# 1. Lean 4.29.0: the statements of DecodeNative.lean about its own compiled encdec_backwards.
echo "base: Lean $LEAN_VERSION, commit $(PATH="$base_path" lean --githash)" >&2
[[ $(PATH="$base_path" lean --short-version) == "$LEAN_VERSION" ]]
side_lean base "${flags[@]}" "$here/DecodeNative.lean" | tee "$tmp/native-base.txt"
compare "$here/expected-base.txt" "$tmp/native-base.txt" || die 'the Lean 4.29.0 report differs from expected-base.txt'

# 2. Lean 4.36.0: the same file, compiled as a module for step 3.
echo "target: Lean $TARGET_VERSION, commit $(PATH="$target_path" lean --githash)" >&2
[[ $(PATH="$target_path" lean --short-version) == "$TARGET_VERSION" ]]
# The unpatched dump reader from compat. The P5t search patch is not used.
cp "$compat/lean/Transport.lean" "$here/DecodeNative.lean" "$tmp/target/"
side_lean target "${flags[@]}" --root="$tmp/target" -o "$tmp/target/Transport.olean" "$tmp/target/Transport.lean"
side_lean target "${flags[@]}" --root="$tmp/target" -o "$tmp/target/DecodeNative.olean" \
  "$tmp/target/DecodeNative.lean" | tee "$tmp/native-target.txt"
compare "$here/expected-target.txt" "$tmp/native-target.txt" ||
  die 'the Lean 4.36.0 report differs from expected-target.txt'
# The same statements on both versions. Only the axiom and support lines may differ.
diff -u <(grep -v '^  AXIOMS ' "$tmp/native-base.txt") <(grep -v '^  AXIOMS ' "$tmp/native-target.txt") ||
  die 'the two versions report different statements'

# 3. Lean 4.36.0: rebuild the Lean 4.29.0 term from the base dump and relate it to the target constant.
report() (
  export P5T_BASE="$1" P5T_TARGET="$imports/.build/target/dump"
  side_lean target "${flags[@]}" "$here/Decode.lean"
)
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
while IFS= read -r line; do
  grep -Fxv -- "$line" "$tmp/result.txt" > "$tmp/fault.txt" || true
  if compare "$here/expected.txt" "$tmp/fault.txt" > /dev/null; then die "accepted a report without: $line"; fi
  echo "REJECTED transport report without: $line"
done < <(grep '^REJECTED ' "$here/expected.txt")
# The base term must come from the base dump. With the target dump as base, the rebuild must stop.
if report "$imports/.build/target/dump" > "$tmp/same.txt" 2>&1; then die 'accepted the target dump as base'; fi
grep -Fq 'the base value of LeanRV64D.Functions.encdec_backwards is the target value' "$tmp/same.txt" ||
  { tail -5 "$tmp/same.txt"; die 'the target dump as base failed for another reason'; }
echo 'REJECTED target dump as base: the base value is the target value'

# Faulty specifications. Each one changes one line of decodeTerm. Each version must then reject exactly the
# theorem about the actual compiled decoder.
mutate() { # side, label, original line, faulty line
  local side=$1 label=$2 from=$3 to=$4 theorem=decode_term dir=$tmp/mutant-$1-$2 first next got
  mkdir -p "$dir"
  [[ $(grep -cFx -- "$from" "$here/DecodeNative.lean") == 1 ]] || die "no unique line for the $label mutant"
  awk -v from="$from" -v to="$to" '$0 == from { print to; next } 1' "$here/DecodeNative.lean" > "$dir/DecodeNative.lean"
  first=$(grep -n "^theorem $theorem " "$dir/DecodeNative.lean" | cut -d: -f1)
  next=$(awk -v start="$first" 'NR > start && /^(theorem|def|private|\/-)/ { print NR; exit }' "$dir/DecodeNative.lean")
  [[ -n $first && -n $next ]] || die "no theorem $theorem"
  if side_lean "$side" "${flags[@]}" "$dir/DecodeNative.lean" > "$dir/out.txt" 2>&1; then
    die "the $label mutant passed on $side"
  fi
  # A resource limit is not a rejection.
  if grep -Eq 'heartbeats|maximum recursion depth|deterministic timeout|stack overflow' "$dir/out.txt"; then
    head -20 "$dir/out.txt"; die "the $label mutant hit a resource limit on $side"
  fi
  got=$(sed -n "s|^$dir/DecodeNative.lean:\([0-9]*\):[0-9]*: error.*|\1|p" "$dir/out.txt" | head -1)
  [[ -n $got && $got -ge $first && $got -lt $next ]] ||
    { head -20 "$dir/out.txt"; die "the $label mutant failed outside $theorem on $side"; }
  echo "REJECTED $side mutant $label: $theorem fails at line $got"
}
add_line='    pure (.RTYPE (.Regidx j, .Regidx i, .Regidx d, .ADD))'
for side in base target; do
  mutate "$side" 'with swapped rs1 and rs2' "$add_line" '    pure (.RTYPE (.Regidx i, .Regidx j, .Regidx d, .ADD))'
  mutate "$side" 'with rd as rs1' "$add_line" '    pure (.RTYPE (.Regidx j, .Regidx d, .Regidx d, .ADD))'
  mutate "$side" 'with swapped NTL.P1 and NTL.PALL' \
    '  if d = 0 ∧ i = 0 ∧ j = 2 then pure (.NTL .NTL_P1)' '  if d = 0 ∧ i = 0 ∧ j = 2 then pure (.NTL .NTL_PALL)'
  mutate "$side" 'without the Zicfilp read' \
    '  else currentlyEnabled .Ext_Zicfilp >>= fun _ =>' '  else pure () >>= fun _ =>'
done
echo 'PASS P5tDecode local transport of encdec_backwards on every P0 word, controls rejected'
echo 'OPEN P5tDecode unrestricted transport of encdec_backwards and full transport: see the UNRESTRICTED lines and the toolchain constants'
