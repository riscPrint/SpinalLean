package spinallean

import java.io.File
import java.nio.charset.StandardCharsets.UTF_8
import java.nio.file.Files

import spinal.core._
import spinal.core.internals._

import scala.collection.mutable.ArrayBuffer

/** @param namespace       Lean namespace that holds one child namespace per component
  * @param provenanceDepth user stack frames kept per signal and statement, innermost first */
final case class LeanOptions(namespace: String = "SpinalLean.Generated", provenanceDepth: Int = 8)

/** The artifacts of one elaboration. */
final case class LeanReport[T <: Component](spinal: SpinalReport[T], design: LeanDesign, lean: File, rtl: File, manifest: File)

/** A configuration with the Lean phases installed, for flows that call SpinalHDL themselves. */
final class LeanAttachment private[spinallean] (val config: SpinalConfig, phases: => LeanPhases) {
  def report[T <: Component](spinal: SpinalReport[T]): LeanReport[T] = {
    val p = phases
    LeanReport(spinal, p.design, p.leanFile, p.rtlFile, p.manifestFile)
  }
}

object SpinalLean {
  val version = "0.1.0"
  /** Version of the manifest layout. */
  val schema = "spinallean.generated.v1"
  /** A separate identifier, so a reader of combinational models cannot accept a model with state by accident. */
  val sequentialSchema = "spinallean.generated.sequential.v1"

  /** Adds `config.generateLean(new Top)`. */
  implicit final class SpinalLeanConfig(private val config: SpinalConfig) extends AnyVal {
    def generateLean[T <: Component](gen: => T): LeanReport[T] = SpinalLean.generate(config)(gen)
    def generateLean[T <: Component](options: LeanOptions)(gen: => T): LeanReport[T] = SpinalLean.generate(config, options)(gen)
  }

  /** Elaborates `gen` once and writes `<Top>.lean`, `<Top>.v` and `<Top>.spinallean.json`.
    * @throws UnsupportedDesignException before any RTL or Lean is written */
  def generate[T <: Component](config: SpinalConfig, options: LeanOptions = LeanOptions())(gen: => T): LeanReport[T] = {
    val attached = attach(config, options)
    attached.report(attached.config.generateVerilog(gen))
  }

  /** Installs the phases in a copy of `config`. Add other phase inserters before this call. */
  def attach(config: SpinalConfig, options: LeanOptions = LeanOptions()): LeanAttachment = {
    require(config.mode == null || config.mode == Verilog, "SpinalLean: only the Verilog back end is supported")
    require(config.emitFullComponentBindings, "SpinalLean: emitFullComponentBindings must be true")
    require(!config.mergeAsyncProcess, "SpinalLean: mergeAsyncProcess must be false")
    require(!config.oneFilePerComponent, "SpinalLean: oneFilePerComponent is not supported. The manifest binds one RTL file.")
    require(config.netlistFileName == null || !config.netlistFileName.endsWith(".lean"), "SpinalLean: netlistFileName must name an RTL file")
    var installed: LeanPhases = null
    val inserters = ArrayBuffer[ArrayBuffer[Phase] => Unit]() ++ config.phasesInserters
    inserters += { phases =>
      require(installed == null, "SpinalLean: elaborated twice. Attach a new configuration for each design.")
      installed = new LeanPhases(options)
      installed.insertInto(phases)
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

private[spinallean] final class LeanPhases(options: LeanOptions) {
  private val provenance = new Provenance(options.provenanceDepth)
  private var printer: PhaseVerilog = null
  var design: LeanDesign = null
  var leanFile, rtlFile, manifestFile: File = null

  def insertInto(phases: ArrayBuffer[Phase]): Unit = {
    val create = phases.indexWhere(_.isInstanceOf[PhaseCreateComponent])
    require(create >= 0, "SpinalLean: PhaseCreateComponent not found")
    phases.insert(create + 1, provenance.RecordExpressions)
    phases.insert(0, provenance.Install)
    val naming = phases.indexWhere(_.isInstanceOf[PhaseNameNodesByReflection])
    require(naming >= 0, "SpinalLean: component naming phase not found")
    phases.insert(naming + 1, InvalidatePrevious)
    val print = phases.indexWhere(_.isInstanceOf[PhaseVerilog])
    require(print >= 0, "SpinalLean: PhaseVerilog not found")
    printer = phases(print).asInstanceOf[PhaseVerilog]
    phases.insert(print + 1, Seal)
    phases.insert(print, Translate)
  }

  /** Invalidate a previous successful run before width, hierarchy and other checks can fail.
    * Only remove files identified by that run. The top name can still change before translation.
    */
  object InvalidatePrevious extends PhaseMisc {
    override def impl(pc: PhaseContext): Unit = {
      val dir = new File(pc.config.targetDirectory)
      val name = pc.topLevel.definitionName
      ManifestWriter.invalidate(dir, name, new File(printer.targetPath))
    }
  }

  /** Reads the exact netlist that the next phase prints. */
  object Translate extends PhaseMisc {
    override def impl(pc: PhaseContext): Unit = {
      require(pc.config.emitFullComponentBindings && !pc.config.mergeAsyncProcess,
        "SpinalLean: unsupported component binding or process merging configuration")
      val top = pc.topLevel
      val dir = new File(pc.config.targetDirectory)
      leanFile = new File(dir, top.definitionName + ".lean")
      rtlFile = new File(printer.targetPath)
      manifestFile = new File(dir, top.definitionName + ".spinallean.json")
      // A failed run must not leave artifacts of an earlier run behind.
      Seq(leanFile, rtlFile, manifestFile).foreach(f => Files.deleteIfExists(f.toPath))
      try design = new Translator(options.namespace, provenance).design(top)
      catch {
        case e: UnsupportedDesignException => write(manifestFile, ManifestWriter.unsupported(top.definitionName, e.problems)); throw e
      }
    }
  }

  object Seal extends PhaseMisc {
    override def impl(pc: PhaseContext): Unit = {
      write(leanFile, LeanPrinter(design))
      write(manifestFile, ManifestWriter.generated(design, pc.config, leanFile, rtlFile))
    }
  }

  private def write(file: File, text: String): Unit = {
    file.getAbsoluteFile.getParentFile.mkdirs()
    Files.write(file.toPath, text.getBytes(UTF_8))
  }
}

private object LeanPrinter {
  def apply(design: LeanDesign): String = {
    val head =
      s"""/- Generated by SpinalLean ${SpinalLean.version}. Do not edit.
         |   Top: ${design.top.module.namespace}.eval -/
         |set_option autoImplicit false
         |set_option linter.unusedVariables false
         |""".stripMargin
    design.modules.map(m => s"\nnamespace ${m.namespace}\n\n${m.text}\nend ${m.namespace}\n").mkString(head, "", "")
  }
}
