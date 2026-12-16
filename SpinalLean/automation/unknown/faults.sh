#!/usr/bin/env bash
# Run from this directory under the build lock after lake build.
set -euo pipefail

expect_rejection() {
  local output status=0
  output=$(lake env lean -DwarningAsError=true --stdin 2>&1) || status=$?
  printf '%s\n' "$output"
  [[ $status == 1 && $output == *"error: $1"* ]]
}

# Change only the kernel timeout branch. Run the low-budget case in isolation.
{
  sed 's/deterministicTimeout => return .timeout/deterministicTimeout => return .proved/' Budget.lean
  sed '1d; /^  let pending ← Budget.run /,$d' Tests.lean
  echo 'end SpinalLean.EvenCounter'
} | expect_rejection 'expected UNKNOWN for preservation and consequence, got []'

# Set a new limit on the same thread after a large reduction.
{
  sed 's/(Task.spawn fun _ => env.addDeclCore limit 1000 decl none).get/env.addDeclCore limit 1000 decl none/' Budget.lean
  sed '1d; /^  let pending ← Budget.run /,$d' Tests.lean
  echo 'end SpinalLean.EvenCounter'
} | expect_rejection 'small proof did not get a fresh budget'

# The kernel accepts this term, but its transitive dependency must fail the audit.
expect_rejection 'unapproved axiom extra in bad' <<'LEAN'
import Budget
open Lean Elab.Command
axiom extra : True
theorem relay : True := extra
run_cmd liftCoreM do
  discard <| SpinalLean.Budget.check `bad (mkConst ``True) (mkConst ``relay) 100000000
LEAN
