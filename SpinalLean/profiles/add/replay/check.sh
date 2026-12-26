#!/usr/bin/env bash
# P5e. Run under scripts/with-lock.sh boom after ../import/run.sh in this checkout.
# Export the open P5j terms and the links to the originals separately. Replay each export
# with a program that loads no model or proof .olean file. Check the three controls.
# P5E_LOGS=DIR keeps the text logs. P5E_TMP=DIR (new or empty) keeps all output for a review.
# Otherwise all output is removed on exit. P5E_NANODA_LINK=SECONDS limits nanoda on the link
# export (default 600). A link timeout is UNKNOWN (exit 2).
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
add=$(cd "$here/.." && pwd)
imports=$add/import
source "$add/../../compat/checks.sh"
fresh_dir() {
  local entries
  mkdir -p "$1"
  entries=$(ls -Aq "$1")
  [[ -z $entries ]] || die "$2 is not empty"
}
if [[ -n ${P5E_LOGS:-} ]]; then
  fresh_dir "$P5E_LOGS" P5E_LOGS
  P5E_LOGS=$(cd "$P5E_LOGS" && pwd)
fi
"$imports/check.sh"
source "$imports/.build/riscv/scripts/common.sh"
source "$add/../../compat/pins.env"
if [[ -n ${P5E_TMP:-} ]]; then
  fresh_dir "$P5E_TMP" P5E_TMP
  [[ -z ${P5E_LOGS:-} || ! $P5E_TMP -ef $P5E_LOGS ]] || die "P5E_TMP and P5E_LOGS must differ"
  tmp=$(cd "$P5E_TMP" && pwd)
else
  tmp=$(mktemp -d)
