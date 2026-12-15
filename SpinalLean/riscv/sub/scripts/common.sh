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
  local f want log
  for f in tests/negative/*.lean; do
    want=$(sed -n '1s/^-- expect: //p' "$f")
    if log=$(lake env lean "$f" 2>&1); then echo "FAIL $f was accepted" >&2; return 1; fi
    grep -qF -- "$want" <<<"$log" || { echo "FAIL $f gave a different error:" >&2; echo "$log" >&2; return 1; }
    [[ $(grep -c ': error' <<<"$log") == 1 ]] || { echo "FAIL $f gave more than one error:" >&2; echo "$log" >&2; return 1; }
    echo "PASS rejected $f"
  done
}
