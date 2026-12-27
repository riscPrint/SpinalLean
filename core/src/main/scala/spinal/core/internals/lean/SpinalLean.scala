package spinal.core.internals.lean

import java.io.File
import java.nio.charset.StandardCharsets.UTF_8
import java.nio.file.Files
import java.nio.file.StandardOpenOption.CREATE_NEW
import java.util.UUID

import spinal.core._
import spinal.core.internals._

import scala.collection.mutable.ArrayBuffer

/** @param namespace       Lean namespace that holds one child namespace per component
  * @param provenanceDepth user stack frames kept per signal and statement, innermost first */
final case class LeanOptions(namespace: String = "SpinalLean.Generated", provenanceDepth: Int = 8)

/** Standalone native output of one elaboration: a Lean model and a v2 manifest, with no RTL file.
  * `spinal.toplevel` is `design.top.component`. The RTL source sets of `spinal` stay empty. */
final case class LeanOnlyReport[T <: Component](spinal: SpinalReport[T], design: LeanDesign, lean: File, manifest: File,
                                                runId: UUID)

/** Paired artifacts of one elaboration. Legacy v1 reports have no run ID. */
final case class LeanReport[T <: Component](spinal: SpinalReport[T], design: LeanDesign, lean: File, rtl: File, manifest: File,
                                            runId: Option[UUID] = None)

/** A configuration with the Lean phases installed, for flows that call SpinalHDL themselves. */
final class LeanAttachment private[lean] (val config: SpinalConfig, phases: => LeanPhases) {
  def report[T <: Component](spinal: SpinalReport[T]): LeanReport[T] = {
    val p = phases
    require(spinal != null && (p.design.top.component eq spinal.toplevel),
      "SpinalLean: report does not match the translated top")
    LeanReport(spinal, p.design, p.leanFile, p.rtlFile, p.manifestFile)
  }
}

object SpinalLean {
  val version = "0.1.0"
  /** Version of the manifest layout. */
  val schema = "spinallean.generated.v1"
  /** A separate identifier, so a reader of combinational models cannot accept a model with state by accident. */
  val sequentialSchema = "spinallean.generated.sequential.v1"

  private[lean] def checkConfig(config: SpinalConfig): Unit = {
    require(config.mode == null || config.mode == Verilog, "SpinalLean: only the Verilog back end is supported")
    require(config.emitFullComponentBindings, "SpinalLean: emitFullComponentBindings must be true")
    require(!config.mergeAsyncProcess, "SpinalLean: mergeAsyncProcess must be false")
    require(!config.oneFilePerComponent, "SpinalLean: oneFilePerComponent is not supported. The manifest binds one RTL file.")
    // The wave block is RTL behavior that the Lean model, the manifest and the RTL frontend do not describe.
    require(config.dumpWave == null,
      "SpinalLean: dumpWave is not supported. The paired RTL must not contain a wave block. Dump waves from the simulator instead.")
    // SpinalHDL drops assertions at construction with noAssert, so the translation could not refuse them.
    require(!config.noAssert, "SpinalLean: noAssert must be false. It drops assertions before translation.")
    if (config.netlistFileName != null) {
      val name = new File(config.netlistFileName).getName.toLowerCase(java.util.Locale.ROOT)
      require(!name.endsWith(".lean") && !name.endsWith(".spinallean.json"),
        "SpinalLean: netlistFileName must name an RTL file")
    }
  }

