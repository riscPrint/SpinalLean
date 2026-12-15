#!/usr/bin/env bash
# Change the generated SUB and SUBW clauses in temporary copies. The proofs must then fail.
# Run scripts/check.sh first. Each of the two mutants rebuilds one large model file.
source "$(dirname "${BASH_SOURCE[0]}")/../scripts/common.sh"
"$ROOT/scripts/prepare.sh"
export PATH=$LEAN_HOME/bin:$PATH
work=$OUT/mutant
trap 'rm -rf "$work"' EXIT

mutant() { # name, then each text that the failed goals must show
  local name=$1 text; shift
  cd "$SUB"; rm -rf "$work"; mkdir -p "$work/.build" "$work/sub"
  cp -Rp "$ROOT"/{SpinalLeanRiscv,SpinalLeanRiscv.lean,lakefile.toml,lake-manifest.json,lean-toolchain} "$work/"
  cp -Rp "$BUILD/generated" "$BUILD/lean-sail" "$work/.build/"
  cp -Rp "$SUB"/{SpinalLeanRiscvSub,SpinalLeanRiscvSub.lean,lakefile.toml,lake-manifest.json,lean-toolchain} "$work/sub/"
  python3 -I - "$name" "$work/.build/generated/model/LeanRV64D/InstsEnd.lean" <<'P'
import sys
name, path = sys.argv[1:]
edits = {
    "swapped-operands": (
        ("def execute_RTYPE ", "| .SUB => (pure ((← (rX_bits rs1)) - (← (rX_bits rs2))))",
                              "| .SUB => (do let a ← rX_bits rs1; let b ← rX_bits rs2; pure (b - a))"),
        ("def execute_RTYPEW ", "| .SUBW => (rs1_val - rs2_val)", "| .SUBW => (rs2_val - rs1_val)"),
    ),
    "zero-extension": (
        ("def execute_RTYPEW ", "(sign_extend (m := 64) result)", "(match op with | .SUBW => zero_extend (m := 64) result | _ => sign_extend (m := 64) result)"),
    ),
}[name]
text = open(path, encoding="utf-8").read()
for clause, old, new in edits:
    start = text.index(clause)
    end = text.index("\ndef ", start)
    body = text[start:end]
    assert body.count(old) == 1, clause
    text = text[:start] + body.replace(old, new) + text[end:]
open(path, "w", encoding="utf-8").write(text)
P
  cd "$work/sub"
  lake build LeanRV64D.InstsEnd > "$OUT/mutant-$name-model.log" 2>&1 || { echo "FAIL the $name model does not build" >&2; exit 1; }
  # The mutants keep ADD and ADDW, so the proofs of the pilot must still pass.
  lake build SpinalLeanRiscv > "$OUT/mutant-$name-pilot.log" 2>&1 || { echo "FAIL the $name model breaks the pilot" >&2; exit 1; }
  if lake build SpinalLeanRiscvSub.Execution > "$OUT/mutant-$name.log" 2>&1; then
    echo "FAIL the proofs accepted the $name model" >&2; exit 1
  fi
  for text in "$@"; do
    grep -qF -- "$text" "$OUT/mutant-$name.log" || { cat "$OUT/mutant-$name.log" >&2; echo "FAIL no goal with: $text" >&2; exit 1; }
  done
  grep '^error: SpinalLeanRiscvSub' "$OUT/mutant-$name.log" || { echo "FAIL the error is not in this package" >&2; exit 1; }
  echo "PASS the proofs fail on the $name model"
}

# The SUB mutant keeps the order of the register reads. Only the subtraction changes.
mutant swapped-operands "wX_bits rd (b - a)" "Sail.BitVec.extractLsb b 31 0 - Sail.BitVec.extractLsb a 31 0"
mutant zero-extension "wX_bits rd (zero_extend (Sail.BitVec.extractLsb a 31 0 - Sail.BitVec.extractLsb b 31 0))"
