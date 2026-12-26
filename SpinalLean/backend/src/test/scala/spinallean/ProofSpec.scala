package spinallean

import java.io.File
import java.nio.file.Files

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._
import spinallean.SpinalLean._

/** Shows that the generated model supports proofs over all operands. The right-hand sides are local
  * formulas, so this says nothing about an ISA. */
class ProofSpec extends AnyFunSuite {
  class SignBugAlu extends Designs.AluShapes { override def high(sign: Bool): Bits = B(0, 32 bits) }

  private def prove(name: String)(gen: => Component): ProcessCapture.Proof = {
    val r = TestRun.config(name).generateLeanWithVerilog(gen)
    val dir = Equivalence.compileLean(r)
    val model = r.design.top.module.namespace
    val word = r.design.top.signals.find(_.rtl.startsWith("when_")).get.lean
    Files.write(new File(dir, "Proof.lean").toPath,
      s"""import ${r.lean.getName.stripSuffix(".lean")}
         |open $model
         |def out (fn : BitVec 5) (dw : BitVec 1) (a b : BitVec 64) : BitVec 64 :=
         |  (eval { fn := fn, dw := dw, in1 := a, in2 := b }).o
         |theorem add (a b : BitVec 64) : out 0 1 a b = a + b := by
         |  simp [out, eval, Node.o, Node.result, Node.sum, Node.in2Inv, Node.isSub, Node.$word]
         |theorem word (s : BitVec 64) : ((if s.getLsbD 31 then 0xffffffff#32 else 0x0#32) ++ s.extractLsb' 0 32 : BitVec 64)
         |    = (s.setWidth 32).signExtend 64 := by
         |  have ones : (0xffffffff#32) = BitVec.allOnes 32 := rfl
         |  apply BitVec.eq_of_getLsbD_eq
         |  intro i hi
         |  rw [BitVec.getLsbD_append, BitVec.getLsbD_signExtend]
         |  by_cases k : i < 32
         |  · simp [k, hi]
         |  · have : i - 32 < 32 := by omega
         |    rw [ones]
         |    cases h : s[31] <;> simp [k, hi, h, this, BitVec.msb_eq_getLsbD_last, -BitVec.reduceAllOnes]
         |theorem addw (a b : BitVec 64) : out 0 0 a b = ((a + b).setWidth 32).signExtend 64 := by
         |  rw [← word]
         |  simp [out, eval, Node.o, Node.result, Node.sum, Node.in2Inv, Node.isSub, Node.$word]
         |#print axioms add
         |#print axioms addw
         |""".stripMargin.getBytes("UTF-8"))
    ProcessCapture(dir)
  }

  private val axioms = "depends on axioms: [propext, Classical.choice, Quot.sound]"
  private def expectedProofs(log: String): Boolean =
    log.linesIterator.toList == List(s"'add' $axioms", s"'addw' $axioms")

  test("add and sign-extended word add hold for all operands without extra axioms") {
    val result = prove("proof")(new Designs.AluShapes)
    assert(result.success && expectedProofs(result.reports.mkString("\n")), result)
  }

  test("an axiom report for another theorem or a duplicate cannot stand in for addw") {
    for (other <- Seq("other", "add", "Other.addw"))
      assert(!expectedProofs(s"'add' $axioms\n'$other' $axioms\n"))
  }

  test("a crash, duplicate error or failure in another theorem cannot replace the addw failure") {
    val error = ujson.Obj("severity" -> "error", "pos" -> ujson.Obj("line" -> 2), "data" -> "unsolved goals")
    val proof = ProcessCapture.Proof(1, Vector("theorem add ", "theorem addw "), Vector(error))
    def accepted(p: ProcessCapture.Proof) = p.failsAt("theorem addw ")(_ == "unsolved goals")
    assert(accepted(proof))
    assert(!accepted(proof.copy(code = 137)))
    assert(!accepted(proof.copy(messages = Vector(error, error))))
    assert(!accepted(proof.copy(source = proof.source.reverse)))
  }

  test("the word proof fails when the hardware extends with zeros") {
    val result = prove("proof-zero-extended")(new SignBugAlu)
    assert(result.failsAt("theorem addw ")(_.startsWith("unsolved goals\n")), result)
    assert(result.errors.head("kind").str == "Tactic.unsolvedGoals", result)
    assert(result.reports == Seq(s"'add' $axioms",
      "'addw' depends on axioms: [propext, sorryAx, Classical.choice, Quot.sound]"), result)
  }
}
