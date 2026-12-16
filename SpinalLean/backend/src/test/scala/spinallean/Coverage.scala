package spinallean

import scala.collection.immutable.TreeMap

/** Keep hits private until every registered comparison has passed. */
private[spinallean] final class Coverage(fixtures: Seq[String]) {
  private val expected = fixtures.toSet
  require(expected.nonEmpty && expected.size == fixtures.size, "expected distinct fixture names")

  private var verified = Map.empty[String, Map[String, Int]]

  def compare(name: String, hits: => Map[String, Int])(check: => Seq[_]): Unit = {
    require(expected(name), s"unregistered fixture $name")
    require(!verified.contains(name), s"duplicate comparison for $name")
    val bad = check
    require(bad.isEmpty, s"$name mismatch count ${bad.size}, first ${bad.head}")
    verified += name -> hits
  }

  def totals: TreeMap[String, Int] = {
    val missing = (expected -- verified.keySet).toSeq.sorted
    require(missing.isEmpty, s"missing successful comparisons for ${missing.mkString(", ")}")
    verified.valuesIterator.flatten.foldLeft(TreeMap.empty[String, Int]) {
      case (sum, (id, count)) => sum.updated(id, sum.getOrElse(id, 0) + count)
    }
  }
}
