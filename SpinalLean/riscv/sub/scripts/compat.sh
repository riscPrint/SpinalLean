#!/usr/bin/env bash
# Build the SUB and SUBW references with Lean 4.36.0 and compare their terms with Lean 4.29.0.
# Run scripts/check.sh first. The script reads ../../compat and writes only to .build/compat and .build/evidence.
# Set LEAN_TARGET to use another location of the 4.36.0 toolchain.
source "$(dirname "${BASH_SOURCE[0]}")/common.sh"
COMPAT=$ROOT/../compat
source "$COMPAT/pins.env"
source "$COMPAT/checks.sh"
TARGET=$BUILD/lean-$TARGET_VERSION-$LEAN_PLATFORM
[[ -z ${LEAN_TARGET:-} ]] || TARGET=$(cd "$LEAN_TARGET" && pwd)
W=$OUT/compat
EV=$OUT/evidence
say() { echo "$*" | tee -a "$EV/summary.txt"; }
"$ROOT/scripts/prepare.sh"
pin=TARGET_SHA256_$LEAN_PLATFORM
"$ROOT/scripts/install-lean.sh" "$TARGET_VERSION" "${!pin}" ${LEAN_TARGET:+"$TARGET"}
[[ -d $SUB/.lake/build ]] || die "run scripts/check.sh first"
in_base() (cd "$SUB" && PATH=$LEAN_HOME/bin:$PATH "$@")
in_target() (cd "$W/riscv/sub" && PATH=$TARGET/bin:$PATH "$@")

# 1. Copy sources only. Compiled files never cross a toolchain.
rm -rf "$W" "$EV"; mkdir -p "$W/riscv/.build/generated" "$W/tools" "$EV"
trap 'rm -rf "$W"' EXIT
rsync -a --exclude .lake "$BUILD/generated/model" "$W/riscv/.build/generated/"
rsync -a --exclude .lake --exclude .git "$BUILD/lean-sail" "$W/riscv/.build/"
rsync -a "$ROOT"/{SpinalLeanRiscv,SpinalLeanRiscv.lean,tests,lakefile.toml,lake-manifest.json} "$W/riscv/"
rsync -a "$SUB"/{SpinalLeanRiscvSub,SpinalLeanRiscvSub.lean,tests,lakefile.toml,lake-manifest.json} "$W/riscv/sub/"
[[ $(tree_hash "$W/riscv/.build/generated/model") == "$MODEL_TREE_SHA256" ]] || die "the model differs from compat/pins.env"
[[ $(tree_hash "$W/riscv/.build/lean-sail") == "$LEAN_SAIL_TREE_SHA256" ]] || die "lean-sail differs from compat/pins.env"
say "base:   Lean $(in_base lean --short-version), commit $(in_base lean --githash)"
say "target: Lean $(in_target lean --short-version), commit $(in_target lean --githash)"

# 2. Apply the approved compatibility patches to the copies. The SUB and SUBW files need no patch.
patch -s -d "$W/riscv/.build/generated/model" -p1 < "$COMPAT/patches/generated-model.patch"
patch -s -d "$W/riscv" -p1 < "$COMPAT/patches/support.patch"

check_guards "$BUILD/generated/model" "$W/riscv/.build/generated/model" "${GUARD_SITES[@]}"
[[ $(tree_hash "$W/riscv/.build/lean-sail") == "$LEAN_SAIL_TREE_SHA256" ]] || die "a patch changes lean-sail"

# 3. Build, replay and audit on the target, with the same audit report and negative tests as on 4.29.0.
in_target lake build SpinalLeanRiscvSub SpinalLeanRiscv.Audit > "$OUT/compat.log" 2>&1 || die "the target build fails, see $OUT/compat.log"
in_target lake env leanchecker --fresh SpinalLeanRiscvSub
say "target: build and leanchecker --fresh passed"
(cd "$W/riscv/sub" && PATH=$TARGET/bin:$PATH audit "$OUT/audit-target.txt")
say "target: audit report equal to evidence/audit.txt, $(ls "$SUB"/tests/negative/*.lean | wc -l | tr -d ' ') negative tests rejected"

# 4. Compare exact kernel terms with the tools of the pilot. Both tools count this package as model code.
ROOTS=(SpinalLean.sailSub SpinalLean.sailSubw SpinalLean.sailSub_eq SpinalLean.sailSubw_eq SpinalLean.sailSubw_toInt
  SpinalLean.swappedSub_refuted SpinalLean.swappedSubw_refuted SpinalLean.zeroExtendedSubw_refuted
  SpinalLean.Riscv.run_sub SpinalLean.Riscv.run_subw SpinalLean.Riscv.execute_sub_wrote SpinalLean.Riscv.execute_subw_wrote)
for tool in Dump Transport; do
  sed 's/`SpinalLeanRiscv\]/`SpinalLeanRiscv, `SpinalLeanRiscvSub]/' "$COMPAT/lean/$tool.lean" > "$W/tools/$tool.lean"
  grep -q '`SpinalLeanRiscvSub\]' "$W/tools/$tool.lean" || die "compat/lean/$tool.lean changed"
done
mkdir -p "$W/dump/base" "$W/dump/target"
in_base lake env lean --run "$W/tools/Dump.lean" "$W/dump/base" SpinalLeanRiscvSub "${ROOTS[@]}"
in_target lake env lean --run "$W/tools/Dump.lean" "$W/dump/target" SpinalLeanRiscvSub "${ROOTS[@]}"
python3 -I "$COMPAT/compare.py" "$W/dump/base" "$W/dump/target" "SUB and SUBW references, base to target" "$EV/references" | tee -a "$EV/summary.txt"
equal() { in_target lake env lean --run "$W/tools/Transport.lean" "$1" "$EV/references-model.txt" SpinalLeanRiscvSub; }
equal "$W/dump/base" > "$OUT/equal.log" 2>&1 || die "a changed definition is not shown equal: $(cat "$OUT/equal.log")"
say "base terms checked by the target kernel:"
tee -a "$EV/summary.txt" < "$OUT/equal.log"
# The check must notice a defect in the base terms of the SUB and SUBW clauses.
reject() { # defect, then each definition that must not be shown equal
  local kind=$1 def; shift
  mkdir "$W/dump/$kind"
  python3 -I "$SUB/tests/term_defect.py" "$kind" "$W/dump/base/model.txt" "$W/dump/$kind/model.txt"
  local status=0
  equal "$W/dump/$kind" > "$OUT/defect-$kind.log" 2>&1 || status=$?
  [[ $status == 1 ]] || die "expected the $kind defect to fail with exit 1, got $status"
  diff -u "$SUB/tests/expected-$kind.txt" "$OUT/defect-$kind.log" || die "unexpected $kind defect report"
  for def in "$@"; do
    grep -Fxq "  NOT SHOWN def LeanRV64D.Functions.$def: no proof by rfl or by the monad laws" "$OUT/defect-$kind.log" || die "wrong reason: $(cat "$OUT/defect-$kind.log")"
  done
  [[ $(grep -c 'NOT SHOWN' "$OUT/defect-$kind.log") == $# ]] || die "unexpected difference: $(cat "$OUT/defect-$kind.log")"
  say "  rejected base terms with the $kind defect in: $*"
}
reject swap execute_RTYPE execute_RTYPEW
reject zero execute_RTYPEW
say "DONE"
check_evidence "$SUB/evidence/compat" "$EV"
