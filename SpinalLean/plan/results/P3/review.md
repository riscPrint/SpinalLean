# P3 implementation record

Base `9e6810d26b25f0a44a3c1fea3232f4b9535243d0` on
`t3/spinallean-p3-evidence-validator`. The changes cover only
`SpinalLean/profiles/rva23/check/` and `SpinalLean/plan/results/P3/`.
The parent owns the claim, independent review, registry and integration.
Retain the unmerged checkout until integration or explicit release.

## Scope

Check the [miniature manifest](../../../profiles/rva23/check/example.json)
against the [fixed rules](../../../profiles/rva23/check/README.md)
and [synthetic receipts](../../../profiles/rva23/check/receipts.py).
The host fixture selects Sv48 and Sv57, excludes Svadu and sets both
effective ADUE bits to zero. The receipt table models recipient results.
Only the manifest comes from the producer. No trusted input changed.

## Reproduce from the fork root

I used Python 3.15.2 and 3.11.18 with the standard library, Git 2.56.1
and sed. No seed, external dependencies or hardware builds are needed.

```sh
base=9e6810d26b25f0a44a3c1fea3232f4b9535243d0
p=SpinalLean/profiles/rva23/check
python3 -B scripts/spinallean_tasks.py show P3
python3 -B -m SpinalLean.profiles.rva23.check.closure "$p/example.json"
python3 -B -m unittest discover -s "$p" -v
python3.11 -B -m unittest discover -s "$p" -v
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope P3 --base "$base"
git diff --check "$base"
```

The example exited 0. All 11 tests passed on both versions. Smoke,
scope and whitespace checks passed. Run the focused tests separately.
Smoke at this base does not include P3.

```text
P3 fixture only: 14 requirements, 21 receipts. No proof replayed.
```

## Faults

Run each pipeline separately. Each exited 1 with no success output.

```sh
p=SpinalLean/profiles/rva23/check
python3 -B -c 'import json,sys; m=json.load(sys.stdin); del m["requirements"]["RVA23S64.Svade"]; print(json.dumps(m))' < "$p/example.json" |
  python3 -B -m SpinalLean.profiles.rva23.check.closure -
```

```text
rejected: requirements: missing RVA23S64.Svade
```

```sh
p=SpinalLean/profiles/rva23/check
sed 's/"f16"/"test"/' "$p/example.json" |
  python3 -B -m SpinalLean.profiles.rva23.check.closure -
```

```text
rejected: RVA23S64.Svade/leaf: TEST with status PROVED cannot close this obligation
```

The [tests](../../../profiles/rva23/check/test_closure.py) also delete
each requirement and obligation in turn. They check dependency failures,
receipt substitution, structural results, links, producer claims, duplicate
keys, inconsistent choices and unsupported values. They use no scratch files.

All actual requirements remain open. No hardware, reference, profile or
proof was validated. RVFI fidelity and translation fidelity remain
assumptions for a future processor claim.
