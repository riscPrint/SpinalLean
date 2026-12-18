# N1. Native Lean generation

Reviewed API contract against `fc1bec5da816c0bcd32b2bdce3626e26700819c9`.
The [compiler contract](../../contracts/compiler.md) and the
[IR2 trace](../../plan/results/IR2/review.md) constrain this proposal.
One checked elaboration supplies every requested artifact. A second evaluation
of the generator, even after an error, or a dependency from core to an ISA
package fails review. This change adds no compiler feature.

## Public Scala API

Add these members to [SpinalConfig](../../../core/src/main/scala/spinal/core/Spinal.scala).
Use `import spinal.core.internals.lean.{LeanOptions, LeanOnlyReport, LeanReport}`.
The single argument forms forward by name with `LeanOptions()`. Give no
overload a default parameter. Keep the constructor, `SpinalMode`, `generate`
and the three existing printers unchanged.

```scala
def generateLean[T <: Component] (gen: => T): LeanOnlyReport[T]
def generateLean[T <: Component] (options: LeanOptions)(gen: => T): LeanOnlyReport[T]
def generateLeanWithVerilog[T <: Component] (gen: => T): LeanReport[T]
def generateLeanWithVerilog[T <: Component] (options: LeanOptions)(gen: => T): LeanReport[T]
```

Publish these types from core, in the same package as the moved
[LeanDesign](../../../core/src/main/scala/spinal/core/internals/lean/LeanModel.scala).
They are public despite the `internals` path. No facade import is needed.

```scala
package spinal.core.internals.lean
import java.io.File
import java.util.UUID
import spinal.core.{Component, SpinalReport}

final case class LeanOptions(namespace: String = "SpinalLean.Generated", provenanceDepth: Int = 8)
final case class LeanOnlyReport[T <: Component] (spinal: SpinalReport[T], design: LeanDesign,
    lean: File, manifest: File, runId: UUID)
final case class LeanReport[T <: Component] (spinal: SpinalReport[T], design: LeanDesign,
    lean: File, rtl: File, manifest: File, runId: Option[UUID] = None)
```

Both reports wrap the actual `SpinalReport[T]`. Its `toplevel` must be
`design.top.component` by identity. Use the `globalData` installed by
provenance. Fill `toplevelName`, pruning, unused signals and counters. Standalone
has no `rtl` accessor. Its RTL source sets stay empty. Paired has one
`generatedSourcesPaths` entry, the same file as `rtl`. Never add Lean or JSON
to those sets. Native paired returns `Some(id)`. Only legacy v1 uses `None`.

```scala
import spinal.core._
import spinal.core.internals.lean.{LeanOptions, LeanOnlyReport, LeanReport}
class Top extends Component {
  val x = in Bool()
  val y = out Bool()
  y := !x
}
object Generate extends App {
  val a: LeanOnlyReport[Top] = SpinalConfig(targetDirectory = "model").generateLean(new Top)
  val b: LeanReport[Top] = SpinalConfig(targetDirectory = "pair")
    .generateLeanWithVerilog(LeanOptions("Demo", 0))(new Top)
  val v: java.io.File = b.rtl
  // a.rtl must fail to type check
}
```

## Decisions before elaboration

Use the defaults in `SpinalConfig` and the restrictions in
[attach](../../../core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala) with
the following rules for native calls. Throw `IllegalArgumentException`
with the offending option before evaluating `gen` for invalid inputs.

| Input | Standalone | Paired |
|---|---|---|
| `mode` | Unset (`null`) | Unset or `Verilog` |
| `netlistFileName` | Unset | Unset means `<top>.v`. Otherwise require a simple nonempty basename ending in `.v` with no path separator. |
| `targetDirectory` | Use the configured directory and expand initial `~` as in `Spinal.apply` | Same |
| `oneFilePerComponent`, `mergeAsyncProcess`, `svInterface` | Require false | Same |
| `emitFullComponentBindings`, `singleTopLevel` | Require true | Same |
| `namespace` | One or more dot-separated ASCII identifiers matching `[A-Za-z][A-Za-z0-9_]*`. Reject LeanNames.reserved segments except leading `SpinalLean`. | Same |
| `provenanceDepth` | Nonnegative. Zero disables frame output. | Same |

Reject null options and namespace. Keep configured memory, clock, device,
naming, pruning and checking policies. Preserve the
[existing refusals](../../backend/README.md) including unsupported state,
unknown values, black boxes and analog nodes. No option grants semantics
to an unsupported node. RTL formatting options affect only paired printing.