  /** Installs the phases in a copy of `config`. Add other phase inserters before this call. */
  def attach(config: SpinalConfig, options: LeanOptions): LeanAttachment = {
    checkConfig(config)
    var installed: LeanPhases = null
    val callerInserters = config.phasesInserters.toList
    val inserters = ArrayBuffer[ArrayBuffer[Phase] => Unit]()
    inserters += { phases =>
      require(installed == null, "SpinalLean: elaborated twice. Attach a new configuration for each design.")
      // Capture the boot printer before a caller can substitute a PhaseVerilog subclass.
      val printer = phases.collectFirst { case p: PhaseVerilog => p }
        .filter(_.getClass == classOf[PhaseVerilog])
        .getOrElse(throw new IllegalArgumentException("SpinalLean: original PhaseVerilog not found"))
      callerInserters.foreach(_(phases))
      installed = new LeanPhases(options)
      installed.insertInto(phases, printer)
    }
    val copy = config.copy(
      mode = Verilog,
      phasesInserters = inserters,
      transformationPhases = ArrayBuffer[Phase]() ++ config.transformationPhases,
      memBlackBoxers = ArrayBuffer[Phase]() ++ config.memBlackBoxers,
      // A non-empty set stops SpinalHDL from silently elaborating again after an error.
      debugComponents = config.debugComponents.clone() += classOf[LeanPhases])
    new LeanAttachment(copy, { require(installed != null && installed.design != null, "SpinalLean: no design was generated"); installed })
  }
}

