package spinallean

import java.io.File

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._

import scala.util.Try

private object NamesSpec {
  private def byte(k: Int) = U(k, 8 bits)

  class WordOutputs(words: Seq[String]) extends Component {
    val d = in UInt (8 bits)
    val ports = words.map(w => out(UInt(8 bits)).setName(w))
    for ((p, k) <- ports.zipWithIndex) p := d + byte(k)
  }
  class WordInputs(words: Seq[String]) extends Component {
    val ports = words.map(w => in(UInt(8 bits)).setName(w))
    val results = words.indices.map(k => out(UInt(8 bits)).setName(s"r$k"))
    for ((r, k) <- results.zipWithIndex) r := ports(k) + byte(k)
  }
  /** Each word names an output field, a local value and an input field. */
  class Words(words: Seq[String]) extends Component {
    val d = in UInt (8 bits)
    val producer = new WordOutputs(words)
    val consumer = new WordInputs(words)
    producer.d := d
    for ((w, k) <- words.zipWithIndex) {
      val local = UInt(8 bits).setName(w)
      local := producer.ports(k) ^ 0x55
      consumer.ports(k) := local
      out(UInt(8 bits)).setName(s"o$k") := consumer.results(k)
    }
  }
  def wordTable(n: Int): Seq[Seq[BigInt]] =
    (0 until 256).map(d => (0 until n).map(k => BigInt(((((d + k) & 255) ^ 0x55) + k) & 255)))

  class Block(k: Int) extends Component {
    val p = in(UInt(8 bits)).setName("_x")
    val q = in(UInt(8 bits)).setName("x")
    val y = out UInt (8 bits)
    y := (p + byte(k)) ^ q
  }
  /** RTL name and the Lean name after escaping, in allocation order. */
  val locals = Seq(
    "_a" -> "a", "a" -> "a_1", "a_1" -> "a_1_1", "__a" -> "a_2", "a$b" -> "a_b", "a_b" -> "a_b_1",
    "_1x" -> "s1x", "s1x" -> "s1x_1", "_" -> "s", "s" -> "s_1", "_def" -> "def_1", "def_1" -> "def_1_1", "def" -> "def_2",
    "u" -> "u_1", "u_x" -> "u_x_1", "u_x_1" -> "u_x_1_1", "u_y" -> "u_y_1")
  val blocks = Seq(("_u", "u", "_Cell", "Cell"), ("other", "other", "Cell", "Cell_1"), ("theorem", "theorem_1", "BitVec", "BitVec_1"))
  class Collisions extends Component {
    val d = in UInt (8 bits)
    for (((name, _, definition, _), k) <- blocks.zipWithIndex) {
      val b = new Block(k + 1).setName(name)
      b.setDefinitionName(definition)
      b.p := d
      b.q := ~d
      out(UInt(8 bits)).setName(s"block$k") := b.y
    }
    for (((name, _), k) <- locals.zipWithIndex) {
      val local = UInt(8 bits).setName(name)
      local := d + byte(k)
      out(UInt(8 bits)).setName(s"o$k") := local
    }
  }
  val collisionTable: Seq[Seq[BigInt]] = (0 until 256).map { d =>
    blocks.indices.map(k => BigInt(((d + k + 1) & 255) ^ (255 - d))) ++ locals.indices.map(k => BigInt((d + k) & 255))
  }

  /** Registers named after the definitions of a sequential module. */
  class NamedState(words: Seq[String]) extends Component {
    val d = in UInt (4 bits)
    for ((w, k) <- words.zipWithIndex) {
      val r = Reg(UInt(4 bits)).setName(w)
      r := r + d + U(k + 1, 4 bits)
      out(UInt(4 bits)).setName(s"q$k") := r
    }
  }
  class SequentialNames extends Component {
    val d = in UInt (4 bits)
    val first = new NamedState(Seq("State", "Step", "stateAt", "observe")).setName("stateAt")
    val second = new NamedState(Seq("step")).setName("Step")
    for (c <- Seq(first, second)) c.d := d
    val local = UInt(4 bits).setName("observe")
    local := d + 1
    val result = out UInt (4 bits)
    result := local
  }

  /** Each input has the name of a generated local without its prime. */
  class Capture extends Component {
    val sel, s, t, u = in UInt (2 bits)
    val a, v = in Bits (2 bits)
    val picked = out UInt (2 bits)
    val patched = out Bits (2 bits)
    picked := Vec(s, t, u)(sel)
    patched := a
    patched(0) := v(0)
  }

  /** Words that the text of every module uses. */
  val generated = Seq("true", "false", "Bool", "BitVec", "Inputs", "Outputs", "Node", "eval", "SpinalLean", "ofBool", "replicate",
    "mk", "rec", "recOn", "casesOn", "noConfusion", "noConfusionType", "ctorIdx")

  /** Lean keywords that are also HDL keywords. SpinalHDL refuses them as explicit names, so they never reach the emitter. */
  val hdlKeywords = Set("Type", "attribute", "break", "class", "continue", "do", "else", "end", "export", "extends", "for", "if",
    "import", "in", "include", "instance", "local", "matches", "open", "protected", "repeat", "return", "then", "until",
    "variable", "while", "with")