## One compiler run

1. Copy mutable config collections before patching defaults, including
   `memBlackBoxers`, transformations, inserters, flags, debug sets and scope
   properties. Set the internal lowering mode to plain Verilog on both paths.
   Apply `blackboxOnlyIfRequested` only to an empty memory policy list.
   Use the sandbox and checked prefix of
   [SpinalVerilogBoot.singleShot](../../../core/src/main/scala/spinal/core/internals/Phase.scala).
   Bypass the retry in `apply`. Do not call two public generators.
2. Install [provenance](../../../core/src/main/scala/spinal/core/internals/lean/Provenance.scala)
   before the sole `PhaseCreateComponent`. Only that phase forces `gen`.
   Record expression origins immediately afterwards. Keep the existing
   order through `PhaseGetInfoRTL`, including enum lowering to binary
   sequential for native enums, width normalization, pruning, latch, loop
   and crossing checks, name allocation and device handling. Apply inserters
   once. Reject edits that remove, duplicate or reorder required stages,
   add printers or change the graph after the checked boundary.
3. Translate once at that boundary. Freeze names and mappings below.
   Standalone never constructs or runs `PhaseVerilog`, even for naming.
   Paired runs the normal single-file printer once on the same graph
   immediately after translation. Collect final RTL names before sealing.
   Run pending error and global checks before publishing anything.
   Preserve original failures. Never replay `gen` to improve a stack trace.

## Names and sharing

Follow [Translator.design and One.result](../../../core/src/main/scala/spinal/core/internals/lean/Translator.scala)
and [LeanNames](../../../core/src/main/scala/spinal/core/internals/lean/LeanModel.scala).
For fixed inputs, order and options, both paths must produce the same Lean
names and bytes. This guarantee excludes changes to source lines and
nondeterministic user code.

* Snapshot each component by identity in children-first DFS, visiting
  `children` in order. Save its allocated `definitionName`, class and path
  (top definition followed by child `getName()` segments). Save ordered
  flattened ports, local signals and origins per instance before sharing.
  Reject ambiguous paths. Keep the top last.
* Allocate locals as today, starting with non-clock ports in
  `getOrdredNodeIo` order, then children, child bindings and declarations.
  Map non-ASCII or non-alphanumeric characters to underscores, strip leading
  underscores and prefix empty or digit-leading results with `s`. Skip
  reserved, sequential-only when applicable, and used names by trying
  `base`, `base_1`, `base_2`, etc. Thus `a-b` then `a_b` give `a_b` and
  `a_b_1`. Use a separate allocator for module namespace segments.
* Intern by exact ordered interface and body equality. Compare port names,
  directions and hardware types including widths, clock, register descriptors
  including controls, stateful child names and the generated body lines
  including child references. Omit only marked `--@` provenance lines.
  Use structured keys or compare full fields on hash hits. Allocate
  `namespace + "." + escapedDefinition` only for a new key. Keep its first
  representative and emit once in discovery order. Never derive order from
  a hash map. Equal children `Top/a` and `Top/b` share code but retain two
  paths, source records and state slots if stateful. Changing a width or
  reset polarity must prevent sharing.
* [PhaseVerilog.compile](../../../core/src/main/scala/spinal/core/internals/PhaseVerilog.scala)
  compares emitter traces, honors `definitionNameNoMerge` and can mutate
  `definitionName`. This is a separate decision. In paired output join
  final RTL module and port names back by component and port identity.
  Require a complete mapping. Never infer one RTL module per Lean namespace
  or copy the first instance's provenance. Standalone has no RTL mapping.
  In the shared legacy Scala model, fields named `rtl` denote allocated
  hardware names until confirmed by paired emission.

## Native output and failures

