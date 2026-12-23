# The mutant control of the Decode and Enable runners. Source this file after compat/checks.sh.
# test_runners.py runs both runners on each kind of failure with a fake Lean.

# Messages of the pinned Lean 4.29.0 and 4.36.0 binaries for a resource limit, not for a false statement.
mutant_limits='heartbeats|deterministic timeout|maximum recursion depth|deep recursion|stack overflow'
mutant_limits+='|excessive memory|out of memory|maximum number of steps exceeded'
# Signs that Lean crashed instead of reporting an error.
mutant_crashes='PANIC|uncaught exception|Segmentation fault|Bus error|Abort trap|libc\+\+abi|terminate called'
# The errors by which the pinned Lean binaries reject the statement mutants of both runners.
mutant_proofs='^(Tactic `(rfl|rewrite)` failed|Type mismatch|unsolved goals)'
# A linter warning, an error under warningAsError, that a failed proof can cause in a later proof.
mutant_lints='^This simp argument is unused:'

# A failed mutant is a rejection only if all of these hold:
# - Lean exits with status 1. The output has no resource limit, no crash and no error without a position.
# - Every error is in the mutant file. The first error is a proof failure inside the theorem.
# - The last error is the audit of the file: the theorem, closed with sorryAx after its failed proof, uses the
#   axioms [sorryAx]. No other error is an audit line. Each other error is a proof failure or the linter warning.
check_mutant() { # output, exit status, mutant file, theorem, first line, next line, label, side
  local out=$1 rc=$2 file=$3 theorem=$4 first=$5 next=$6 what="the $7 mutant" side=$8 line at msg n=0 audit=0
  local sorry="^([A-Za-z0-9_]+\\.)*$theorem uses the axioms \\[sorryAx\\]\$"
  ((rc != 0)) || die "$what passed on $side"
  if grep -Eiq -- "$mutant_limits" "$out"; then head -20 "$out" >&2; die "$what hit a resource limit on $side"; fi
  if grep -Eq -- "$mutant_crashes" "$out"; then head -20 "$out" >&2; die "$what crashed Lean on $side"; fi
  ((rc == 1)) || { head -20 "$out" >&2; die "$what stopped Lean with exit status $rc on $side"; }
  if grep -Eq '^(error|uncaught)' "$out"; then head -20 "$out" >&2; die "$what has an error without a position on $side"; fi
  # Each error line is FILE:LINE:COLUMN: error: MESSAGE or FILE:LINE:COLUMN: error(NAME): MESSAGE.
  while IFS= read -r line; do
    n=$((n + 1))
    ((audit == 0)) || { head -20 "$out" >&2; die "$what has an error after the audit on $side: $line"; }
    at=${line#"$file:"}
    [[ $at != "$line" && $at =~ ^([0-9]+):[0-9]+:\ error(\([^\)]*\))?:\ ?(.*)$ ]] ||
      { head -20 "$out" >&2; die "$what failed outside $theorem on $side: $line"; }
    msg=${BASH_REMATCH[3]}
    if ((n == 1)); then
      ((BASH_REMATCH[1] >= first && BASH_REMATCH[1] < next)) ||
        { head -20 "$out" >&2; die "$what failed outside $theorem on $side: $line"; }
      mutant_line=${BASH_REMATCH[1]}
      [[ $msg =~ $mutant_proofs ]] ||
        { head -20 "$out" >&2; die "$what failed in $theorem without a proof failure on $side: $line"; }
    elif [[ $msg =~ $sorry ]]; then
      audit=1
    elif [[ $msg == *' uses the axioms '* ]]; then
      head -20 "$out" >&2; die "$what has an audit error for another theorem or axiom on $side: $line"
    elif ! [[ $msg =~ $mutant_proofs || $msg =~ $mutant_lints ]]; then
      head -20 "$out" >&2; die "$what has an error that is not a proof failure on $side: $line"
    fi
  done < <(grep -E ':[0-9]+:[0-9]+: error(\(|:)' "$out")
  ((n > 0)) || { head -20 "$out" >&2; die "$what failed outside $theorem on $side: no error"; }
  ((audit == 1)) || { head -20 "$out" >&2; die "$what has no audit line for $theorem with sorryAx on $side"; }
}