  final case class Name(component: String, kind: String, rtl: String, lean: String)

  /** The keyword tokens that a file without imports sees, read from the pinned Lean and not from the emitter. */
  private[spinallean] lazy val keywords: Seq[String] = {
    val dir = new File(TestRun.config("ir5-keywords").targetDirectory)
    Equivalence.write(new File(dir, "Keywords.lean"),
      """import Lean
        |open Lean
        |def main : IO Unit := do
        |  initSearchPath (← findSysroot)
        |  unsafe enableInitializersExecution
        |  let env ← importModules #[{ module := `Init }] {} (loadExts := true)
        |  for k in (Parser.getTokenTable env).values do
        |    if k.any Char.isAlpha && k.all (fun c => c.isAlphanum || c == '_') then IO.println k
        |""".stripMargin)
    val found = Equivalence.run(Seq("lean", "--run", "Keywords.lean"), dir).linesIterator.toList.sorted
    require(Set("def", "theorem", "fun", "let", "match", "Type", "Prop", "end").subsetOf(found.toSet))
    found
  }
}

/** Lean names stay valid, distinct and stable, and generated locals never capture an input. */
class NamesSpec extends AnyFunSuite {
  import NamesSpec._
  import scala.concurrent.{Await, ExecutionContext, Future}
  import scala.concurrent.duration.Duration

  private val parallel = !sys.env.get("SBT_TEST_PARALLEL").exists(v => v == "0" || v.equalsIgnoreCase("false"))
  private def parForeach[A](items: Seq[A])(f: A => Unit): Unit = {
    if (!parallel || items.size <= 1) items.foreach(f)
    else {
      implicit val ec: ExecutionContext = ExecutionContext.global
      Await.result(Future.traverse(items)(a => Future(f(a))), Duration.Inf)
    }
  }

  private def generate(name: String)(gen: => Component) = SpinalLean.generate(TestRun.sync(name))(gen)

  private def names(r: LeanReport[_ <: Component]): Seq[Name] = r.design.components.flatMap { c =>
    val path = c.component.getPath()
    val own = c.module.inputs.map(p => Name(path, "input", p.rtl, p.lean)) ++
      c.signals.map(s => Name(path, s.instance.fold("signal")("input of " + _), s.rtl, s.lean)) ++
      c.instances.map(i => Name(path, "instance", i.rtl, i.lean))
    assert(own.map(_.lean).distinct.size == own.size, s"$path reuses a Lean name")
    for (n <- own) assert(n.lean.matches("[A-Za-z][A-Za-z0-9_]*"), n)
    own :+ Name(path, "namespace", c.component.definitionName, c.module.namespace)
  }

  private def checkTable(r: LeanReport[_ <: Component], table: Seq[Seq[BigInt]], rtl: Boolean = true): Unit = {
    val vs = Equivalence.vectors(r.design.top.module.inputs, seed = 0)
    assert(vs == table.indices.map(n => Seq(BigInt(n))))
    if (rtl && parallel) {
      implicit val ec: ExecutionContext = ExecutionContext.global
      val lf = Future(Equivalence.runLean(r, vs))
      val rf = Future(Equivalence.runVerilator(r, vs))
      assert(Await.result(lf, Duration.Inf) == table)
      assert(Await.result(rf, Duration.Inf) == table)
    } else {
      assert(Equivalence.runLean(r, vs) == table)
      if (rtl) assert(Equivalence.runVerilator(r, vs) == table)
    }
  }

  /** Each word keeps its RTL spelling and gets a suffix in Lean. */
  private def checkWords(r: LeanReport[_ <: Component], words: Seq[String]): Unit = {
    val top = r.design.top
    val expected = words.map(w => w -> s"${w}_1")
    val List(producer, consumer) = List("producer", "consumer").map(n => top.instances.find(_.rtl == n).get.module)
    for (ps <- Seq(producer.outputs, consumer.inputs)) assert(ps.map(p => p.rtl -> p.lean) == expected)
    assert(top.signals.filter(s => s.instance.isEmpty && words.contains(s.rtl)).map(s => s.rtl -> s.lean) == expected)
  }

  private def covered: Seq[String] = keywords.filterNot(w => hdlKeywords(w)) ++ generated

  /** Each word adds three nested lets to the top `eval`. One module for all words exceeds Lean's default `maxRecDepth` of 512. */
  private def groups(words: Seq[String]): Seq[Seq[String]] = words.grouped(60).toList

  test("every covered Lean keyword and generated word is safe as a field and as a local") {
    assert(hdlKeywords.subsetOf(keywords.toSet))
    // Verilator reads SystemVerilog, where `let` is a keyword that SpinalHDL does not refuse. Check it without RTL.
    val words = covered.filterNot(_ == "let")
    assert((generated ++ Seq("def", "theorem", "fun", "match", "at", "from", "have", "where")).forall(words.contains))
    val jobs: Seq[() => Unit] = groups(words).zipWithIndex.map { case (group, n) =>
      () => {
        val r = generate(s"ir5-words-$n")(new Words(group))
        checkWords(r, group)
        checkTable(r, wordTable(group.size))
      }
    } :+ (() => {
      val let = generate("ir5-let")(new Words(Seq("let")))
      checkWords(let, Seq("let"))
      checkTable(let, wordTable(1), rtl = false)
    })
    parForeach(jobs)(_())
    info(s"${words.size} words with RTL and `let` without RTL")
  }

