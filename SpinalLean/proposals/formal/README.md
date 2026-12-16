# F0. Formal observations v1

**Claim.** Preserve each included property's activation and Boolean result on
every allowed trace. A register `q` with no power-on constraint can start at 1.
At edge 0, `q <= 0` and `assert(!q)` can therefore fail the check. Adding
a simulation default of 0 hides the failure.

Run the [bounded examples](check.py) from the fork root with Python 3.11+,
Yosys, yosys-smtbmc and Z3 on PATH.

```sh
python3 -B SpinalLean/proposals/formal/check.py
```

`spinallean.formal.v1` is a proposal for F1 through F4. It changes no
[compiler gate](../../backend/inventory.tsv). The [review record](../../plan/results/F0/review.md)
gives the tool versions and limits.

## Inputs and inclusion

Use fork `dc13009b5a0925a9285404ebb9a485e1f006f4e5` for all local links.
Use Yosys `18b832247bfd6511d9274aeed645b455a3d90d1f` for the reference
links below. The reference is the plain Verilog FORMAL branch with
`read_verilog -formal`, `prep`, `async2sync`, `write_smt2 -stbv -wires`
and normal initialized, unit-step bounded checks. Use one rising clock
and two-state data. Do not use this flow to justify other clock schedules.

Bind the [compiler inputs](../../contracts/compiler.md), this version,
the requested properties and exclusions, flags, reference mode, assumption
set, initial relation, clock schedule, choice sites and query bound.
Use the [checked phases](../../../core/src/main/scala/spinal/core/internals/Phase.scala#L3544-L3623)
at [Translate](../../../core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala#L70-L75).
Keep one record per instance and statement occurrence before code sharing.
Save path, source location if available, kind, trigger, domain and active
levels, enclosing branch predicates, condition, severity and message.
Keep identity through pruning and printing. A location alone is ambiguous.

| Decision | Rule and reference |
|---|---|
| Which statements exist? | [AssertStatementHelper](../../../core/src/main/scala/spinal/core/internals/Statement.scala#L626-L677) skips insertion for `noAssert`. [Pruning](../../../core/src/main/scala/spinal/core/internals/Phase.scala#L2309-L2327) roots ASSERT unconditionally and ASSUME and COVER with `formalAsserts`. [includeFormal](../../../core/src/main/scala/spinal/core/Spinal.scala#L277-L283) sets this option and the formal generation flag. Record both. |
| Which checks count? | Use actual surviving nodes and reconcile them with the request. Record intentional exclusions and reasons separately. Reject a missing required node, extra unapproved assumption or unknown inclusion. Absence after pruning cannot identify the omitted source. |
| Which printer branch? | [Verilog](../../../core/src/main/scala/spinal/core/internals/ComponentEmitterVerilog.scala#L799-L839) needs FORMAL defined and SYNTHESIS absent. [Yosys](https://github.com/YosysHQ/yosys/blob/18b832247bfd6511d9274aeed645b455a3d90d1f/frontends/verilog/verilog_frontend.cc#L493-L494) supplies this by default with `-formal`. Reject conflicting defines, dropped checks and other printer modes here. |
| What affects truth? | Use the keyword and condition. `noAssertAtTimeZero`, severity, message, display and finish do not guard this formal branch. Even [report](../../../core/src/main/scala/spinal/core/core.scala#L580-L594) can construct ASSERT of false. Never discard it by severity. |

## Trigger and sampling table

Use [K1](../events/README.md) with its [single-clock projection](../../backend/SEQUENTIAL.md).
At rise `n` take `P[n] = settle(s[n], i[n])` with the current witness.
Use this snapshot for all guards, conditions, operands and next values.
Commit simultaneously after sampling. Record each property as inactive or
active with its sampled truth. Preserve the settled data outputs and next
state independently of all checks.

Start at `s[0]` with arbitrary register bits from [X1](../choices/README.md).
Use `i[0]` and the same choice slots for the initial observation and first
pre-edge snapshot. Require stability between them. No implicit reset or
prior edge exists. Register `init` only specifies reset behavior here.
Reject BOOT, initial writes, simInit and randBoot pending separate initial
relations. [emitInitials](../../../core/src/main/scala/spinal/core/internals/ComponentEmitterVerilog.scala#L291-L342)
can include [simulation defaults](../../../core/src/main/scala/spinal/core/internals/ComponentEmitterVerilog.scala#L1182-L1214)
under `ifndef SYNTHESIS` even in formal input.

Use the first matching row for each trigger. The last four rows apply only to CLOCKED. A missing enable is active.
Absent resets are inactive. Test each signal at its configured polarity.

| Case | Property observation | Clocked history |
|---|---|---|
| INITIAL | Evaluate once in the initial snapshot under the enclosing guard only. No clock, enable or reset test. | No advance from this observation |
| CLOCKED without a rise, including a drive or fall | Inactive | Hold |
| Rise with enable inactive | Inactive | Sample |
| Enabled rise with synchronous main reset or soft reset active | Inactive | Sample |
| Remaining rise outside the enclosing branch | Inactive | Sample |
| Remaining rise inside the branch | Active, read the condition | Sample |

[Grouping](../../../core/src/main/scala/spinal/core/internals/ComponentEmitter.scala#L222-L231)
puts CLOCKED in the data branch with `hasInit=true` even without an
initialized user register. [Process emission](../../../core/src/main/scala/spinal/core/internals/ComponentEmitterVerilog.scala#L514-L620)
nests enable outside synchronous reset. Preserve [when and switch paths](../../../core/src/main/scala/spinal/core/internals/ComponentEmitterVerilog.scala#L845-L990),
including else, priority and default. Reject unresolved branch semantics.
The printer puts asynchronous reset outside enable and suppresses the data
branch on assertion. Reject a connected asynchronous reset in v1.
Its extra trigger invalidates the single-edge history argument and
[async2sync](https://github.com/YosysHQ/yosys/blob/18b832247bfd6511d9274aeed645b455a3d90d1f/passes/sat/async2sync.cc#L82-L129)
rejects multiple triggers on a check. Reject derived clocks, crossings,
mixed edges and any schedule outside this projection.

[Public constructors](../../../core/src/main/scala/spinal/core/core.scala#L549-L561) use INITIAL for
`assumeInitial` and CLOCKED for ordinary checks. Preserve the actual IR
pair. Reject unknown kinds and triggers. [Yosys check cells](https://github.com/YosysHQ/yosys/blob/18b832247bfd6511d9274aeed645b455a3d90d1f/frontends/ast/genrtlil.cc#L888-L946)
encode kind, branch enable and trigger. The above async2sync pass gates
initial checks by initstate. It registers clocked enable and truth with
enable initially false, then [lowers checks](https://github.com/YosysHQ/yosys/blob/18b832247bfd6511d9274aeed645b455a3d90d1f/passes/sat/async2sync.cc#L359-L363).
Thus initial results appear in SMT state 0 and edge `n` results in state
`n+1`. Inspect `N+1` states for `N` edges. Do not shift the source operand.

`Operator.Formal.InitState` is true exactly in state 0, including edge 0
sampling. It is false at every later sample, even on reset or the first
enabled edge. See the [printed functions](../../../core/src/main/scala/spinal/core/internals/ComponentEmitterVerilog.scala#L1920-L1940),
[SMT state flag](https://github.com/YosysHQ/yosys/blob/18b832247bfd6511d9274aeed645b455a3d90d1f/backends/smt2/smt2.cc#L555-L563)
and [bounded initialization](https://github.com/YosysHQ/yosys/blob/18b832247bfd6511d9274aeed645b455a3d90d1f/backends/smt2/smtbmc.py#L1990-L2004).
Reject a run that disables initialization.

## History

Use the [formal IR](../../../core/src/main/scala/spinal/core/internals/Expression.scala#L347-L451) and
the printed functions above. The [Scala helpers](../../../core/src/main/scala/spinal/core/formal/package.scala#L9-L53)
`past`, `pastValid`, `pastValidAfterReset`, `rose`, `fell`, `stable` and
`changed` use ordinary circuit logic. Apply K1 to their actual registers,
including enable and any init. Do not replace them by `formalPast` or the
other formal operators. No helper name proves validity.

For each printed temporal occurrence bind its process and sampled source.
[Yosys](https://github.com/YosysHQ/yosys/blob/18b832247bfd6511d9274aeed645b455a3d90d1f/frontends/ast/simplify.cc#L3631-L3745)
appends nonblocking shifts to the outer clocked block. Append the operand
from `P[n]` once per rise **after** reading old history. This includes
disabled, reset and out-of-branch rises. Never clear or pause this history
on those events. Ignore changes between rises.

Yosys [copies the operand twice](https://github.com/YosysHQ/yosys/blob/18b832247bfd6511d9274aeed645b455a3d90d1f/frontends/ast/simplify.cc#L3711-L3743)
when it expands `$stable`, `$changed`, `$rose` and `$fell`. Reject a formal
choice anywhere inside that printed operand. Require the choice to reach
the operator through a separately declared net that survives inlining.
Check the final expression. A Scala name alone gives no guarantee.
For example, `$stable($anyconst(1))` compares two independent constants.
With `wire x = $anyconst(1);`, `$stable(x)` observes the same constant twice.
A direct `$past` call does not duplicate its operand this way.

| Operator | Result at rise n |
|---|---|
| PastBool, PastBits, PastUInt, PastSInt, PastEnum with constant delay `d ≥ 0` | For `d = 0` use the current operand. For `n ≥ d > 0` use the sample at `n-d`. Otherwise return `unavailable`. Keep type, width, signed interpretation and final enum encoding. |
| Rose, Fell | For previous and current Boolean samples `p,x` use `!p && x` and `p && !x` respectively. |
| Stable, Changed | Use `p == x` and `p != x` for Boolean operands. All four derived operators need a previous sample. |

Yosys creates uninitialized history registers. Their early values can
vary. F0 restricts use to defined observations. Require a structural guard
or independent proof that every demanded sample exists, including reads
in guards and history operands. Check outer guards before inner ones.
Do not use the assumption under test to prove its own validity.
Reject reachable or unresolved uses of unavailable history. Do not force
zero, assume a valid bit, drop an obligation or treat an early cover as
a hit. For depth two, excluding only `$initstate()` is insufficient.

Reject a negative or nonconstant delay, ambiguous clock, nested temporal
source without a validity rule, or an initial or combinational temporal
call. Check actual placement. An intermediate continuous assignment can
move `$past` outside the clocked block. Reject width or sign changes from
context sizing, unknown enum maps and unsupported data paths. Yosys masks
Rose and Fell to bit zero. This version admits only the Boolean API.

## Queries and choices

Use the [SMT predicates](https://github.com/YosysHQ/yosys/blob/18b832247bfd6511d9274aeed645b455a3d90d1f/backends/smt2/smt2.cc#L1110-L1149).
For active bit `e` and sampled truth `b`, retain distinct records.

| Kind | Predicate | Query |
|---|---|---|
| ASSUME | `e → b` | Conjoin eligible assumptions through the current observation, including it. Report them with the result. |
| ASSERT | `e → b` | Look for a legal prefix ending in `e && !b`. A failure never restricts the design. |
| COVER | `e && b` | Seek one legal hit per site. A disabled site is no hit. Never require a hit to continue. |

At each horizon include initial checks and all sampled clocked checks up
to that point. Use no future assumptions to erase an earlier failure.
Keep the [assertion search](https://github.com/YosysHQ/yosys/blob/18b832247bfd6511d9274aeed645b455a3d90d1f/backends/smt2/smtbmc.py#L2033-L2069)
and [cover search](https://github.com/YosysHQ/yosys/blob/18b832247bfd6511d9274aeed645b455a3d90d1f/backends/smt2/smtbmc.py#L1889-L1917)
separate. A cover witness can also violate an assertion. Record both.
If cover search stops at that failure, leave other sites unresolved.

Extend X1 keys with formal kind. Use instance path, defining producer,
bit and lifetime. Preserve one value across all aliases, guards, reads,
outputs and updates at that sample. Distinct sites vary independently.
A captured value becomes state. Reject duplication by inlining or sharing
that changes identity. After temporal expansion,
[Yosys constructs a cell per remaining call](https://github.com/YosysHQ/yosys/blob/18b832247bfd6511d9274aeed645b455a3d90d1f/frontends/ast/genrtlil.cc#L2322-L2345).
For RandomExpBool use one bit. For Bits, UInt and SInt use all bit patterns
at final positive width. For Enum use the printed encoding width including
holes. Refuse any consumer that assumes only named codes without justification.

| IR kind | Printed source | Lifetime | Role in a bounded witness |
|---|---|---|---|
| RANDOM_ANY_CONST | `$anyconst` | One value for the trace | Fixed in the outer witness |
| RANDOM_ANY_SEQ | `$anyseq` | One value per step, including disabled edges | Sequence fixed in the outer witness |
| RANDOM_ALL_CONST | `$allconst` | One value for the trace | Vary over every constant for assumptions |
| RANDOM_ALL_SEQ | `$allseq` | One value per step | Vary over every sequence for assumptions |

For a fixed prefix let `E` contain ordinary initial bits, inputs and ANY
choices. Let `U` contain ALL choices. Let `T(E,U)` mean a valid unrolling
of the design independent of the properties. Let `A` mean the conjunction
of enabled assumptions. Write `Q` for the requested failure or cover hit.
For this deterministic single-module reference after choices are supplied,
the bounded query is

```text
∃ E,U. T(E,U) ∧ A(E,U) ∧ Q(E,U)
       ∧ (∀ U'. T(E,U') → A(E,U'))
```

Recompute dependent states for each `U'`. Keep `E` fixed. Without ALL
this reduces to ordinary witness search. The extra universal check applies
to assumptions. Failure or hit still needs one witness. Safety requires
absence of a failure for **all** admissible choices at every horizon.
One replay proves only membership. Do not interpret ANY as a convenient
fixed implementation, or ALL as a requirement that every trace hit a cover.

See [sequence equality](https://github.com/YosysHQ/yosys/blob/18b832247bfd6511d9274aeed645b455a3d90d1f/backends/smt2/smt2.cc#L613-L643),
[input equality](https://github.com/YosysHQ/yosys/blob/18b832247bfd6511d9274aeed645b455a3d90d1f/backends/smt2/smt2.cc#L1033-L1065),
[initial equality and constant transitions](https://github.com/YosysHQ/yosys/blob/18b832247bfd6511d9274aeed645b455a3d90d1f/backends/smt2/smt2.cc#L1202-L1226),
[forall mode](https://github.com/YosysHQ/yosys/blob/18b832247bfd6511d9274aeed645b455a3d90d1f/backends/smt2/smt2.cc#L1886-L1895),
[assumptions](https://github.com/YosysHQ/yosys/blob/18b832247bfd6511d9274aeed645b455a3d90d1f/backends/smt2/smtbmc.py#L1628-L1648)
and the [quantified copy](https://github.com/YosysHQ/yosys/blob/18b832247bfd6511d9274aeed645b455a3d90d1f/backends/smt2/smtbmc.py#L1658-L1769).
Reject ALL if the backend cannot preserve this prefix, including across
hierarchy without a verified equality map. Never flatten ALL into ANY.

Check that the initial domain is nonempty and that each legal design prefix
can extend for each legal input before assumptions. Check assumption
feasibility separately at each bound. Report contradictory assumptions,
unreachable activation and missing requested properties separately.
Require a legal activation witness for each claimed nonvacuous check.
A bounded miss leaves reachability open. A bounded success gives no
unbounded proof. Treat timeout or unknown as inconclusive. On unsupported
translation give the path, construct, source if known and violated policy.
Issue no success manifest.

## Expected examples

The [probe](check.py) uses a counter constrained to zero once.
On edges 0 through 4, `d` is `0,1,0,1,0`. Main reset, inactive enable,
soft reset and a false guard respectively block the first four checks.
At edge 4 the four earlier samples are `0101` in time order. The value
fell. Expect a hit in SMT state 5. Replacing `0101` by `0001` must fail.
The first `$past(1'b0)` can be 1. A continuous `$past` must be
rejected outside a clocked block. The arbitrary and defaulted `q` cases must disagree.

Requiring `x == $initstate()` on two edges demands `1,0`. ANY_SEQ
can supply it. ANY_CONST fails feasibility on edge 1. Both ALL kinds
fail on edge 0 because 0 is possible. Requiring stability after the
first edge distinguishes ALL_CONST from ALL_SEQ. These are assumption
tests. A pass of the repeated condition conveys no independent guarantee.
