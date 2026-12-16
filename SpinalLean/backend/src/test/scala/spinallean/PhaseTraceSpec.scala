package spinallean

import org.scalatest.exceptions.TestFailedException
import org.scalatest.funsuite.AnyFunSuite
import spinal.core._
import spinal.core.internals._

class PhaseTraceSpec extends AnyFunSuite {
  private class Sample extends Component {
    val io = new Bundle {
      val lanes = in Vec(UInt(5 bits), 4)
      val index = in UInt (2 bits)
      val bias = in UInt (3 bits)
      val sum = out UInt (5 bits)
    }
    val selected = io.lanes(io.index)
    io.sum := selected + io.bias
    val unused = UInt(5 bits)
    unused := io.lanes(0)
  }

  // Elaboration can leave intermediate wires where later phases inline the expression.
  private def driver(e: Expression): Expression = e match {
    case wire: BaseType if wire.isDirectionLess => driver(wire.head.source)
    case other => other
  }

  private val missingResize = "Translate saw the raw 3-bit bias before width normalization"

  private def inspect(pc: PhaseContext, atTranslate: Boolean): Unit = {
    val top = pc.topLevel.asInstanceOf[Sample]
    val io = top.io
    val leaves = io.lanes.toList ++ List(io.index, io.bias, io.sum)
    assert(io.flatten == leaves)
    assert(top.getAllIo.toSet == leaves.toSet)
    assert(leaves.map(_.getWidth) == List(5, 5, 5, 5, 2, 3, 5))
    assert(leaves.init.forall(_.isInput) && io.sum.isOutput)

    val add = driver(io.sum.head.source).asInstanceOf[Operator.UInt.Add]
    val mux = driver(add.left).asInstanceOf[MultiplexerUInt]
    assert(mux.select eq io.index)
    assert(mux.inputs.toList == io.lanes.toList)

    val ports = Set.newBuilder[BaseType]
    var declared = false
    var driven = false
    pc.walkStatements {
      case b: BaseType if !b.isDirectionLess => ports += b
      case b: BaseType if b eq top.unused => declared = true
      case a: DataAssignmentStatement if a.target eq top.unused => driven = true
      case _ =>
    }
    assert(ports.result() == leaves.toSet)
    val stage = if (atTranslate) "Translate" else "PhaseCreateComponent"
    info(s"$stage: ${leaves.size} UInt ports, MultiplexerUInt(${mux.inputs.size}), " +
      s"UInt.Add right=${Support.idOf(add.right.getClass)}(${add.right.getWidth}), unused declared=$declared driven=$driven")
    if (atTranslate) {
      if (add.right eq io.bias) fail(missingResize)
      val resize = add.right.asInstanceOf[ResizeUInt]
      assert((resize.input eq io.bias) && resize.getWidth == 5)
      assert(!declared && !driven)
    } else {
      assert(add.right eq io.bias)
      assert(declared && driven)
    }
  }

  private def trace(moveEarly: Boolean): LeanReport[Sample] = {
    val name = if (moveEarly) "phase-early" else "phase-checked"
    val attached = SpinalLean.attach(TestRun.config(name).copy(removePruned = true))
    // Inspect the installed phase list. Match the nested object by type, independent of JVM names.
    val translateClass = new LeanPhases(LeanOptions()).Translate.getClass
    attached.config.phasesInserters += { phases =>
      val translate = phases.find(translateClass.isInstance).get
      val print = phases.indexWhere(_.isInstanceOf[PhaseVerilog])
      assert(phases(print - 1) eq translate)
      val checked = phases.indexWhere(_.isInstanceOf[PhaseGetInfoRTL])
      assert(checked >= 0 && checked < print - 1)
      if (moveEarly) {
        phases.remove(phases.indexOf(translate))
        phases.insert(phases.indexWhere(_.isInstanceOf[PhaseNormalizeNodeInputs]), translate)
      }
      phases.insert(phases.indexWhere(_.isInstanceOf[PhaseCreateComponent]) + 1, new PhaseMisc {
        override def impl(pc: PhaseContext): Unit = inspect(pc, atTranslate = false)
      })
      phases.insert(phases.indexOf(translate), new PhaseMisc {
        override def impl(pc: PhaseContext): Unit = inspect(pc, atTranslate = true)
      })
    }
    attached.report(attached.config.generateVerilog(new Sample))
  }

  test("Vec indexing and Bundle leaves reach Translate after normalization and pruning") {
    val report = trace(moveEarly = false)
    val ports = report.design.top.module.inputs ++ report.design.top.module.outputs
    val leaves = report.spinal.toplevel.io.flatten
    assert(ports.size == leaves.size)
    assert(ports.map(p => (p.rtl, p.tpe, p.isInput)).toSet ==
      leaves.map(b => (b.getName(), HwType("UInt", b.getBitsWidth), b.isInput)).toSet)
    for (node <- Seq("MultiplexerUInt", "Operator.UInt.Add", "ResizeUInt"))
      assert(report.design.coverage.contains(node), node)
  }

  test("moving Translate just before PhaseNormalizeNodeInputs exposes the raw bias") {
    val error = intercept[TestFailedException](trace(moveEarly = true))
    assert(error.message.contains(missingResize))
  }
}