Use `<top>.lean`, `<top>.spinallean.json` and, only when paired, the
printer's actual basename. Use the allocated top for filenames. Keep
[the v1 layouts](../../backend/README.md#manifest) for the legacy facade.
For native output use the following changes to the fields in
[ManifestWriter.generated](../../../core/src/main/scala/spinal/core/internals/lean/ManifestWriter.scala).
These JSON fragments show selected fields for the two calls above.
IDs and digests are illustrative.

```json
{"schema":"spinallean.generated.v2","status":"GENERATED","mode":"lean","top":"Top",
 "runId":"654168a3-7c32-4720-a438-88e330102613",
 "lean":{"file":"Top.lean","eval":"SpinalLean.Generated.Top.eval","sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}}
```

```json
{"schema":"spinallean.generated.v2","status":"GENERATED","mode":"lean+verilog","top":"Top",
 "runId":"54064e99-bffa-45e1-b554-a658dfc83013",
 "lean":{"file":"Top.lean","eval":"Demo.Top.eval","sha256":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"},
 "rtl":{"file":"Top.v","module":"Top","sha256":"cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc"}}
```

* Require fresh UUID v4 `runId`, output `mode`, `top`, `tool`, `options` (both
  Lean fields) and effective `config`. `tool` has `backend` (backend version),
  `spinalhdl` (`Info.version`), `spinalhdlRevision` and `scala` (Scala version).
  `spinalhdlRevision` is `Info.gitHash`, or null if the Spinal build had no Git
  revision. A build without Git sets `Info.gitHash` to `???`. A reader refuses
  `???` and the empty string there. Keep v1 config fields with `config.mode` the
  lowering mode. Add the five validated flags above, `globalPrefix`,
  `privateNamespace`, `keepAll`, `removePruned`, the ordered phase class names
  `transformationPhases` and `memBlackBoxers`, and `device` with `vendor`,
  `family`, `name` and `supportBootResetKind`.
  Record available generator parameters and source revision in `parameters`
  and `sourceRevision`. Use JSON null for unavailable metadata, including
  unknown revisions. Do not infer user inputs from the compiler revision.
  `parameters` is an object of strings.
* Require `lean`, ordered `ports` (inputs then outputs), `components` and
  sorted `coverage` on success. Rename v1 local `rtl` keys to `name` for
  graph names. Add each component's `definition`, `source` (the frames of
  this instance) and per-instance `ports`. The top `ports` equal the ports of
  the top component, including sources. No port list contains a clock.
  Keep path, class, namespace, child bindings, signal, assignment and
  expression origins. Preserve v1 frame order and bare filenames. Use an
  empty array for absent frames. Include `lsb: 0` and `msb: width-1` on
  ports with bit 0 least significant. Keep direction, type, width, Lean
  field and type. Paired alone requires top-level `rtl`, each component's
  `rtlModule` and each port's confirmed `rtl` name.
* State requires `spinallean.generated.sequential.v2`, the extra four
  entry points and `sequential` block from v1 with the same name change.
  Keep the clock separate from data ports. Record the one top clock in
  `sequential.clock` with `name` and `edge`. Each entry of
  `sequential.components` replaces the v1 `clock` string with `clocks`, a
  list of every clock pin of that instance with `name` and `source`. Each
  pin carries the top clock. Two pins of one child can carry it. Children
  with different clock pins can share Lean code. The state slot of a
  stateful child is the `lean` field of its entry in the parent's
  `instances`. Record arbitrary
  initial state, pre-edge observation, enable/reset/data priority, register
  names, widths, reset and enable identities and polarities. Reset, when
  present, is synchronous under [this policy](../../backend/SEQUENTIAL.md).
  Reject unknown schemas and inconsistent mode, state or artifact sets.

Use one writer per target. Check for a prior native result after reflection
naming and again if allocation changes the name. Require the same top, mode
and expected basenames. Invalidate a matching success by removing its
manifest first. Delete only owned artifacts with matching SHA-256. Replace
matching native diagnostics on retry. Refuse symlinks, foreign, corrupt or
modified targets. Never take paths from JSON. Standalone leaves existing
RTL untouched. Use separate directories across modes.
A failure before naming can leave old files. A reader must require the
successful return for this invocation, its matching ID, schema, mode, top,
status and all requested hashes. File presence alone never establishes success.

Stage outputs privately on the target filesystem. Give the paired printer
the staging directory on its config copy. Restore the final directory and
report paths before returning. Close and hash actual artifact bytes with SHA-256 (lowercase hex). Publish artifacts then atomically
rename the manifest last. Return only after publication. On a failed check,
generator, printer, hash or write, propagate the error. Clean staged and
partly published files of this run. Report cleanup failures too. Never
publish a successful manifest on failure. For unsupported translation,
throw `UnsupportedDesignException` with `problems`. Write only a diagnostic
manifest with the common metadata, base v2 schema, `status: "UNSUPPORTED"`
and nonempty `unsupported` array of `construct`, `where`, `detail` (including
policy) and `source`. No artifact entries or success report. Generation
makes no proof claim.

## Packaging and migration order

