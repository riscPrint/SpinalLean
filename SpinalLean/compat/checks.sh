# Checks that run.sh enforces. Source this file. tests/test_checks.py tests each function without a build.

die() { echo "FAIL: $*" >&2; exit 1; }

tree_hash() (cd "$1" && find . -type f -not -path './.lake/*' -not -path './.git*' | LC_ALL=C sort | while read -r f; do sha256 "$f"; done | sha256 | cut -d' ' -f1)

# The two term dumps must be the same bytes.
same_terms() { # dump A, dump B
  local part
  for part in model core; do
    [[ -s $1/$part.txt ]] && cmp -s "$1/$part.txt" "$2/$part.txt" || die "$part.txt is missing or differs between $1 and $2"
  done
}

# Count adjacent equal lines as BSD `uniq -c` does. GNU `uniq -c` pads the count to 7 columns, BSD to 4, and the
# tracked evidence uses 4.
count_lines() { uniq -c | LC_ALL=C awk '{n = $1; sub(/^ *[0-9]+ /, ""); printf "%4d %s\n", n, $0}'; }

# Every error of the unmodified model must be at an approved site, and every site must have an error.
check_blockers() { # blocker.txt, site...
  local lines; lines=$(sed -nE 's/^ *[0-9]+ line ([0-9]+): .*/\1/p' "$1" | sort -nu)
  shift
  [[ $lines == "$(printf '%s\n' "$@" | cut -d: -f1 | sort -nu)" ]] || die "the error lines are not the approved guard sites: $(echo $lines)"
}

# The patched model must be the unmodified model with one guard line before each approved declaration.
# Give the sites in line order.
check_guards() { # unmodified model, patched model, site...
  local a=$1 b=$2 defs=LeanRV64D/Defs.lean site rest want='' line added=0; shift 2
  for site in "$@"; do
    line=${site%%:*}
    want+=${want:+$'\n'}"$((line - 1))a$((line + added))"$'\n''> #guard_msgs (drop error) in'
    added=$((added + 1))
    [[ $(sed -n "${line}p" "$a/$defs") == "${site#*:}" ]] || die "line $line of $defs is not '${site#*:}'"
  done
  rest=$(diff -rq -x .lake "$a" "$b" | grep -vxF "Files $a/$defs and $b/$defs differ" || true)
  [[ -z $rest ]] || die "the patch changes files other than $defs: $rest"
  # `diff` must report one inserted line before each site and nothing else.
  [[ $(diff "$a/$defs" "$b/$defs") == "$want" ]] || die "the changes in $defs are not exactly the approved guards"
}

check_reference() { # export, approved digest
  local got; got=$(sha256 "$1" | cut -d' ' -f1)
  [[ $got == "$2" ]] || die "the reference export is $got, the approved export is $2"
}

# The pinned reference export has 6037 declarations. Check the full reports,
# including the one known pretty printer error of the pinned nanoda binary.
check_export_reports() {
  printf '%s\n' 'Lean default kernel accepts the solution' | cmp -s - "$1/leanchecker.log" ||
    die "unexpected leanchecker report in $1/leanchecker.log"
  printf '%s\n' 'Checked 6037 declarations with no typechecker errors, 1 pretty printer errors: [' \
    '    "Unable to print axioms",' ']' | cmp -s - "$1/nanoda.log" ||
    die "unexpected nanoda report in $1/nanoda.log"
}

# Compare new evidence with the tracked evidence. Nothing is overwritten.
check_evidence() { # tracked, new
  diff -r "$1" "$2" >&2 || die "the new evidence in $2 differs from $1. Review the difference before you replace a tracked file"
}
