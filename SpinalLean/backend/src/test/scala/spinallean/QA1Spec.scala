package spinallean

import org.scalatest.funsuite.AnyFunSuite

class QA1Spec extends AnyFunSuite {
  private val original = Map("BoolLiteral" -> 2, "WhenStatement" -> 1)
  private val extra = Map("BoolLiteral" -> 3, "Register" -> 1)

  test("a registered fixture adds its hits once after comparison") {
    val coverage = new Coverage(Seq("original", "extra"))
    coverage.compare("original", original)(Nil)
    coverage.compare("extra", extra)(Nil)
    assert(coverage.totals == Map("BoolLiteral" -> 5, "WhenStatement" -> 1, "Register" -> 1))
    val duplicate = intercept[IllegalArgumentException](coverage.compare("extra", extra)(Nil))
    assert(duplicate.getMessage.contains("duplicate comparison for extra"))
    val unknown = intercept[IllegalArgumentException](coverage.compare("unknown", extra)(Nil))
    assert(unknown.getMessage.contains("unregistered fixture unknown"))
    assert(coverage.totals("BoolLiteral") == 5)
  }

  test("an omitted fixture blocks totals even when its constructs were covered") {
    val coverage = new Coverage(Seq("original", "extra"))
    coverage.compare("original", original ++ extra)(Nil)
    val missing = intercept[IllegalArgumentException](coverage.totals)
    assert(missing.getMessage.contains("missing successful comparisons for extra"))
  }

  test("a mismatch cannot supply hits or satisfy the registry") {
    val coverage = new Coverage(Seq("original", "extra"))
    coverage.compare("original", original)(Nil)
    val mismatch = Equivalence.Mismatch(Map.empty, "q", 0, 1)
    val failed = intercept[IllegalArgumentException] {
      coverage.compare("extra", fail("read hits from a failed comparison"))(Seq(mismatch))
    }
    assert(failed.getMessage.contains(s"extra mismatch count 1, first $mismatch"))
    val missing = intercept[IllegalArgumentException](coverage.totals)
    assert(missing.getMessage.contains("missing successful comparisons for extra"))
  }
}
