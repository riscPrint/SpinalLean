package boom.spinallean

import java.io.File
import java.nio.charset.StandardCharsets
import java.nio.file.Files
import java.security.MessageDigest

import scala.collection.mutable.ArrayBuffer
import spinal.core._
import spinal.core.internals._

import boom.common.{BoomConfigs, SpinalBoomConfig}
import rocketchip.config.{Parameters, SystemParams}
import rocketchip.rocket.ALU
import rocketchip.tile.CoreParams

/** One port of the elaborated ALU: its name in `ALU.scala` (as used by the SpinalLean request) and in the emitted Verilog. */
case class AluPort(name: String, rtl: String, direction: String, width: Int)

/** The result of one elaboration. `report.toplevel` is the ALU instance that produced `rtl`. */
case class AluElaboration(report: SpinalReport[ALU], rtl: File, rtlSha256: String, ports: Seq[AluPort])

/**
 * Elaborates the production `rocketchip.rocket.ALU` as the top level, for SpinalLean.
 *
 * An external compiler phase can observe the netlist immediately before Verilog emission, so its
 * output and the RTL come from the same elaboration. The fixture needs only Spinal's `Phase` type
 * from the phase; nothing here depends on the Lean backend, and the phase needs no BOOM types.
 */
object RocketAluFixture {
  /**
   * The parameters of the ALU in Spinal BOOM: the giga tile, the only supported core configuration.
   * The ALU reads only the core parameters listed by `aluParameters`. The system parameters do not affect it.
   */
  def boomGiga: Parameters = Parameters(BoomConfigs.giga(), SystemParams())

  /** Every parameter that `ALU.scala` reads. */
  def aluParameters(p: Parameters): Seq[(String, Any)] = {
    val core: CoreParams = p.tile.core
    Seq(
      "xLen" -> core.xLen,
      "useConditionalZero" -> core.useConditionalZero,
      "useZbb" -> core.useZbb,
      "useZbs" -> core.useZbs)
  }

  /** Port name, direction and width required by `SpinalLean/contracts/rocket-v1.json`. */
  private val requestPorts = Seq(("in1", "in", 64), ("in2", "in", 64), ("fn", "in", 5), ("dw", "in", 1), ("out", "out", 64))

  /**
   * Elaborate the ALU once and write `RocketALU.v` and `elaboration.json` to `outDir`.
   *
   * @param parameters the tile and system parameters of the ALU
   * @param phases     run in order immediately before Verilog emission. Names and widths are final and
   *                   `PhaseContext.topLevel` is the ALU. A phase must not change the netlist.
   */
  def elaborate(outDir: File, parameters: Parameters, phases: Seq[Phase] = Nil,
                configure: SpinalConfig => SpinalConfig = identity): AluElaboration = {
    for (phase <- phases)
      require(!phase.hasNetlistImpact, s"${phase.getClass.getName} declares a netlist impact, so the RTL would not be the production RTL")
    outDir.mkdirs()

    val config = SpinalBoomConfig(outDir.getPath).copy(
      // Comment only. Without it the RTL hash does not change with each commit.
      headerWithRepoHash = false,
      // Records Scala locations for the phase. It also stops Spinal from elaborating a second time after an error.
      debugComponents = scala.collection.mutable.HashSet[Class[_]](classOf[ALU]))
    config.phasesInserters += { (all: ArrayBuffer[Phase]) =>
      val emission = all.indexWhere(_.isInstanceOf[PhaseVerilog])
      require(emission >= 0, "Spinal's Verilog emission phase was not found")
      all.insertAll(emission, phases)
    }

    val report = configure(config).generateVerilog(new ALU()(parameters))
    require(report.toplevel.getClass == classOf[ALU], s"elaborated ${report.toplevel.getClass.getName}")
    val rtl = report.generatedSourcesPaths.toSeq match {
      case Seq(path) => new File(path)
      case paths     => sys.error(s"expected one RTL file, got $paths")
    }

    val ports = report.toplevel.getAllIo.toSeq.sortBy(_.getName()).map { io =>
      AluPort(io.getName().stripPrefix("io_"), io.getName(), if (io.isInput) "in" else "out", io.getBitsWidth)
    }
    for ((name, direction, width) <- requestPorts)
      require(ports.contains(AluPort(name, s"io_$name", direction, width)), s"no $width-bit $direction port $name in $ports")

    val result = AluElaboration(report, rtl, sha256(Files.readAllBytes(rtl.toPath)), ports)
    Files.write(new File(outDir, "elaboration.json").toPath,
      manifest(result, parameters, phases).getBytes(StandardCharsets.UTF_8))
    result
  }

