package spinallean

import java.io.File

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._

/** Every declaration below has one source line for both lanes. Only the lines in `Pair` tell them apart. */
object ProvenanceFixtures {
  /** Constructor frames as class and line, innermost first. */
  type Chain = List[(String, Int)]
  final case class Origin(declared: Chain, driven: List[Chain])

  private def line(implicit l: sourcecode.Line): Int = l.value

  class Leaf extends Component {
    val x = in UInt (3 bits); val xLine = line
    val q = out UInt (3 bits); val qLine = line
    q := x + 1; val driveLine = line
  }

  class Lane extends Component {
    val x = in UInt (3 bits); val xLine = line
    val q = out UInt (3 bits); val qLine = line
    // SpinalHDL renames an instance called `leaf`, because the name matches the module `Leaf`.
    val inner = new Leaf; val innerLine = line
    inner.x := x; val inLine = line
    q := inner.q; val outLine = line
  }

  class Pair extends Component {
    val a, b = in UInt (3 bits)
    val l, r = out UInt (3 bits)
    val left = new Lane; val leftLine = line
    val right = new Lane; val rightLine = line
    left.x := a; val aLine = line
    right.x := b; val bLine = line
    l := left.q
    r := right.q
  }
}

/** Public v1 identity of two equal instances. N5gSpec covers the private snapshot. */
class ProvenanceSpec extends AnyFunSuite {
  import ProvenanceFixtures._

  private type Pin = (String, String) // instance path and RTL port name

  private def generate(name: String, depth: Int = 8): LeanReport[Pair] =
    SpinalLean.generate(TestRun.config("ir4-" + name), LeanOptions(provenanceDepth = depth))(new Pair)

  private def components(r: LeanReport[Pair]): List[ujson.Value] = {
    val doc = ujson.read(TestRun.text(r.manifest))
    assert(doc("schema").str == "spinallean.generated.v1" && doc("status").str == "GENERATED")
    doc("components").arr.toList
  }

  private def only[T](xs: Seq[T]): T = { assert(xs.size == 1, xs); xs.head }

  private def chain(frames: ujson.Value): Chain =
    frames.arr.toList.takeWhile(_("method").str == "<init>").map { f =>
      assert(f("file").str == "ProvenanceSpec.scala")
      f("class").str.stripPrefix("spinallean.ProvenanceFixtures$") -> f("line").num.toInt
    }

  /** v1 records a child input in its parent and an output in the child itself. */
  private def resolve(cs: List[ujson.Value])(pin: Pin): Origin = {
    val (path, port) = pin
    val cut = path.lastIndexOf('/')
    def signals(p: String) = only(cs.filter(_("path").str == p))("signals").arr.toList.filter(_("rtl").str == port)
    val signal = only(
      if (port == "x") signals(path.take(cut)).filter(s =>
        s("kind").str == "childInput" && s("instance").str == path.drop(cut + 1))
      else signals(path).filter(_("kind").str == "signal"))
    Origin(chain(signal("source")), signal("assignments").arr.toList.map(chain))
  }

  private def expected(top: Pair): List[(Pin, Origin)] =
    List(("left", top.left, top.leftLine, top.aLine), ("right", top.right, top.rightLine, top.bLine)).flatMap {
      case (name, lane, made, driven) =>
        val inPair = List("Pair" -> made)
        val inLane = ("Lane" -> lane.innerLine) :: inPair
        val path = "Pair/" + name
        List(
          (path, "x") -> Origin(("Lane" -> lane.xLine) :: inPair, List(List("Pair" -> driven))),
          (path, "q") -> Origin(("Lane" -> lane.qLine) :: inPair, List(("Lane" -> lane.outLine) :: inPair)),
          (path + "/inner", "x") -> Origin(("Leaf" -> lane.inner.xLine) :: inLane, List(("Lane" -> lane.inLine) :: inPair)),
          (path + "/inner", "q") -> Origin(("Leaf" -> lane.inner.qLine) :: inLane, List(("Leaf" -> lane.inner.driveLine) :: inLane)))
    }

  /** The pins whose resolved origin is wrong, with the origin found. */
  private def wrong(table: List[(Pin, Origin)])(lookup: Pin => Origin): List[(Pin, Origin)] =
    table.collect { case (pin, origin) if lookup(pin) != origin => pin -> lookup(pin) }

