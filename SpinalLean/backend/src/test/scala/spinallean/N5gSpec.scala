package spinallean {
  import spinal.core._

  // Keep the fixture outside the compiler package so provenance includes its Scala frames.
  object N5gFixtures {
    class Cell(second: Boolean, width: Int) extends Component {
      val x = if (second) in Bits(width bits)
              else in Bits(width bits)
      val inputLine = implicitly[sourcecode.Line].value - (if (second) 2 else 1)
      val q = if (second) out Bits(width bits)
              else out Bits(width bits)
      val outputLine = implicitly[sourcecode.Line].value - (if (second) 2 else 1)
      val stateAt = Reg(Bits(width bits)) init 0
      stateAt := ~x
      q := stateAt
    }

    class Lane(second: Boolean, width: Int) extends Component {
      val x = in Bits(width bits)
      val q = out Bits(width bits)
      val cellUnit = new Cell(second, width)
      cellUnit.x := x
      q := cellUnit.q
    }

    class OppositeResets extends Component {
      val clk, rst, en = in Bool()
      val x = in UInt(3 bits)
      val high = new SequentialDesigns.Controlled(HIGH, HIGH)
      val low = new SequentialDesigns.Controlled(LOW, HIGH)
      for (child <- List(high, low)) {
        child.clk := clk
        child.rst := rst
        child.en := en
        child.a := x
      }
      val q = out Bits(12 bits)
      q := high.q ## high.plain ## low.q ## low.plain
    }

    class TwoPins extends Component {
      val clkA, clkB = in Bool()
      val a = in Bits(2 bits)
      val p, q = out Bits(2 bits)
      val first = new ClockingArea(ClockDomain(clkA)) { val r = RegNext(a) }
      val second = new ClockingArea(ClockDomain(clkB)) { val r = RegNext(a) }
      p := first.r
      q := second.r
    }

    class OneRoot extends Component {
      val clk = in Bool()
      val a = in Bits(2 bits)
      val p, q = out Bits(2 bits)
      val child = new TwoPins
      child.clkA := clk
      child.clkB := clk
      child.a := a
      p := child.p
      q := child.q
    }

    class Twins(rightWidth: Int = 2) extends Component {
      val a = in Bits(2 bits)
      val l = out Bits(2 bits)
      val b = in Bits(rightWidth bits)
      val r = out Bits(rightWidth bits)
      val step = new Lane(false, 2)
      val leftLine = implicitly[sourcecode.Line].value - 1
      val step_1 = new Lane(true, rightWidth)
      val rightLine = implicitly[sourcecode.Line].value - 1
      step.x := a
      step_1.x := b
      l := step.q
      r := step_1.q
    }
  }

  class N5gSpec extends spinal.core.internals.lean.N5gChecks
}

