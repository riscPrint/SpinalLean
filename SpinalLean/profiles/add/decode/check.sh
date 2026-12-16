#!/usr/bin/env bash
# Run under scripts/with-lock.sh boom after ../import/run.sh in this checkout.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
out=$here/../import/.build
"$here/../import/check.sh"
source "$out/riscv/scripts/common.sh"
source "$here/../../../compat/pins.env"

check() (
  cd "$out/$1"
  export PATH="$2/bin:/usr/bin:/bin"
  lean --version
  cp "$here/P5b.lean" SpinalLeanRiscv/
  lake env lean -DwarningAsError=true -s65536 -o .lake/build/lib/lean/SpinalLeanRiscv/P5b.olean SpinalLeanRiscv/P5b.lean
  lake env lean -DwarningAsError=true "$here/Audit.lean" | tee p5b-audit.txt
  # Match the decoder's existing external dependency exactly. This grants no permission.
  for decl in decode_word decode_add decode_sub sub_not_add; do
    echo "SpinalLean.P5b.$decl"
    sed -n '/^LeanRV64D\.Functions\.ext_decode$/{n;p;n;p;}' "$here/../import/evidence/axioms.txt"
  done > p5b-expected.txt
  sed -n '/^SpinalLean\.P5b\.decode_word$/,$p' p5b-audit.txt | diff -u p5b-expected.txt -
  if lake env lean "$here/SubAsAdd.lean" > p5b-fault.txt 2>&1; then
    echo "FAIL accepted SUB as ADD" >&2
    exit 1
  fi
  cat p5b-fault.txt
  [[ $(grep -c 'error:' p5b-fault.txt) == 1 ]]
  grep -Fq 'Tactic `rfl` failed' p5b-fault.txt
  grep -Fq 'rop.SUB' p5b-fault.txt
  grep -Fq 'rop.ADD' p5b-fault.txt
  echo "PASS $1 P5b decode and SUB rejection"
)
check base "$LEAN_HOME"
check target "$BUILD/lean-$TARGET_VERSION-$LEAN_PLATFORM"
