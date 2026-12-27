#!/usr/bin/env bash
# Build the generated Sail ADD and ADDW references with Lean 4.29.0 and Lean 4.36.0 and compare them.
# Usage: run.sh [--keep] [--threads N] [--jobs N] [path of the SpinalLean/riscv directory]
# The source directory and the tracked evidence are only read. All output goes to .build/ here. It is removed at the
# end unless --keep is given. After a failure, the logs and the new evidence stay.
# LEAN_BASE and LEAN_TARGET can name other copies of the two toolchains. They get the same check as the default copies.
set -euo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
source "$HERE/../riscv/scripts/common.sh"
source "$HERE/checks.sh"
source "$HERE/pins.env"
KEEP=
options=()
while [[ ${1:-} == --* ]]; do
  if [[ $1 == --keep ]]; then KEEP=1; shift; continue; fi
  [[ $# -ge 2 ]] || die "missing value for $1"
  options+=("$1" "$2")
  shift 2
done
(( $# <= 1 )) || die "expected at most one source directory"
resources "${options[@]}"
SRC=$(cd "${1:-$ROOT}" && pwd)
OUT=$HERE/.build
EV=$OUT/evidence
BASE=$LEAN_HOME
TARGET=$BUILD/lean-$TARGET_VERSION-$LEAN_PLATFORM
[[ -z ${LEAN_BASE:-} ]] || BASE=$(cd "$LEAN_BASE" && pwd)
[[ -z ${LEAN_TARGET:-} ]] || TARGET=$(cd "$LEAN_TARGET" && pwd)

say() { echo "$*" | tee -a "$EV/summary.txt"; }
cleanup() {
  local status=$?
  [[ -n $KEEP ]] && return
  if [[ $status == 0 ]]; then rm -rf "$OUT"; else rm -rf "$OUT"/{base,target,dump,loader}; echo "The logs are in $OUT" >&2; fi
}
# Run a tool of one toolchain in its build directory, with no network for Lake.
in_base() (cd "$OUT/base" && PATH=$BASE/bin:$PATH "$@")
in_target() (cd "$OUT/target" && PATH=$TARGET/bin:$PATH "$@")

# 0. Compare both toolchains with their pinned archives. The version that a binary reports is not evidence.
"$ROOT/scripts/install-lean.sh" ${LEAN_BASE:+"$LEAN_VERSION" "" "$BASE"}
pin=TARGET_SHA256_$LEAN_PLATFORM
"$ROOT/scripts/install-lean.sh" "$TARGET_VERSION" "${!pin}" ${LEAN_TARGET:+"$TARGET"}

rm -rf "$OUT"
mkdir -p "$EV"
trap cleanup EXIT

export PATH=/usr/bin:/bin

# 1. Copy sources only. Compiled files never cross a toolchain.
for d in base target; do
  mkdir -p "$OUT/$d/.build/generated"
  rsync -a --exclude .lake "$SRC/.build/generated/model" "$OUT/$d/.build/generated/"
  rsync -a --exclude .lake --exclude .git "$SRC/.build/lean-sail" "$OUT/$d/.build/"
  rsync -a --exclude .lake --exclude .build "$SRC/SpinalLeanRiscv" "$SRC/SpinalLeanRiscv.lean" "$SRC/tests" \
    "$SRC/lakefile.toml" "$SRC/lake-manifest.json" "$OUT/$d/"
done
model=$(tree_hash "$OUT/target/.build/generated/model")
sail=$(tree_hash "$OUT/target/.build/lean-sail")
say "base:   Lean $("$BASE/bin/lean" --short-version), commit $("$BASE/bin/lean" --githash)"
say "target: Lean $("$TARGET/bin/lean" --short-version), commit $("$TARGET/bin/lean" --githash)"
say "generated model tree: $model"
say "lean-sail tree:       $sail"
[[ $model == "$MODEL_TREE_SHA256" && $sail == "$LEAN_SAIL_TREE_SHA256" ]] || die "the sources differ from pins.env"
(cd "$OUT/base" && sha256 SpinalLeanRiscv/*.lean) > "$EV/support-sources.sha256"

# 2. The target rejects the unmodified model. Every error must come from the code generator.
in_target lake build Sail > "$OUT/target-sail.log" 2>&1 || die "lean-sail does not build, see $OUT/target-sail.log"
DEFS=.build/generated/model/LeanRV64D/Defs.lean
status=0
in_target lake env lean -j"$THREADS" --tstack=400000 -DmaxErrors=0 "$DEFS" > "$OUT/blocker.log" 2>&1 || status=$?
[[ $status == 1 ]] || die "expected the unmodified model to fail with exit 1, got $status"
grep -E '(error|error\([a-zA-Z.]*\)): ' "$OUT/blocker.log" | sed -E "s/^[^:]*:([0-9]+):[0-9]+: error(\([a-zA-Z.]*\))?: /line \1: /; s/'[^']*'/NAME/g; s/\`LeanRV64D[^\`]*\`/NAME/g" |
  LC_ALL=C sort | count_lines > "$EV/blocker.txt"
other=$(grep -vE 'line [0-9]+: (tag for constructor NAME is too big, this is a limitation of the current runtime|NAME was not compiled; `compileDecls` must run on inductive types first|failed to compile definition, consider marking it as NAME because it depends on NAME, which is NAME)$' "$EV/blocker.txt" || true)
[[ -z $other ]] || die "the model has errors that are not code generation errors: $other"
check_blockers "$EV/blocker.txt" "${GUARD_SITES[@]}"
say "unmodified model on target: rejected, $(awk '{n+=$1} END {print n}' "$EV/blocker.txt") errors, all from the code generator"

# 3. The patches may add only the approved guards to the generated model and change nothing in lean-sail.
patch -s -d "$OUT/target/.build/generated/model" -p1 < "$HERE/patches/generated-model.patch"
patch -s -d "$OUT/target" -p1 < "$HERE/patches/support.patch"
check_guards "$OUT/base/.build/generated/model" "$OUT/target/.build/generated/model" "${GUARD_SITES[@]}"
[[ $(tree_hash "$OUT/target/.build/lean-sail") == "$LEAN_SAIL_TREE_SHA256" ]] || die "a patch changes lean-sail"
say "model patch: ${#GUARD_SITES[@]} guards at the approved sites in Defs.lean, no other change"

ROOTS=(SpinalLean.sailAdd SpinalLean.sailAddw SpinalLean.sailAdd_eq SpinalLean.sailAddw_eq SpinalLean.sailAddw_eq_low
  SpinalLean.sailAdd_toNat SpinalLean.sailAddw_toInt SpinalLean.sailAddw_witness SpinalLean.zeroExtendedAddw_ne_iff
  SpinalLean.zeroExtendedAddw_refuted SpinalLean.Riscv.run_add SpinalLean.Riscv.run_addw)
WHOLE=(LeanRV64D.Functions.execute SpinalLean.Riscv.execute_add_x3 SpinalLean.Riscv.execute_addw_x3)
TARGETS=(SpinalLeanRiscv SpinalLeanRiscv.Audit)
audit() { # runner name
  "$1" lake env lean -j"$THREADS" tests/Audit.lean > "$EV/audit-$2.txt" 2>&1 || die "the audit fails for $2, see $EV/audit-$2.txt"
  local n
  "$1" python3 -I "$ROOT/scripts/check_negative.py" > "$OUT/$2-negative.log" 2>&1 ||
    die "$2 negative controls failed, see $OUT/$2-negative.log"
  n=$(grep -c '^PASS rejected ' "$OUT/$2-negative.log")
  say "$2: audit passed, $n negative tests rejected"
}
dump() { # runner name
  mkdir -p "$OUT/dump/$2" "$OUT/dump/$2-whole"
  "$1" lake env lean -j"$THREADS" --run "$HERE/lean/Dump.lean" "$OUT/dump/$2" SpinalLeanRiscv "${ROOTS[@]}"
  "$1" lake env lean -j"$THREADS" --run "$HERE/lean/Dump.lean" "$OUT/dump/$2-whole" SpinalLeanRiscv "${WHOLE[@]}"
}

# 4. Build and audit. The base also runs with the support patch, to show that one source can serve both.
build_pair
audit in_base base; dump in_base base
patch -s -d "$OUT/base" -p1 < "$HERE/patches/support.patch"
in_base lake build "${TARGETS[@]}" > "$OUT/base-patched.log" 2>&1 || die "the base build fails with support.patch"
audit in_base base-with-support-patch; dump in_base base-with-support-patch
audit in_target target; dump in_target target

# 5. Compare exact kernel terms. The support patch may not change any term on the base.
same_terms "$OUT/dump/base" "$OUT/dump/base-with-support-patch"
same_terms "$OUT/dump/base-whole" "$OUT/dump/base-with-support-patch-whole"
python3 -I "$HERE/compare.py" "$OUT/dump/base" "$OUT/dump/base-with-support-patch" "references, base, support patch" | tee -a "$EV/summary.txt"
python3 -I "$HERE/compare.py" "$OUT/dump/base" "$OUT/dump/target" "references, base to target" "$EV/references" | tee -a "$EV/summary.txt"
python3 -I "$HERE/compare.py" "$OUT/dump/base-whole" "$OUT/dump/target-whole" "whole execute, base to target (text only, equality not tested)" "$EV/execute" | tee -a "$EV/summary.txt"
say "references, base terms checked by the target kernel:"
equal() { in_target lake env lean -j"$THREADS" --run "$HERE/lean/Transport.lean" "$1" "$EV/references-model.txt" SpinalLeanRiscv; }
equal "$OUT/dump/base" > "$OUT/equal.log" 2>&1 || die "a changed definition is not shown equal: $(cat "$OUT/equal.log")"
tee -a "$EV/summary.txt" < "$OUT/equal.log"
# The check must notice a zero-extending ADDW in the base terms.
mkdir "$OUT/dump/defect"
awk '/^def LeanRV64D.Functions.execute_RTYPEW /{on=1} /^$/{on=0} on{sub(/Functions.sign_extend/, "Functions.zero_extend")} {print}' \
  "$OUT/dump/base/model.txt" > "$OUT/dump/defect/model.txt"
! cmp -s "$OUT/dump/base/model.txt" "$OUT/dump/defect/model.txt" || die "the defect was not inserted"
status=0
equal "$OUT/dump/defect" > "$OUT/defect.log" 2>&1 || status=$?
[[ $status == 1 ]] || die "expected the zero-extending ADDW to fail with exit 1, got $status"
# Only the proof count and the single failed declaration may differ from the good run.
sed 's/9 equal by rfl, 1 equal by the monad laws, 0 not shown/8 equal by rfl, 1 equal by the monad laws, 1 not shown/' \
  "$OUT/equal.log" > "$OUT/expected-defect.log"
echo '  NOT SHOWN def LeanRV64D.Functions.execute_RTYPEW: no proof by rfl or by the monad laws' >> "$OUT/expected-defect.log"
diff -u "$OUT/expected-defect.log" "$OUT/defect.log" || die "unexpected zero-extending ADDW failure"
say "  a zero-extending ADDW is not accepted"

transport_start=$SECONDS
python3 -I "$HERE/tests/test_transport.py" --jobs "$JOBS" --base "$BASE" --target "$TARGET" --real "$OUT" > "$OUT/transport-tests.log" 2>&1 ||
  die "a transport test failed, see $OUT/transport-tests.log"
echo "Transport elapsed=$((SECONDS-transport_start))s" >&2
say "  $(tail -1 "$OUT/transport-tests.log")"

# 6. Export from the target, then check the export again without any .olean file of the model.
REF=$OUT/reference.ndjson
in_target lake env leanexport SpinalLeanRiscv -- "${ROOTS[@]}" > "$REF"
check_reference "$REF" "$REFERENCE_SHA256"
say "reference export: $(wc -c < "$REF" | tr -d ' ') bytes, sha256 $REFERENCE_SHA256, approved"
(cd "$OUT" && PATH=$TARGET/bin:$PATH leanchecker --from-export "$REF") > "$OUT/leanchecker.log" 2>&1 || die "leanchecker rejects the export"
printf '{"export_file_path": "%s", "permitted_axioms": ["propext", "Classical.choice", "Quot.sound"], "unpermitted_axiom_hard_error": true, "nat_extension": true, "string_extension": true, "print_success_message": true}' "$REF" > "$OUT/nanoda.json"
"$TARGET/bin/nanoda_bin" "$OUT/nanoda.json" > "$OUT/nanoda.log" 2>&1 || die "nanoda rejects the export: $(tail -3 "$OUT/nanoda.log")"
check_export_reports "$OUT"
check_reference "$REF" "$REFERENCE_SHA256"
say "leanchecker --from-export: $(tail -1 "$OUT/leanchecker.log")"
say "nanoda: $(head -1 "$OUT/nanoda.log")"

# 7. Give the export to the reference loader of the checker in this checkout. Build it from a copy of the sources.
mkdir "$OUT/loader"
rsync -a --exclude .lake --exclude __pycache__ "$HERE/../checker" "$HERE/../rtl" "$OUT/loader/"
(cd "$OUT/loader/checker" && export PATH=$TARGET/bin:$PATH && lake build SpinalLeanChecker > "$OUT/checker.log" 2>&1) ||
  die "the checker does not build, see $OUT/checker.log"
(cd "$OUT/loader/checker" && export PATH=$TARGET/bin:$PATH &&
  lake env lean -j"$THREADS" --run "$HERE/lean/LoadReference.lean" "$TARGET" "$HERE/../contracts/rocket-v1.json" "$REF" "$REFERENCE_SHA256") \
  > "$OUT/load.log" 2>&1 || die "the checker refuses the reference: $(tail -3 "$OUT/load.log")"
grep -q '^LOADED: ' "$OUT/load.log" || die "the checker loader gave no result, see $OUT/load.log"
say "SpinalLean checker loader: $(tail -1 "$OUT/load.log")"

# 8. The new evidence must equal the tracked evidence.
check_evidence "$HERE/evidence" "$EV"
echo "PASS: the new evidence equals the tracked evidence"
