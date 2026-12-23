# SL-A4 acceptance parity of the two RTL netlist readers

Base `c4689bdb9`. SL-A4 is an assigned audit task. It has no row in the
task graph, and this record does not change the graph, the tracker or
[completed.json](../../completed.json).

The change edits [Audit.lean](../../../rtl/SpinalLeanRtl/Audit.lean),
[test_rejections.py](../../../rtl/tests/test_rejections.py), the
[RTL README](../../../rtl/README.md), the [checker README](../../../checker/README.md) and adds
[AuditPolicy.lean](../../../rtl/tests/lean/AuditPolicy.lean) and this record.
It does not change `netlist.py` or any other file under
`rtl/spinallean_rtl/`, so the checker pins in `RtlView.frontendPins` and the
smoke frontend digests stay valid. It does not change `Semantics.lean`, so
the checker's semantics hash is the same. It does not touch HardwareEq, S1b,
the checker, profiles, evidence, contracts or obligations.

## Goal

The RTL path has two readers of the Yosys JSON netlist: `netlist.py`, which
generates the Lean netlist, and `Audit.lean`, which compares that netlist
with the JSON. The audit is the independent check of the generator. The task
compares what each reader accepts for five input families: signed ports,
attributes, parameter defaults, duplicate JSON keys and zero widths.

## Comparison and disposition

"Before" is base `c4689bdb9`. "After" is this change.

| Input | `netlist.py` | `Audit.lean` before | `Audit.lean` after | Disposition |
|---|---|---|---|---|
| Port with `"signed": 1` (input or output) | Rejects, `port.signed` | Accepts | Rejects, `port N is signed` | Gap in the audit. Fixed |
| Port with `"signed": 0` | Accepts | Accepts | Accepts | Same |
| Cell attribute other than `src`, `full_case` | Rejects, `cell.attribute` | Accepts | Rejects, `the cell has attribute K` | Gap in the audit. Fixed |
| Net attribute other than `src`, `single_bit_vector`, `hdlname`, `unused_bits` | Rejects, `net.attribute` | Accepts | Rejects, `the net has attribute K` | Gap in the audit. Fixed |
| Module attribute other than `top`, `src`, `dynports` | Accepts | Accepts | Rejects, `module has attribute K` | Gap in both readers. Audit fixed. `netlist.py` needs a pin decision |
| Module attribute `dynports` with the value 1 (Yosys adds it, see below) | Accepts | Accepts | Accepts | Same. The first version of this change rejected it; corrected after review |
| Module attribute `dynports` with another value | Accepts | Accepts | Rejects, `module attribute dynports is V` | Yosys writes only 1. Audit stricter |
| Non-empty `parameter_default_values` | Accepts | Accepts | Rejects, `module has parameters` | Gap in both readers. Audit fixed. `netlist.py` needs a pin decision |
| Empty `parameter_default_values` | Accepts | Accepts | Accepts | Same |
| Duplicate key in any object, also spelled with an escape | Rejects, `json.duplicate` | Rejects in `Lean.Json.parse` | Same | No gap. Regression tests added |
| Port, operand or result width 0 | Rejects, `width.range` | Accepts | Rejects, `X has width 0; accepted: 1 to 128` | Gap in the audit. Fixed |
| Port, operand or result width above 128 | Rejects, `width.range` | Accepts | Rejects | Gap in the audit. Fixed with the same range |
| `$pmux` with no select | Rejects, `cell.width` | Accepts | Rejects, `port S has width 0` | Gap in the audit. Fixed |

