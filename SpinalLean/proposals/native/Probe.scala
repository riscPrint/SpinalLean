// N1 signature probe only. All hardware, generation, files and reports are fakes.
package spinal.core {
  import internals.lean._
  class Component
  class SpinalReport[T <: Component](val toplevel: T)

  // Model the three member sets without putting a compiler on the classpath.
  case class SpinalConfig() {
    // N5
    def generateLean[T <: Component](gen: => T): LeanOnlyReport[T] =
      generateLean(LeanOptions())(gen)
    def generateLean[T <: Component](options: LeanOptions)(gen: => T): LeanOnlyReport[T] =
      LeanOnlyReport(new SpinalReport(gen), new LeanDesign, Fake.model, Fake.json, Fake.id)
    // N6
    def generateLeanWithVerilog[T <: Component](gen: => T): LeanReport[T] =
      generateLeanWithVerilog(LeanOptions())(gen)
    def generateLeanWithVerilog[T <: Component](options: LeanOptions)(gen: => T): LeanReport[T] =
      Fake.pair(gen, Some(Fake.id))
    // end members
  }
}

package spinal.core.internals.lean {
  import java.io.File
  import java.util.UUID
  import spinal.core._
  final case class LeanOptions(namespace: String = "SpinalLean.Generated", provenanceDepth: Int = 8)
  class LeanDesign
  final case class LeanOnlyReport[T <: Component](spinal: SpinalReport[T], design: LeanDesign,
      lean: File, manifest: File, runId: UUID)
  final case class LeanReport[T <: Component](spinal: SpinalReport[T], design: LeanDesign,
      lean: File, rtl: File, manifest: File, runId: Option[UUID] = None)

  object Fake {
    val model = new File("Top.lean")
    val json = new File("Top.spinallean.json")
    val id = new UUID(0, 1)
    var duplicate = false
    def pair[T <: Component](gen: => T, id: Option[UUID]): LeanReport[T] = {
      if (duplicate) gen
      LeanReport(new SpinalReport(gen), new LeanDesign, model, new File("Top.v"), json, id)
    }
  }
}

package object spinallean {
  import spinal.core._
  type LeanOptions = internals.lean.LeanOptions
  val LeanOptions = internals.lean.LeanOptions
  type LeanReport[T <: Component] = internals.lean.LeanReport[T]
  val LeanReport = internals.lean.LeanReport
}

package spinallean {
  import spinal.core._
  object SpinalLean {
    def generate[T <: Component](config: SpinalConfig, options: LeanOptions = LeanOptions())(gen: => T): LeanReport[T] =
      internals.lean.Fake.pair(gen, None)
    implicit final class SpinalLeanConfig(private val config: SpinalConfig) extends AnyVal {
      def generateLean[T <: Component](gen: => T): LeanReport[T] = generate(config)(gen)
      def generateLean[T <: Component](options: LeanOptions)(gen: => T): LeanReport[T] = generate(config, options)(gen)
      def generateLeanWithVerilog[T <: Component](gen: => T): LeanReport[T] = generate(config)(gen)
      def generateLeanWithVerilog[T <: Component](options: LeanOptions)(gen: => T): LeanReport[T] = generate(config, options)(gen)
    }
  }
}

object Probe {
  import spinal.core._
  import spinallean._
  import spinallean.SpinalLean._
  class Top extends Component
  def main(args: Array[String]): Unit = {
    val c = SpinalConfig()
    val opt = LeanOptions(namespace = "Demo", provenanceDepth = 0)
    assert(LeanOptions() == LeanOptions("SpinalLean.Generated", 8))
    var calls = 0
    def top: Top = { calls += 1; new Top }
    def once[A](f: => A): A = {
      calls = 0
      val r = f
      require(calls == 1, s"generator calls=$calls")
      r
    }
    def check(r: LeanReport[Top]): Unit = {
      val t: Top = r.spinal.toplevel
      assert(t != null && r.rtl.getName == "Top.v" && r.runId.isDefined == (args.head == "N6"))
    }
    check(once(c.generateLeanWithVerilog(top)))
    check(once(c.generateLeanWithVerilog(opt)(top)))
    assert(once(SpinalLean.generate(c, opt)(top)).runId.isEmpty)
    val a = once(c.generateLean(top))
    val b = once(c.generateLean(opt)(top))
    // legacy calls
    check(a)
    check(b)
    // native calls
    val reports: List[internals.lean.LeanOnlyReport[Top]] = List(a, b)
    assert(reports.forall(_.lean.getName == "Top.lean"))
    // end calls
    var failed = false
    def bad: Top = { calls += 1; throw new IllegalStateException("elaboration") }
    calls = 0
    try c.generateLeanWithVerilog(bad)
    catch { case e: IllegalStateException if e.getMessage == "elaboration" => failed = true }
    assert(failed && calls == 1)
    internals.lean.Fake.duplicate = true
    try once(c.generateLeanWithVerilog(top))
    catch { case e: IllegalArgumentException if e.getMessage == "requirement failed: generator calls=2" =>
      println(args.head + " OK, rejected generator calls=2")
      return
    }
    sys.error("accepted duplicate generator")
  }
}
