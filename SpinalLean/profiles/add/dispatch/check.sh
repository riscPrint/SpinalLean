#!/usr/bin/env bash
# Run after ../import/run.sh under the same boom lock.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
out=$here/../import/.build
"$here/../import/check.sh"
source "$out/riscv/scripts/common.sh"
source "$here/../../../compat/pins.env"

check() (
  cd "$out/$1"
  export PATH="$BUILD/lean-$2-$LEAN_PLATFORM/bin:/usr/bin:/bin"
  echo "$1: Lean $(lean --short-version), commit $(lean --githash)"
  cp "$here/P5c.lean" SpinalLeanRiscv/
  lake build SpinalLeanRiscv.P5c > p5c-build.log 2>&1 ||
    { tail -40 p5c-build.log; exit 1; }
  lake env lean -DwarningAsError=true SpinalLeanRiscv/P5c.lean
  lake env lean -DwarningAsError=true "$here/Audit.lean" > p5c-audit.txt 2>&1 ||
    { head -40 p5c-audit.txt; tail -12 p5c-audit.txt; exit 1; }
  grep 'axioms as execute' p5c-audit.txt
)
check base "$LEAN_VERSION"
check target "$TARGET_VERSION"
diff -u "$out/base/p5c-audit.txt" "$out/target/p5c-audit.txt"
echo 'PASS P5c dispatch examples, negative controls and axiom comparison only'
