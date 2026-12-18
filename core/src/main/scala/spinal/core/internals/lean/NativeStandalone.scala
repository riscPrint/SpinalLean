package spinal.core.internals.lean

import java.nio.file.{Files, Path, Paths}
import java.util.UUID

import spinal.core._
import spinal.core.internals._

import scala.collection.mutable.ArrayBuffer

/** One native `SpinalConfig.generateLean` call. The boot in core runs the shared checked phases once
  * with `config` and `configure`, then calls `finish`. This class never constructs an RTL printer.
  *
  * Order of effects: check the options before elaboration, invalidate a prior native result after
  * reflection naming (again if allocation renames the top), translate at the checked boundary,
  * then publish the model and the manifest only after every compiler check has passed. */
private[core] final class NativeStandalone private (user: SpinalConfig, options: LeanOptions, directory: Path) {
  import NativeStandalone._

  val runId: UUID = UUID.randomUUID()

  /** A private copy. Elaboration and inserters cannot change the caller's configuration. */
  val config: SpinalConfig = {
    val c = user.copy(
      mode = Verilog, // The internal lowering mode. No printer runs.
      targetDirectory = directory.toString,
      flags = user.flags.clone(),
      debugComponents = user.debugComponents.clone(),
      phasesInserters = ArrayBuffer[ArrayBuffer[Phase] => Unit]() ++ user.phasesInserters,
      transformationPhases = ArrayBuffer[Phase]() ++ user.transformationPhases,
      memBlackBoxers = ArrayBuffer[Phase]() ++ user.memBlackBoxers,
      scopeProperties = user.scopeProperties.clone())
    if (c.memBlackBoxers.isEmpty) c.addStandardMemBlackboxing(blackboxOnlyIfRequested)
    c
  }

  private val translation = new LeanTranslation(options)
  private var context: PhaseContext = null
  private var outputs: NativeOutputs = null
  private var snapshot: NativeSnapshot = null
  private var refused: UnsupportedDesignException = null

  private def target(top: String): Unit =
    if (outputs == null || outputs.names.top != top) {
      outputs = new NativeOutputs(directory, NativeOutputs.Names(top, None), NativeManifest.read)
      outputs.invalidate()
    }

  /** Remove a prior native result of this top before width, hierarchy and other checks can fail. */
  private object Invalidate extends PhaseMisc {
    override def impl(pc: PhaseContext): Unit = target(pc.topLevel.definitionName)
  }

  /** The checked boundary. Translate the final graph once. A refusal is published in `finish`. */
  private object Translate extends PhaseMisc {
    override def impl(pc: PhaseContext): Unit = {
      pc.checkGlobalData()
      val top = pc.topLevel
      target(top.definitionName)
      try {
        snapshot = translation.snapshot(top)
        if (snapshot.top.definition != outputs.names.top) throw new IllegalStateException("SpinalLean: top renamed during translation")
      } catch {
        case e: UnsupportedDesignException => refused = e
      }
    }
  }

  /** Install provenance and the native phases, apply the caller's inserters once and check their edits. */
  def configure(pc: PhaseContext, phases: ArrayBuffer[Phase], report: SpinalReport[_]): Unit = {
    if (context != null) throw new IllegalStateException("SpinalLean: a native call elaborates once")
    context = pc
    translation.installProvenance(phases)
    val naming = phases.indexWhere(_.isInstanceOf[PhaseNameNodesByReflection])
    val boundary = phases.indexWhere(_.isInstanceOf[PhaseGetInfoRTL])
    if (naming < 0 || boundary != phases.size - 1) throw new IllegalStateException("SpinalLean: unexpected checked phase list")
    phases.insert(naming + 1, Invalidate)
    phases += Translate
    val required = phases.toList
    for (inserter <- config.phasesInserters) inserter(phases)
    checkEdits(required, phases.toList)
  }

  private def checkEdits(required: List[Phase], actual: List[Phase]): Unit = {
    def refuse(why: String): Nothing = throw new IllegalArgumentException("SpinalLean: phasesInserters " + why)
    if (actual.contains(null)) refuse("added a null phase")
    if (actual.exists(p => p.isInstanceOf[PhaseVerilog] || p.isInstanceOf[PhaseVhdl])) refuse("added an RTL printer")
    if (actual.count(_.isInstanceOf[PhaseCreateComponent]) != 1) refuse("added an elaboration phase")
    val kept = actual.filter(p => required.exists(_ eq p))
    if (kept.size != required.size || kept.zip(required).exists { case (a, b) => !(a eq b) })
      refuse("removed, duplicated or reordered a required phase")
    // Provenance records expression origins directly after the only elaboration.
    val create = required.indexWhere(_.isInstanceOf[PhaseCreateComponent])
    val at = actual.indexWhere(_ eq required(create))
    if (!(actual(at + 1) eq required(create + 1))) refuse("separated elaboration from provenance recording")
    // Nothing may run between the checked boundary and the translation, or after it.
    if (!(actual(actual.size - 2) eq required(required.size - 2)) || !(actual.last eq Translate))
      refuse("changed the graph after PhaseGetInfoRTL")
  }

  /** Publish the result of the checked run, or its refusal. Returns only after publication. */
  def finish[T <: Component](report: SpinalReport[T]): LeanOnlyReport[T] = {
    if (context == null || (snapshot == null) == (refused == null)) throw new IllegalStateException("SpinalLean: no checked translation")
    val run = NativeManifest.Run(runId, options, context.config)
    if (refused != null) {
      try outputs.diagnostic(NativeManifest.unsupported(run, outputs.names, refused.problems))
      catch { case e: Throwable => refused.addSuppressed(e) }
      throw refused
    }
    val top = snapshot.top.component
    if (!(report.toplevel eq top)) throw new IllegalStateException("SpinalLean: report does not match the translated top")
    // Provenance replaced the compiler state before elaboration. Report the state the design was built in.
    report.globalData = context.globalData
    if (!(top.globalData eq report.globalData)) throw new IllegalStateException("SpinalLean: global data changed after elaboration")
    report.toplevelName = outputs.names.top
    if (report.rtlSourcesPaths.nonEmpty) throw new IllegalStateException("SpinalLean: standalone output has RTL sources")
    SpinalProgress(s"Generate Lean to $directory")
    outputs.publish(stage => LeanPrinter.write(snapshot.design)(bytes => Files.write(stage.resolve(outputs.names.lean), bytes))) {
      hashes => NativeManifest.generated(run, outputs.names, snapshot, hashes)
    }
    LeanOnlyReport(report, snapshot.design, outputs.lean.toFile, outputs.manifest.toFile, runId)
  }
}