private[lean] final class LeanPhases(options: LeanOptions) {
  private val translation = new LeanTranslation(options)
  private var translated: LeanDesign = null
  private var printer: PhaseVerilog = null
  private var schedule: ArrayBuffer[Phase] = null
  private var install, create, record, namingPhase: Phase = null
  private var named = false
  private var pendingModel: Array[Byte] = null
  private var pendingManifest: String = null
  var design: LeanDesign = null
  var leanFile, rtlFile, manifestFile: File = null

  def insertInto(phases: ArrayBuffer[Phase], bootPrinter: PhaseVerilog): Unit = {
    translation.installProvenance(phases)
    install = phases.head
    val elaboration = phases.indexWhere(_.isInstanceOf[PhaseCreateComponent])
    create = phases(elaboration)
    record = phases(elaboration + 1)
    val naming = phases.indexWhere(_.isInstanceOf[PhaseNameNodesByReflection])
    require(naming >= 0, "SpinalLean: component naming phase not found")
    // The release boot has no callback between naming and the next phase.
    // Even if an inserter removes InvalidatePrevious, retire the old result
    // as soon as we know its name, before any intervening phase can fail.
    val original = phases(naming)
    namingPhase = new PhaseNameNodesByReflection(GlobalData.get.phaseContext) {
      override def impl(pc: PhaseContext): Unit = {
        original.impl(pc)
        named = true
        if (!validInvalidation) {
          invalidate(pc)
          throw new IllegalArgumentException(invalidationError)
        }
      }
    }
    phases(naming) = namingPhase
    phases.insert(naming + 1, InvalidatePrevious)
    printer = bootPrinter
    val print = phases.indexWhere(_ eq printer)
    require(print >= 0 && phases.count(_.isInstanceOf[PhaseVerilog]) == 1,
      "SpinalLean: keep the original PhaseVerilog exactly once")
    schedule = phases
    phases.insert(print + 1, Prepare)
    phases.insert(print, Translate)
    phases += Seal
  }

  private val invalidationError = "SpinalLean: InvalidatePrevious must run once immediately after naming and before Translate"

  private def validInvalidation: Boolean = {
    val name = schedule.indexWhere(_ eq namingPhase)
    name >= 0 && schedule.count(_ eq namingPhase) == 1 && schedule.count(_ eq InvalidatePrevious) == 1 &&
      name + 1 < schedule.indexWhere(_ eq Translate) && (schedule(name + 1) eq InvalidatePrevious)
  }

  private def checkEarlyOrder(): Unit = {
    require(validInvalidation, invalidationError)
    val elaboration = schedule.indexWhere(_ eq create)
    require((schedule.head eq install) && schedule.count(_ eq install) == 1 && elaboration > 0 &&
      schedule.count(_.isInstanceOf[PhaseCreateComponent]) == 1,
      "SpinalLean: InstallProvenance must run first and once before elaboration")
    val capture = schedule.indexWhere(_ eq record)
    require(capture > elaboration && capture < schedule.indexWhere(_ eq namingPhase) && schedule.count(_ eq record) == 1,
      "SpinalLean: RecordExpressions must run once between elaboration and naming")
  }

  // Later inserters can still edit the list. Check object identity on the list the boot actually runs.
  private def checkOrder(): Unit = {
    checkEarlyOrder()
    val print = schedule.indexWhere(_ eq printer)
    require(print > 0 && (schedule(print - 1) eq Translate) && schedule.count(_ eq Translate) == 1 &&
      schedule.count(_.isInstanceOf[PhaseVerilog]) == 1,
      "SpinalLean: Translate must run once immediately before PhaseVerilog")
    require(print + 1 < schedule.size && (schedule(print + 1) eq Prepare) && schedule.count(_ eq Prepare) == 1,
      "SpinalLean: Prepare must run once immediately after PhaseVerilog")
    require(schedule.count(_ eq Seal) == 1 && (schedule.last eq Seal),
      "SpinalLean: prepare the pair and seal it last")
  }

  /** Invalidate a previous successful run before width, hierarchy and other checks can fail.
    * Only remove files identified by that run. The top name can still change before translation.
    */
  private def invalidate(pc: PhaseContext): Unit =
    ManifestWriter.invalidate(new File(pc.config.targetDirectory), pc.topLevel.definitionName, new File(printer.targetPath))

  object InvalidatePrevious extends PhaseMisc {
    override def impl(pc: PhaseContext): Unit = {
      // A copy moved ahead of naming has no safe target. Naming will reject it.
      if (!named) return
      invalidate(pc)
      checkEarlyOrder()
    }
  }

  /** Reads the exact netlist that the next phase prints. */
  object Translate extends PhaseMisc {
    override def impl(pc: PhaseContext): Unit = {
      // A caller can change the attached configuration. Invalidate the prior
      // pair after naming, then check the options before writing this pair.
      SpinalLean.checkConfig(pc.config)
      val top = pc.topLevel
      val dir = new File(pc.config.targetDirectory)
      leanFile = new File(dir, top.definitionName + ".lean")
      rtlFile = new File(printer.targetPath)
      manifestFile = new File(dir, top.definitionName + ".spinallean.json")
      // A failed run must not leave artifacts of an earlier run behind.
      Seq(leanFile, rtlFile, manifestFile).foreach(f => Files.deleteIfExists(f.toPath))
      checkOrder()
      try translated = translation(top)
      catch {
        case e: UnsupportedDesignException => writeManifest(ManifestWriter.unsupported(top.definitionName, e.problems)); throw e
      }
    }
  }

  // Keep the printed pair bound to its original bytes while trailing phases run.
  private object Prepare extends PhaseMisc {
    override def impl(pc: PhaseContext): Unit = {
      checkOrder()
      LeanPrinter.write(translated)(bytes => pendingModel = bytes)
      pendingManifest = ManifestWriter.generated(translated, pc.config, leanFile, rtlFile, pendingModel)
    }
  }

  object Seal extends PhaseMisc {
    override def impl(pc: PhaseContext): Unit = {
      checkOrder()
      require(pendingManifest != null && (translated.top.component eq pc.topLevel),
        "SpinalLean: no matching printed pair")
      require(pendingManifest == ManifestWriter.generated(translated, pc.config, leanFile, rtlFile, pendingModel),
        "SpinalLean: a trailing phase changed the printed pair")
      // Config-only clients need automatic publication. The release boot has no completion hook.
      // Run its final checks here, after all user phases and all reads of the design.
      pc.checkPendingErrors("SpinalLean: errors before sealing the pair")
      pc.checkGlobalData()
      write(leanFile, pendingModel)
      try writeManifest(pendingManifest)
      catch {
        case e: Throwable =>
          try Files.deleteIfExists(leanFile.toPath) catch { case cleanup: Throwable => e.addSuppressed(cleanup) }
          throw e
      }
      pendingModel = null
      pendingManifest = null
      // Only a sealed run can supply an attachment report.
      design = translated
    }
  }

  private def writeManifest(text: String): Unit = write(manifestFile, text.getBytes(UTF_8))

  private def write(file: File, bytes: Array[Byte]): Unit = {
    file.getAbsoluteFile.getParentFile.mkdirs()
    Files.write(file.toPath, bytes, CREATE_NEW)
  }
}