package spinal.core.internals.lean {
  import java.io.File
  import java.nio.file.Files

  import org.scalatest.funsuite.AnyFunSuite
  import spinal.core._
  import spinal.core.internals._
  import spinallean.{Designs, SequentialEquivalence, TestRun}
  import spinallean.N5gFixtures._

  abstract class N5gChecks extends AnyFunSuite {
    // Both build axes have the checked Verilog prefix. Replace the printer before it runs.
    private def checked[T <: Component](name: String, depth: Int = 8)(gen: => T)
                                       (check: (T, LeanTranslation) => Unit): Unit = {
      val config = TestRun.sync("n5g-" + name)
      val translation = new LeanTranslation(LeanOptions(provenanceDepth = depth))
      var calls = 0
      var checks = 0
      config.phasesInserters += { phases =>
        translation.installProvenance(phases)
        val printer = phases.indexWhere(_.isInstanceOf[PhaseVerilog])
        val checkedAt = phases.indexWhere(_.isInstanceOf[PhaseGetInfoRTL])
        assert(checkedAt >= 0 && checkedAt < printer)
        phases(printer) = new PhaseMisc {
          override def impl(pc: PhaseContext): Unit = {
            checks += 1
            check(pc.topLevel.asInstanceOf[T], translation)
          }
        }
      }
      val report = config.generateVerilog { calls += 1; gen }
      assert(calls == 1 && checks == 1)
      assert(report.generatedSourcesPaths.isEmpty && new File(config.targetDirectory).list().isEmpty)
    }

    test("one root clock keeps both child pins by identity") {
      checked("clock-aliases")(new OneRoot) { (dut, translation) =>
        val snapshot = translation.snapshot(dut)
        assert(snapshot.components.size == 2)
        for (entry <- snapshot.components) {
          val pins = entry.ports.map(_.node) ++ entry.clocks.map(_.node)
          val expected = entry.component.getOrdredNodeIo
          assert(expected.forall(bt => pins.count(_ eq bt) == 1), "snapshot lost a port identity")
          assert(pins.size == expected.size)
        }
        val clocks = snapshot.components.head.clocks
        assert(clocks.map(_.name) == List("clkA", "clkB"))
        assert((clocks.head.node eq dut.child.clkA) && (clocks.last.node eq dut.child.clkB))
        assert(snapshot.top.clocks.map(_.name) == List("clk"))
      }
    }

    test("shared nested siblings keep their own pins, origins, names and state") {
      var bytes: Array[Byte] = null
      checked("twins")(new Twins) { (dut, translation) =>
        val snapshot = translation.snapshot(dut)
        val List(left, a, right, b, top) = snapshot.components
        assert(snapshot.top eq top)
        assert(snapshot.components.map(_.path) == List("Twins/step/cellUnit", "Twins/step",
          "Twins/step_1/cellUnit", "Twins/step_1", "Twins"))
        assert(snapshot.components.map(_.elaborated) == snapshot.design.components)
        assert(snapshot.design.modules == List(left.module, a.module, top.module))
        assert((left.module eq right.module) && (a.module eq b.module))
        assert(left.module.namespace == "SpinalLean.Generated." + left.definition)
        assert(a.definition != b.definition && left.definition != right.definition)
        assert(top.ports.map(_.port.rtl) == List("a", "l", "b", "r", "reset"))
        assert((top.inputs ++ top.outputs).map(_.port.rtl) == List("a", "b", "reset", "l", "r"))
        for ((entry, node) <- snapshot.components.zip(List(dut.step.cellUnit, dut.step, dut.step_1.cellUnit, dut.step_1, dut))) {
          assert(entry.component eq node)
          assert(entry.className == node.getClass.getName && entry.definition == node.definitionName)
          assert(entry.clocks.size == 1)
          val clk = entry.clocks.head
          assert(clk.name == "clk" && (clk.node eq node.getOrdredNodeIo.find(_.getName() == "clk").get))
          val data = node.getOrdredNodeIo.filterNot(_ eq clk.node)
          assert(data.size == entry.ports.size)
          for ((pin, bt) <- entry.ports.zip(data)) {
            assert(pin.node eq bt)
            assert(pin.port.rtl == bt.getName() && pin.port.isInput == bt.isInput)
            assert(pin.port.tpe == (if (bt.getName() == "reset") HwType("Bool", 1) else HwType("Bits", 2)))
          }
        }

        def at(frames: Seq[SourceFrame], line: Int) =
          frames.exists(f => f.file == "N5gSpec.scala" && f.line == line)
        def ownSources(entry: NativeSnapshot.Entry, cell: Cell): Boolean =
          at(entry.inputs.head.port.source, cell.inputLine) && at(entry.outputs.head.port.source, cell.outputLine)
        for ((entry, lane, line) <- List((left, dut.step, dut.leftLine), (right, dut.step_1, dut.rightLine))) {
          assert(ownSources(entry, lane.cellUnit), "wrong port origin")
          assert(at(entry.source, line))
          val reg = entry.signals.find(_.isRegister).get
          assert(at(reg.source, line) && at(reg.assignments.head, line) && reg.expressions.nonEmpty)
          assert(entry.registers.map(_.lean) == List("stateAt_1"))
        }
        assert(top.signals.filter(_.rtl == "x").map(_.instance.get) == Seq("step", "step_1"))
        assert(a.stateful.head ne b.stateful.head)
        def slots(entry: NativeSnapshot.Entry) = entry.stateful.map(_.lean)
        assert(slots(a) == List("cellUnit") && slots(b) == slots(a))
        def ownSlots(parent: NativeSnapshot.Entry): Boolean = slots(parent) == List("step_1", "step_1_1")
        assert(ownSlots(top), "wrong child state slot")
        assert(SequentialEquivalence.registers(top.module).map(_.lean) ==
          List("step_1.cellUnit.stateAt_1", "step_1_1.cellUnit.stateAt_1"))

        // Faults copy the first sibling's provenance or bind both children to the same state field.
        val copied = right.ports.zip(left.ports).map { case (r, l) => r.copy(port = r.port.copy(source = l.port.source)) }
        assert(!ownSources(right.copy(ports = copied), dut.step_1.cellUnit))
        val aliased = top.copy(stateful = List.fill(2)(top.stateful.head))
        assert(!ownSlots(aliased))

        // Simulate late printer renaming. Graph names and identities must remain available together.
        dut.step_1.definitionName = a.definition
        dut.step_1.x.unsetName().setName("latePin")
        dut.step_1.unsetName().setName("lateChild")
        assert(b.component.definitionName != b.definition && b.path == "Twins/step_1")
        assert(b.component.getName() == "lateChild" && b.inputs.head.node.getName() == "latePin")
        assert(b.inputs.head.port.rtl == "x" && top.instances.last.rtl == "step_1")
        LeanPrinter.write(snapshot.design)(data => bytes = data)
      }

      val paired = spinallean.SpinalLean.generate(TestRun.sync("n5g-pair"))(new Twins)
      assert(bytes.sameElements(Files.readAllBytes(paired.lean.toPath)))
      val traces = Seq(SequentialEquivalence.Trace(Seq(0, 3), Seq(Seq(1, 2, 0), Seq(3, 0, 0), Seq(2, 1, 1))))
      val expected = Seq(Seq(0, 3, 2, 1), Seq(2, 1, 0, 3), Seq(0, 3, 0, 0))
      assert(SequentialEquivalence.runLean(paired, traces) == expected)
      assert(SequentialEquivalence.runVerilator(paired, traces) == expected)
    }

    test("different widths prevent sharing through the parent and depth zero suppresses origins") {
      checked("width", 0)(new Twins(3)) { (dut, translation) =>
        val snapshot = translation.snapshot(dut)
        assert(snapshot.design.modules.size == 5)
        for (entry <- snapshot.components) {
          assert(entry.source.isEmpty && entry.ports.forall(_.port.source.isEmpty))
          assert(entry.clocks.forall(_.source.isEmpty))
          assert(entry.signals.forall(s => s.source.isEmpty && s.assignments.flatten.isEmpty && s.expressions.isEmpty))
        }
      }
    }

    test("opposite reset polarities on the same clock prevent sharing") {
      checked("polarity")(new OppositeResets) { (dut, translation) =>
        val List(high, low, _) = translation.snapshot(dut).components
        assert(high.module ne low.module)
        assert(high.registers.flatMap(_.reset).map(_.activeHigh) == List(true))
        assert(low.registers.flatMap(_.reset).map(_.activeHigh) == List(false))
      }
    }

    test("combinational sharing keeps data pins separate and has no clock or state") {
      checked("comb")(new Designs.Hierarchy) { (dut, translation) =>
        val snapshot = translation.snapshot(dut)
        val List(first, second, _, other, _) = snapshot.components
        assert((first.module eq second.module) && (first.module ne other.module))
        assert((first.inputs.head.node eq dut.middle.first.io.x) && (second.inputs.head.node eq dut.middle.second.io.x))
        assert(snapshot.components.forall(e => e.clocks.isEmpty && e.registers.isEmpty && e.stateful.isEmpty))
      }
    }

    test("an ambiguous path cannot identify a checked instance") {
      checked("duplicate")(new Twins) { (dut, translation) =>
        dut.step_1.unsetName().setName(dut.step.getName())
        assert(dut.step.getName() == dut.step_1.getName())
        val error = intercept[UnsupportedDesignException](translation.snapshot(dut))
        assert(error.problems.exists(p => p.construct == "ambiguous component path" && p.where == "Twins/step"))
      }
    }
  }
}
