package spinallean

import java.io.File
import java.nio.file.Files

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._
import spinallean.SpinalLean._

/** Proofs about generated sequential models for all states and inputs, and the matching negative cases. */
class SequentialProofSpec extends AnyFunSuite {
  import SequentialDesigns._

  /** Counts to 12 instead of 9. */
  class LongCounter extends Counter { setDefinitionName("Counter"); override def limit: UInt = U(12, 4 bits) }

  private def generate[T <: Component](name: String)(gen: => T): LeanReport[T] = TestRun.sync(name).generateLeanWithVerilog(gen)

  private def lean(r: LeanReport[_ <: Component], text: String): ProcessCapture.Proof = {
    val dir = Equivalence.compileLean(r)
    Equivalence.write(new File(dir, "Proof.lean"),
      s"import ${r.lean.getName.stripSuffix(".lean")}\nopen ${r.design.top.module.namespace}\n$text")
    ProcessCapture(dir)
  }

  /** Requires a clean run and only the approved axioms. */
  private def proves(r: LeanReport[_ <: Component], theorems: Seq[String], text: String): Unit = {
    val result = lean(r, text + theorems.map(t => s"#print axioms $t\n").mkString)
    assert(result.success, result)
    val lines = result.reports
    assert(lines.size == theorems.size, result)
    for ((line, t) <- lines.zip(theorems)) {
      val allowed = Set("propext", "Classical.choice", "Quot.sound")
      assert(line.startsWith(s"'$t' "), line)
      val used = line.stripPrefix(s"'$t' ") match {
        case "does not depend on any axioms" => Set[String]()
        case x =>
          assert(x.startsWith("depends on axioms: [") && x.endsWith("]"), line)
          x.stripPrefix("depends on axioms: [").stripSuffix("]").split(", ").toSet
      }
      assert(used.subsetOf(allowed), line)
    }
  }

  private def counterProof(r: LeanReport[_ <: Component]): String = {
    val nodes = r.design.top.signals.filterNot(_.isRegister).filter(_.rtl != "last").map("Node." + _.lean)
    s"""theorem reset (s : State) (i : Inputs) (h : i.reset = true) : (next s i).count = 0 := by
       |  simp [next, step, Next.count, h]
       |theorem hold (s : State) (i : Inputs) (r : i.reset = false) (u : i.up = false) : (next s i).count = s.count := by
       |  simp [next, step, Next.count, r, u]
       |theorem keeps (s : State) (i : Inputs) (h : s.count ≤ 9) : (next s i).count ≤ 9 := by
       |  simp only [next, step, Next.count${nodes.map(", " + _).mkString}]
       |  generalize s.count = c at *
       |  generalize i.up = u
       |  generalize i.reset = r
       |  revert c u r
       |  decide
       |/-- For every initial state and input sequence, a reset at edge `k` bounds every later state. -/
       |theorem bounded (s : State) (i : Nat → Inputs) (k : Nat) (h : (i k).reset = true) (n : Nat) :
       |    (stateAt s i (k + 1 + n)).count ≤ 9 := by
       |  induction n with
       |  | zero => show (next (stateAt s i k) (i k)).count ≤ 9; rw [reset _ _ h]; decide
       |  | succ n ih => exact keeps _ _ ih
       |""".stripMargin
  }

  test("a counter invariant holds by induction after a reset, and only after a reset") {
    proves(generate("proof-counter")(new Counter),
      Seq("reset", "hold", "bounded", "unreset", "reached", "before_edge"),
      counterProof(generate("proof-counter-names")(new Counter)) +
        """/-- The model assumes no initial value. Without the reset the invariant is false. -/
          |theorem unreset : ¬ ∀ (s : State) (i : Nat → Inputs) (n : Nat), (stateAt s i n).count ≤ 9 := by
          |  intro h
          |  exact absurd (h { count := 12 } (fun _ => { reset := false, up := false }) 1) (by decide)
          |/-- The bound is reached, so the invariant is not vacuous. -/
          |theorem reached (s : State) : (stateAt s (fun n => { reset := n == 0, up := true }) 10).count = 9 := by
          |  cases s with | _ c => revert c; decide
          |/-- The output at the reset edge still shows the old state. -/
          |theorem before_edge (s : State) (i : Nat → Inputs) : (observe s i 0).count = s.count := rfl
          |""".stripMargin)
  }

