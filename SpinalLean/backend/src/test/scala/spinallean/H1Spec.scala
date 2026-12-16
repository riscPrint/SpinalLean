package spinal.core.internals.lean {
  import spinal.core._
  import spinal.core.internals._

  /** Inspect the same checked nodes as Translate, without changing the emitter. */
  object H1Probe {
    def inspect[T <: Component](config: SpinalConfig)(gen: => T)
                               (check: (T, Component => Map[BaseType, Set[BaseType]]) => Unit): Unit = {
      var inspected = false
      config.phasesInserters += { phases =>
        val provenance = new Provenance(8)
        phases.insert(phases.indexWhere(_.isInstanceOf[PhaseCreateComponent]) + 1, provenance.RecordExpressions)
        phases.insert(0, provenance.Install)
        phases.insert(phases.indexWhere(_.isInstanceOf[PhaseVerilog]), new PhaseMisc {
          override def impl(pc: PhaseContext): Unit = {
            val clocking = new Clocking(pc.topLevel, provenance)
            check(pc.topLevel.asInstanceOf[T], c => Dependencies.perOutput(c, clocking, provenance))
            inspected = true
          }
        })
      }
      config.generateVerilog(gen)
      require(inspected, "the H1 probe did not run")
    }
  }
}

package spinallean {
  import org.scalatest.exceptions.TestFailedException
  import org.scalatest.funsuite.AnyFunSuite
  import spinal.core._
  import spinal.core.internals.lean.H1Probe

  class H1Spec extends AnyFunSuite {
    private class Child extends Component {
      val data, bias = in Bits (4 bits)
      val take = in Bool()
      val mode, index = in UInt (2 bits)
      val direct, delayed = out Bits (4 bits)
      val shared = ~bias
      direct := shared
      when(take) {
        switch(mode) {
          is(1) { direct(index) := data(0) }
        }
      }
      delayed := RegNext(data) ^ shared
    }

    private class Parent(returnDirect: Boolean) extends Component {
      val bias = in Bits (4 bits)
      val take = in Bool()
      val mode, index = in UInt (2 bits)
      val result = out Bits (4 bits)
      val child = new Child
      child.bias := bias
      child.take := take
      child.mode := mode
      child.index := index
      child.data := (if (returnDirect) child.direct else child.delayed)
      result := child.direct
    }

    test("shared wire, nested controls and indexed write retain only pre-edge input paths") {
      H1Probe.inspect(TestRun.sync("h1-feedback"))(new Parent(returnDirect = false)) { (top, analyze) =>
        val c = top.child
        val table = analyze(c)
        assert(table == Map(
          c.direct -> Set[BaseType](c.bias, c.take, c.mode, c.index, c.data),
          c.delayed -> Set[BaseType](c.bias)))
        // Returning delayed to data is safe. Returning direct to data would close a loop.
        assert(!table(c.delayed).contains(c.data))
        def checkFeedback(edges: Map[BaseType, Set[BaseType]]): Unit =
          if (!edges(c.direct).contains(c.data)) fail("missed combinational feedback from direct to data")
        checkFeedback(table)
        val cut = table.updated(c.direct, table(c.direct) - c.data)
        val error = intercept[TestFailedException](checkFeedback(cut))
        assert(error.getMessage.contains("missed combinational feedback from direct to data"))
        info(error.getMessage)
        val crossing = intercept[UnsupportedDesignException](analyze(top))
        assert(crossing.problems.head.construct == "hierarchy violation")
      }
    }

    test("SpinalHDL rejects the direct return path before translation") {
      val error = intercept[SpinalExit] {
        TestRun.sync("h1-loop").generateVerilog(new Parent(returnDirect = true))
      }
      assert(error.getMessage.contains("COMBINATORIAL LOOP"))
      assert(error.getMessage.contains("PhaseCheckCombinationalLoops"))
    }

    test("suppressing the compiler loop diagnostic cannot hide an active read cycle") {
      H1Probe.inspect(TestRun.config("h1-suppressed-loop"))(new Component {
        val q = out(Bool()).addTag(noCombinatorialLoopCheck)
        q := !q
      }) { (top, analyze) =>
        val error = intercept[UnsupportedDesignException](analyze(top))
        assert(error.problems.map(_.construct) == List("combinational feedback"))
        assert(error.problems.head.detail == "cycle through q")
      }
    }

    test("a registered output and a literal have no current input reads") {
      H1Probe.inspect(TestRun.sync("h1-leaves"))(new Component {
        val data = in Bool()
        val saved = out(Reg(Bool()))
        val fixed = out Bool()
        saved := data
        fixed := True
      }) { (top, analyze) =>
        val table = analyze(top)
        assert(table.size == 2 && table.values.forall(_.isEmpty))
      }
    }

    test("a wire with latch checks disabled cannot be assumed combinational") {
      H1Probe.inspect(TestRun.config("h1-latch"))(new Component {
        val take, data = in Bool()
        val q = out(Bool()).addTag(noLatchCheck)
        when(take) { q := data }
      }) { (top, analyze) =>
        val error = intercept[UnsupportedDesignException](analyze(top))
        assert(error.problems.map(_.construct) == List("noLatchCheck"))
      }
    }

    test("an unknown expression cannot silently cut a path") {
      H1Probe.inspect(TestRun.config("h1-unknown"))(new Component {
        val a, b = in UInt (4 bits)
        val q = out UInt (4 bits)
        q := a / b
      }) { (top, analyze) =>
        val error = intercept[UnsupportedDesignException](analyze(top))
        assert(error.problems.map(_.construct) == List("Operator.UInt.Div"))
        assert(error.problems.head.source.exists(_.file == "H1Spec.scala"))
      }
    }
  }
}
