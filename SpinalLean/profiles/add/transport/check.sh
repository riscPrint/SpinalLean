#!/usr/bin/env bash
# Run with scripts/with-lock.sh boom. P5a verifies both models first.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
imports=$here/../import
compat=$here/../../../compat
rm -f "$imports/.build/transport.tsv"
"$imports/run.sh"
source "$imports/.build/riscv/scripts/common.sh"
source "$compat/pins.env"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export PATH="$BUILD/lean-$TARGET_VERSION-$LEAN_PLATFORM/bin:/usr/bin:/bin"
cd "$imports/.build/target"
test "$(lean --short-version)" = "$TARGET_VERSION"
cp "$compat/lean/Transport.lean" "$tmp/"
patch -s -F0 -d "$tmp" -p0 < "$here/search.patch"
lake env lean --root="$tmp" -o "$tmp/Transport.olean" "$tmp/Transport.lean"
lake env bash -euc '
  export LEAN_PATH="$1:$LEAN_PATH"
  python3 -I "$2/run.py"
' bash "$tmp" "$here"
