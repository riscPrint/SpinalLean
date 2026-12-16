# Choose a SpinalLean task

Read [the roadmap](ROADMAP.md), [contribution guide](CONTRIBUTING.md) and [compiler map](COMPILER.md). All assignments live in two tables.

- [Compiler](plan/compiler.md) covers native integration, operator and statement support, hierarchy, state, time, memory and external IP.
- [Verification](plan/verification.md) covers generic automation, optional RTL evidence, explicit RVFI, the RISC-V library and profile expansion.

## Start from a clean checkout

Run these commands at the fork root with Python 3.11 or later.

```sh
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py check
python3 -B scripts/spinallean_tasks.py ready
python3 -B scripts/spinallean_tasks.py batch
python3 -B scripts/spinallean_tasks.py show E1
python3 -B scripts/spinallean_tasks.py json
```

`ready` means that all prerequisites are closed. `batch` gives one greedy selection with disjoint declared write paths. `show` expands paths and lists conflicts with ready tasks. `json` exports the whole graph. A dash in Needs means no prerequisite. The graph cannot see current claims, fixture conflicts, semantic dependencies or external locks. Check the tracker as well. For example, E1 and MEM1 both edit LeanModel.scala. Start only one at a time. Check the [completion records](plan/completed.json) before starting an independent task.

Claim the ID on the fork's issue tracker or in a draft PR if issues are disabled. List owner, base SHA, estimated scope, paths, conflicting IDs and release condition. Use one isolated checkout per writer. Release the claim when you stop. Leave a short handoff with the last command and open problem. Check the graph again after rebasing.

## Contract for each row

One owner, one independently reviewable change. Aim for a few focused days. If a task needs a new public interface, two unrelated behaviors or weeks of work, first submit a smaller contract split. Keep the old ID as the integration test. State a runnable positive example and the failure expected from the listed fault before implementation. Never broaden a claim just to finish a row.

Write paths are relative to SpinalLean except root core and lib. A trailing slash owns a subtree. @src expands under the Lean emitter in core. @tests expands under the backend Scala tests. @lib expands under the Scala RISC-V library. The command adds an ID-specific test path for Scala work and a results directory for every row. The expanded list is authoritative. See the [path table](proposals/native/remap/README.md) for the mapping after N4. The @Support token also grants the inventory and ConstructSpec coverage files. Change only the affected rows and fixture registrations. Test new gate entries before submitting. Helpers must retain existing refusals until integrated. Coordinate any additional files first. Reserve changes to the graph, shared scripts, CI, trusted inputs and completion registry for separate maintainer review.

Use [setup](README.md#setup) and [test selection](CONTRIBUTING.md#test-selection). All suites require the smoke check. The following are the minimum additional checks. Include exact, copyable commands in the result. A future suite must add its missing fixture and test entry point within the owned paths.

| Suite | Acceptance |
|---|---|
| unit | Run the backend suite on both axes. Test the helper against a hand-checked table and the named fault. Do not enable translation, count a construct or claim RTL equivalence at this stage. |
| emit | Run the backend test command on the released and source axes. For new behavior compile emitted Lean and compare settled outputs and state with Verilator. For undefined choices check the allowed relation. For formal-only nodes use the F0 reference and check the ordinary data path with Verilator. For test harness work use a hand-checked fixture. Refusal tests require the specific diagnostic and no valid new manifest. |
| native | Run emit plus `sbt -batch core/compile lib/compile` from the root under the build lock. Check Mill packaging and compare unaffected Verilog and VHDL examples. |
| spec | Supply versioned inputs, an example, a rejected example and a decision table. A reviewer traces each rule to the cited source and reproduces the examples. Freeze approved choices separately. |
| lib | Compile the root lib and test sources with `sbt -batch lib/compile lib/Test/compile`. Provide a plain Scala test object with main in the ID-specific test path. Run `sbt -batch "lib/Test/runMain spinal.lib.misc.lean.riscv.IDSpec"` with ID replaced. Include a bad call. Run the binding validator for RVFI work. |
| bind | Supply Python unittest cases. Run `python3 -B -m unittest discover -s DIR` in the owned test directory with DIR replaced by its root-relative path. |
| lean | Include a standalone Lean example or Lake target with the pinned toolchain. Record the exact goal, run `lake env lean FILE.lean` in the package and inspect `#print axioms`. Recheck the fault for the intended reason. Run the reference suite for Sail changes. |
| rtl | Run lean plus the RTL and checker tests. Reproduce the positive and negative reports against independently lowered bytes. Preserve v1 when adding another target. |
| sim | Pin source, parameters, stimuli and tools. Run the smallest Verilator reproduction under the lock and record the first divergence. Simulation alone never closes a proof. |

## Lean tasks

The [starter package](plan/lean/WorkExample.lean) uses the backend and checker toolchain. Try it from the fork root.

```sh
(cd SpinalLean/plan/lean && ../../../scripts/with-lock.sh boom lake build)
```

For a new package copy only lean-toolchain, lakefile.toml and the example source to the assigned directory. Rename WorkExample consistently and run `lake build` there. Add local package dependencies on prerequisite modules explicitly. Tests must be runnable without another contributor's build cache.

Keep upstream Sail on its [original toolchain](riscv/lean-toolchain). Use the [compatibility procedure](compat/README.md) for the target toolchain. Do not copy compiled Lean modules between versions. P5a through P5 produce a separately reviewed target export. V2 must import the matching regenerated target sources and check against that export. The existing arithmetic export cannot discharge full dispatch. Split unexpected declaration families into new review rows before relying on them.

## Check a contribution

Use `python3 -B scripts/spinallean_tasks.py scope E1 --base COMMIT_SHA` with the claimed base SHA and task ID. This checks the tracked diff from that base and non-ignored untracked files. It checks both sides of a rename. Use a clean checkout of the contribution. For a trusted review use the approved base copy of the tool and graph. This local check is advisory. A contributor can edit their own copy of the rules.

## Integration

1. Put `review.md` under `SpinalLean/plan/results/ID/`. Record the goal, assumptions, base, paths, tools, seeds, commands, positive output, fault and observed failure, limitations and reproducible evidence. Do not commit disposable builds.
2. A second contributor checks the actual diff against `show ID`, reproduces both cases from clean inputs and checks that the fault fails for the right reason. A broken build is not a counterexample. Re-run after any conflicting merge.
3. After review, the integrator records the implementation commit and independent reviewer in [completed.json](plan/completed.json), for example `{"IR2":{"commit":"<40 lowercase hex digits>","reviewer":"<reviewer handle>"}}`. Run smoke and the affected suites on the combined tree. Record closure only after prerequisites. Reopen dependent rows when their assumptions change.
4. The registry records accepted work, not active reservations or a proof verdict. CI checks structure and referenced files. Maintainers must check actual identities, commits, evidence and permissions. Never let a submitted proof change the checker, profile, binding, approved axioms or required statement in its own acceptance run.
