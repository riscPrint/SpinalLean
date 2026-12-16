#!/usr/bin/env bash
# Run under scripts/with-lock.sh boom. All writes stay in this task's .build.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
sl=$(cd "$here/../../.." && pwd)
out=$here/.build
compat=$sl/compat
mkdir -p "$out/riscv"
rsync -a "$sl/riscv/"{scripts,pins.env,model} "$out/riscv/"
source "$out/riscv/scripts/common.sh"
source "$compat/pins.env"
source "$compat/checks.sh"

# The installer verifies the complete tree even on a cache hit.
"$ROOT/scripts/install-lean.sh"
pin=TARGET_SHA256_$LEAN_PLATFORM
"$ROOT/scripts/install-lean.sh" "$TARGET_VERSION" "${!pin}"
if [[ ! -d $BUILD/lean-sail ]]; then
  checkout "$LEAN_SAIL_REPO" "$LEAN_SAIL_REV" "$BUILD/lean-sail"
fi
mkdir -p "$BUILD/generated"
tar -xzf "$ROOT/model/lean-rv64d.tar.gz" -C "$BUILD/generated"
tree_hashes "$BUILD/generated" | diff "$ROOT/model/SHA256SUMS" -
[[ $(tree_hash "$BUILD/generated/model") == "$MODEL_TREE_SHA256" ]] || die 'wrong generated model'
[[ $(tree_hash "$BUILD/lean-sail") == "$LEAN_SAIL_TREE_SHA256" ]] || die 'wrong lean-sail'
grep -Fqx '          writeReg nextPC (BitVec.addInt (← readReg PC) 4)' \
  "$BUILD/generated/model/LeanRV64D/Step.lean" || die 'PC setup changed'

# Keep each version's Lake cache local. Apply only the reviewed patches to copies.
for side in base target; do
  project=$out/$side
  mkdir -p "$project/.build/generated"
  rsync -ac --delete --exclude .lake "$BUILD/generated/model/" "$project/.build/generated/model/"
  rsync -ac --delete --exclude .lake --exclude .git "$BUILD/lean-sail/" "$project/.build/lean-sail/"
  rsync -ac --delete "$sl/riscv/"{SpinalLeanRiscv,tests} "$project/"
  cp "$sl/riscv/"{SpinalLeanRiscv.lean,lakefile.toml,lake-manifest.json} "$project/"
  patch -s -d "$project" -p1 < "$compat/patches/support.patch"
  cp "$here/P5a.lean" "$project/SpinalLeanRiscv/"
done
model=.build/generated/model
patch -s -d "$out/target/$model" -p1 < "$compat/patches/generated-model.patch"
check_guards "$out/base/$model" "$out/target/$model" "${GUARD_SITES[@]}"

# The same explicit roots drive #print axioms and the term comparison.
roots=()
while read -r name; do roots+=("$name"); done < <(sed -n 's/^#print axioms //p' "$here/Audit.lean")
ev=$out/evidence
rm -rf "$ev"
mkdir "$ev"
printf 'root %s\n' "${roots[@]}" > "$ev/summary.txt"
inspect() (
  cd "$out/$1"
  export PATH="$2/bin:/usr/bin:/bin"
  echo "$1: Lean $(lean --short-version), commit $(lean --githash)"
  lake build SpinalLeanRiscv SpinalLeanRiscv.Audit SpinalLeanRiscv.P5a > build.log 2>&1 ||
    { tail -40 build.log; exit 1; }
  lake env lean "$here/Audit.lean" > audit.txt || { tail -40 audit.txt; exit 1; }
  mkdir -p dump
  lake env lean --run "$compat/lean/Dump.lean" dump SpinalLeanRiscv.P5a "${roots[@]}"
  for decl in "${roots[@]}"; do
    grep -Fq "def $decl " dump/model.txt || die "missing definition $decl"
  done
  sed '/ uses generated functions:/,$d' audit.txt > axioms.txt
  grep '^effects ' audit.txt > effects.txt
  sha256 dump/model.txt dump/core.txt audit.txt | sed "s/^/$1 /"
)
inspect base "$LEAN_HOME" | tee -a "$ev/summary.txt"
inspect target "$BUILD/lean-$TARGET_VERSION-$LEAN_PLATFORM" | tee -a "$ev/summary.txt"
for report in axioms effects; do
  diff -u "$out/base/$report.txt" "$out/target/$report.txt"
  cp "$out/base/$report.txt" "$ev/"
done
python3 -I "$compat/compare.py" "$out/base/dump" "$out/target/dump" \
  'P5a base to target (text only)' "$ev/changes" | tee -a "$ev/summary.txt"
"$here/check.sh"
