# Compiler write paths, version 1

N4 moved the generic emitter into SpinalHDL core. N4a maps the work
contracts to the same sources on both builds. The release build compiles
those files directly. The source build uses the classes from core.

Use `python3 -B scripts/spinallean_tasks.py show ID` from the fork root.
Read the expanded list before claiming a task.

| Token or task | Owner path |
|---|---|
| `@src/Foo.scala` | `core/src/main/scala/spinal/core/internals/lean/Foo.scala` |
| `@LeanModel`, `@Translator`, `@Clocking`, `@SpinalLean` | The corresponding Scala file in the same core directory |
| `@Support` | Core `Support.scala`, the backend inventory and the two fixture registry files |
| `@tests/Foo.scala`, test for a compiler task | `SpinalLean/backend/src/test/scala/spinallean/` |
| Explicit `backend/` | The compatibility API, its build and tests |
| `@lib/` entries | The optional processor package in SpinalHDL lib |

For example, E1 owns the new `EnumEncoding.scala` and the shared
`LeanModel.scala` in core. Its test stays in the backend. E2 owns
`Translator.scala` and `Support.scala` in core. Its coverage changes
also touch `inventory.tsv`, `ConstructSpec.scala` and `Coverage.scala`.

Do not put a second translator beside the compatibility API. The
[planner tests](../../../../scripts/test_spinallean_tasks.py) check these
examples and reject a second source at the old path. The
[class loading tests](../../../backend/src/test/scala/spinallean/N4Spec.scala)
check the actual implementation selected by the build. These checks
cover different failure modes.

Use each recorded implementation revision to check historical scopes.
The current planner describes the files to edit for new work.
