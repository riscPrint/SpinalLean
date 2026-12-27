# Shared paths and pins. Source this file. It changes nothing outside BUILD.
set -euo pipefail
# Variables such as LEAN_PATH and LAKE_HOME can make Lean use files outside the checked toolchain.
thread_budget=${LEAN_NUM_THREADS-}
for v in $(compgen -e | grep -E '^(LEAN|LAKE|ELAN)' | grep -vE '^LEAN_(BASE|TARGET)$' || true); do unset "$v"; done
# Only restore a decimal worker count. Never restore paths or compiler options.
if [[ -n $thread_budget ]]; then
  [[ $thread_budget =~ ^[1-9][0-9]{0,2}$ ]] || { echo "Invalid LEAN_NUM_THREADS" >&2; exit 2; }
  export LEAN_NUM_THREADS=$thread_budget
fi
unset thread_budget
ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
BUILD=$ROOT/.build
source "$ROOT/pins.env"
mkdir -p "$BUILD"


case "$(uname -s)-$(uname -m)" in
  Darwin-arm64) LEAN_PLATFORM=darwin_aarch64 ;;
  Linux-x86_64) LEAN_PLATFORM=linux ;;
  Linux-aarch64) LEAN_PLATFORM=linux_aarch64 ;;
  *) echo "No pinned Lean archive for $(uname -s)-$(uname -m)" >&2; exit 2 ;;
esac
LEAN_HOME=$BUILD/lean-$LEAN_VERSION-$LEAN_PLATFORM

sha256() { if command -v sha256sum >/dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }

# Print "<hash>  <relative path>" for every file below a directory.
tree_hashes() (cd "$1" && find . -type f -not -path '*/.lake/*' | LC_ALL=C sort | sed 's|^\./||' | while read -r f; do sha256 "$f"; done)

# Check out one exact commit in an empty directory.
checkout() { # repo rev dir
  [[ -d $3/.git ]] || { git init -q "$3"; git -C "$3" remote add origin "$1"; }
  git -C "$3" cat-file -e "$2^{commit}" 2>/dev/null || git -C "$3" fetch -q --depth 1 origin "$2"
  git -C "$3" checkout -q --detach "$2"
  [[ $(git -C "$3" rev-parse HEAD) == "$2" && -z $(git -C "$3" status --porcelain) ]] ||
    { echo "$3 is not a clean checkout of $2" >&2; exit 1; }
}