Yosys writes the module attributes `top` and `src`, and `dynports` when a
`localparam` gives the range of a port, a wire or a reg (see
[the correction](#correction-after-review-dynports)). It never writes
`"signed": 0`. For a top module with `parameter K`, Yosys writes
`parameter_default_values`. The source scan rejects `parameter`
(`source.keyword`) and `(*` (`source.attribute`), so today no real input
reaches the two gaps in `netlist.py`. The audit now covers them.

The audit is a little stricter than `netlist.py` in two details. A cell or
net without an `attributes` object is an audit failure. `netlist.py` gives
`KeyError`, which the CLI reports as `INVALID_MODEL`. A `signed` value that
is not the number 0, such as `false`, is an audit failure. `netlist.py` uses
Python truth and accepts it. Yosys writes neither form.

## Decision needed: `netlist.py` (not done)

To close the two gaps in `netlist.py`, add these checks to `read_netlist`:

- reject a non-empty `parameter_default_values` (for example, code `module.parameters`)
- reject a module attribute other than `top`, `src` and `dynports` with the value 1 (for example, code `module.attribute`)

This changes the bytes of `netlist.py`. Then the digest in
`checker/SpinalLeanChecker/RtlView.lean` (`frontendPins`) and
`integration/evidence/rocket-rtl.json` (`frontendSha256`, checked by smoke)
must change, and the Rocket RTL evidence must be reproduced. That is a
maintainer pin decision, so this change does not do it. The source scan and
the audit already reject both inputs, so the risk is limited to a future
caller that skips the source scan.

`read_netlist` alone is therefore not an acceptance check. A Python caller
that calls it directly accepts a netlist with any module attributes and with
parameter defaults. Make a trusted claim only from the `check` subcommand.
It runs `cli.lower`, which runs the source scan before Yosys and
`read_netlist` after it, and then `cli.check`, which proves and audits the
files that `cli.lower` wrote in the same run. `cli.check` alone does not run
the source scan.

The checker calls `Json.parse text >>= Audit.check nl`
([Check.lean](../../../checker/SpinalLeanChecker/Check.lean)), so it gets the
duplicate-key rejection and the new rules after a rebuild. Its source, its
`frontendPins` and its semantics hash do not change, because none of them
covers `Audit.lean`. The frontend that the checker runs in `../rtl` also runs
the new audit. So this change changes what the checker accepts. The
[checker README](../../../checker/README.md#limits) now says that a change to
`Audit.lean` is a checker change.

## Trusted preprocessing

The [RTL README](../../../rtl/README.md#trust-boundary) now lists the steps
before the readers compare anything: the source scan is the only pre-Yosys
check for `parameter` and user attributes; both readers reject duplicate keys
before use (`object_pairs_hook` in Python, `Lean.Json.parse` in Lean 4.36.0,
which refuses a repeated key at
`src/lean/Lean/Data/Json/Parser.lean:224`); `cli.check` reads the output
order again with plain `json.loads` from `netlist.json` in the output
directory. In the `check` subcommand, these are the bytes that
`read_netlist` accepted in the same run.

## Tools

macOS arm64. Python 3.11.18 with pytest 9.0.3 (the default `python3` 3.15.2
has no pytest). Lean 4.36.0 (commit `611c117bf`). Yosys 0.64+174 (git sha1
`18b832247-dirty`, OSS CAD Suite). Verilator from the same OSS CAD Suite.
`source /Users/mahir/fun/saviour/spinal-boom/env.sh` sets the tools. Heavy
runs used `with-lock.sh boom`.

## Reproduction of the gaps on the base

A copy of `SpinalLean/rtl` at the base, made with
`git archive c4689bdb9 SpinalLean/rtl`, was built with `lake build`. A
scratch script lowered `mini_alu.v`, compiled `DUT.lean`, changed one item
in `netlist.json` and ran `Lean.audit` and `read_netlist` on it.

```
case                         base python       base audit                   new audit
control                      accepted          audit ok: 33 cells           audit ok: 33 cells
signed input port            port.signed       audit ok: 33 cells           port io_in1 is signed
signed output port           port.signed       audit ok: 33 cells           port io_out is signed
cell attribute keep          cell.attribute    audit ok: 33 cells           cell $xor$rtl.v:31$4: the cell has attribute keep
net attribute init           net.attribute     audit ok: 33 cells           net slt: the net has attribute init
module attribute blackbox    accepted          audit ok: 33 cells           module has attribute blackbox
parameter default            accepted          audit ok: 33 cells           module has parameters
duplicate module key         json.duplicate    duplicate object key "MiniAlu"  same
```

`netlist.py` rejects every zero or too large width, so a generated pair
cannot test the audit for widths. `tests/lean/AuditPolicy.lean` uses
hand-written netlists and the JSON that matches them bit by bit. Against
the base library, every negative `#guard` fails: the eight width cases and
the parameter case evaluate to `Except.ok ()`. The five JSON-rule cases also
fail, as the scratch run above shows for the real netlist. The positive
controls (lines 44, 45, 114, 120) and the duplicate-key guard pass on the
base. Against the new library, the file compiles with no error.

## Tests

New tests in `tests/test_rejections.py`:

- `test_audit_accepts_the_unchanged_netlist`: positive control on the real MiniAlu netlist.
- `test_audit_applies_reader_policy` (6 cases): the change from the table on the real MiniAlu netlist. The test asserts the `netlist.py` code (or acceptance, for the two pin-decision rows) and the audit message.
- `test_audit_rejects_duplicate_keys`: a duplicate module key and a duplicate cell parameter, written as text. Both readers must reject.
- `test_audit_policy_on_hand_written_netlists`: compiles `AuditPolicy.lean`. Its `#guard` lines are the cases.

Added after review (see [the correction](#correction-after-review-dynports)):

- `test_audit_applies_reader_policy[dynports value]`: `dynports` with a value other than 1 on the real MiniAlu netlist. `netlist.py` accepts it. The audit rejects it.
- `test_audit_accepts_yosys_dynports` (3 cases): a `localparam` gives the range of the ports (non-ANSI), of an internal wire (non-ANSI) and of an internal wire (ANSI). Yosys adds `dynports` with the value 1. `check` proves and audits each design, and Verilator gives the same results.
- `test_source_scan_rejects_a_written_dynports`: `(* dynports = 1 *)` in the source is rejected with `source.attribute`.
- Four new `#guard` lines in `AuditPolicy.lean` for `dynports`: the value 1 as Yosys writes it is accepted. The values `...10`, `"1"` and the number 1 are rejected.

## Commands

From the fork root:

```sh
source /Users/mahir/fun/saviour/spinal-boom/env.sh
(cd SpinalLean/rtl && ../../scripts/with-lock.sh boom python3.11 -B -m pytest -q -p no:cacheprovider tests)
(cd SpinalLean/rtl && ROCKET_EVIDENCE=$PWD/../rocket/formal/spinallean/evidence \
  ../../scripts/with-lock.sh boom python3.11 -B -m pytest -q -s -p no:cacheprovider tests/rocket_replay.py)
(cd SpinalLean/checker && ../../scripts/with-lock.sh boom bash -ec 'lake build && python3.11 -B -m unittest discover -s tests')
python3.11 -B scripts/spinallean-smoke.py
git diff --check c4689bdb9
```

## Results

These results are for the first version of this change, commit `65193bc12`.
[The correction](#correction-after-review-dynports) has the results for the
corrected tree.

| Command | Result |
|---|---|
| RTL suite | 109 passed in 125 s (100 earlier tests and 9 new) |
| Rocket replay, both pinned RTL files | 2 passed in 55 s. `correct` and `mutant`: 328 cells, 14,816 vectors each. The audit accepts both pinned netlists |
| Checker build and tests | Build completed (27 jobs). 58 tests OK in 252 s |
| Smoke | Repository checks passed |
| `git diff --check c4689bdb9` | No output |

The first suite run had one failure: `test_audit_policy_on_hand_written_netlists`.
The `wide` netlist gave its cell net 129 instead of net 1, so the audit
failed with "the Lean netlist is not well formed" and not for the width.
After the fix, the case fails on the base library with `Except.ok ()` and
passes on the new library.

## Limits

- The audit runs as compiled code, not as a kernel proof. It stays in the trust table.
- Port keys `offset` and `upto`, and the `signed` key on internal nets, are ignored by both readers. They do not change the bits of a port. This task did not check them against Verilator.
- Neither reader checks unknown keys inside a port, cell or net object, such as `hide_name` and `port_directions`. This task did not change that.
- Duplicate-key rejection in the audit depends on `Lean.Json.parse` in the pinned toolchain. A caller that builds `Json` another way does not get it.
- The test design for widths is hand-written. Yosys does not produce those widths from the accepted source subset.

## Correction after review: `dynports`

The review of `65193bc12` found an over-refusal. The first version accepted
only `top` and `src` as module attributes. Yosys adds a third, `dynports`,
when a `localparam` gives the range of a port, a wire or a reg. The source
scan accepts `localparam`, so the `check` subcommand refused designs in the accepted
subset with `audit failed: module has attribute dynports`. Before this
change, the audit accepted any module attribute, so these designs were
accepted on the base.

Yosys 0.64+174 with the frontend script, module attributes of small `T`
designs:

| Design | `dynports` |
|---|---|
| Non-ANSI, `localparam` gives the port ranges | 1 |
| Non-ANSI, `localparam` gives an internal wire range, before or after the port declarations | 1 |
| Non-ANSI, `localparam` gives an internal reg range | 1 |
| ANSI, `localparam` gives an internal wire range | 1 |
| `localparam` not used, or used only in an expression (ANSI and non-ANSI) | absent |
| Literal ranges only | absent |

The fix is in `Audit.lean` only. `moduleAttributes` is now `top`, `src`
and `dynports`. `checkModuleAttributes` accepts `dynports` only with the
value that `write_json` writes for 1, the string
`00000000000000000000000000000001`. The source scan rejects `parameter`,
`defparam` and `#`, so nothing overrides a `localparam`, and the netlist is
the same as with a literal range. These negatives are unchanged: an unknown
module attribute (`blackbox`), a non-empty `parameter_default_values` and
an attribute written in the source. `netlist.py`, the frontend Python, the
semantics, the pins and the trust table do not change.

### Reproduction and results

The red run copied `SpinalLean/rtl` from the working tree to a scratch
directory and replaced `Audit.lean` with the one at `65193bc12`. Then it
ran the `dynports`, reader policy and hand-written tests. All other runs
used the corrected tree. The heavy runs ran in one job under
`with-lock.sh boom` from `risc-v-workstation`.

| Command | Result |
|---|---|
| Red: new tests against the `Audit.lean` of `65193bc12` | 5 failed, 7 passed. The three `test_audit_accepts_yosys_dynports` cases fail in `check` with `audit failed: module has attribute dynports`. `AuditPolicy.lean` fails on the four `dynports` guards. The `dynports value` case gets `module has attribute dynports`. The `blackbox` and parameter cases pass |
| RTL suite | 114 passed in 138 s (109 earlier and 5 new) |
| Rocket replay, both pinned RTL files | 2 passed in 54 s. `correct` and `mutant`: 328 cells, 14,816 vectors each |
| Checker build and tests | Build completed (27 jobs). 58 tests OK in 240 s |
| Smoke | 11 tests OK. Repository checks passed |
| `git diff --check` | No output |

### Reviewer probes

The independent review of `5e34076c1` ran these probes. They are not in
the test suite. The review ran them on the tree that merges `5e34076c1`
with the local `spinallean` branch at `349a71134` (tree `5af345d03`).

- Only the three accepted designs went through `cli.lower` and then
  `cli.check`, as in the `check` subcommand.
- For the rejection probes, the review lowered the chained design with
  `cli.lower` and compiled its Lean file. Then the probe script edited a
  copy of `netlist.json` for each case, outside Yosys.
- The seven edit cases called `read_netlist` and `lean.audit` directly.
- The duplicate key case used only the audit. It did not call the Python
  reader.

| Probe | Result |
|---|---|
| ANSI, a `localparam` declared after the ports gives the port ranges (forward reference) | `dynports` 1. Proved and audited. Verilator gives the same results for 4 input pairs |
| Non-ANSI, chained `localparam` (`W = V * 2`) gives the port ranges | `dynports` 1. Proved and audited. Verilator gives the same results |
| Non-ANSI, a `localparam` gives an internal reg range | `dynports` 1. Proved and audited. Verilator gives the same results |
| `dynports` 1 together with `blackbox`, or with parameter defaults | `netlist.py` accepts. The audit rejects (`module has attribute blackbox`, `module has parameters`) |
| `dynports` as the number 1, 33 bits, empty string, `null` or `{}` | `netlist.py` accepts. The audit rejects (`module attribute dynports is ...`) |
| Duplicate `dynports` key | The audit rejects (`duplicate object key "dynports"`) |

The probes do not change the limits above. The audit still cannot verify
the origin of the JSON, and the `netlist.py` pin decision is still open.

## Integration

The reviewed commit `c53e161db` (base `c4689bdb9`) was merged with `--no-ff`
as `daed80f167024336ad341c1e4ac9c38733d94710` on `d9b4daef1`. The diff from
`d9b4daef1` to the merge is byte-identical to the reviewed diff from
`c4689bdb9` to `c53e161db`. Between the review tree (`349a71134`) and
`d9b4daef1`, no file changed under `rtl/`, `checker/`, `rocket/`,
`integration/`, `proposals/sub-v2/`, the backend main sources and build,
`scripts/` or root `core/`. Before the merge, a fetch showed that
`origin/spinallean` was `d9b4daef1` and contained `8f95b549c`, so the merge is
a fast-forward of `origin`. SL-A4 is an audit ID: no planner task closes, and
`completed.json` does not change.

An independent review accepted `5e34076c1`. Before the merge, the integrator
compared the final wording of `e43994519` and `c53e161db` with the review
evidence, that is the probe script, its log and the replay script. The
[reviewer probes](#reviewer-probes) section agrees with them. Only the three
accepted designs went through `cli.lower` and `cli.check`. The seven edit
cases called `read_netlist` and `lean.audit` directly. The duplicate key case
called only the audit. The README text that `cli.check` does not compare
`netlist.json` with the manifest digest agrees with `cli.py`. The
same-bytes claim assumes that no other process writes to the output
directory.

The integrator ran the replay script of the review, with only the base, the
tree and the directories changed, on a `git archive` of the merge (tree
`88137592`), in one `scripts/with-lock.sh boom` job with
`spinal-boom/env.sh`:

| Step | Result |
|---|---|
| Frontend pins | The nine Python digests in `RtlView.frontendPins` match. The merge does not change the frontend Python, `Semantics.lean`, `Attr.lean`, `Lemmas.lean`, the checker sources, `rocket/` or `integration/` |
| Red: new tests against the `Audit.lean` of `65193bc12` | 5 failed, 7 passed, as in the review |
| Red: new tests against the `Audit.lean` of `c4689bdb9` | 8 failed, 4 passed, as in the review |
| Green: the same tests | 12 passed |
| RTL suite | 114 passed |
| Reviewer probes on the merge | 11 passed. The output is the same as the review log, apart from the time |
| Rocket replay, both pinned RTL files | 2 passed. `correct` and `mutant`: 328 cells, 14,816 vectors each |
| Checker build and tests | 58 tests OK |
| Rocket emit from the pinned `spinal-boom` `24c1ddd6` | `RocketALU.lean` has the pinned `modelSha` `1799df1a…` |
| S1b: `rtl.py` and its 12 tests | Same output as the S1b merge and the review. The map digest tests pass |
| S1f: `faults.py` and its 9 tests | Same output as the S1b merge and the review |
| SUB-v2 examples | Same output as the S1b merge and the review |
| Records | `correspondence.json`, the lost-borrow record and RTL, and the Rocket evidence files in the replay tree are byte-identical to the merge. `correspondence.json` is also byte-identical to `d9b4daef1` |

Smoke on Python 3.15.2 and 3.11.18, the planner check (190 tasks, 73 closed)
and `git diff --check` passed on the merge. Logs are in the workspace
directory `.spinallean-paused-20261216/evidence/sla4-merged/`. They are not in
this fork.

This merge changes what the checker accepts, as stated above, but it changes
no pin, no trust table entry and no evidence. The `netlist.py` pin decision
stays open. The future S1p obligation stays open: bind the audit identity of
both the checker and the RTL CLI, and refuse a mismatch. The current pins do
not cover `Audit.lean`, so until S1p this replay is a process check.
