#!/usr/bin/env bash
# Change the generated ADD and ADDW clauses in a temporary copy. The proofs must then fail.
# Run scripts/check.sh first. This test takes about three minutes.
source "$(dirname "${BASH_SOURCE[0]}")/../scripts/common.sh"
"$ROOT/scripts/prepare.sh"
export PATH=$LEAN_HOME/bin:$PATH
work=$BUILD/mutant
trap 'rm -rf "$work"' EXIT
rm -rf "$work"; mkdir -p "$work/.build"
cp -Rp "$ROOT/SpinalLeanRiscv" "$ROOT/SpinalLeanRiscv.lean" "$ROOT/lakefile.toml" "$ROOT/lean-toolchain" "$work/"
cp -Rp "$BUILD/generated" "$BUILD/lean-sail" "$work/.build/"
python3 -I - "$work/.build/generated/model/LeanRV64D/InstsEnd.lean" <<'P'
import sys
path = sys.argv[1]
text = open(path).read()
for clause, old, new in (
    ("def execute_RTYPEW ", "(sign_extend (m := 64) result)", "(zero_extend (m := 64) result)"),
    ("def execute_RTYPE ", "(← (rX_bits rs1)) + (← (rX_bits rs2))", "(← (rX_bits rs1)) - (← (rX_bits rs2))"),
):
    start = text.index(clause)
    end = text.index("\ndef ", start)
    body = text[start:end]
    assert body.count(old) == 1, clause
    text = text[:start] + body.replace(old, new) + text[end:]
open(path, "w").write(text)
P
cd "$work"
lake build LeanRV64D.InstsEnd
if lake build SpinalLeanRiscv > "$BUILD/mutant.log" 2>&1; then echo "FAIL the proofs accepted a changed model" >&2; exit 1; fi
for changed in "wX_bits rd (a - b)" "wX_bits rd (zero_extend "; do
  grep -qF "$changed" "$BUILD/mutant.log" || { cat "$BUILD/mutant.log" >&2; exit 1; }
done
grep '^error: SpinalLeanRiscv' "$BUILD/mutant.log"
echo "PASS both proofs fail when the generated ADD and ADDW clauses change"
