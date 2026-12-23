package spinal.core.internals.lean

import spinal.core._
import spinal.core.internals._

import scala.collection.mutable
import scala.collection.mutable.ArrayBuffer

/** Translates the checked netlist into Lean before any RTL printing.
  *
  * Each driven signal becomes a small function of the signals it reads (`Node.<signal>`). `eval`
  * composes them with `let`. A proof can unfold the nodes it needs and leave the others opaque.
  *
  * A component with registers gets a `State` and a `step` function instead. Each register becomes a
  * function (`Next.<register>`) of the values before the clock edge. */
private[lean] final class Translator(root: String, provenance: Provenance) {
  private val problems = ArrayBuffer[Unsupported]()
  private val coverage = mutable.TreeMap[String, Int]()
  private val byBody = mutable.HashMap[Translator.Key, LeanModule]()
  private val modules = ArrayBuffer[LeanModule]()
  private val components = new java.util.IdentityHashMap[Component, NativeSnapshot.Entry]()
  private val namespaces = new LeanNames

  private var clocking: Clocking = null

  def snapshot(top: Component): NativeSnapshot = {
    clocking = new Clocking(top, provenance)
    problems ++= clocking.problems
    val entries = List.newBuilder[NativeSnapshot.Entry]
    val paths = mutable.HashSet[String]()
    def walk(c: Component): Unit = {
      c.children.foreach(walk)
      val entry = new One(c).result()
      val segment = if (c eq top) entry.definition else c.getName()
      if (segment.isEmpty || segment.contains("/") || !paths.add(entry.path) || components.containsKey(c))
        problems += Unsupported("ambiguous component path", entry.path, "expected a unique path with nonempty segments", entry.source)
      components.put(c, entry)
      entries += entry
    }
    walk(top)
    if (problems.nonEmpty) throw new UnsupportedDesignException(problems.distinct.toList)
    val ordered = entries.result()
    new NativeSnapshot(LeanDesign(modules.toList, ordered.map(_.elaborated), coverage.toMap), ordered)
  }

  private def use(id: String): Unit = coverage(id) = coverage.getOrElse(id, 0) + 1

  private final class One(c: Component) {
    private val sequential = clocking.isStateful(c)
    private val names = new LeanNames(if (sequential) LeanNames.sequential else Set.empty)
    private val path = Clocking.pathOf(c)

    private def reject(construct: String, detail: String, source: Seq[SourceFrame]): Unit =
      problems += Unsupported(construct, path, detail, source)

    private def typeOf(bt: BaseType): HwType = {
      def vector(kind: String): HwType = {
        val w = bt.getBitsWidth
        if (w == 0) reject("zero-width signal", bt.getName(), provenance.of(bt))
        HwType(kind, w)
      }
      bt.getTypeObject match {
        case TypeBool => HwType("Bool", 1)
        case TypeBits => vector("Bits")
        case TypeUInt => vector("UInt")
        case TypeSInt => vector("SInt")
        case _ =>
          reject(Support.idOf(bt.getClass), s"signal ${bt.getName()} has no bit-vector type", provenance.of(bt))
          HwType("Bits", 1)
      }
    }

    /** The ports with a value in the model. The clock has none. */
    private def portsOf(x: Component): List[BaseType] = x.getOrdredNodeIo.filterNot(clocking.isClock).toList

    private def port(bt: BaseType): Port = {
      if (bt.isInOut || bt.isAnalog) reject("inout", bt.getName(), provenance.of(bt))
      Port(bt.getName(), names(bt.getName()), typeOf(bt), bt.isInput, provenance.of(bt))
    }

    private val io = portsOf(c).map(bt => bt -> port(bt))
    private val inputs = mutable.LinkedHashMap[BaseType, Port]() ++ io.filter(_._1.isInput)
    private val outputs = mutable.LinkedHashMap[BaseType, Port]() ++ io.filterNot(_._1.isInput)
    private val instances: Map[Component, Instance] =
      c.children.map(k => k -> Instance(k.getName(), names(k.getName()), components.get(k).module)).toMap

    /** Signals this component drives: its own non-input signals and its children's inputs. */
    private val driven = mutable.LinkedHashMap[BaseType, (String, HwType)]()
    private val childOutputs = mutable.LinkedHashMap[BaseType, (String, HwType, String)]()
    private val drivers = mutable.LinkedHashMap[BaseType, ArrayBuffer[AssignmentStatement]]()

    private def collect(): Unit = {
      for ((bt, p) <- outputs) driven(bt) = (p.lean, p.tpe)
      for (child <- c.children; NativeSnapshot.Pin(bt, p) <- components.get(child).ports) {
        val name = names(instances(child).lean + "_" + p.rtl)
        if (bt.isInput) driven(bt) = (name, p.tpe)
        else childOutputs(bt) = (name, p.tpe, s"${instances(child).lean}${if (clocking.isStateful(child)) ".out" else ""}.${p.lean}")
      }
      c match {
        case bb: BlackBox => reject("BlackBox", bb.definitionName, provenance.of(bb))
        case _            =>
      }
      c.dslBody.walkStatements {
        case bt: BaseType if clocking.isClock(bt)                         =>
        case s: AssignmentStatement if clocking.isClock(s.finalTarget) => // `Clocking` checked this connection
        case bt: BaseType =>
          if (bt.isAnalog) reject("analog signal", bt.getName(), provenance.of(bt))
          if (!inputs.contains(bt) && !driven.contains(bt)) driven(bt) = (names(bt.getName()), typeOf(bt))
        case s: AssignmentStatement => gate(s, s); drivers.getOrElseUpdate(s.finalTarget, ArrayBuffer()) += s
        case s: TreeStatement       => gate(s, s)
        case s => reject(Support.idOf(s.getClass), "statement", provenance.of(s))
      }
    }

    private def gate(node: AnyRef, at: Statement): Boolean = {
      val id = Support.idOf(node.getClass)
      val ok = Support.constructs(id)
      if (ok) use(id)
      else reject(id, "no exact Lean meaning is defined", node match {
        case e: Expression => provenance.of(e, at)
        case _             => provenance.of(at)
      })
      ok
    }

    // ---- expressions ----

    /** Translates the expressions of one signal and records what they read. */
    private final class Reader(val target: BaseType) {
      val reads = mutable.LinkedHashSet[BaseType]()
      val locations = mutable.LinkedHashSet[SourceFrame]()

      private def ref(bt: BaseType, at: Statement): String = {
        if (clocking.isClock(bt)) { reject("clock used as data", bt.getName(), provenance.of(at)); return "false" }
        val name = inputs.get(bt).map(_.lean).orElse(driven.get(bt).map(_._1)).orElse(childOutputs.get(bt).map(_._1))
        if (name.isEmpty) reject("hierarchy violation", s"${bt.getName()} is not visible here", provenance.of(at))
        else reads += bt
        name.getOrElse("false")
      }

      private def width(e: Expression): Int = e match {
        case w: WidthProvider => w.getWidth
        case _                => 1
      }

      def literal(value: BigInt, width: Int): String =
        s"0x${(value & ((BigInt(1) << width) - 1)).toString(16)}#$width"

      def apply(e: Expression, at: Statement): String = e match {
        case bt: BaseType => ref(bt, at)
        case _ =>
          locations ++= provenance.of(e, at).headOption
          if (gate(e, at)) supported(e, at) else "false"
      }

      private def supported(e: Expression, at: Statement): String = {
        def go(x: Expression) = apply(x, at)
        /** An operand in front of `.method`. Lean reads `0x1#4.f` as a malformed number. */
        def on(x: Expression) = { val t = go(x); if (t.head.isDigit) s"($t)" else t }
        def w = width(e)
        def refuse(construct: String, detail: String): String = { reject(construct, detail, provenance.of(e, at)); "false" }
        def sameWidth(result: Boolean, es: Expression*): Unit = {
          val ws = es.map(width) ++ (if (result) Seq(w) else Nil)
          if (ws.distinct.size != 1) refuse("width mismatch", s"${Support.idOf(e.getClass)} has widths ${ws.mkString(", ")}")
        }
        def binary(op: String)(b: BinaryOperator): String = { sameWidth(true, b.left, b.right); s"(${go(b.left)} $op ${go(b.right)})" }
        def equality(op: String)(b: BinaryOperator): String = { sameWidth(false, b.left, b.right); s"(${go(b.left)} $op ${go(b.right)})" }
        def compare(fn: String)(b: BinaryOperator): String = { sameWidth(false, b.left, b.right); s"(${on(b.left)}.$fn ${go(b.right)})" }
        def inRange(index: Expression, extra: Int, size: Int): Boolean = {
          val ok = (BigInt(1) << width(index)) - 1 + extra <= size
          if (!ok) refuse("out-of-range index", s"a ${width(index)}-bit index can exceed $size bits, which Verilog leaves unspecified")
          ok
        }
        if (e.isInstanceOf[WidthProvider] && w <= 0) return refuse("zero-width expression", Support.idOf(e.getClass))
        Translator.illegalVerilog(e) match {
          case Some(detail) => return refuse(Translator.illegal, detail)
          case None         =>
        }

        e match {
          case l: BoolLiteral => l.value.toString
          case l: BitVectorLiteral =>
            if (l.hasPoison()) refuse("poison literal", "don't-care bits have no single value") else literal(l.value, l.getWidth)

          case o: Operator.Bool.And      => binary("&&")(o)
          case o: Operator.Bool.Or       => binary("||")(o)
          case o: Operator.Bool.Xor      => binary("^^")(o)
          case o: Operator.Bool.Equal    => equality("==")(o)
          case o: Operator.Bool.NotEqual => equality("!=")(o)
          case o: Operator.Bool.Not      => s"(!${go(o.source)})"
          case o: Operator.Bool.Repeat   => s"(if ${go(o.source)} then ${literal(-1, w)} else ${literal(0, w)})"

          case o: Operator.BitVector.And      => binary("&&&")(o)
          case o: Operator.BitVector.Or       => binary("|||")(o)
          case o: Operator.BitVector.Xor      => binary("^^^")(o)
          case o: Operator.BitVector.Add      => binary("+")(o)
          case o: Operator.BitVector.Sub      => binary("-")(o)
          case o: Operator.BitVector.Equal    => equality("==")(o)
          case o: Operator.BitVector.NotEqual => equality("!=")(o)
          case o: Operator.Bits.Not           => s"(~~~${go(o.source)})"
          case o: Operator.UInt.Not           => s"(~~~${go(o.source)})"
          case o: Operator.SInt.Not           => s"(~~~${go(o.source)})"
          case o: Operator.SInt.Minus         => s"(-${go(o.source)})"
          case o: Operator.UInt.Mul           => s"(${on(o.left)}.setWidth $w * ${on(o.right)}.setWidth $w)"
          case o: Operator.SInt.Mul           => s"(${on(o.left)}.signExtend $w * ${on(o.right)}.signExtend $w)"
          case o: Operator.UInt.Smaller        => compare("ult")(o)
          case o: Operator.UInt.SmallerOrEqual => compare("ule")(o)
          case o: Operator.SInt.Smaller        => compare("slt")(o)
          case o: Operator.SInt.SmallerOrEqual => compare("sle")(o)
          case o: Operator.Bits.Cat            => s"(${go(o.left)} ++ ${go(o.right)} : BitVec $w)"
          case o: Operator.BitVector.Repeat    => s"(BitVec.replicate ${o.count} ${go(o.source)} : BitVec $w)"

          case o: Operator.BitVector.ShiftRightByInt => s"(${on(o.source)}.extractLsb' ${o.shift} $w)"
          case o: Operator.BitVector.ShiftLeftByInt  => s"(${go(o.source)} ++ 0x0#${o.shift} : BitVec $w)"
          case o: Operator.SInt.ShiftRightByUInt     => s"(${on(o.left)}.sshiftRight' ${go(o.right)})"
          case o: Operator.BitVector.ShiftRightByUInt => s"(${go(o.left)} >>> ${go(o.right)})"
          case o: Operator.SInt.ShiftLeftByUInt       => s"(${on(o.left)}.signExtend $w <<< ${go(o.right)})"
          case o: Operator.BitVector.ShiftLeftByUInt  => s"(${on(o.left)}.setWidth $w <<< ${go(o.right)})"
          case o: Operator.SInt.ShiftRightByIntFixedWidth      => s"(${on(o.source)}.sshiftRight ${o.shift})"
          case o: Operator.BitVector.ShiftRightByIntFixedWidth => s"(${go(o.source)} >>> ${o.shift})"
          case o: Operator.BitVector.ShiftLeftByIntFixedWidth  => s"(${go(o.source)} <<< ${o.shift})"
          case o: Operator.BitVector.ShiftLeftByUIntFixedWidth => s"(${go(o.left)} <<< ${go(o.right)})"

          case o: Operator.BitVector.orR  => s"(${go(o.source)} != 0x0#${width(o.source)})"
          case o: Operator.BitVector.andR => s"(${go(o.source)} == ${literal(-1, width(o.source))})"
          case o: Operator.BitVector.xorR =>
            (0 until width(o.source)).map(n => s"x'.getLsbD $n").mkString(s"(let x' := ${go(o.source)}; ", " ^^ ", ")")

          case o: CastBoolToBits           => s"(BitVec.ofBool ${go(o.input)})"
          case o: CastBitVectorToBitVector => sameWidth(true, o.input); go(o.input)
          case o: ResizeSInt if o.size > o.input.getWidth => s"(${on(o.input)}.signExtend ${o.size})"
          case o: Resize                                  => s"(${on(o.input)}.setWidth ${o.size})"

          case o: BinaryMultiplexer =>
            sameWidth(true, o.whenTrue, o.whenFalse)
            s"(if ${go(o.cond)} then ${go(o.whenTrue)} else ${go(o.whenFalse)})"
          case o: Multiplexer =>
            // The emitted case statement uses the last input for every remaining select value.
            sameWidth(true, o.inputs.toSeq: _*)
            val sw = o.select.getWidth
            if (o.inputs.isEmpty || BigInt(o.inputs.size) > (BigInt(1) << sw)) refuse("unreachable mux input", s"$sw-bit select, ${o.inputs.size} inputs")
            else {
              val arms = o.inputs.init.zipWithIndex.map { case (x, n) => s"if s' == ${literal(n, sw)} then ${go(x)} else " }
              arms.mkString(s"(let s' := ${go(o.select)}; ", "", s"${go(o.inputs.last)})")
            }

          case o: BitVectorBitAccessFixed    => s"(${on(o.source)}.getLsbD ${o.bitId})"
          case o: BitVectorRangedAccessFixed => s"(${on(o.source)}.extractLsb' ${o.lo} $w)"
          case o: BitVectorBitAccessFloating =>
            if (inRange(o.bitId, 1, width(o.source))) s"((${go(o.source)} >>> ${go(o.bitId)}).getLsbD 0)" else "false"
          case o: BitVectorRangedAccessFloating =>
            if (inRange(o.offset, o.size, width(o.source))) s"((${go(o.source)} >>> ${go(o.offset)}).extractLsb' 0 ${o.size})" else "false"

          case _ => refuse(Support.idOf(e.getClass), "listed as supported but not translated") // keeps the list honest
        }
      }

      // ---- statements ----

      private val (targetName, tpe) = driven(target)
      private val full = (BigInt(1) << tpe.width) - 1
      /** The scope that declares the signal. A signal declared inside a `when` is complete if it is
        * assigned there, and Verilog prints its driver without the surrounding condition. */
      private val rootScope = target.rootScopeStatement
      private val relevant = mutable.HashMap[ScopeStatement, mutable.LinkedHashSet[Statement]]()

      /** Selects the assignments that `mask` and `block` see. */
      private def select(assignments: Iterable[AssignmentStatement]): Unit = {
        relevant.clear()
        for (s <- assignments) {
          var child: Statement = s
          while (child != null) {
            val scope = child.parentScope
            val added = relevant.getOrElseUpdate(scope, mutable.LinkedHashSet()).add(child)
            child = if (added && scope != rootScope) scope.parentStatement else null
          }
        }
      }

      private def bits(hi: Int, lo: Int): BigInt = ((BigInt(1) << (hi - lo + 1)) - 1) << lo
      private def statementsOf(scope: ScopeStatement): Seq[Statement] =
        if (scope == null) Nil else relevant.get(scope).map(_.toList).getOrElse(Nil)

      /** Bits that a scope assigns on every path through it. */
      private def mask(scope: ScopeStatement): BigInt = statementsOf(scope).foldLeft(BigInt(0))((m, s) => m | mask(s))
      private def mask(s: Statement): BigInt = s match {
        case a: AssignmentStatement => a.target match {
          case _: BaseType              => full
          case t: BitAssignmentFixed    => bits(t.bitId, t.bitId)
          case t: RangedAssignmentFixed => bits(t.hi, t.lo)
          case _                        => 0
        }
        case w: WhenStatement   => mask(w.whenTrue) & mask(w.whenFalse)
        case x: SwitchStatement => x.elements.map(el => mask(el.scopeStatement)).foldLeft(mask(x.defaultScope))(_ & _)
        case _                  => 0
      }

      private def assigned(a: AssignmentStatement): String = {
        val value = apply(a.source, a)
        val sourceWidth = width(a.source)
        val targetWidth = a.target match { case t: WidthProvider => t.getWidth; case _ => 1 }
        if (sourceWidth != targetWidth)
          reject("width mismatch", s"${target.getName()} assigns $sourceWidth bits to $targetWidth", provenance.of(a))
        def insert(lo: Int, size: Int, bits: String): String = {
          val above = tpe.width - lo - size
          val parts = (if (above > 0) Seq(s"v'.extractLsb' ${lo + size} $above") else Nil) ++ Seq(bits) ++
            (if (lo > 0) Seq(s"v'.extractLsb' 0 $lo") else Nil)
          if (parts.size == 1) bits else parts.mkString("(", " ++ ", s" : BitVec ${tpe.width})")
        }
        def insertAt(index: Expression, size: Int, text: String): String = {
          val bits = if (text.head.isDigit) s"($text)" else text
          if ((BigInt(1) << width(index)) - 1 + size > tpe.width) {
            reject("out-of-range index", s"a ${width(index)}-bit index can exceed the ${tpe.width} bits of ${target.getName()}", provenance.of(a))
            return "false"
          }
          val at = apply(index, a)
          s"((v' &&& ~~~(${literal(bits_(size), tpe.width)} <<< $at)) ||| ($bits.setWidth ${tpe.width} <<< $at))"
        }
        a.target match {
          case _: BaseType => value
          case t if !gate(t, a) => "false"
          case t: BitAssignmentFixed       => insert(t.bitId, 1, s"(BitVec.ofBool $value)")
          case t: RangedAssignmentFixed    => insert(t.lo, t.getWidth, value)
          case t: BitAssignmentFloating    => insertAt(t.bitId, 1, s"(BitVec.ofBool $value)")
          case t: RangedAssignmentFloating => insertAt(t.offset, t.bitCount, value)
        }
      }
      private def bits_(size: Int): BigInt = (BigInt(1) << size) - 1

      private def switchCondition(x: SwitchStatement, element: SwitchStatementElement): String = {
        // Same choice as the Verilog printer: literal and masked keys become case labels.
        val pure = x.elements.forall(_.keys.forall {
          case k: SwitchStatementKeyBool => k.key != null
          case _: Literal                => true
          case _                         => false
        })
        element.keys.map {
          case k: SwitchStatementKeyBool =>
            gate(k, x)
            if (!pure) apply(k.cond, x)
            else {
              val w = k.key.width
              if (w != width(x.value)) reject("width mismatch", "masked switch key", provenance.of(x))
              s"((${apply(x.value, x)} &&& ${literal(k.key.careAbout, w)}) == ${literal(k.key.value & k.key.careAbout, w)})"
            }
          case k =>
            if (width(k) != width(x.value)) reject("width mismatch", "switch key", provenance.of(x))
            s"(${apply(x.value, x)} == ${apply(k, x)})"
        }.mkString(" || ")
      }

      /** Without a default, SpinalHDL omits the label of an element that does not assign this signal.
        * A value that matches it then reaches a later overlapping label, unlike in the source. */
      private def checkOmittedLabels(x: SwitchStatement): Unit = if (x.defaultScope == null) {
        def keys(el: SwitchStatementElement): Seq[(BigInt, BigInt)] = el.keys.toList.collect {
          case k: SwitchStatementKeyBool if k.key != null => (k.key.value, k.key.careAbout)
          case l: Literal                                 => (l.getValue(), BigInt(-1))
        }
        val elements = x.elements.toList
        for ((first, n) <- elements.zipWithIndex if statementsOf(first.scopeStatement).isEmpty;
             later <- elements.drop(n + 1) if statementsOf(later.scopeStatement).nonEmpty;
             (v, vCare) <- keys(first); (w, wCare) <- keys(later) if ((v ^ w) & vCare & wCare) == 0)
          reject("overlapping switch keys", s"SpinalHDL omits a label that ${target.getName()} needs. Add a default.", provenance.of(x))
      }

      /** The value of the signal after `scope`. `v'` is its value so far, if `defined`. A register
        * starts with its value before the edge. Reads never see `v'`, so every read is simultaneous. */
      private def block(scope: ScopeStatement, defined: Boolean, indent: String): String = {
        val statements = statementsOf(scope)
        if (statements.isEmpty) return indent + (if (defined || !target.isReg) "v'" else ref(target, target))
        val out = new StringBuilder
        var known = defined
        if (!known && mask(statements.head) != full) {
          // For other signals every path overwrites these bits, so the value chosen here never escapes.
          val start = if (target.isReg) ref(target, target) else if (tpe.spinal == "Bool") "false" else literal(0, tpe.width)
          out ++= s"${indent}let v' : ${tpe.lean} := $start\n"
          known = true
        }
        for ((s, n) <- statements.zipWithIndex) {
          val last = n == statements.size - 1
          val inner = if (last) indent else indent + "  "
          val text = s match {
            case a: AssignmentStatement => inner + assigned(a)
            case w: WhenStatement =>
              s"${inner}if ${apply(w.cond, w)} then\n${block(w.whenTrue, known, inner + "  ")}\n${inner}else\n${block(w.whenFalse, known, inner + "  ")}"
            case x: SwitchStatement =>
              checkOmittedLabels(x)
              val arms = x.elements.map(el => s"if ${switchCondition(x, el)} then\n${block(el.scopeStatement, known, inner + "  ")}\n${inner}else")
              if (arms.isEmpty) block(x.defaultScope, known, inner)
              else arms.mkString(inner, " ", "\n") + block(x.defaultScope, known, inner + "  ")
            case _ => inner + "v'" // already rejected in collect()
          }
          out ++= (if (last) text
            else s"${indent}let v' : ${tpe.lean} :=" + (if (s.isInstanceOf[AssignmentStatement]) " " + text.trim else "\n" + text) + "\n")
          known = true
        }
        out.result()
      }

      /** The register value after the edge, in the order that SpinalHDL prints: enable, reset, data. */
      def register(): (Node, Register) = {
        use("Register")
        val cd = target.clockDomain
        val (inits, data) = drivers.getOrElse(target, ArrayBuffer()).toList.partition(_.isInstanceOf[InitAssignmentStatement])
        def control(signal: Bool, active: Polarity, construct: String): Option[(String, Control)] = {
          use(construct)
          c.pulledDataCache.get(signal).collect { case pin: BaseType =>
            val name = if (pin.component eq c) pin.getName() else pin.component.getName() + "." + pin.getName()
            (if (active == HIGH) ref(pin, target) else s"(!${ref(pin, target)})", Control(name, active == HIGH))
          }.orElse { reject("hierarchy violation", s"$construct of ${target.getName()} is not visible here", provenance.of(target)); None }
        }
        val enable = if (cd.hasClockEnableSignal) control(cd.clockEnable, cd.config.clockEnableActiveLevel, "ClockEnable") else None
        val reset = if (cd.hasResetSignal && inits.nonEmpty) control(cd.reset, cd.config.resetActiveLevel, "SynchronousReset") else None

        def branch(assignments: Seq[AssignmentStatement], indent: String): String = { select(assignments); block(rootScope, defined = false, indent) }
        def edge(indent: String): String = reset.fold(branch(data, indent)) { case (active, _) =>
          s"${indent}if $active then\n${branch(inits, indent + "  ")}\n${indent}else\n${branch(data, indent + "  ")}"
        }
        val text = enable.fold(edge("  ")) { case (active, _) => s"  if $active then\n${edge("    ")}\n  else\n    ${ref(target, target)}" }
        (Node(target, targetName, tpe, text, reads.toList, locations.toList),
          Register(target.getName(), targetName, tpe, reset.map(_._2), enable.map(_._2)))
      }

      def definition(): Node = {
        select(drivers(target))
        val text = if (mask(rootScope) == full) block(rootScope, defined = false, "  ") else {
          reject("incomplete assignment", s"${target.getName()} keeps an old value on some path (latch)", provenance.of(target))
          "  false"
        }
        Node(target, targetName, tpe, text, reads.toList, locations.toList)
      }
    }

    private case class Node(target: BaseType, name: String, tpe: HwType, body: String, reads: Seq[BaseType], locations: Seq[SourceFrame])

    private def typeFor(bt: BaseType): (String, String) =
      inputs.get(bt).map(p => (p.lean, p.tpe.lean))
        .orElse(driven.get(bt).map { case (n, t) => (n, t.lean) })
        .getOrElse { val (n, t, _) = childOutputs(bt); (n, t.lean) }

    /** A register of this component. Its value is available before any logic is evaluated. */
    private def isState(bt: BaseType): Boolean = bt.isReg && driven.contains(bt)

    private def argument(bt: BaseType): String =
      if (isState(bt)) "s'." + driven(bt)._1
      else inputs.get(bt).map("i'." + _.lean).orElse(driven.get(bt).map(_._1)).getOrElse(childOutputs(bt)._3)

    /** Orders nodes and instances so that each follows everything it reads. */
    private def schedule(nodes: Seq[Node]): Seq[Either[Node, Component]] = {
      val items: Seq[Either[Node, Component]] = nodes.map(Left(_)) ++ c.children.map(Right(_))
      val indexOf: Map[AnyRef, Int] = items.zipWithIndex.map {
        case (Left(n), k)  => (n.target: AnyRef) -> k
        case (Right(x), k) => (x: AnyRef) -> k
      }.toMap
      val needs: IndexedSeq[Seq[Int]] = items.map {
        case Left(n)  => n.reads.filterNot(bt => inputs.contains(bt) || isState(bt)).map(bt => indexOf(if (driven.contains(bt)) bt else bt.component)).distinct
        case Right(x) => x.getOrdredNodeIo.filter(bt => bt.isInput && indexOf.contains(bt)).map(indexOf(_))
      }.toIndexedSeq
      val users = needs.zipWithIndex.flatMap { case (ds, k) => ds.map(_ -> k) }.groupBy(_._1)
      val waiting = needs.map(_.size).toArray
      val ready = mutable.TreeSet[Int]() ++ waiting.indices.filter(waiting(_) == 0)
      val order = ArrayBuffer[Int]()
      while (ready.nonEmpty) {
        val k = ready.head
        ready -= k
        order += k
        for ((_, u) <- users.getOrElse(k, Nil)) { waiting(u) -= 1; if (waiting(u) == 0) ready += u }
      }
      if (order.size != items.size) {
        // Every stuck item reads another stuck item. Follow those reads until one repeats.
        val walk = ArrayBuffer(waiting.indices.find(waiting(_) > 0).get)
        while (walk.distinct.size == walk.size) walk += needs(walk.last).find(waiting(_) > 0).get
        val cycle = walk.drop(walk.indexOf(walk.last)).map(items(_))
        val label = cycle.map { case Left(n) => n.target.getName(); case Right(x) => x.getName() }.mkString(" <- ")
        val at = cycle.collectFirst { case Left(n) => drivers(n.target).head: ContextUser }.getOrElse(c)
        reject("combinational feedback", s"whole-signal dependency cycle $label", provenance.of(at))
      }
      order.map(items(_)).toList
    }

    def result(): NativeSnapshot.Entry = {
      collect()
      val registers = ArrayBuffer[Register]()
      val nodes = driven.keys.toList.flatMap { bt =>
        if (bt.isReg) { val (n, r) = new Reader(bt).register(); registers += r; Some(n) }
        else if (drivers.contains(bt)) Some(new Reader(bt).definition())
        else { reject("undriven signal", bt.getName(), provenance.of(bt)); None }
      }
      for ((bt, ss) <- drivers if !driven.contains(bt)) reject("hierarchy violation", s"assigns ${bt.getName()}", provenance.of(ss.head))
      val order = if (nodes.size == driven.size) schedule(nodes.filterNot(_.target.isReg)) else Nil
      checkUnreadConditions()

      def at(frames: Seq[SourceFrame]): String = frames.headOption.fold("")(f => s" $f")
      val text = new StringBuilder // `--@` marks provenance comments, which do not take part in sharing
      def structure(name: String, ports: Iterable[Port]): Unit = {
        text ++= s"structure $name where\n"
        for (p <- ports) text ++= s"--@  /-- `${p.rtl}` : ${p.tpe.spinal}(${p.tpe.width})${at(p.source)} -/\n  ${p.lean} : ${p.tpe.lean}\n"
        text ++= "\n"
      }
      structure("Inputs", inputs.values)
      structure("Outputs", outputs.values)
      val stateful = c.children.filter(clocking.isStateful).map(instances).toList
      if (sequential) {
        text ++= "/-- Register values between two clock edges. No value is assumed at power-on. -/\nstructure State where\n"
        for (n <- nodes if n.target.isReg)
          text ++= s"--@  /-- `${n.target.getName()}` : ${n.tpe.spinal}(${n.tpe.width})${at(provenance.of(n.target))} -/\n  ${n.name} : ${n.tpe.lean}\n"
        for (i <- stateful) text ++= s"  ${i.lean} : ${i.module.namespace}.State\n"
        text ++= "\nstructure Step where\n  next : State\n  out : Outputs\n\n"
      }
      for (n <- nodes) {
        val params = n.reads.map(typeFor).map { case (p, t) => s" ($p : $t)" }.mkString
        text ++= s"--@/-- `${n.target.getName()}` : ${n.tpe.spinal}(${n.tpe.width})${at(provenance.of(n.target))} -/\n"
        text ++= s"def ${if (n.target.isReg) "Next" else "Node"}.${n.name}$params : ${n.tpe.lean} :=\n${n.body}\n\n"
      }
      text ++= (if (sequential) "/-- One rising clock edge. `out` is the settled output just before the edge. -/\ndef step (s' : State) (i' : Inputs) : Step :=\n"
        else "def eval (i' : Inputs) : Outputs :=\n")
      order.foreach {
        case Left(n) =>
          text ++= s"  let ${n.name} : ${n.tpe.lean} := Node.${n.name}${n.reads.map(" " + argument(_)).mkString}\n"
        case Right(k) =>
          use("ComponentInstance")
          val inst = instances(k)
          if (clocking.isStateful(k)) use("StatefulInstance")
          val fields = components.get(k).inputs.map(pin => s"${pin.port.lean} := ${driven(pin.node)._1}")
          val call = if (clocking.isStateful(k)) s"step s'.${inst.lean}" else "eval"
          text ++= s"  let ${inst.lean} := ${inst.module.namespace}.$call ${fields.mkString("{ ", ", ", " }")}\n"
      }
      def record(fields: Iterable[String]): String = fields.mkString("{ ", ", ", " }")
      val out = record(outputs.map { case (bt, p) => s"${p.lean} := ${if (isState(bt)) argument(bt) else p.lean}" })
      if (!sequential) text ++= s"  $out\n"
      else {
        val next = nodes.filter(_.target.isReg).map(n => s"${n.name} := Next.${n.name}${n.reads.map(" " + argument(_)).mkString}") ++
          stateful.map(i => s"${i.lean} := ${i.lean}.next")
        text ++= s"  { next := ${record(next)},\n    out := $out }\n" + Translator.sequential
      }

      // Freeze local metadata before interning. Only code and its namespace may come from a sibling.
      val definition = c.definitionName
      val className = c.getClass.getName
      val source = provenance.of(c)
      val ports = io.map { case (bt, p) => NativeSnapshot.Pin(bt, p) }
      // A child can receive one top clock on several pins. Keep every pin for
      // the printer join, while v1 and the sharing key keep their single clock.
      val clocks = c.getOrdredNodeIo.filter(clocking.isClock).toList.map { bt =>
        NativeSnapshot.Clock(bt, bt.getName(), provenance.of(bt))
      }
      val regs = registers.toList
      val bindings = c.children.map(instances).toList
      val signals = nodes.map(n => Signal(n.target.getName(), n.name, n.tpe, provenance.of(n.target),
        drivers.getOrElse(n.target, ArrayBuffer()).map(provenance.of(_)).toList,
        n.locations, instances.get(n.target.component).map(_.rtl), n.target.isReg))

      val lines = text.result().linesIterator.toList
      val key = Translator.Key(ports.map(_.port.copy(source = Nil)), clocking.clockOf(c).map(_.getName()), regs,
        stateful.map(_.rtl), lines.filterNot(_.startsWith("--@")))
      val module = byBody.getOrElseUpdate(key, {
        val m = new LeanModule(s"$root.${namespaces(definition)}", lines.map(_.stripPrefix("--@")).mkString("", "\n", "\n"),
          inputs.values.toList, outputs.values.toList, regs, stateful, key.clock)
        modules += m
        m
      })
      NativeSnapshot.Entry(Elaborated(c, module, signals, bindings), path, definition, className, source,
        ports, clocks, regs, stateful)
    }

    /** A `when` condition or `switch` subject that no translated signal reads changes no output. SpinalHDL
      * removes a statement with an empty body before this phase. A statement that survives is still printed,
      * so its constructs must be supported and its RTL must be legal. A value check that only concerns an
      * unspecified value, such as an index that can exceed the vector, does not apply: that value reaches no
      * output. A condition that a signal reads gets every check in `Reader`, and `distinct` merges the duplicate. */
    private def checkUnreadConditions(): Unit = c.dslBody.walkStatements {
      case s: TreeStatement => s.walkExpression {
        case _: BaseType => ()
        case e =>
          val id = Support.idOf(e.getClass)
          if (!Support.constructs(id)) reject(id, "no exact Lean meaning is defined", provenance.of(e, s))
          else Translator.illegalVerilog(e).foreach(detail => reject(Translator.illegal, detail, provenance.of(e, s)))
      }
      case _ =>
    }
  }
}

