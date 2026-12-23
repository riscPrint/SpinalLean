#!/usr/bin/env bash
# P5e. Run under scripts/with-lock.sh boom after ../import/run.sh in this checkout.
# Export the open P5j terms and the links to the originals separately. Replay each export
# with a program that loads no model or proof .olean file. Check the three controls.
# P5E_LOGS=DIR keeps the text logs. P5E_TMP=DIR (new or empty) keeps all output for a review.
# Otherwise all output is removed on exit. P5E_NANODA_LINK=SECONDS limits nanoda on the link
# export (default 600). An expired limit gives no verdict and is reported as such.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
add=$(cd "$here/.." && pwd)
imports=$add/import
"$imports/check.sh"
source "$imports/.build/riscv/scripts/common.sh"
source "$add/../../compat/pins.env"
source "$add/../../compat/checks.sh"
if [[ -n ${P5E_TMP:-} ]]; then
  mkdir -p "$P5E_TMP"
  [[ -z $(ls -A "$P5E_TMP") ]] || die "P5E_TMP is not empty"
  tmp=$(cd "$P5E_TMP" && pwd)
else
  tmp=$(mktemp -d)
  trap 'rm -rf "$tmp"' EXIT
fi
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

replay() {
  local out=$1 name=$2 want=$3
  shift 3
  env -u LEAN_PATH "$out/replay/.lake/build/bin/replay" "$@" > "$out/$name.log" 2>&1 && status=0 || status=$?
  tail -1 "$out/$name.log"
  [[ $(tail -1 "$out/$name.log") == "$want" ]] || { cat "$out/$name.log"; die "$name: unexpected result"; }
  [[ $want != ACCEPTED* || $status == 0 ]] || die "$name: exit status $status"
}

side() (
  side=$1 version=$2
  toolchain=$BUILD/lean-$version-$LEAN_PLATFORM
  export PATH="$toolchain/bin:/usr/bin:/bin"
  [[ $(lean --short-version) == "$version" ]]
  echo "$side: Lean $version, commit $(lean --githash)"
  out=$tmp/$side
  build "$side" "$out"
  for f in open link required open-hidden link-changed; do sha256 "$out/$f.ndjson" | sed "s|$out/||"; done
  # The replay program is built from its two source files with this toolchain only.
  mkdir "$out/replay"
  cp "$here"/{Walk.lean,Replay.lean,lakefile.toml} "$out/replay/"
  (cd "$out/replay" && env -u LEAN_PATH lake build > build.log 2>&1) || { cat "$out/replay/build.log"; die "replay build failed"; }
  x=("$tmp/execute.txt" "$tmp/decode.txt")
  python3 -I "$here/faults.py" axiom "$out/open.ndjson" "$out/open-axiom.ndjson" "$hidden"
  replay "$out" open ACCEPTED\ open open "$out/open.ndjson" "$out/required.ndjson" "${x[@]}" "$out/open-replay.txt"
  replay "$out" link ACCEPTED\ link link "$out/link.ndjson" "$out/open.ndjson" "$out/required.ndjson" "${x[@]}" "$out/link-replay.txt"
  diff -u "$out/open-source.txt" "$out/open-replay.txt"
  diff -u "$out/link-source.txt" "$out/link-replay.txt"
  echo "dependency lists of the replay equal the elaborated environment: open $(grep -c . "$out/open-replay.txt") lines, link $(grep -c . "$out/link-replay.txt") lines"
  # Two further kernels replay each export from an empty environment.
  (cd "$out" && leanchecker --from-export open.ndjson && leanchecker --from-export link.ndjson)
  nanoda() {
    python3 -I -c 'import json, sys; print(json.dumps({"export_file_path": sys.argv[1], "permitted_axioms": sys.argv[2:],
      "unpermitted_axiom_hard_error": True, "nat_extension": True, "string_extension": True, "print_success_message": True}))' \
      "$@" > "$out/nanoda.json"
    local start=$SECONDS
    perl -e 'alarm shift; exec @ARGV or die' "$limit" "$toolchain/bin/nanoda_bin" "$out/nanoda.json" > "$out/nanoda.log" 2>&1 && s=0 || s=$?
    echo "nanoda $(basename "$1"): exit $s after $((SECONDS - start)) s"
    head -3 "$out/nanoda.log"
    cat "$out/nanoda.log" >> "$out/nanoda-all.log"
    return "$s"
  }
  foundations=(propext Classical.choice Quot.sound)
  limit=0
  nanoda "$out/open.ndjson" "${foundations[@]}"
  limit=${P5E_NANODA_LINK:-600}
  if nanoda "$out/link.ndjson" "${foundations[@]}" $(cat "${x[@]}"); then :
  elif [[ $s == 142 ]]; then echo "nanoda link: NO VERDICT, stopped at the limit of $limit s"
  else die "nanoda rejects the link export"; fi
  limit=0
  # Controls. Each must fail for the expected reasons only. F1 and F3 pass every statement check.
  # F1 also exposes the original operation itself in the open export. The F3 definition leaves
  # its own helpers without a user.
  replay "$out" open-hidden 'REJECTED open: [LINK_IN_OPEN_EXPORT, EXTERNAL_AXIOM]' open "$out/open-hidden.ndjson" "$out/required.ndjson" "${x[@]}" "$out/hidden-replay.txt"
  grep -Fxq 'FAIL EXTERNAL_AXIOM: SpinalLean.P5j.open_word depends on axiom riscv_f16Add' "$out/open-hidden.log"
  grep -Fxq 'FAIL LINK_IN_OPEN_EXPORT: riscv_f16Add' "$out/open-hidden.log"
  grep -Fq 'OK SpinalLean.P5j.open_word has exactly the required statement' "$out/open-hidden.log"
  replay "$out" open-axiom 'REJECTED open: [EXTERNAL_AXIOM, EXTRA]' open "$out/open-axiom.ndjson" "$out/required.ndjson" "${x[@]}" "$out/axiom-replay.txt"
  grep -Fxq "FAIL EXTERNAL_AXIOM: SpinalLean.P5j.open_word depends on axiom $hidden" "$out/open-axiom.log"
  grep -Fq 'OK SpinalLean.P5j.open_word has exactly the required statement' "$out/open-axiom.log"
  [[ $(grep -c '^FAIL EXTRA: ' "$out/open-axiom.log") == 2 ]]
  replay "$out" link-changed 'REJECTED link: [STATEMENT]' link "$out/link-changed.ndjson" "$out/open.ndjson" "$out/required.ndjson" "${x[@]}" "$out/changed-replay.txt"
  grep -Fxq 'FAIL STATEMENT: SpinalLean.P5j.original_word does not have the required statement' "$out/link-changed.log"
  # Stock leanchecker accepts the first two controls. Only the dependency audit rejects them.
  (cd "$out" && leanchecker --from-export open-hidden.ndjson && leanchecker --from-export open-axiom.ndjson)
  if nanoda "$out/open-hidden.ndjson" "${foundations[@]}"; then die "nanoda accepts F1"; fi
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
if [[ -n ${P5E_LOGS:-} ]]; then
  mkdir -p "$P5E_LOGS/target"
  cp "$tmp/target.txt" "$P5E_LOGS/"
  cp "$tmp/target"/*.log "$tmp/target"/*-source.txt "$tmp/target"/*-replay.txt "$P5E_LOGS/target/"
fi
echo "PASS P5e on Lean $TARGET_VERSION"
