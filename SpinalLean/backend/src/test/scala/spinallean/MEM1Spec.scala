package spinal.core.internals.lean {
  import spinal.core._
  import spinal.core.internals._

  /** Describe memories in the checked graph, without changing the emitter. */
  object MEM1Probe {
    final class Shape private[lean] (private[lean] val descriptor: MemoryDescriptor) {
      def depth: Int = descriptor.depth
      def width: Int = descriptor.width
      def lean: String = descriptor.lean
      def contents(words: BigInt*): Contents = new Contents(MemoryContents(descriptor, words.toVector))
    }
    final class Contents private[lean] (contents: MemoryContents) {
      def words: Seq[BigInt] = contents.words
      def lean: String = contents.lean
      def apply(address: BigInt): BigInt = contents(address)
    }

    def shape(depth: Int, width: Int): Shape = new Shape(MemoryDescriptor(depth, width))

    /** Runs `check` where Translate runs. */
    def inspect[T <: Component](config: SpinalConfig)(gen: => T)(check: (T, Mem[_] => Shape) => Unit): SpinalReport[T] = {
      var inspected = false
      config.phasesInserters += { phases =>
        val provenance = new Provenance(8)
        phases.insert(phases.indexWhere(_.isInstanceOf[PhaseCreateComponent]) + 1, provenance.RecordExpressions)
        phases.insert(0, provenance.Install)
        phases.insert(phases.indexWhere(_.isInstanceOf[PhaseVerilog]), new PhaseMisc {
          override def impl(pc: PhaseContext): Unit = {
            check(pc.topLevel.asInstanceOf[T], m => new Shape(MemoryDescriptor.of(m, provenance)))
            inspected = true
          }
        })
      }
      val report = config.generateVerilog(gen)
      require(inspected, "the MEM1 probe did not run")
      report
    }
  }
}