private object Translator {
  private final case class Key(ports: List[Port], clock: Option[String], registers: List[Register],
                               stateful: List[String], body: List[String])

  val illegal = "illegal Verilog"

  /** The detail of an expression for which SpinalHDL prints Verilog that tools refuse, wherever it occurs. */
  def illegalVerilog(e: Expression): Option[String] = e match {
    case o: Operator.SInt.ShiftLeftByUInt if o.left.isInstanceOf[Literal] =>
      Some("SpinalHDL prints a bit select of a literal for SInt literal << UInt. Assign the literal to a signal first.")
    case _ => None
  }

  /** The fixed part of a sequential module. It states which cycle each value belongs to. */
  val sequential: String =
    """
      |/-- The settled outputs just before the edge. -/
      |def eval (s' : State) (i' : Inputs) : Outputs := (step s' i').out
      |
      |/-- The registers just after the edge. -/
      |def next (s' : State) (i' : Inputs) : State := (step s' i').next
      |
      |/-- The registers just before edge `n`, from any state `s'` before edge 0. `i' n` is the input at edge `n`. -/
      |def stateAt (s' : State) (i' : Nat → Inputs) : Nat → State
      |  | 0 => s'
      |  | n + 1 => next (stateAt s' i' n) (i' n)
      |
      |/-- The settled outputs just before edge `n`. -/
      |def observe (s' : State) (i' : Nat → Inputs) (n : Nat) : Outputs := eval (stateAt s' i' n) (i' n)
      |""".stripMargin
}
