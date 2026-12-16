package spinal.core.internals.lean

/** A construct the backend has no exact Lean meaning for. */
final case class Unsupported(construct: String, where: String, detail: String, source: Seq[SourceFrame]) {
  override def toString: String =
    s"$construct in $where: $detail" + source.headOption.fold(" (no source location)")(f => s" at $f")
}

/** Generation stopped. No Lean model and no RTL were written. */
class UnsupportedDesignException(val problems: Seq[Unsupported])
  extends RuntimeException(problems.mkString(s"SpinalLean: ${problems.size} unsupported construct(s)\n  ", "\n  ", ""))

/** The complete construct list: M1 and the sequential slice. The translator rejects every other compiler class by name, so a
  * new or subclassed SpinalHDL operator can never be translated by accident. */
object Support {
  private def vector(tpe: String, shared: String*): Set[String] = (Seq(
    "And", "Or", "Xor", "Not", "Equal", "NotEqual", "Repeat",
    "ShiftRightByInt", "ShiftLeftByInt", "ShiftRightByUInt", "ShiftLeftByUInt",
    "ShiftRightByIntFixedWidth", "ShiftLeftByIntFixedWidth", "ShiftLeftByUIntFixedWidth") ++ shared)
    .map(op => s"Operator.$tpe.$op").toSet

  private val arithmetic = Seq("Add", "Sub", "Mul", "Smaller", "SmallerOrEqual")

  private def perType(suffixes: String*): Set[String] =
    (for (t <- Seq("Bits", "UInt", "SInt"); s <- suffixes) yield t + s).toSet

  val expressions: Set[String] =
    Set("BoolLiteral", "BitsLiteral", "UIntLiteral", "SIntLiteral") ++
      Set("And", "Or", "Xor", "Not", "Equal", "NotEqual", "Repeat").map("Operator.Bool." + _) ++
      vector("Bits", "Cat") ++ vector("UInt", arithmetic: _*) ++ vector("SInt", "Minus" +: arithmetic: _*) ++
      Set("orR", "andR", "xorR").map("Operator.BitVector." + _) ++
      Set("CastSIntToBits", "CastUIntToBits", "CastBitsToUInt", "CastSIntToUInt", "CastBitsToSInt", "CastUIntToSInt", "CastBoolToBits") ++
      Set("ResizeBits", "ResizeUInt", "ResizeSInt") ++
      Set("Bool", "Bits", "UInt", "SInt").flatMap(t => Set(s"BinaryMultiplexer$t", s"Multiplexer$t")) ++
      perType("BitAccessFixed", "BitAccessFloating", "RangedAccessFixed", "RangedAccessFloating")

  val statements: Set[String] = Set(
    "DataAssignmentStatement", "BitAssignmentFixed", "RangedAssignmentFixed", "BitAssignmentFloating", "RangedAssignmentFloating",
    "WhenStatement", "SwitchStatement", "SwitchStatementKeyBool", "ComponentInstance")

  /** [[Clocking]] accepts the clock of each register. `InitAssignmentStatement` gives a reset value. */
  val sequential: Set[String] = Set("Register", "InitAssignmentStatement", "SynchronousReset", "ClockEnable", "StatefulInstance")

  val constructs: Set[String] = expressions ++ statements ++ sequential

  /** `spinal.core.internals.Operator$UInt$Add` -> `Operator.UInt.Add`. Other classes keep their full name. */
  def idOf(cls: Class[_]): String =
    cls.getName.stripPrefix("spinal.core.internals.").replaceAll("\\$+", ".").stripSuffix(".")
}
