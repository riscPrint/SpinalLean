#!/usr/bin/env bash
# Check the Sail reference: pinned inputs, kernel-checked proofs, dependency audit, negative cases.
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
"$ROOT/scripts/prepare.sh"
export PATH=$LEAN_HOME/bin:$PATH
cd "$ROOT"
lean --version
lake build SpinalLeanRiscv SpinalLeanRiscv.Audit
# Check every declaration again in an empty kernel environment, including Lean core and the Sail model.
lake env leanchecker --fresh SpinalLeanRiscv.Dispatch
echo "PASS leanchecker"
lake env lean tests/Audit.lean > "$BUILD/audit.txt"
diff "$ROOT/evidence/audit.txt" "$BUILD/audit.txt"
echo "PASS dependency audit"
for f in tests/negative/*.lean; do
  want=$(sed -n '1s/^-- expect: //p' "$f")
  if log=$(lake env lean "$f" 2>&1); then echo "FAIL $f was accepted" >&2; exit 1; fi
  grep -qF -- "$want" <<<"$log" || { echo "FAIL $f gave a different error:" >&2; echo "$log" >&2; exit 1; }
  echo "PASS rejected $f"
done
