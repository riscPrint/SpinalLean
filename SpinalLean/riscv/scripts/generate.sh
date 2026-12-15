#!/usr/bin/env bash
# Generate the Lean RV64 model again with the official sail-riscv CMake target.
# Compare it with the stored model. With --update, replace the stored model.
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
out=$BUILD/regenerated
"$ROOT/scripts/install-sail.sh"
checkout "$SAIL_RISCV_REPO" "$SAIL_RISCV_REV" "$BUILD/sail-riscv"
[[ $(git -C "$BUILD/sail-riscv" rev-parse "HEAD^{tree}") == "$SAIL_RISCV_TREE" ]]
export PATH=$BUILD/opam/sail/bin:$PATH
rm -rf "$BUILD/cmake" "$out"
cmake -S "$BUILD/sail-riscv" -B "$BUILD/cmake" -DCMAKE_BUILD_TYPE=RelWithDebInfo
cmake --build "$BUILD/cmake" --target generated_lean_rv64d
[[ -z $(git -C "$BUILD/sail-riscv" status --porcelain) ]] || { echo "The model sources changed during generation" >&2; exit 1; }
mkdir "$out"
cp -R "$BUILD/cmake/model/Lean_RV64D" "$out/model"
cp "$BUILD/cmake/config/$SAIL_RISCV_CONFIG" "$out/config.json"
cp "$BUILD/sail-riscv/LICENCE" "$out/LICENCE"
# The generator selects the Lean version and the support library. Check that the pins agree.
grep -qx "leanprover/lean4:v$LEAN_VERSION" "$out/model/lean-toolchain"
tag=$(sed -n 's/^rev = "\(.*\)"$/\1/p' "$out/model/lakefile.toml")
git ls-remote "$LEAN_SAIL_REPO" "refs/tags/$tag" "refs/tags/$tag^{}" | grep -q "^$LEAN_SAIL_REV" ||
  { echo "lean-sail tag $tag does not name $LEAN_SAIL_REV" >&2; exit 1; }
z3 --version
if [[ ${1:-} == --update ]]; then
  mkdir -p "$ROOT/model"
  tree_hashes "$out" > "$ROOT/model/SHA256SUMS"
  python3 -I "$ROOT/scripts/pack.py" "$out" "$ROOT/model/lean-rv64d.tar.gz"
  rm -rf "$BUILD/generated"
fi
tree_hashes "$out" | diff "$ROOT/model/SHA256SUMS" - || { echo "The generated model differs from the stored model" >&2; exit 1; }
echo "MATCH: the generated model equals the stored model"
