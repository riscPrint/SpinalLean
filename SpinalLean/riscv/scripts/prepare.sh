#!/usr/bin/env bash
# Put the pinned Lean toolchain, the Lean support library and the stored model in BUILD.
# The first run needs the network. Later runs do not.
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
"$ROOT/scripts/install-lean.sh"
checkout "$LEAN_SAIL_REPO" "$LEAN_SAIL_REV" "$BUILD/lean-sail"
if [[ ! -d $BUILD/generated ]]; then
  rm -rf "$BUILD/generated.part"; mkdir "$BUILD/generated.part"
  tar -xzf "$ROOT/model/lean-rv64d.tar.gz" -C "$BUILD/generated.part"
  mv "$BUILD/generated.part" "$BUILD/generated"
fi
tree_hashes "$BUILD/generated" | diff "$ROOT/model/SHA256SUMS" - ||
  { echo "The model in $BUILD/generated differs from model/SHA256SUMS" >&2; exit 1; }
