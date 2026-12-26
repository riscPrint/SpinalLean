package spinallean

import java.io.File

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._
import spinal.core.internals._
import spinallean.SLA6Fixtures.Inverter

class V1PhaseSpec extends AnyFunSuite {
  private def manifest(config: SpinalConfig): File =
    new File(config.targetDirectory, "Inverter.spinallean.json")

  private def noSuccess(attached: LeanAttachment): Unit = {
    val file = manifest(attached.config)
    assert(!file.exists, if (file.isFile) TestRun.text(file) else file.toString)
    val error = intercept[IllegalArgumentException](attached.report(new SpinalReport[Inverter]))
    assert(error.getMessage.contains("no design was generated"))
  }

  test("a late inserter cannot replace inversion with a wire between translation and printing") {
    val config = TestRun.config("v1-phase-gap")
    SpinalLean.generate(config)(new Inverter)
    val attached = SpinalLean.attach(config)
    var edited = false
    attached.config.phasesInserters += { phases =>
      phases.insert(phases.indexWhere(_.isInstanceOf[PhaseVerilog]), new PhaseMisc {
        override def impl(pc: PhaseContext): Unit = {
          val top = pc.topLevel.asInstanceOf[Inverter]
          top.y.head.source = top.x
          edited = true
        }
      })
    }
    val error = intercept[IllegalArgumentException](attached.config.generateVerilog(new Inverter))
    assert(error.getMessage.contains("immediately before PhaseVerilog"))
    assert(!edited)
    noSuccess(attached)
  }

  test("a phase registered before attachment can fail after printing without publishing success") {
    val config = TestRun.config("v1-phase-throws")
    val fault = new IllegalStateException("failure after printing")
    config.phasesInserters += { phases =>
      phases += new PhaseMisc {
        override def impl(pc: PhaseContext): Unit = {
          assert(new File(config.targetDirectory, "Inverter.v").isFile)
          throw fault
        }
      }
    }
    val attached = SpinalLean.attach(config)
    assert(intercept[IllegalStateException](attached.config.generateVerilog(new Inverter)) eq fault)
    noSuccess(attached)
  }

  test("a final global check failure invalidates the prior pair and leaves no new success") {
    val config = TestRun.config("v1-phase-scope")
    SpinalLean.generate(config)(new Inverter)
    config.phasesInserters += { phases =>
      phases += new PhaseMisc {
        override def impl(pc: PhaseContext): Unit = DslScopeStack.set(pc.topLevel.dslBody)
      }
    }
    val attached = SpinalLean.attach(config)
    val error = intercept[SpinalExit](attached.config.generateVerilog(new Inverter))
    assert(error.getMessage.contains("dslScope stack is not empty"))
    noSuccess(attached)
  }

  test("a late inserter cannot duplicate the printer or append a phase after sealing") {
    for (duplicate <- Seq(true, false)) {
      val attached = SpinalLean.attach(TestRun.config(s"v1-phase-last-$duplicate"))
      attached.config.phasesInserters += { phases =>
        if (duplicate) phases.insert(phases.size - 1, phases.find(_.isInstanceOf[PhaseVerilog]).get)
        else phases += new PhaseDummy(fail("a phase ran after sealing"))
      }
      val error = intercept[IllegalArgumentException](attached.config.generateVerilog(new Inverter))
      assert(error.getMessage.contains(if (duplicate) "immediately before PhaseVerilog" else "seal it last"))
      noSuccess(attached)
    }
  }

  test("a trailing phase cannot replace the printed RTL and get a fresh digest") {
    val config = TestRun.config("v1-phase-overwrite")
    config.phasesInserters += { phases =>
      phases += new PhaseMisc {
        override def impl(pc: PhaseContext): Unit = {
          val rtl = new File(config.targetDirectory, "Inverter.v")
          java.nio.file.Files.write(rtl.toPath, "changed".getBytes("UTF-8"))
        }
      }
    }
    val attached = SpinalLean.attach(config)
    val error = intercept[IllegalArgumentException](attached.config.generateVerilog(new Inverter))
    assert(error.getMessage.contains("a trailing phase changed the printed pair"))
    noSuccess(attached)
  }

  test("the attached config seals automatically only after a successful trailing phase") {
    val config = TestRun.config("v1-phase-success")
    var observed = false
    config.phasesInserters += { phases =>
      phases += new PhaseMisc {
        override def impl(pc: PhaseContext): Unit = {
          assert(!manifest(config).exists)
          observed = true
        }
      }
    }
    val attached = SpinalLean.attach(config)
    val spinal = attached.config.generateVerilog(new Inverter)
    assert(observed && ujson.read(TestRun.text(manifest(config)))("status").str == "GENERATED")
    assert(attached.report(spinal).spinal eq spinal)
  }
}
