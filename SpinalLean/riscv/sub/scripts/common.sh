# Paths of this package and of the pilot that it extends. Source this file.
SUB=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
source "$SUB/../scripts/common.sh"   # sets ROOT, BUILD and LEAN_HOME of the pilot
OUT=$SUB/.build
mkdir -p "$OUT"

# Audit the proofs in the current project directory. Then require that every negative test fails as expected.
audit() { # report file
  lake env lean tests/Audit.lean > "$1" || { cat "$1" >&2; echo "FAIL dependency audit" >&2; return 1; }
  diff "$SUB/evidence/audit.txt" "$1" || { echo "FAIL the audit report differs" >&2; return 1; }
  echo "PASS dependency audit"
  python3 -I "$ROOT/scripts/check_negative.py" --sub
}