  test("SpinalHDL refuses the Lean keywords that are HDL keywords") {
    val error = intercept[SpinalExit](generate("ir5-hdl")(new Words(hdlKeywords.toSeq.sorted))).getMessage
    for (w <- hdlKeywords) assert(error.contains(s"Reserved name $w is not free for (toplevel/producer/$w "), w)
  }

  test("RTL names that collide after escaping keep distinct Lean names and values") {
    val r = generate("ir5-collisions")(new Collisions)
    val top = r.design.top
    val found = names(r)
    assert(top.signals.filter(s => s.instance.isEmpty && locals.exists(_._1 == s.rtl)).map(s => s.rtl -> s.lean) == locals)
    assert(top.instances.map(i => (i.rtl, i.lean, i.module.namespace)) ==
      blocks.map { case (rtl, lean, _, namespace) => (rtl, lean, s"SpinalLean.Generated.$namespace") })
    assert(top.signals.filter(_.instance.contains("_u")).map(s => s.rtl -> s.lean) == Seq("_x" -> "u__x", "x" -> "u_x"))
    assert(top.instances.forall(_.module.inputs.map(p => p.rtl -> p.lean) == Seq("_x" -> "x", "x" -> "x_1")))
    assert(found.count(_.kind == "namespace") == 4)
    checkTable(r, collisionTable)
  }

  test("registers and instances can use the names of sequential definitions") {
    val r = generate("ir5-sequential")(new SequentialNames)
    names(r)
    val top = r.design.top
    assert(top.instances.map(i => i.rtl -> i.lean) == Seq("stateAt" -> "stateAt_1", "Step" -> "Step_1"))
    assert(top.instances.map(_.module.registers.map(_.lean)) ==
      Seq(Seq("State_1", "Step_1", "stateAt_1", "observe_1"), Seq("step_1")))
    assert(top.signals.exists(s => s.rtl == "observe" && s.lean == "observe_1"))
    assert(SequentialEquivalence.check(r, seed = 5).isEmpty)
  }

  test("a second elaboration gives the same names and files") {
    val words = covered
    val specs: Seq[(String, () => Component)] = groups(words).zipWithIndex.map { case (group, k) =>
      s"words-$k" -> (() => new Words(group))
    } ++ Seq(
      "collisions" -> (() => new Collisions),
      "sequential" -> (() => new SequentialNames))
    parForeach(specs) { case (tag, mk) =>
      val List(a, b) = List(1, 2).map(n => generate(s"ir5-twice-$tag-$n")(mk()))
      assert(a.design ne b.design)
      assert(names(a).nonEmpty && names(a) == names(b))
      for (file <- Seq[LeanReport[_ <: Component] => File](_.lean, _.rtl, _.manifest))
        assert(TestRun.text(file(a)) == TestRun.text(file(b)))
      parForeach(Seq(a, b))(Equivalence.compileLean(_))
    }
  }

  test("a generated let without its prime captures an input and the comparison finds it") {
    val r = generate("ir5-capture")(new Capture)
    val m = r.design.top.module
    assert(m.inputs.map(p => p.rtl -> p.lean) == Seq("sel", "s", "t", "u", "a", "v").map(n => n -> n))
    assert(m.outputs.map(_.rtl) == Seq("picked", "patched"))
    val vs = Equivalence.vectors(m.inputs, seed = 0)
    assert(vs.distinct.size == 4096)
    def table(captureS: Boolean, captureV: Boolean): Seq[Seq[BigInt]] = vs.map { case Seq(sel, s, t, u, a, v) =>
      val first = if (captureS) sel else s
      Seq(if (sel == 0) first else if (sel == 1) t else u, (a & 2) | ((if (captureV) a else v) & 1))
    }
    val good = table(captureS = false, captureV = false)
    val text = TestRun.text(r.lean)
    val mutantChecks: Seq[() => Unit] = Seq(("s", true, false, 768), ("v", false, true, 2048)).map {
      case (local, s, v, count) =>
        () => {
          assert(text.split(s"let $local' ", -1).length == 2, text)
          val mdir = new File(r.lean.getParentFile, s"mutant-$local")
          val mutant = new File(mdir, s"Capture_$local.lean")
          Equivalence.write(mutant, text.replace(s"$local'", local))
          val faulty = Equivalence.runLean(r.copy(lean = mutant), vs)
          assert(faulty == table(s, v))
          val wrong = faulty.zip(good).count { case (x, y) => x != y }
          assert(wrong == count)
          info(s"let $local captures input $local: $wrong of ${vs.size} vectors differ")
        }
    }
    parForeach(
      Seq(
        () => assert(Equivalence.runLean(r, vs) == good),
        () => assert(Equivalence.runVerilator(r, vs) == good)
      ) ++ mutantChecks
    )(_())
  }
}
