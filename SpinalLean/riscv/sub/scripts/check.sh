#!/usr/bin/env bash
# Check the SUB and SUBW references on the pinned Lean 4.29.0: proofs, kernel replay, audit, negative tests.
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
"$ROOT/scripts/prepare.sh"
export PATH=$LEAN_HOME/bin:$PATH
cd "$SUB"
lean --version
lake build SpinalLeanRiscvSub SpinalLeanRiscv.Audit
# Check every declaration again in an empty kernel environment, including Lean core and the Sail model.
lake env leanchecker --fresh SpinalLeanRiscvSub
echo "PASS leanchecker"
audit "$OUT/audit.txt"
