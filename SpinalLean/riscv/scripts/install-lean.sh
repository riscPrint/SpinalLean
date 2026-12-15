#!/usr/bin/env bash
# Install a pinned Lean toolchain in BUILD, or check an installed one. elan and its defaults are not used.
# Usage: install-lean.sh [version sha256 [existing tree]]. The default is the pinned version in pins.env.
# Each run compares the whole tree with the pinned archive. A cached tree is never trusted.
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
version=${1:-$LEAN_VERSION}
pin=LEAN_SHA256_$LEAN_PLATFORM
want=${2:-${!pin}}
home=${3:-$BUILD/lean-$version-$LEAN_PLATFORM}
name=lean-$version-$LEAN_PLATFORM
archive=$name.tar.zst
cd "$BUILD"
[[ -f $archive ]] || { curl -sSfL -o "$archive.part" "https://github.com/leanprover/lean4/releases/download/v$version/$archive"; mv "$archive.part" "$archive"; }
got=$(sha256 "$archive" | cut -d' ' -f1)
[[ $got == "$want" ]] || { echo "Checksum mismatch for $archive: $got" >&2; exit 1; }
if [[ ! -e $home && -z ${3:-} ]]; then
  rm -rf lean-unpack; mkdir lean-unpack
  tar -xf "$archive" -C lean-unpack
  mv "lean-unpack/$name" "$home"
  rmdir lean-unpack
fi
python3 -I "$ROOT/scripts/verify_lean.py" "$archive" "$want" "$home"
