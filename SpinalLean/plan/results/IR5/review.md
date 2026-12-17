# IR5 Lean identifiers

Base `cad5ffe002c52d72c8caee1bce92a79139fd3ddf`. The change adds
[NamesSpec.scala](../../../backend/src/test/scala/spinallean/NamesSpec.scala)
and this record at `2ed5a76f3`. The integrator reserved 21 additional names
in a separate change at `156c9c223` and moved their checks into the
positive fixture. The [combined replay](#combined-replay-with-ir4) then
split the word fixture. The scope command below applies to the original
test commit. Later commits also change `LeanModel.scala`. Independent review
accepted commit `703db6406`. See [integration](#integration).

## Claim

For these fixtures, the emitter gives each component distinct and valid
Lean names. A second elaboration gives the same names and the same bytes.
The generated locals `s'` and `v'` do not capture inputs `s` and `v`.

| Test | Check |
|---|---|
| Keywords and generated words | The test reads the keyword tokens of `Init` from the pinned Lean, not from the emitter. It covers 155 of the 182 tokens and 18 words of the generated text. Each word names an output field, a local value and an input field. Its Lean name is the word with suffix `_1`. |
| HDL keywords | SpinalHDL refuses the other 27 tokens as explicit names, for example `end` and `Type`. |
| Collisions | A hand table gives the Lean name of 17 local signals, three instances, three namespaces and two child pins. Examples are `_a`, `a`, `a_1` and `__a`, which become `a`, `a_1`, `a_1_1` and `a_2`. |
| Sequential names | Registers, instances and a wire use `State`, `Step`, `stateAt`, `observe` and `step`. |
| Second elaboration | Each round elaborates five designs: three groups of at most 60 words, the collision fixture and the sequential fixture. A second round elaborates all five again. For each pair, names, Lean, Verilog and v1 manifest are equal, and both Lean files compile. |
| Capture | See below. |

The word and collision fixtures have one 8-bit input. Lean and Verilator
run on all 256 values. Both must equal a table that does not use generated
expressions. The table can detect incorrect wiring. Some output columns
coincide, so the test also compares names and order directly. The sequential fixture compares Lean with Verilator over 100
traces of 20 edges from arbitrary states, with seed 5.

`let` is checked against the table in Lean only. SpinalHDL accepts it as a
name, but it is a SystemVerilog keyword and Verilator reads SystemVerilog.

## Fault: capture an input in a generated let

The inputs `s` and `v` have the names of two generated locals without the
prime. The test removes the prime from one local in a copy of the model.

```lean
(let s' := sel; if s' == 0x0#2 then s else if s' == 0x1#2 then t else u)
(let s := sel; if s == 0x0#2 then s else if s == 0x1#2 then t else u)
```

All widths agree, so each copy compiles. It must equal a separate table
that describes the capture. Over all 4096 input vectors, the original Lean
and the Verilog equal the correct table.

| Copy | Captured value | Vectors that differ |
|---|---|---:|
| `s'` becomes `s` | `sel` replaces `s` when `sel` is 0 | 768 |
| `v'` becomes `v` | `a(0)` replaces `v(0)` | 2048 |

The local `x'` of `xorR` has no such fault. Its body reads no other value.

## Original defects

`LeanNames.reserved` in
[LeanModel.scala](../../../../core/src/main/scala/spinal/core/internals/lean/LeanModel.scala)
was incomplete. The original test used one design per name. The
emitter reported success but the pinned Lean rejected each model.

| Names | Lean error |
|---|---|
| `declare_bitwise_int_theorems` `declare_bitwise_uint_theorems` `declare_decidable_int_quantifiers` `declare_decidable_uint_quantifiers` `declare_int_theorems` `declare_simp_like_tactic` `declare_syntax_cat` `declare_uint_theorems` `init_grind_norm` `register_error_explanation` `register_sym_dsimp` `register_sym_simp` `register_tactic_tag` `with_weak_namespace` | Unexpected token. `Init` defines these keywords. |
| `mk` `rec` `recOn` `casesOn` `noConfusion` `noConfusionType` `ctorIdx` | Lean adds these names to each structure, so a field cannot use them. `mk` is the constructor. |

The additional reservations can also rename wires, instances and
namespaces that previously worked. Consumers must use the recorded
mapping. The test uses the default namespace. It does not check
shadowing of a custom namespace by a hardware signal.

## Replay

Use Bash at the fork root with the [backend tools](../../../backend/README.md).

```bash
set -e
root="$PWD"
(
  cd SpinalLean/backend
  for axis in release source; do
    unset RVW_SPINAL_SOURCE
    if [ "$axis" = source ]; then export RVW_SPINAL_SOURCE="$root"; fi
    "$root/scripts/with-lock.sh" boom sbt -J-Djava.net.preferIPv4Stack=true -batch \
      '++2.13.14!' 'testOnly spinallean.NamesSpec'
  done
)
base=cad5ffe002c52d72c8caee1bce92a79139fd3ddf
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope IR5 --base "$base"
git diff --check "$base"
```

## Observations

### Original reproduction before the fix

The host was macOS 27.2.1 on arm64 with Temurin 21.0.13, Lean 4.36.0,
Verilator 5.049 devel (v5.048-26-g25d4827bd, modified) and Python 3.15.2.
SpinalHDL 1.15.0 and the source checkout at the base each gave the same
result on Scala 2.13.14.

```text
Tests: succeeded 6, failed 0, canceled 0, ignored 0, pending 2
let s captures input s: 768 of 4096 vectors differ
let v captures input v: 2048 of 4096 vectors differ
```

The first draft failed four tests on both axes. It assumed that SpinalHDL
renames explicit HDL keywords, and its table omitted the inner underscore
of `u__x`. The author corrected both fixture assumptions before the run above.

## Combined replay with IR4

The first replay at `793c0dccb` failed two of the six NamesSpec tests on
both Scala 2.13.14 builds. No name was wrong. The fixture put all 172
words in one component, so its `eval` had 519 nested lets. Lean stopped
with `maximum recursion depth has been reached` at its default limit of
512. The same file had no such error with `-DmaxRecDepth=600`. The test
now uses groups of at most 60 words. It keeps the default limit and all
checks for each word. Words in different groups no longer share a
component.

The input was `git archive` of `910c4eb84` with the IR4 and IR5 changes
applied. Its Git tree is `28f95feee1de4462cdf2946f8351352feac9aea5`. It
differs from `910c4eb84` only in ProvenanceSpec, NamesSpec, LeanModel and
the two review records. The focused set is ProvenanceSpec (3), NamesSpec
(6), ArtifactSpec (7) and N5gSpec (6).

| Build | Suites | Passed | Failed | Pending |
|---|---|---:|---:|---:|
| SpinalHDL 1.15.0, Scala 2.13.14 | focused | 22 | 0 | 0 |
| This fork, Scala 2.13.14 | focused | 22 | 0 | 0 |
| SpinalHDL 1.15.0, Scala 2.13.14 | full backend, 25 suites | 187 | 0 | 0 |
| This fork, Scala 2.13.14 | full backend, 25 suites | 187 | 0 | 0 |
| SpinalHDL 1.15.0, Scala 2.12.18 | focused | 22 | 0 | 0 |
| This fork, Scala 2.12.18 | focused | 22 | 0 | 0 |

Every run reported 768 and 2048 differing vectors for the two capture
mutants. As a control, the 21 reservations were removed from a copy of
the combined input. The release build then failed two of 22 tests. The
word test reported a wrong name table. The second elaboration test
failed in Lean with `unexpected token 'declare_bitwise_int_theorems'`.

## Limits

- The full backend suite was not run on Scala 2.12.18.
- The emitter does not set `maxRecDepth`. A component whose `eval` has
  many nested lets can fail in Lean with the default options, even with
  valid names. It failed here with 519. The exact threshold was not
  measured, and no test covers it.
- The tests use finite fixtures and two-state values. They prove nothing
  about all possible names.
- The keyword list is that of Lean 4.36.0 with `Init` only. A file that
  imports more modules can see more keywords.
- Names that SpinalHDL invents, and names with characters that Verilog
  does not allow, are not tested.

## Integration

An independent Claude Opus 5.5 reviewer accepted the exact commits
`703db6406db303359e17164dfea2643ad302ea86` (IR5) and
`434e504e19204306def3dac3d55e2cd1956c6e5f` (IR4), with the grouped word
tests. The reviewer rebuilt the combined input and checked the stored logs
and XML reports: 22 focused tests on both builds with Scala 2.13.14 and
2.12.18, 187 full backend tests on both builds with Scala 2.13.14, the
capture mutants with 768 and 2048 vectors, the emitter fault and the
reservation fault.

`scope IR5 --base cad5ffe00` reports one path outside the task:
`LeanModel.scala`. This is the only authorized exception. The integrator
checked that its diff adds exactly the 21 names in the table above to
`LeanNames.reserved` and changes nothing else. The set grows from 184 to
205 names with no duplicates.

The integrator merged IR4 as `0665710abeba0b9df9ee0884e77dd96c8f95e4ba`
on `8abf6b194`, then IR5 as `5289d5af49c5557618f2a1f5e2999c166ebbb679`.
NamesSpec, `LeanModel.scala` and this record in the merge commit are
byte-identical to the reviewed commit. The next commit corrects the
second-elaboration row and adds this section.

The combined replay above used the Git tree
`28f95feee1de4462cdf2946f8351352feac9aea5`. That tree object was not kept.
The integrator rebuilt `910c4eb84` with both final commits and got a
different tree. The stored `ir4.patch` matches the final ProvenanceSpec, and
the stored `ir5.patch` matches the final `LeanModel.scala`. That
`ir5.patch` holds the NamesSpec from before the split, blob `ce69e17ea`,
not the final `31e1005c1`. The two review records in that tree were drafts
that were never committed. So the integrator could not reproduce the tree
hash or prove which NamesSpec it held. The integrator therefore repeated the focused suites on the merged
tree. Main changed after `910c4eb84` only in BO1 and S1f paths and records.
No backend, core or library file changed.

The integrator checked a `git archive` of main at `5289d5af4`, Git tree
`1e28f5f566b220c7ec93187296cefbac859159db`. Logs and XML reports are in the
workspace directory
`.spinallean-paused-20261216/evidence/ir4-ir5-merged/`. They are not in
this fork.

| Build | Scala | Passed | Failed |
|---|---|---:|---:|
| SpinalHDL 1.15.0 | 2.13.14 | 22 | 0 |
| This fork | 2.13.14 | 22 | 0 |
| SpinalHDL 1.15.0 | 2.12.18 | 22 | 0 |
| This fork | 2.12.18 | 22 | 0 |
| SpinalHDL 1.15.0 without the 21 reservations | 2.13.14 | 20 | 2 |

Every run reported 768 and 2048 differing vectors for the two capture
mutants. Without the 21 reservations, the word test gave a wrong name table
and the second elaboration failed in Lean with `unexpected token
'declare_bitwise_int_theorems'`. Smoke, the planner check and `git diff
--check` passed on main.

The integrator did not repeat the full backend suite or the emitter fault.
Neither the reviewer nor the integrator ran the full backend suite on
Scala 2.12.18. No reviewer logs are in this record.

The new reservations change the emitter tree from
`dec03efcff64ed298713b67891a2da6b3fb3fd22` to
`6affbba32302beed9a660005d288381abaff0e9c`. The
[BO1 evidence](../../../examples/boom/evidence.json) records the earlier
tree. It describes the emitter before IR5. Its offline tests do not compare
the tree. A new BO1 survey run would record the new tree.

The recursion limit above remains open. It is a follow-up, not part of IR5.