private[core] object NativeStandalone {
  private def invalid(option: String, why: String): Nothing =
    throw new IllegalArgumentException(s"SpinalLean: $option $why for generateLean")

  /** Check every option before the generator is evaluated. */
  def apply(config: SpinalConfig, options: LeanOptions): NativeStandalone = {
    if (config == null) invalid("config", "must not be null")
    if (options == null) invalid("options", "must not be null")
    if (options.namespace == null) invalid("namespace", "must not be null")
    if (!NativeManifest.isNamespace(options.namespace))
      invalid("namespace", s"'${options.namespace}' must be dot-separated Lean identifiers")
    if (options.provenanceDepth < 0) invalid("provenanceDepth", "must not be negative")
    if (config.mode != null) invalid("mode", "must be unset")
    if (config.netlistFileName != null) invalid("netlistFileName", "must be unset")
    if (config.oneFilePerComponent) invalid("oneFilePerComponent", "must be false")
    if (config.mergeAsyncProcess) invalid("mergeAsyncProcess", "must be false")
    if (config.svInterface) invalid("svInterface", "must be false")
    if (!config.emitFullComponentBindings) invalid("emitFullComponentBindings", "must be true")
    if (!config.singleTopLevel) invalid("singleTopLevel", "must be true")
    if (config.targetDirectory == null || config.targetDirectory.isEmpty) invalid("targetDirectory", "must be set")
    new NativeStandalone(config, options, physical(config.targetDirectory))
  }

  /** Expand an initial `~` as `Spinal.apply` does. Resolve links in existing ancestors, such as
    * `/tmp` and `/var` on macOS. Keep the last named segment, so a link there is refused, not followed. */
  private[lean] def physical(targetDirectory: String): Path = {
    val expanded =
      if (targetDirectory.startsWith("~")) System.getProperty("user.home") + targetDirectory.drop(1) else targetDirectory
    val absolute = Paths.get(expanded).toAbsolutePath
    // A trailing `.` must not turn a link at the last named segment into an ancestor.
    val names = (0 until absolute.getNameCount).map(i => absolute.getName(i).toString).toList.reverse.dropWhile(_ == ".").reverse
    val (ancestors, last) = names.lastOption match {
      case Some(n) if n != ".." => (names.init, Some(n))
      case _ => (names, None) // The root, or a real ancestor after `..`.
    }
    val parent = ancestors.foldLeft(absolute.getRoot) { (p, n) =>
      val next = p.resolve(n)
      if (Files.exists(next)) next.toRealPath() else next.normalize()
    }
    last.fold(parent)(parent.resolve)
  }
}
