package spinallean

import java.io.File

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._
import spinal.core.internals._

class SuffixSpec extends AnyFunSuite {
  private class SuffixPass extends Component {
    val data = in Bool()
    val result = out Bool()
    val assignLine = implicitly[sourcecode.Line].value + 1
    result := data
  }

  test("an injected SuffixExpression stops translation before the printer and removes prior success") {
    val config = TestRun.config("IR1")
    val original = SpinalLean.generate(config)(new SuffixPass)
    assert(Equivalence.check(original, seed = 1L).isEmpty)
    assert(original.lean.isFile && original.rtl.isFile && original.manifest.isFile)

    val attached = SpinalLean.attach(config)
    var injections = 0
    var assignment = 0
    attached.config.phasesInserters += { phases =>
      val index = phases.indexWhere(lean.LeanTestAccess.translateClass.isInstance)
      val checked = phases.indexWhere(_.isInstanceOf[PhaseGetInfoRTL])
      assert(checked >= 0 && index > checked)
      assert(phases(index + 1).isInstanceOf[PhaseVerilog])
      phases.insert(index, new PhaseMisc {
        override def impl(pc: PhaseContext): Unit = {
          val top = pc.topLevel.asInstanceOf[SuffixPass]
          val driver = top.result.head
          assert(driver.source eq top.data)
          // This internal factory has no caller in the regular compiler.
          val suffix = SuffixExpression(top.data)
          assert(suffix.target eq top.data)
          assert(suffix.getTypeObject == TypeStruct)
          driver.source = suffix
          assignment = top.assignLine
          injections += 1
        }
      })
    }

    val failure = intercept[UnsupportedDesignException] {
      attached.config.generateVerilog(new SuffixPass)
    }
    assert(injections == 1)
    val problem = failure.problems.find(_.construct == "SuffixExpression").getOrElse(fail(failure.getMessage))
    assert(problem.detail == "no exact Lean meaning is defined")
    assert(problem.source.headOption.exists(f => f.file == "SuffixSpec.scala" && f.line == assignment))
    assert(!original.lean.exists && !original.rtl.exists)
    val manifests = new File(config.targetDirectory).listFiles().filter(_.getName.endsWith(".spinallean.json"))
    assert(manifests.map(_.getCanonicalFile).toList == List(original.manifest.getCanonicalFile))
    val record = ujson.read(TestRun.text(original.manifest))
    assert(record("status").str == "UNSUPPORTED")
    assert(record("unsupported").arr.exists(_("construct").str == "SuffixExpression"))
  }
}