  test("shared modules keep exact instance paths and source chains, and the first instance is a wrong origin") {
    val r = generate("origins")
    val cs = components(r)
    assert(cs.map(_("path").str) == List("Pair/left/inner", "Pair/left", "Pair/right/inner", "Pair/right", "Pair"))

    // Both lanes and both leaves share their Lean namespace and their Verilog module.
    for (key <- Seq("namespace", "rtlModule")) {
      val List(leaf, lane, leaf2, lane2, top) = cs.map(_(key).str)
      assert(leaf == leaf2 && lane == lane2 && Set(leaf, lane, top).size == 3)
    }
    for (m <- cs.map(_("rtlModule").str).distinct)
      assert(TestRun.text(r.rtl).linesIterator.count(_.startsWith(s"module $m ")) == 1)

    def childInputs(c: ujson.Value) = c("signals").arr.toList.filter(_("kind").str == "childInput")
      .map(s => s("instance").str -> s("rtl").str)
    assert(cs.map(childInputs) == List(Nil, List("inner" -> "x"), Nil, List("inner" -> "x"), List("left" -> "x", "right" -> "x")))

    val table = expected(r.spinal.toplevel)
    assert(table.map(_._2).distinct.size == 8)
    assert(wrong(table)(resolve(cs)) == Nil)

    // The fault: follow the shared namespace to the first instance that uses it.
    def first(pin: Pin): Pin = {
      val shared = cs.find(_("path").str == pin._1).get("namespace").str
      cs.find(_("namespace").str == shared).get("path").str -> pin._2
    }
    val (left, right) = table.splitAt(4)
    assert(wrong(table)(pin => resolve(cs)(first(pin))) == right.map(_._1).zip(left.map(_._2)))

    // The shared module itself has this fault. Its port origins are those of the left lane.
    val lanes = r.design.components.filter(e => e.component.isInstanceOf[Lane])
    assert(lanes.map(_.component) == List(r.spinal.toplevel.left, r.spinal.toplevel.right))
    for (lane <- lanes; made = lane.module.inputs.head.source.filter(_.className.endsWith("$Pair")).map(_.line))
      assert(made == Seq(r.spinal.toplevel.leftLine))
  }

  test("v1 expression frames and a depth of one give the same line for both instances") {
    val full = generate("expressions")
    for (path <- Seq("Pair/left/inner", "Pair/right/inner")) {
      val q = only(only(components(full).filter(_("path").str == path))("signals").arr.toList)
      assert(chain(q("expressions")).distinct == List("Leaf" -> full.spinal.toplevel.left.inner.driveLine))
    }

    val short = generate("depth", depth = 1)
    val cs = components(short)
    for ((pin, origin) <- expected(short.spinal.toplevel)) {
      val cut = Origin(origin.declared.take(1), origin.driven.map(_.take(1)))
      assert(resolve(cs)(pin) == cut)
    }
  }

  test("each lane reads its own pin, and binding both lanes to the left pin changes r") {
    val r = generate("pins")
    val m = r.design.top.module
    assert(m.inputs.map(_.rtl) == Seq("a", "b") && m.outputs.map(_.rtl) == Seq("l", "r"))
    val vectors = Equivalence.vectors(m.inputs, 4L)
    assert(vectors.distinct.size == 64)
    val oracle = vectors.map { case Seq(a, b) => Seq((a + 1) % 8, (b + 1) % 8) }
    assert(Equivalence.runLean(r, vectors) == oracle)
    assert(Equivalence.runVerilator(r, vectors) == oracle)

    val text = TestRun.text(r.lean)
    val binding = "{ x := right_x }"
    assert(text.contains(binding) && text.indexOf(binding) == text.lastIndexOf(binding))
    val mutant = new File(r.lean.getParentFile, "FirstLane.lean")
    Equivalence.write(mutant, text.replace(binding, "{ x := left_x }"))
    assert(Equivalence.runLean(r.copy(lean = mutant), vectors) == vectors.map { case Seq(a, _) => Seq((a + 1) % 8, (a + 1) % 8) })
  }
}
