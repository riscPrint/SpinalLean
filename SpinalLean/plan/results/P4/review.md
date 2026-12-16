# P4 review record

Base `f93e3adb07dc62c60adf844c3e54e67f3855ff9c` on
`t3/inventory-rv64i-isa-families`. Only [profiles/rv64i](../../../profiles/rv64i/)
and this result directory change. The [decision tables](../../../profiles/rv64i/README.md)
cover RV64I 2.1 at the [P1 ISA pin](../../../profiles/rva23/index/README.md).
The claim is inventory consistency. Every instruction, exception and
environment obligation stays open. The processor assumptions remain
**RVFI fidelity** and **translation fidelity**.

## Offline examples

Run the Bash blocks from the fork root. The spec suite used macOS arm64,
Git 2.56.1 and Python 3.11.18, 3.14.10 and 3.15.2. One Python 3.11 or
later suffices for local replay. Use the installed command in the loop.
Tests use fixed cases and temporary copies. They need no seed.

```bash
set -e
p=SpinalLean/profiles/rv64i
for py in python3.11 python3.14 python3.15; do
  "$py" --version
  "$py" -B "$p/check.py"
  "$py" -B -m unittest discover -s "$p" -v
done
```

All three runs passed six test groups. The checker printed
`P4 inventory only: 52 primary patterns, 2 subcases, 30 rules, all open`.
The [pattern tests](../../../profiles/rv64i/test_inventory.py) checked all
64 amounts for each of three immediate shifts and their word forms.
Only the low 32 amounts matched the word forms. The tests retained four
NTL encodings under ADD and both named FENCE subcases. They rejected
each of 84 single-row omissions, changed IDs, duplicate IDs, promoted
statuses, extra evidence columns, an option made mandatory and a fixed
EEI choice. A changed mask, prose rule or source list failed the local
snapshot check.

## Required fault

Change all three reserved policies in a temporary copy. The checker must
reject the copy before testing the snapshot digest.

```bash
(
  set -eu
  p=SpinalLean/profiles/rv64i
  d=$(mktemp -d)
  trap 'rm -rf "$d"' EXIT
  cp "$p/instructions.tsv" "$p/sources.sha256" "$d/"
  sed -e 's/unspecified/mandatory-trap/g' -e 's/normal-fence/mandatory-trap/g' "$p/rules.tsv" > "$d/rules.tsv"
  if python3 -B "$p/check.py" "$d"; then exit 1; fi
)
```

Observed diagnostic from the checker, exit 1.

```text
rejected: RV64I.v1.reserved-fence: expected policy=normal-fence, got mandatory-trap
```

The separate single-rule tests require `unspecified` for reserved
instructions and reserved word shifts. They require `normal-fence` for
reserved FENCE configurations and `illegal-instruction` for explicitly
illegal encodings. This distinction does not forbid stricter platform
rules where the base leaves the result unspecified.

## Optional online audit

```bash
(
  set -eu
  p=SpinalLean/profiles/rv64i
  d=$(mktemp -d)
  trap 'rm -rf "$d"' EXIT
  manual=584390d9d872835b1bc45ab9ea946b56db3ad485
  while read -r hash file; do
    curl -fsSL "https://raw.githubusercontent.com/riscv/riscv-isa-manual/$manual/src/$file" -o "$d/$file"
  done < "$p/sources.sha256"
  python3 -B "$p/check.py" --sources "$d"
)
```

The [audit](../../../profiles/rv64i/check.py) matched eight source hashes.
It checked line bounds for every rule. It reconstructed the fixed fields
of 54 listing rows and matched their IDs, line numbers, masks and values.
The pattern test checks all 1,431 pairs. Only the two named FENCE words
overlap their parent. A separate test checks that `0x8330808f` matches only
FENCE in the table. It assigns no ordering to that noncanonical word. The audit uses
the table layout at this revision. A reviewer must still compare each
summary with its cited text. The local digests detect edits after newline
normalization. They do not authenticate the checker or approve inputs.

## Repository checks and limits

```bash
set -e
base=f93e3adb07dc62c60adf844c3e54e67f3855ff9c
python3 -B scripts/spinallean_tasks.py show P4
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope P4 --base "$base"
git diff --check "$base"
```

Smoke, scope and whitespace checks passed on the completed files.
The source downloads and mutation copies were removed. No build directory
was needed. Keep the unmerged checkout for independent review and integration.

This work adds no approved profile, checker policy, reference export or
registry entry. It tests no processor. No Lean, Sail, RTL or hardware
run took place. The masks cannot resolve extension precedence or classify
all words outside the base. The EEI, exception observations, memory model
checks, dispatch proofs, continuing state relation and progress proofs
need separate review. Neither a successful inventory check nor the
existing ADD slice supplies that evidence.
