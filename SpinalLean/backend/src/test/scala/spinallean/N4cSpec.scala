package spinallean

import java.io.File

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._
import spinallean.SpinalLean._

class N4cSpec extends AnyFunSuite {
  private class Invert extends Component {
    val a = in Bool()
    val q = out Bool()
    q := !a
  }

  private def check(report: LeanReport[Invert], namespace: String, nativePair: Boolean): Unit = {
    val rtl: File = report.rtl
    assert(rtl.isFile, "paired report lost its RTL file")
    assert(report.spinal.generatedSourcesPaths.toList.map(p => new File(p).getCanonicalFile) == List(rtl.getCanonicalFile))
    assert(report.spinal.toplevel eq report.design.top.component)
    assert(report.design.top.module.namespace == s"$namespace.Invert")
    assert(report.lean.isFile && report.manifest.isFile)
    assert(report.runId.isDefined == nativePair)
    val m = ujson.read(TestRun.text(report.manifest))
    assert(m("schema").str == (if (nativePair) "spinallean.generated.v2" else "spinallean.generated.v1"))
    assert(m("rtl")("file").str == rtl.getName)
  }

  test("both paired overloads retain report.rtl and elaborate once") {
    val nativePair = classOf[SpinalConfig].getMethods.exists(_.getName == "generateLeanWithVerilog")
    var calls = 0
    def gen: Invert = { calls += 1; new Invert }
    val plain: LeanReport[Invert] = TestRun.config("n4c-default").generateLeanWithVerilog(gen)
    assert(calls == 1)
    check(plain, "SpinalLean.Generated", nativePair)
    val custom: LeanReport[Invert] = TestRun.config("n4c-custom").generateLeanWithVerilog(LeanOptions("Demo", 0))(gen)
    assert(calls == 2)
    check(custom, "Demo", nativePair)
    assert(custom.design.top.module.inputs.head.source.isEmpty)
  }

  test("both legacy extensions still return v1 pairs when a member shadows them") {
    val plain = new SpinalLeanConfig(TestRun.config("n4c-old")).generateLean(new Invert)
    val custom = new SpinalLeanConfig(TestRun.config("n4c-old-custom")).generateLean(LeanOptions("Demo"))(new Invert)
    check(plain, "SpinalLean.Generated", nativePair = false)
    check(custom, "Demo", nativePair = false)
  }
}
