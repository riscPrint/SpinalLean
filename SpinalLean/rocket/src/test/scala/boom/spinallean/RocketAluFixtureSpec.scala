package boom.spinallean

import java.io.File
import java.nio.file.Files

import org.scalatest.funsuite.AnyFunSuite
import spinal.core.Component
import spinal.core.internals.{PhaseContext, PhaseMisc, PhaseNetlist}

import boom.common.SpinalBoomConfig
import boom.exu.ALUExeUnit
import rocketchip.config.Parameters
import rocketchip.rocket.ALU

/** Records what an external phase sees. Loaded by class name, as the Lean backend would be. */
class RecordingPhase(outDir: File) extends PhaseMisc {
  var topLevel: Component = _
  var portNames: Set[String] = _
  var statements = 0
  var rtlExisted = false

  override def impl(pc: PhaseContext): Unit = {
    topLevel = pc.topLevel
    portNames = pc.topLevel.getAllIo.map(_.getName()).toSet
    pc.walkStatements(_ => statements += 1)
    rtlExisted = new File(outDir, "RocketALU.v").exists()
  }
}

class RewritingPhase extends PhaseNetlist {
  override def impl(pc: PhaseContext): Unit = ()
}

class FailingPhase extends PhaseMisc {
  var runs = 0
  override def impl(pc: PhaseContext): Unit = { runs += 1; throw new UnsupportedOperationException("unsupported construct") }
}

class RocketAluFixtureSpec extends AnyFunSuite {
  import RocketAluFixture._

  private def freshDir(name: String): File = {
    val dir = new File(s"generated/spinallean/$name")
    Option(dir.listFiles()).toSeq.flatten.foreach(_.delete())
    dir
  }

  test("an external phase sees the real ALU before emission and leaves the RTL unchanged") {
    val plain = elaborate(freshDir("plain"), boomGiga)
    val dir = freshDir("phase")
    val phase = loadPhase(classOf[RecordingPhase].getName, dir).asInstanceOf[RecordingPhase]
    val observed = elaborate(dir, boomGiga, Seq(phase))

    assert(phase.topLevel eq observed.report.toplevel)
    assert(phase.topLevel.getClass == classOf[ALU])
    assert(phase.portNames == observed.ports.map(_.rtl).toSet)
    assert(phase.statements > 0)
    assert(!phase.rtlExisted)
    assert(observed.rtlSha256 == plain.rtlSha256)
  }

  test("a phase that declares a netlist impact is rejected") {
    val error = intercept[IllegalArgumentException](elaborate(freshDir("rewrite"), boomGiga, Seq(new RewritingPhase)))
    assert(error.getMessage.contains("netlist impact"))
  }

  test("a failing phase stops the run after one elaboration and writes no RTL") {
    val dir = freshDir("fail")
    val phase = new FailingPhase
    intercept[UnsupportedOperationException](elaborate(dir, boomGiga, Seq(phase)))
    assert(phase.runs == 1)
    assert(dir.list().isEmpty)
  }

  test("the fixture ALU matches the ALU module inside BOOM's ALU execution unit") {
    def module(verilog: File): String = {
      val text = new String(Files.readAllBytes(verilog.toPath), "UTF-8")
      val start = text.indexOf("module RocketALU ")
      assert(start >= 0)
      text.substring(start, text.indexOf("endmodule", start))
    }
    implicit val p: Parameters = boom.BoomTestParams()
    val dir = freshDir("exe-unit")
    dir.mkdirs()
    val unit = SpinalBoomConfig(dir.getPath).generateVerilog(new ALUExeUnit(0))
    assert(module(new File(unit.generatedSourcesPaths.head)) == module(elaborate(freshDir("plain"), boomGiga).rtl))
  }
}
