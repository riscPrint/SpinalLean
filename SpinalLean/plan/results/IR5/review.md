# IR5 Lean identifiers

Base `cad5ffe002c52d72c8caee1bce92a79139fd3ddf`. The change adds
[NamesSpec.scala](../../../backend/src/test/scala/spinallean/NamesSpec.scala)
and this record. It does not change the compiler.

**Two defects are open.** The emitter can report `GENERATED` for a model
that Lean rejects. See [open defects](#open-defects). Decide on them
before you close IR5.

## Claim

For these fixtures, the emitter gives each component distinct and valid
Lean names. A second elaboration gives the same names and the same bytes.
The generated locals `s'` and `v'` do not capture inputs `s` and `v`.

| Test | Check |
|---|---|
| Keywords and generated words | The test reads the keyword tokens of `Init` from the pinned Lean, not from the emitter. It covers 141 of the 182 tokens and 11 words of the generated text. Each word names an output field, a local value and an input field. Its Lean name is the word with suffix `_1`. |
| HDL keywords | SpinalHDL refuses the other 27 tokens as explicit names, for example `end` and `Type`. |
| Collisions | A hand table gives the Lean name of 17 local signals, three instances, three namespaces and two child pins. Examples are `_a`, `a`, `a_1` and `__a`, which become `a`, `a_1`, `a_1_1` and `a_2`. |
| Sequential names | Registers, instances and a wire use `State`, `Step`, `stateAt`, `observe` and `step`. |
| Second elaboration | Three fixtures are elaborated, then all three again. Names, Lean, Verilog and v1 manifest are equal. Both Lean files compile. |
| Capture | See below. |

The word and collision fixtures have one 8-bit input. Lean and Verilator
run on all 256 values. Both must equal a table that does not use generated
expressions. Each signal has its own constant, so a wrong name gives a
wrong value. The sequential fixture compares Lean with Verilator over 100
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

## Open defects

`LeanNames.reserved` in
[LeanModel.scala](../../../../core/src/main/scala/spinal/core/internals/lean/LeanModel.scala)
is incomplete. That file is outside the IR5 paths. Each name below has its
own design. Generation succeeds and the pinned Lean rejects the model.

| Names | Lean error |
|---|---|
| `declare_bitwise_int_theorems` `declare_bitwise_uint_theorems` `declare_decidable_int_quantifiers` `declare_decidable_uint_quantifiers` `declare_int_theorems` `declare_simp_like_tactic` `declare_syntax_cat` `declare_uint_theorems` `init_grind_norm` `register_error_explanation` `register_sym_dsimp` `register_sym_simp` `register_tactic_tag` `with_weak_namespace` | Unexpected token. `Init` defines these keywords. |
| `mk` `rec` `recOn` `casesOn` `noConfusion` `noConfusionType` `ctorIdx` | Lean adds these names to each structure, so a field cannot use them. `mk` is the constructor. |

The second group is plausible in hardware, for example a port `rec`.
Suggested fix: add the 21 names to `LeanNames.reserved`. This fix is not
tested. It would rename signals that have these names.

Two tests hold the defects with `pendingUntilFixed`. They report pending
now. When the fix lands they fail. Then empty `openKeywords` and
`openMembers`, and add the member names to `generated`. The keyword test
then covers them.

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
of `u__x`. The compiler was not changed to get the recorded result.

## Limits

- Scala 2.12.18 and the full backend suite were not run.
- The tests use finite fixtures and two-state values. They prove nothing
  about all possible names.
- The keyword list is that of Lean 4.36.0 with `Init` only. A file that
  imports more modules can see more keywords.
- Names that SpinalHDL invents, and names with characters that Verilog
  does not allow, are not tested.