package spinallean {
  import java.io.File
  import java.nio.file.Files

  import org.scalatest.exceptions.TestFailedException
  import org.scalatest.funsuite.AnyFunSuite
  import spinal.core._
  import spinal.core.internals.lean.MEM1Probe
  import spinal.core.internals.lean.MEM1Probe.{Contents, Shape}

  import scala.sys.process._

  class MEM1Spec extends AnyFunSuite {
    private class ThreeWords extends Component {
      val address = in UInt (2 bits)
      val q = out Bits (8 bits)
      val words = Mem(Bits(8 bits), 3)
      q := words.readAsync(address)
    }

    private val table = Seq(BigInt(0x00), BigInt(0xa5), BigInt(0xff))

    /** Compares a shape with the three-word table and the address that has no word. */
    private def checkThreeWords(shape: Shape): Unit = {
      if (shape.depth != 3) fail(s"a three-word memory has ${shape.depth} accessible words")
      assert(shape.width == 8)
      val contents = shape.contents(table: _*)
      assert((0 until 3).map(a => contents(a)) == table)
      val fourth = intercept[IllegalArgumentException](contents(3))
      assert(fourth.getMessage.contains("address 3 is outside a memory of 3 words"))
    }

    /** Runs Lean below `target/`, so elan selects the pinned toolchain. */
    private def lean(name: String, text: String): (Int, String) = {
      val dir = new File(TestRun.config(name).targetDirectory)
      Files.write(new File(dir, "Check.lean").toPath, text.getBytes("UTF-8"))
      val log = new StringBuilder
      val code = Process(Seq("lean", "Check.lean"), dir).!(ProcessLogger(l => log ++= l + "\n"))
      (code, log.result())
    }

    test("a checked three-word memory keeps its depth and width, and the fourth address is rejected") {
      var rounded: TestFailedException = null
      val report = MEM1Probe.inspect(TestRun.config("mem1-three"))(new ThreeWords) { (top, describe) =>
        val shape = describe(top.words)
        checkThreeWords(shape)
        assert(shape.lean == "_root_.Vector (BitVec 8) 3")
        // The address port can select four words. The named fault takes its range as the depth.
        assert(top.words.addressWidth == 2)
        rounded = intercept[TestFailedException](checkThreeWords(MEM1Probe.shape(1 << top.words.addressWidth, shape.width)))
      }
      assert(rounded.getMessage.contains("a three-word memory has 4 accessible words"))
      info(rounded.getMessage)
      val rtl = report.getRtlString()
      assert("""reg\s+\[7:0\]\s+words\s+\[0:2\];""".r.findFirstIn(rtl).isDefined, rtl)
    }

    test("depth and width are exact at the boundaries and for a bundle word") {
      class Pair extends Bundle { val flag = Bool(); val count = UInt(4 bits) }
      MEM1Probe.inspect(TestRun.config("mem1-shapes"))(new Component {
        // SpinalHDL turns a one-word memory into a register, unless the memory opts out.
        val one = Mem(Bool(), 1).preventAsBlackBox()
        val two = Mem(Bits(32 bits), 2)
        val four = Mem(SInt(64 bits), 4)
        val five = Mem(UInt(65 bits), 5)
        val pairs = Mem(new Pair, 1025)
      }) { (top, describe) =>
        val shapes = Seq[Mem[_]](top.one, top.two, top.four, top.five, top.pairs).map(describe)
        assert(shapes.map(s => (s.depth, s.width)) == Seq((1, 1), (2, 32), (4, 64), (5, 65), (1025, 5)))
      }
    }

    test("contents need one fitting word per address") {
      val shape = MEM1Probe.shape(3, 8)
      def refuses(message: String)(body: => Any): Unit =
        assert(intercept[IllegalArgumentException](body).getMessage.contains(message))
      refuses("expected 3 words, got 2")(shape.contents(table.init: _*))
      refuses("expected 3 words, got 4")(shape.contents(table :+ BigInt(0): _*))
      refuses("word 2 does not fit in 8 bits: 256")(shape.contents(0, 0, 256))
      refuses("word 1 does not fit in 8 bits: -1")(shape.contents(0, -1, 0))
      val contents = shape.contents(table: _*)
      refuses("address -1 is outside")(contents(-1))
      refuses("address 4294967296 is outside")(contents(BigInt(1) << 32)) // its low 32 bits are zero
      refuses("at least one word")(MEM1Probe.shape(0, 8))
      refuses("at least one bit")(MEM1Probe.shape(3, 0))
    }

    test("an empty memory and initial contents are refused at their source line") {
      def refuses(construct: String)(mem: => Mem[Bits]): Unit =
        MEM1Probe.inspect(TestRun.config("mem1-refused"))(new Component { val m = mem }) { (top, describe) =>
          val problem = intercept[UnsupportedDesignException](describe(top.m)).problems match { case Seq(p) => p }
          assert(problem.construct == construct && problem.detail.startsWith("memory m: "))
          assert(problem.source.headOption.exists(_.file == "MEM1Spec.scala"))
        }
      refuses("empty memory")(Mem(Bits(8 bits), 0).preventAsBlackBox())
      refuses("memory initial contents")(Mem(Bits(8 bits), 3).initBigInt(table))
    }

    test("a random boot memory is refused, because its RTL has an initial block") {
      val report = MEM1Probe.inspect(TestRun.config("mem1-rand-boot"))(new ThreeWords { words.randBoot() }) { (top, describe) =>
        assert(top.words.initialContent == null) // only the tag records the power-on value
        val problem = intercept[UnsupportedDesignException](describe(top.words)).problems match { case Seq(p) => p }
        assert(problem.construct == "power-on value" && problem.detail == "memory words: an initial block in the RTL sets every word to all ones")
        assert(problem.source.headOption.exists(_.file == "MEM1Spec.scala"))
        info(problem.toString)
      }
      val rtl = report.getRtlString()
      assert("""initial begin\s+for[^\n]*verilogIndex < 3;[^\n]*\s+words\[verilogIndex\] = -1;""".r.findFirstIn(rtl).isDefined, rtl)
    }

    test("Lean reads back every supplied word") {
      val small = MEM1Probe.shape(3, 2)
      val all = for (a <- 0 until 4; b <- 0 until 4; c <- 0 until 4) yield small.contents(a, b, c)
      val wide = (BigInt(1) << 65) - 1
      val cases: Seq[Contents] = all ++ Seq(
        MEM1Probe.shape(3, 8).contents(table: _*),
        MEM1Probe.shape(1, 1).contents(1),
        MEM1Probe.shape(5, 65).contents(0, 1, BigInt(1) << 64, wide - 1, wide))
      val (code, log) = lean("mem1-words", cases.map(c => s"#eval ${c.lean}.toList.map BitVec.toNat\n").mkString)
      assert(code == 0, log)
      val read = log.linesIterator.map(_.stripPrefix("[").stripSuffix("]").split(", ").map(BigInt(_)).toSeq).toList
      assert(read == cases.map(_.words))
    }

    private def proof(memory: String): String =
      s"""-- Any contents are exactly their three words. The binder shows that an RTL name cannot capture the type.
         |theorem words (Vector : Nat) (m : $memory) : m = #v[m[0], m[1], m[2]] := by
         |  ext i h
         |  match i, h with
         |  | 0, _ => rfl
         |  | 1, _ => rfl
         |  | 2, _ => rfl
         |theorem fourth (m : $memory) : m[3]? = none := by simp
         |#print axioms words
         |#print axioms fourth
         |""".stripMargin

    test("Lean proves that arbitrary contents have three words and no fourth") {
      val shape = MEM1Probe.shape(3, 8)
      val (code, log) = lean("mem1-proof", "set_option linter.unusedVariables false\n" + proof(shape.lean))
      assert(code == 0, log)
      val axioms = log.linesIterator.filter(_.contains("axioms")).toList
      assert(axioms.size == 2 && axioms.forall(l => l.endsWith("does not depend on any axioms") ||
        l.split("axioms: ").last.stripPrefix("[").stripSuffix("]").split(", ").toSet
          .subsetOf(Set("propext", "Classical.choice", "Quot.sound"))), log)
      info(axioms.mkString("; "))
    }

    test("Lean rejects the rounded shape, a fourth read and a fourth word") {
      val (three, four) = (MEM1Probe.shape(3, 8), MEM1Probe.shape(4, 8))
      val (roundedCode, rounded) = lean("mem1-rounded", proof(four.lean))
      assert(roundedCode != 0 && rounded.contains("Vector (BitVec 8) 4"), rounded)
      val (readCode, read) = lean("mem1-fourth-read", s"example (m : ${three.lean}) : BitVec 8 := m[3]\n")
      assert(readCode != 0 && read.contains("failed to prove index is valid") && read.contains("3 < 3"), read)
      val literal = four.contents(table :+ BigInt(0): _*).lean
      val (wordCode, word) = lean("mem1-fourth-word", s"example : ${three.lean} := $literal\n")
      assert(wordCode != 0 && word.contains("Type mismatch") && word.contains("Vector (BitVec 8) 4"), word)
    }
  }
}