  private def manifest(e: AluElaboration, parameters: Parameters, phases: Seq[Phase]): String = {
    def list(items: Seq[String]) = items.mkString("[\n    ", ",\n    ", "\n  ]")
    val classFile = classOf[ALU].getResourceAsStream("ALU.class")
    val classHash = try sha256(classFile.readAllBytes()) finally classFile.close()
    s"""{
       |  "class": "${classOf[ALU].getName}",
       |  "classFileSha256": "$classHash",
       |  "spinalVersion": "${spinal.core.Spinal.version}",
       |  "parameters": {${aluParameters(parameters).map { case (k, v) => s""""$k": $v""" }.mkString(", ")}},
       |  "module": "${e.report.toplevelName}",
       |  "rtl": {"file": "${e.rtl.getName}", "sha256": "${e.rtlSha256}"},
       |  "ports": ${list(e.ports.map(p => s"""{"name": "${p.name}", "rtl": "${p.rtl}", "direction": "${p.direction}", "width": ${p.width}}"""))},
       |  "phases": [${phases.map(p => s""""${p.getClass.getName}"""").mkString(", ")}]
       |}
       |""".stripMargin
  }

  def sha256(bytes: Array[Byte]): String =
    MessageDigest.getInstance("SHA-256").digest(bytes).map(b => f"${b & 0xff}%02x").mkString

  /** Load an external phase by class name. Its constructor takes the output directory (`java.io.File`) or nothing. */
  def loadPhase(className: String, outDir: File): Phase = {
    val cls = Class.forName(className)
    require(classOf[Phase].isAssignableFrom(cls), s"$className is not a ${classOf[Phase].getName}")
    val instance = cls.getConstructors.find(_.getParameterTypes.sameElements(Array(classOf[File]))) match {
      case Some(constructor) => constructor.newInstance(outDir)
      case None              => cls.getConstructor().newInstance()
    }
    instance.asInstanceOf[Phase]
  }
}

/** `EmitRocketAlu OUT_DIR [PHASE_CLASS ...]`: elaborate the BOOM giga ALU with the given external phases. */
object EmitRocketAlu {
  def main(args: Array[String]): Unit = {
    require(args.nonEmpty, "usage: EmitRocketAlu OUT_DIR [PHASE_CLASS ...]")
    val origin = new File(sys.props("rocket.origin")).getCanonicalFile
    for (cls <- Seq(classOf[ALU], ALU.getClass, classOf[rocketchip.rocket.AbstractALU])) {
      val actual = new File(cls.getProtectionDomain.getCodeSource.getLocation.toURI).getCanonicalFile
      require(actual == origin, s"${cls.getName} loaded from $actual instead of $origin")
    }
    val outDir = new File(args.head)
    val configure = sys.props.get("rocket.configurator") match {
      case Some(name) => Class.forName(name).getConstructor().newInstance().asInstanceOf[SpinalConfig => SpinalConfig]
      case None => identity[SpinalConfig] _
    }
    val result = RocketAluFixture.elaborate(outDir, RocketAluFixture.boomGiga,
      args.tail.toSeq.map(RocketAluFixture.loadPhase(_, outDir)), configure)
    println(s"${result.rtl.getPath} sha256 ${result.rtlSha256}")
  }
}