1. N2 and N3 preserve v1 bytes. N4 moves generic sources once into
   `core/src/main/scala/spinal/core/internals/lean/`. Both
   [sbt](../../../build.sbt) (`core`) and [Mill](../../../build.mill)
   (`Core` via `CrossSbtModule`) already compile that tree, generate `Info`
   and depend on idslplugin and sim. Lib depends on core. Keep this direction.
   Both read [the same compiler list](../../../project/version.conf) via
   [Version.scala](../../../project/Version.scala) and [Version.mill](../../../project/Version.mill).
   Add no ujson, collection shim, lib, RVFI, ISA, proof, Yosys or Lean
   requirement to core.
   Keep JSON test dependencies in the backend.
2. Keep the [backend sbt project](../../backend/build.sbt) as a thin facade.
   With [SpinalAxis](../../../scripts/sbt/SpinalAxis.scala) on release 1.15.0,
   add only the shared relocated Scala files as unmanaged sources. Put
   native boot wiring in `Spinal.scala` and `Phase.scala`, outside that set.
   With `RVW_SPINAL_SOURCE` use the core project alone for those classes.
   Never compile both copies. After N4 the source axis requires core with
   the relocated package. Fail early with a diagnostic if it is absent.
   In N4 update the unmanaged-source recipe in the backend README. A
   release build also needs the relocated source directory. A native
   source build must obtain those classes only from core.
    Use package object type aliases and companion
   vals in `spinallean` for moved public model types, options, paired report,
   attachment and diagnostics where applicable. Keep a narrow public
   bridge for v1 attachment. Update package-private tests such as
   [PhaseTraceSpec](../../backend/src/test/scala/spinallean/PhaseTraceSpec.scala)
   with a test-only helper in the relocated package for `LeanPhases` access.
   Change `private[spinallean]` to `private[lean]` there. Keep `Support`
   accessible to InventorySpec. Update the provenance frame filters.
3. Keep `spinallean.SpinalLean.generate[T <: Component] (config: SpinalConfig,
   options: LeanOptions = LeanOptions())(gen: => T): LeanReport[T]` and
   `attach(config: SpinalConfig, options: LeanOptions = LeanOptions()): LeanAttachment`
   explicitly paired v1 on both axes. Keep the one-shot `a.config` and
   `a.report[T <: Component] (spinal: SpinalReport[T]): LeanReport[T]` flow
   and its retry guard. [Rocket](../../rocket/formal/spinallean/AttachLean.scala)
   uses only `attach(config).config`. Preserve its automatic sealing, schema
   constants, filenames and bytes. Recompile clients. The sixth paired field
   preserves five-argument construction but five-field patterns must add
   `, _`. There are none in this checkout. No binary compatibility promise.
4. After N4a, N4c keeps both old paired `generateLean` extension overloads
   and adds both `generateLeanWithVerilog` overloads above, all returning
   `LeanReport[T]` via explicit `SpinalLean.generate`. Keep the import
   `spinallean.SpinalLean._` for cross-axis code. Before N5 rename **all**
   18 calls in ArtifactSpec, ConstructSpec, ProofSpec, RandomSpec,
   SequentialProofSpec and StrictnessSpec, plus both backend README examples.
   Preserve typed Equivalence and SequentialEquivalence inputs. Prepare
   ArtifactSpec to read v2 clock, register and signal `name` fields,
   check each schema and both hashes, and compare native
   repeated manifests after checking and excluding only distinct run IDs.
   Keep exact legacy comparisons. Leave v1-only fixtures on explicit v1.
   The release has no standalone path. Use native core without the facade
   import for clients that require standalone generation.
5. N4b shares the checked prefix. N5 adds only standalone members after
   N4b and N4c. N6 adds paired members. A matching member wins over the
   imported implicit class, including the curried options call. Existing
   untyped code that only reads `.lean` can silently lose RTL. Require
   explicit pairing even if no caller reads `.rtl`.
   [The RVFI validator](../../rvfi/check.py) accepts only sequential v1.
   RV1a must use explicit v1 generation for this validator until a
   separate reviewed change adds v2. Never relabel a v2 manifest as v1.

| Receiver with facade import | `generateLean` | `generateLeanWithVerilog` |
|---|---|---|
| Release or source before N5, after N4c | v1 pair | v1 pair |
| N5 source | v2 standalone | v1 pair |
| N6 source | v2 standalone | v2 pair |

Run `scripts/with-lock.sh boom bash SpinalLean/proposals/native/check.sh`
from the fork root. [Probe.scala](Probe.scala) uses fakes. [The runner](check.sh)
selects each member set, checks both forms and detects duplicate evaluation,
shadowing and a forbidden ISA reference. See [review evidence](../../plan/results/N1/review.md)
for limits and the implementation checks still required.
