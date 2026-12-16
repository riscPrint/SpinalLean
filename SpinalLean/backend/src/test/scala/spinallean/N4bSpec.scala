package spinallean

import java.io.File
import org.scalatest.funsuite.AnyFunSuite
import spinal.core._
import spinal.core.internals._
import scala.collection.mutable.ArrayBuffer

class N4bSpec extends AnyFunSuite {
  private class Pipeline extends Component {
    val x = in Bool()
    val y = out Bool()
    y := RegNext(x)
  }

  // Order observed at 39a4c757, before the printer was split from the checked phases.
  private val checked = """
    PhaseDeviceSpecifics PhaseApplyIoDefault PhaseNameNodesByReflection PhaseCollectAndNameEnum
    PhaseCheckIoBundle PhaseCheckHierarchy PhaseAnalog PhaseNextifyReg PhaseRemoveUselessStuff
    PhaseRemoveIntermediateUnnameds PhasePullClockDomains PhaseInferEnumEncodings PhaseInferWidth
    PhaseNormalizeNodeInputs PhaseRemoveIntermediateUnnameds PhaseSimplifyNodes PhaseCompletSwitchCases
    PhaseRemoveUselessStuff PhaseRemoveIntermediateUnnameds PhaseCheck_noLatchNoOverride
    PhaseCheck_noRegisterAsLatch PhaseCheckCombinationalLoops PhaseCheckCrossClock PhasePropagateNames
    PhaseObfuscate PhaseAllocateNames PhaseDevice
  """.trim.split("\\s+").toList

  for (sv <- List(false, true); interfaces <- List(false, true)) {
    val mode = if (sv) SystemVerilog else Verilog
    val label = (if (sv) "sv" else "v") + "-interfaces-" + interfaces
    test(s"$label preserves phase and hook order, scope and report identity") {
      val setting = ScopeProperty("outside")
      val config = TestRun.config(s"n4b-$label").copy(svInterface = interfaces,
        anonymSignalPrefix = if (interfaces) "_custom" else null).setScopeProperty(setting, "inside")
      val events = ArrayBuffer.empty[String]
      var top: Pipeline = null
      def generate(): Pipeline = {
        events += "generate"
        assert(setting.get == "inside")
        top = new Pipeline
        top
      }

      val transform = new PhaseDummy(events += "transform")
      val memory = new PhaseDummy(events += "memory")
      val inserted = new PhaseDummy(events += "inserted")
      config.transformationPhases += transform
      if (interfaces) config.memBlackBoxers += memory
      config.phasesInserters += { phases =>
        events += "first"
        assert(phases.last.isInstanceOf[PhaseVerilog])
        phases.insert(phases.size - 1, inserted)
      }
      config.phasesInserters += { phases =>
        events += "second"
        assert(phases(phases.size - 2) eq inserted)
        assert(phases(2) eq transform)
        if (interfaces) assert(phases(3) eq memory)
        // Record completion in execution order, without replacing any phase.
        for (i <- phases.indices.reverse) {
          val phase = phases(i)
          if ((phase ne transform) && (phase ne memory) && (phase ne inserted))
            phases.insert(i + 1, new PhaseDummy(events += phase.getClass.getSimpleName))
        }
      }

      val report = if (sv) config.generateSystemVerilog(generate()) else config.generateVerilog(generate())
      val expected = List("first", "second", "generate", "PhaseCreateComponent", "PhaseDummy", "transform",
        if (interfaces) "memory" else "PhaseMemBlackBoxingDefault") ++ checked ++
        (if (sv && interfaces) List("PhaseInterface") else Nil) ++
        List("PhaseGetInfoRTL", "PhaseDummy", "inserted", "PhaseVerilog")
      info(s"$label ${events.mkString(" ")}")
      assert(events.toList == expected)
      assert(setting.get == "outside")
      assert(report.toplevel eq top)
      assert(report.globalData eq top.globalData)
      assert(report.globalData.phaseContext.topLevel eq top)
      assert(report.globalData.config.mode == mode)
      assert(report.globalData.anonymSignalPrefix == (if (interfaces) "_custom" else "_zz"))
      assert(report.counterRegister == 1)
      assert(report.toplevelName == top.definitionName)
      assert(report.generatedSourcesPaths.size == 1)
      val rtl = new File(report.generatedSourcesPaths.head)
      assert(rtl.getName == top.definitionName + (if (sv) ".sv" else ".v"))
      assert(rtl.length() > 0)
    }
  }

  private class Crossing extends Component {
    val x = in Bool()
    val y = out Bool()
    val source = RegNext(x)
    val other = ClockDomain.external("other")
    y := other(RegNext(source))
  }

  test("an unmarked clock crossing fails in PhaseCheckCrossClock on both normal attempts") {
    val config = TestRun.config("n4b-crossing")
    val attempts = ArrayBuffer.empty[Crossing]
    val error = intercept[SpinalExit] {
      config.generateVerilog {
        val dut = new Crossing
        attempts += dut
        dut
      }
    }
    assert(error.getMessage.contains("CLOCK CROSSING VIOLATION"))
    assert(error.getMessage.contains("PhaseCheckCrossClock"))
    assert(attempts.size == 2)
    assert(attempts.head.globalData ne attempts.last.globalData)
    assert(new File(config.targetDirectory).list().isEmpty)
  }
}