  test("the invariant proof fails for a counter that wraps too late, and the RTL shows the defect") {
    val r = generate("proof-counter-defect")(new LongCounter)
    val result = lean(r, counterProof(r) + "#print axioms reset\n")
    assert(result.failsAt("  decide") { msg =>
      msg.startsWith("Tactic `decide` proved that the proposition\n") && msg.endsWith("\nis false")
    }, result)
    assert(result.reports == Seq("'reset' depends on axioms: [propext, Classical.choice, Quot.sound]"), result)
    // Reset once from an invalid state and then count.
    val m = r.design.top.module
    def input(reset: Int, up: Int) = m.inputs.map(p => BigInt(if (p.rtl == "reset") reset else up))
    val trace = SequentialEquivalence.Trace(Seq(15), input(1, 0) +: Seq.fill(12)(input(0, 1)))
    def counts(r: LeanReport[_ <: Component]) = SequentialEquivalence.runVerilator(r, Seq(trace)).map(_.last.toInt)
    assert(counts(r) == (0 to 12))
    assert(counts(generate("proof-counter-correct")(new Counter)) == (0 to 9) ++ (0 to 2))
  }

  test("registers exchange values in one step and a missing reset value changes nothing") {
    proves(generate("proof-exchange")(new Exchange), Seq("exchange", "twice", "no_reset_value"),
      """theorem exchange (s : State) (i : Inputs) (r : i.reset = false) (l : i.load = false) : next s i = { x := s.y, y := s.x } := by
        |  simp [next, step, Next.x, Next.y, r, l]
        |theorem twice (s : State) (i : Nat → Inputs) (r : ∀ n, (i n).reset = false) (l : ∀ n, (i n).load = false) : stateAt s i 2 = s := by
        |  show next (next s (i 0)) (i 1) = s
        |  rw [exchange _ _ (r 1) (l 1), exchange _ _ (r 0) (l 0)]
        |theorem no_reset_value (s : State) (i : Inputs) : (next s i).y = s.x := by simp [next, step, Next.y]
        |""".stripMargin)
  }

  test("the enable has priority over the reset") {
    val r = generate("proof-controlled")(new Controlled(HIGH, HIGH))
    val Seq(q, n) = Seq("area_r", "area_n").map(x => r.design.top.module.registers.find(_.rtl == x).get)
    assert(q.reset.contains(Control("rst", true)) && n.reset.isEmpty && Seq(q, n).forall(_.enable.contains(Control("en", true))))
    proves(r, Seq("disabled", "reset", "data"),
      """theorem disabled (s : State) (i : Inputs) (e : i.en = false) : next s i = s := by
        |  simp [next, step, Next.area_r, Next.area_n, e]
        |theorem reset (s : State) (i : Inputs) (e : i.en = true) (r : i.rst = true) : next s i = { area_r := 5, area_n := i.a } := by
        |  simp [next, step, Next.area_r, Next.area_n, e, r]
        |theorem data (s : State) (i : Inputs) (e : i.en = true) (r : i.rst = false) : next s i = { area_r := s.area_r + i.a, area_n := i.a } := by
        |  simp [next, step, Next.area_r, Next.area_n, e, r]
        |""".stripMargin)
  }

  private def detects(name: String, change: (String, String))(gen: => Component): Unit = test(s"detects a Lean model with $name") {
    val r = generate("tampered-" + name.replace(' ', '-'))(gen)
    val text = TestRun.text(r.lean)
    val wrong = text.replaceFirst(change._1, change._2)
    assert(wrong != text)
    Files.write(r.lean.toPath, wrong.getBytes("UTF-8"))
    assert(SequentialEquivalence.check(r, 1).nonEmpty)
  }

  detects("sequential instead of simultaneous update", """x := (Next\.x [^,]*), y := Next\.y s'\.x""" -> "x := $1, y := Next.y ($1)")(new Exchange)
  detects("an output from after the edge", """count := (Next\.count [^}]*) \},\n    out := \{ count := s'\.count""" -> "count := $1 },\n    out := { count := $1")(new Counter)
  detects("a reset that ignores the enable", """(?s)if en then\n(\s+)if rst then(.*?)else\n\s+area_r""" -> "if en || rst then\n$1if rst then$2else\n    area_r")(new Controlled(HIGH, HIGH))
  detects("a wrong reset value", "0x3#5" -> "0x2#5")(new Exchange)
}
