package spinal.core.internals

import java.io.File
import org.scalatest.funsuite.AnyFunSuite
import spinal.core._
import spinallean.TestRun

// Compile only on the fork. Release 1.15.0 has no runChecked.
class CheckedOnlySpec extends AnyFunSuite {
  private class Pipeline extends Component {
    val x = in Bool()
    val y = out Bool()
    y := RegNext(x)
  }

  test("the checked sequence can run without an RTL printer") {
    val config = TestRun.config("n4b-no-printer").copy(mode = Verilog)
      .addStandardMemBlackboxing(blackboxOnlyIfRequested)
    var elaborations = 0
    var observed: Component = null
    var original: SpinalReport[Pipeline] = null
    val result = SpinalVerilogBoot.runChecked(config) {
      elaborations += 1
      new Pipeline
    } { (pc, phases, report) =>
      assert(elaborations == 0)
      assert(phases.last.isInstanceOf[PhaseGetInfoRTL])
      assert(!phases.exists(_.isInstanceOf[PhaseVerilog]))
      original = report
      phases += new PhaseDummy({ observed = pc.topLevel })
    }
    assert(elaborations == 1)
    assert(result eq original)
    assert(result.toplevel eq observed)
    assert(result.globalData eq observed.globalData)
    assert(result.counterRegister == 1)
    assert(result.rtlSourcesPaths.isEmpty && new File(config.targetDirectory).list().isEmpty)
  }
}
