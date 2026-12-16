#!/usr/bin/env bash
# Check a local replay against the P5a snapshot, including the explicit root list.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")"
source ../../../compat/pins.env
source ../../../compat/checks.sh
ev=.build/evidence

roots=(LeanRV64D.Functions.ext_decode LeanRV64D.Functions.execute
       LeanRV64D.Functions.execute_RTYPE LeanRV64D.Functions.execute_NTL
       SpinalLean.P5a.preparePC LeanRV64D.Functions.tick_pc SpinalLean.Riscv.run)

check_summary() {
  local name
  if grep -Fq "$REFERENCE_SHA256" "$1"; then
    echo 'REJECTED: clause-only reference digest cannot cover decode and dispatch'
    return 1
  fi
  for name in "${roots[@]}"; do
    if ! grep -Fxq "root $name" "$1"; then
      echo "REJECTED: missing explicit root ${name##*.}"
      return 1
    fi
  done
  diff -u evidence/summary.txt "$1"
}

check_summary "$ev/summary.txt"
check_evidence evidence "$ev"

# Change only the reported identity or root list. Both Lean runs must already have succeeded.
reject() {
  local message
  if message=$(check_summary .build/fault.txt); then die 'accepted faulty summary'; fi
  [[ $message == "REJECTED: $1" ]] || die "wrong refusal: $message"
  echo "$message"
}
awk -v digest="$REFERENCE_SHA256" '$1 == "target" && $3 == "dump/model.txt" {sub($2, digest)} 1' \
  "$ev/summary.txt" > .build/fault.txt
reject 'clause-only reference digest cannot cover decode and dispatch'
for name in "${roots[@]}"; do
  grep -Fxv "root $name" "$ev/summary.txt" > .build/fault.txt
  reject "missing explicit root ${name##*.}"
done
echo 'PASS P5a import inventory and negative controls only'
