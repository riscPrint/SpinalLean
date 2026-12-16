# P3 miniature profile check

Check that a manifest covers one fixed set of requirements. The
[recipient rules](closure.py) and [synthetic receipts](receipts.py)
stay separate from the [submitted example](example.json). Keep both
Python files under recipient control. A receipt stands in for a result
that a future checker would obtain by independent replay.

From the fork root, use Python 3.11 or later. No network or build is needed.

```sh
p=SpinalLean/profiles/rva23/check
python3 -B -m SpinalLean.profiles.rva23.check.closure "$p/example.json"
python3 -B -m unittest discover -s "$p" -v
```

Omit the path to check the example. Use `-` for standard input. The
Python function `check(text)` takes raw JSON. It returns the fixture
summary or raises `ValueError` for invalid fields. The command exits 1
on rejection. See the [fault commands](../../../plan/results/P3/review.md).

## Schema and decision table

Use a UTF-8 JSON object with exactly the five fields below. All nested
objects also require exact keys. Reject duplicates at every depth.
Order has no effect. Booleans and integers have distinct types.

| Field | Required value |
|---|---|
| `schema` | `spinallean.profile.fixture.v1` |
| `request` | `p3-svade-v1` |
| `parameters` | Integer `xlen` 64, `endian` little, `environment` host, effective `m_adue` and `h_adue` both false |
| `choices` | `Sv48` and `Sv57` true, `Svadu` false |
| `requirements` | Map each full P1 ID to an object. Map each obligation name to one receipt ID string. |

Use the prefix `RVA23S64.` for each ID in the table. The fixed choices
describe support. The two ADUE values describe effective readbacks.

| Rule | Required entries or decision | Basis |
|---|---|---|
| Mandatory modes | Svbare and Sv39 each need `support` | [P1](../index/index.tsv#L71) |
| Selected modes | Sv57 requires Sv48. Sv48 requires Sv39. Require separate `support` for each. Reject removal even if the choice changes too. | [P1 dependencies](../index/dependencies.tsv#L50) |
| Sha | Require `support` for Sha and separately for H, Ssstateen, Shcounterenw, Shvstvala, Shtvala, Shvstvecd, Shvsatpa and Shgatpa. The last two include the selected modes. | [P1 bundle](../index/index.tsv#L85) |
| Svade | Require `event`, `controls`, `leaf`, `trap`, `effects`, `platform`, `reference` and `progress` | [P2 obligations](../requirements/svade.tsv) |
| ADUE | Reject M set without Svadu or H set without M. Reject all other configurations outside this request. | [P2 controls](../requirements/README.md#configuration) |
| Receipt | Require the same requirement and obligation, kind `fixture-proof` and status `PROVED` in the fixed table. Reject unknown IDs, links, inline claims, tests, structural results and unresolved dependencies. | [Processor contract](../../../contracts/processor.md#reference-and-result) |

## Limits

The 21 positive receipts are public test data. Anyone can copy them.
The three false claims carry the label `PROVED` to test the kind check.
No input can supply or replace the receipt table. The checker never
opens an evidence link or executes submitted code.

A pass means only that the miniature manifest is complete. It establishes
no fact about the actual modes, observations, Sail model or hardware.
The single `support` slots do not expand the underlying specifications.
This subset omits other mandates and options. It does not describe the
stored Sail configuration, which enables Svadu. All P1 and P2 entries
remain open. A processor claim still needs independent proof replay,
RVFI fidelity and translation fidelity under the processor contract.