fi
finish() {
  local status=$?
  if [[ -n ${P5E_LOGS:-} && -f $tmp/target.txt ]]; then
    mkdir -p "$P5E_LOGS/target"
    cp "$tmp/target.txt" "$P5E_LOGS/"
    shopt -s nullglob
    for file in "$tmp/target"/*.{log,txt,json,sha256}; do cp "$file" "$P5E_LOGS/target/"; done
  fi
  if [[ -z ${P5E_TMP:-} ]]; then rm -rf "$tmp"; fi
  exit "$status"
}
trap finish EXIT
python3 -I "$here/faults.py" externals "$imports/evidence/axioms.txt" "$tmp"
# An open definition outside the ADD and NTL path. F3 declares it as an axiom.
hidden=SpinalLean.Add.Open.LeanRV64D.Functions.execute_F_BIN_RM_TYPE_H

open_roots=(SpinalLean.Add.Open.LeanRV64D.Functions.ext_decode SpinalLean.Add.Open.LeanRV64D.Functions.execute
  SpinalLean.P5j.selected SpinalLean.P5j.Composes SpinalLean.P5j.open_word)
link_roots=(SpinalLean.Add.Specialize.LeanRV64D.Functions.ext_decode SpinalLean.Add.Specialize.LeanRV64D.Functions.execute
  SpinalLean.P5j.original_word)
required_roots=(SpinalLean.P5e.Required.addResult SpinalLean.P5e.Required.selected SpinalLean.P5e.Required.Composes)

# Compile the reviewed P5u, P5b, P5d and P5j sources, the restatements and the two controls
# that need Lean. Write the exports. This is the only step that reads model .olean files.
build() (
  cd "$imports/.build/$1"
  out=$2
  mkdir -p "$out"/{src,hidden,changed,x}
  python3 -I "$here/faults.py" parameters "$add/parameters/Parameters.lean" "$out/x/Parameters.lean"
  python3 -I "$here/faults.py" link "$add/composition/P5j.lean" "$out/x/P5j.lean"
  lake env bash -euc '
    add=$1 here=$2 out=$3
    shift 3
    flags=(-s131072 -DwarningAsError=true)
    base=$LEAN_PATH
    cp "$add/decode/P5b.lean" SpinalLeanRiscv/
    lean "${flags[@]}" -o .lake/build/lib/lean/SpinalLeanRiscv/P5b.olean SpinalLeanRiscv/P5b.lean
    compile() { lean "${flags[@]}" --root="$(dirname "$2")" -o "$1/$(basename "$2" .lean).olean" "$2"; }
    export LEAN_PATH="$out/src:$base"
    compile "$out/src" "$add/parameters/Parameters.lean"
    compile "$out/src" "$add/openDecode/P5d.lean"
    compile "$out/src" "$add/composition/P5j.lean"
    compile "$out/src" "$here/Walk.lean"
    compile "$out/src" "$here/Required.lean"
    P5E_OUT=$out lean "${flags[@]}" "$here/Deps.lean"
    roots=("$@")
    leanexport P5j -- "${roots[@]:0:5}" > "$out/open.ndjson"
    leanexport P5j -- "${roots[@]:5:3}" > "$out/link.ndjson"
    leanexport Required -- "${roots[@]:8:3}" > "$out/required.ndjson"
    # F1: the open terms keep riscv_f16Add. Same names and statements.
    export LEAN_PATH="$out/hidden:$base"
    compile "$out/hidden" "$out/x/Parameters.lean"
    compile "$out/hidden" "$add/openDecode/P5d.lean"
    compile "$out/hidden" "$add/composition/P5j.lean"
    leanexport P5j -- "${roots[@]:0:5}" > "$out/open-hidden.ndjson"
    # F2: original_word links a changed decoder under its correct name.
    export LEAN_PATH="$out/changed:$out/src:$base"
    compile "$out/changed" "$out/x/P5j.lean"
    leanexport P5j -- "${roots[@]:5:3}" > "$out/link-changed.ndjson"
  ' bash "$add" "$here" "$out" "${open_roots[@]}" "${link_roots[@]}" "${required_roots[@]}"
)

side() (
  side=$1 version=$2
  toolchain=$BUILD/lean-$version-$LEAN_PLATFORM
  export PATH="$toolchain/bin:/usr/bin:/bin"
  [[ $(lean --short-version) == "$version" ]]
  echo "$side: Lean $version, commit $(lean --githash)"
  out=$tmp/$side
  build "$side" "$out"
  # The replay program is built from its two source files with this toolchain only.
  mkdir "$out/replay"
  cp "$here"/{Walk.lean,Replay.lean,lakefile.toml} "$out/replay/"
  (cd "$out/replay" && env -u LEAN_PATH lake build > build.log 2>&1) || { cat "$out/replay/build.log"; die "replay build failed"; }
  python3 -I "$here/faults.py" axiom "$out/open.ndjson" "$out/open-axiom.ndjson" "$hidden"
  cd "$out"
  sha256 open.ndjson link.ndjson required.ndjson open-hidden.ndjson link-changed.ndjson open-axiom.ndjson > exports.sha256
  head -5 exports.sha256
  manifest=$(sha256 exports.sha256)
  status=0
  env -u LEAN_PATH python3 -I -u "$here/verify.py" || status=$?
  [[ $(sha256 exports.sha256) == "$manifest" ]] || die 'export manifest changed during replay'
  sha256 -c exports.sha256 > hashes.log || { cat hashes.log; die 'exports changed during replay'; }
  if [[ $status == 2 ]] && grep -Eq '^nanoda-link: timed out after [0-9]+ s$' statuses.log; then
    echo "UNKNOWN P5e: nanoda-link timed out after ${P5E_NANODA_LINK:-600} s"
    exit 2
  fi
  [[ $status == 0 ]] || die "replay verification failed (exit $status)"
  echo "PASS $side P5e replay of the open terms and the links, and all three controls"
)

# Lean 4.29.0 ships neither leanexport nor an export parser. Only the target can write and replay
# an export. P5j checks the same sources on the base toolchain.
for tool in leanexport nanoda_bin; do
  [[ ! -e $BUILD/lean-$LEAN_VERSION-$LEAN_PLATFORM/bin/$tool ]] || die "base Lean $LEAN_VERSION has $tool: add the base replay"
done
echo "base: Lean $LEAN_VERSION has no leanexport or nanoda_bin, so no base export is replayed"
side target "$TARGET_VERSION" 2>&1 | tee "$tmp/target.txt"
grep -q '^PASS target ' "$tmp/target.txt"
echo "PASS P5e on Lean $TARGET_VERSION"
