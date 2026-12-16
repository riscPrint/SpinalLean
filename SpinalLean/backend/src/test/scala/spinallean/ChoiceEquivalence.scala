package spinallean

/** Compare complete traces for one fixed input schedule. Each position in the
  * sequences denotes the same initial state and fresh choices on both sides.
  * A different witness for each cycle cannot justify a single trace. */
private[spinallean] object ChoiceEquivalence {
  type Row = Seq[BigInt]
  type Trace = Seq[Row]

  def permitted(domain: Seq[Trace], trace: Trace): Boolean =
    domain.contains(trace)

  def check(expected: Seq[Trace], observed: Seq[Trace]): Unit = {
    require(expected.nonEmpty, "empty witness domain")
    require(observed.nonEmpty, "empty observed relation")
    val possible = expected.toSet
    val actual = observed.toSet
    require(actual.subsetOf(possible), s"impossible trace: ${(actual -- possible).head}")
    require(possible.subsetOf(actual), s"missing trace: ${(possible -- actual).head}")
    require(expected.size == observed.size, "wrong witness count")
    val mismatch = expected.indices.find(i => expected(i) != observed(i))
    require(mismatch.isEmpty, s"wrong trace for witness ${mismatch.get}")
  }
}
