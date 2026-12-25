package spinallean

import scala.collection.immutable.TreeMap

/** Keep hits private until every registered comparison has passed. */
private[spinallean] final class Coverage(fixtures: Seq[String]) {
  private val expected = fixtures.toSet
  require(expected.nonEmpty && expected.size == fixtures.size, "expected distinct fixture names")

  private var verified = Map.empty[String, Map[String, Int]]

  def compare(name: String, hits: => Map[String, Int])(check: => Seq[_]): Unit = {
    require(expected(name), s"unregistered fixture $name")
    synchronized {
      require(!verified.contains(name), s"duplicate comparison for $name")
    }
    val bad = check
    require(bad.isEmpty, s"$name mismatch count ${bad.size}, first ${bad.head}")
    val recorded = hits
    synchronized {
      require(!verified.contains(name), s"duplicate comparison for $name")
      verified += name -> recorded
    }
  }

  def totals: TreeMap[String, Int] = {
    val snapshot = synchronized(verified)
    val missing = (expected -- snapshot.keySet).toSeq.sorted
    require(missing.isEmpty, s"missing successful comparisons for ${missing.mkString(", ")}")
    snapshot.valuesIterator.flatten.foldLeft(TreeMap.empty[String, Int]) {
      case (sum, (id, count)) => sum.updated(id, sum.getOrElse(id, 0) + count)
    }
  }
}
