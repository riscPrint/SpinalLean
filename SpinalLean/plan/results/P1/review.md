# P1 review record

The [index and decision table](../../../profiles/rva23/index/README.md) cover
RVA23U64 and RVA23S64 groups in RVA23 Profiles 1.0, ratified 2024-10-17.
The positive example is a complete, open inventory. Removing Sha must fail
even if its children remain. An RV64G result must never close an entry.

* Base `aa7ccf1b1b062fc73aadaf28eec62ed5482cebce`, branch `t3/rva23-profile-index`.
* Inputs added under `SpinalLean/profiles/rva23/index/` only. This record is
  under `SpinalLean/plan/results/P1/`. The parent owns claims and integration.
* Python 3.15.2 and 3.11.18, standard library only. No seed or hardware configuration.
  Source retrieval uses Bash and curl. Git 2.56.1 checks the diff.

## Reproduction from the fork root

```sh
base=aa7ccf1b1b062fc73aadaf28eec62ed5482cebce
p=SpinalLean/profiles/rva23/index
python3 -B scripts/spinallean_tasks.py show P1
python3 -B "$p/check.py"
python3 -B -m unittest discover -s "$p" -v
python3.11 -B -m unittest discover -s "$p" -v
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope P1 --base "$base"
git diff --check "$base"
```

The index check exited 0 and printed the following line.

```text
P1 inventory only: 106 entries, 55 dependency notes, all open
```

All nine tests passed on both Python versions. The two required negative
cases each exited 1. Run them separately with the commands below. Each
test checks the command's exit code and exact diagnostic on a temporary copy.

```sh
(cd SpinalLean/profiles/rva23/index && python3 -B -m unittest -v test_index.Inventory.test_missing_mandatory_group test_index.Inventory.test_inherited_pass)
```

```text
rejected: missing IDs: RVA23S64.Sha
rejected: RVA23U64.M: expected open, got PASS from RV64G
```

Other cases remove V, an empty category or a dependency. They also change
the inheritance target, option level or privilege. Smoke, scope and
whitespace checks passed. Smoke does not replay proofs.

## Source check and limits

I ran the [optional source audit](../../../profiles/rva23/index/README.md#reproduce)
on fresh downloads. It reported `25 source hashes match, 81 named bullets located`.
I also checked the PDF headings and the section numbers in the HTML edition.
The source check matches names and starting lines. It cannot validate the
meaning of each summary. Independent review must check both bases, trap
routing, inheritance, option classes, bundle conditions and non-instruction
requirements against the linked text.

All requirements remain open. Resolve the Ssnpm PME/PMM discrepancy before
binding a CSR. Review selected dependencies against the eventual ISA version.
No choice, platform obligation, observation map or proof has been approved.
No pilot input or registry entry changed. Keep the unmerged checkout until
the parent integrates or releases it. Source downloads and test copies are
disposable.
