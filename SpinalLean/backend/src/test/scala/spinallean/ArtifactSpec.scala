package spinallean

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._
import spinallean.SpinalLean._

/** Binding between the Lean model, the RTL, the manifest and the Scala source. */
class ArtifactSpec extends AnyFunSuite {
  private def manifest(r: LeanReport[_ <: Component]) = ujson.read(TestRun.text(r.manifest))

  test("one elaboration gives both artifacts and the RTL that SpinalHDL gives alone") {
    var elaborations = 0
    val r = TestRun.config("one").generateLean { elaborations += 1; new Designs.Hierarchy }
    assert(elaborations == 1)
    val plain = TestRun.config("one-plain").generateVerilog(new Designs.Hierarchy)
    assert(TestRun.text(r.rtl) == plain.getRtlString())
  }

  test("output is deterministic") {
    val Seq(a, b) = Seq("same-a", "same-b").map(n => TestRun.config(n).generateLean(new Designs.AluShapes))
    for (f <- Seq[LeanReport[_ <: Component] => java.io.File](_.lean, _.rtl, _.manifest)) assert(TestRun.text(f(a)) == TestRun.text(f(b)))
  }

  test("the manifest binds the files and the ports") {
    val r = TestRun.config("manifest").generateLean(new Designs.AluShapes)
    val m = manifest(r)
    assert(m("schema").str == SpinalLean.schema && m("status").str == "GENERATED")
    def sha(f: java.io.File) = sys.process.Process(Seq("shasum", "-a", "256", f.getPath)).!!.take(64)
    assert(m("lean")("sha256").str == sha(r.lean) && m("rtl")("sha256").str == sha(r.rtl))
    val ports = m("ports").arr.map(p => (p("rtl").str, p("direction").str, p("leanType").str)).toSet
    assert(ports == Set(("fn", "in", "BitVec 5"), ("dw", "in", "BitVec 1"), ("in1", "in", "BitVec 64"), ("in2", "in", "BitVec 64"),
      ("o", "out", "BitVec 64"), ("less", "out", "Bool")))
    assert(!TestRun.text(r.manifest).contains(System.getProperty("user.home")))
  }

  test("a sequential manifest states the clock, the state and the controls") {
    val r = TestRun.sync("manifest-sequential").generateLean(new SequentialDesigns.StatefulHierarchy)
    val m = manifest(r)
    assert(m("schema").str == SpinalLean.sequentialSchema && m("lean")("step").str.endsWith("StatefulHierarchy.step"))
    val s = m("sequential")
    assert(s("clock") == ujson.Obj("rtl" -> "clk", "edge" -> "rising") && s("initialState").str == "arbitrary")
    assert(m("ports").arr.map(_("rtl").str).toSet == Set("reset", "io_x", "io_y", "io_z")) // the clock is not a port of the model
    assert(s("components").arr.map(c => c("path").str -> c("registers").arr.map(_("rtl").str).toList).toMap == Map(
      "StatefulHierarchy" -> List("count"), "StatefulHierarchy/pair" -> Nil,
      "StatefulHierarchy/pair/first" -> List("io_x_regNext"), "StatefulHierarchy/pair/second" -> List("io_x_regNext")))
    assert(s("components")(0)("registers")(0)("reset") == ujson.Obj("rtl" -> "reset", "active" -> "high"))
    val plain = TestRun.sync("manifest-sequential-plain").generateVerilog(new SequentialDesigns.StatefulHierarchy)
    assert(TestRun.text(r.rtl) == plain.getRtlString())
  }

  test("equal components share one Lean module and keep their own provenance") {
    val r = TestRun.config("share").generateLean(new Designs.Hierarchy)
    val cs = manifest(r)("components").arr
    def of(path: String) = cs.find(_("path").str.endsWith(path)).get
    assert(of("middle_1/first")("namespace").str == of("middle_1/second")("namespace").str)
    assert(of("middle_1/first")("rtlModule").str == of("middle_1/second")("rtlModule").str)
    val childInputs = of("middle_1")("signals").arr.filter(_("kind").str == "childInput")
    assert(childInputs.map(p => (p("instance").str, p("rtl").str)).toSet ==
      Set(("first", "io_x"), ("second", "io_x")))
    assert(of("other")("namespace").str != of("middle_1/first")("namespace").str)
    for (c <- cs) assert(TestRun.text(r.rtl).contains(s"module ${c("rtlModule").str} "))
  }

  test("signals, assignments and expressions lead back to Scala lines") {
    class Located extends Component {
      val a, b = in UInt (4 bits)
      val q = out UInt (4 bits); val declared = implicitly[sourcecode.Line].value
      val sum = a + b; val added = implicitly[sourcecode.Line].value
      q := sum ^ 3; val assigned = implicitly[sourcecode.Line].value
      when(a === 0) {
        q := b; val inWhen = implicitly[sourcecode.Line].value; q.addTag(new CommentTag(s"$inWhen"))
      }
    }
    val r = TestRun.config("located").generateLean(new Located)
    val top = r.spinal.toplevel
    val signals = r.design.top.signals.map(s => s.rtl -> s).toMap
    assert(signals("q").source.head == SourceFrame(signals("q").source.head.className, signals("q").source.head.method, "ArtifactSpec.scala", top.declared))
    assert(signals("q").assignments.map(_.head.line) == Seq(top.assigned, top.assigned + 2))
    assert(signals("sum").expressions.map(_.line) == Seq(top.added))
    assert(r.design.top.module.inputs.forall(_.source.nonEmpty))
    assert(TestRun.text(r.lean).contains(s"ArtifactSpec.scala:${top.declared}"))
  }
}
