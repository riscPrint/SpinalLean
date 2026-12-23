package spinallean {
  import spinal.core._

  /** Audit SL-A6 fixtures. Keep them outside the compiler package so provenance includes their Scala frames. */
  object SLA6Fixtures {
    /** One child with two clock pins. Subclasses only change the order of the two registers. */
    abstract class Pins extends Component {
      val clkA, clkB = in Bool()
      val a = in Bits(2 bits)
      val p, q = out Bits(2 bits)
    }

    class ForwardPins extends Pins {
      val first = new ClockingArea(ClockDomain(clkA)) { val r = RegNext(a) }
      val second = new ClockingArea(ClockDomain(clkB)) { val r = RegNext(~a) }
      p := first.r
      q := second.r
    }

    class SwappedPins extends Pins {
      val second = new ClockingArea(ClockDomain(clkB)) { val r = RegNext(~a) }
      val first = new ClockingArea(ClockDomain(clkA)) { val r = RegNext(a) }
      p := first.r
      q := second.r
    }

    /** The control: one pin. */
    class OnePin extends Component {
      val clkA = in Bool()
      val a = in Bits(2 bits)
      val p = out Bits(2 bits)
      val first = new ClockingArea(ClockDomain(clkA)) { val r = RegNext(a) }
      p := first.r
    }

    class PinRoot(swapped: Boolean) extends Component {
      val clk = in Bool()
      val a = in Bits(2 bits)
      val p, q, s = out Bits(2 bits)
      val child: Pins = if (swapped) new SwappedPins else new ForwardPins
      val single = new OnePin
      child.clkA := clk
      child.clkB := clk
      single.clkA := clk
      child.a := a
      single.a := child.q
      p := child.p
      q := child.q
      s := single.p
    }

    class Inverter extends Component {
      val x = in Bits(2 bits)
      val y = out Bits(2 bits)
      y := ~x
    }

    // Each condition below guards only a named local signal that is declared and assigned inside it.
    // The local keeps the statement alive. No translated signal reads the condition itself.
    class LocalDiv extends Component {
      val a, b = in UInt(4 bits)
      val y = out UInt(4 bits)
      y := a
      when(a / b === 0) { val t = Bool().setName("t0"); t := True }
    }

    class LocalIndex extends Component {
      val a = in Bits(3 bits)
      val i = in UInt(2 bits)
      val y = out Bits(3 bits)
      y := a
      when(a(i)) { val t = Bool().setName("t0"); t := True }
    }

    class LocalShift extends Component {
      val u = in UInt(2 bits)
      val a = in Bits(4 bits)
      val y = out Bits(4 bits)
      y := a
      when((S(-3, 4 bits) << u) === 0) { val t = Bool().setName("t0"); t := True }
    }

    class SwitchShift extends Component {
      val u = in UInt(2 bits)
      val a = in Bits(4 bits)
      val y = out Bits(4 bits)
      y := a
      switch(S(-3, 4 bits) << u) { is(0) { val t = Bool().setName("t0"); t := True }; default { val v = Bool().setName("t1"); v := False } }
    }

    class SwitchIndex extends Component {
      val a = in Bits(3 bits)
      val i = in UInt(2 bits)
      val y = out Bits(3 bits)
      y := a
      switch(a(i)) { is(True) { val t = Bool().setName("t0"); t := True }; default { val v = Bool().setName("t1"); v := False } }
    }

    // Controls: the same conditions where an output reads them.
    class UsedShift extends Component {
      val u = in UInt(2 bits)
      val a = in Bits(4 bits)
      val y = out Bits(4 bits)
      y := a
      when((S(-3, 4 bits) << u) === 0) { y := 0 }
    }

    class UsedIndex extends Component {
      val a = in Bits(3 bits)
      val i = in UInt(2 bits)
      val y = out Bits(3 bits)
      y := a
      when(a(i)) { y := 0 }
    }

    // Control: an empty body. SpinalHDL removes the statement before translation.
    class EmptyDiv extends Component {
      val a, b = in UInt(4 bits)
      val y = out UInt(4 bits)
      y := a
      when(a / b === 0) {}
    }

    // Controls: empty bodies over the value-level constructs of the read path.
    class EmptyShift extends Component {
      val u = in UInt(2 bits)
      val a = in Bits(4 bits)
      val y = out Bits(4 bits)
      y := a
      when((S(-3, 4 bits) << u) === 0) {}
    }

    class EmptySwitchShift extends Component {
      val u = in UInt(2 bits)
      val a = in Bits(4 bits)
      val y = out Bits(4 bits)
      y := a
      switch(S(-3, 4 bits) << u) { is(0) {}; default {} }
    }

    class EmptySwitchIndex extends Component {
      val a = in Bits(3 bits)
      val i = in UInt(2 bits)
      val y = out Bits(3 bits)
      y := a
      switch(a(i)) { is(True) {} }
    }
  }

  class SLA6Spec extends spinal.core.internals.lean.SLA6Checks
}

package spinal.core.internals.lean {
  import java.io.File
  import java.nio.charset.StandardCharsets.UTF_8
  import java.nio.file.Files
  import java.util.UUID

  import org.scalatest.funsuite.AnyFunSuite
  import spinal.core._
  import spinal.core.internals._
  import spinallean.{Equivalence, SequentialEquivalence, TestRun}
  import spinallean.SLA6Fixtures._

  import scala.sys.process.{Process, ProcessLogger}
  import scala.util.Try

  abstract class SLA6Checks extends AnyFunSuite {
    private def say(s: String): Unit = println("SL-A6 " + s)
    private def read(f: File): String = new String(Files.readAllBytes(f.toPath), UTF_8)

    /** Runs a command. Each stream has its own synchronized log, so concurrent lines stay whole (SL-A5). */
    private def exec(cmd: Seq[String], dir: File): (Int, String, String) = {
      val (out, err) = (new StringBuffer, new StringBuffer)
      val code = Process(cmd, dir).!(ProcessLogger(l => out.append(l + "\n"), l => err.append(l + "\n")))
      (code, out.toString, err.toString)
    }

    /** v1, v2 and the printed RTL of one elaboration. */
    private case class Triple(v1: ujson.Value, v2: ujson.Value, rtl: String, snapshot: NativeSnapshot)

    private def triple(name: String)(gen: => Component): Triple = {
      val config = TestRun.sync("sla6-" + name)
      val options = LeanOptions()
      val translation = new LeanTranslation(options)
      var snapshot: NativeSnapshot = null
      var effective: SpinalConfig = null
      config.phasesInserters += { phases =>
        translation.installProvenance(phases)
        val printer = phases.indexWhere(_.isInstanceOf[PhaseVerilog])
        phases.insert(printer, new PhaseMisc {
          override def impl(pc: PhaseContext): Unit = { snapshot = translation.snapshot(pc.topLevel); effective = pc.config }
        })
      }
      val report = config.generateVerilog(gen)
      val dir = new File(config.targetDirectory)
      val rtl = new File(dir, report.toplevelName + ".v")
      val lean = new File(dir, report.toplevelName + ".lean")
      LeanPrinter.write(snapshot.design)(bytes => Files.write(lean.toPath, bytes))
      val v1 = ujson.read(ManifestWriter.generated(snapshot.design, effective, lean, rtl))
      val names = NativeOutputs.Names(report.toplevelName, None)
      val bytes = NativeManifest.generated(NativeManifest.Run(UUID.randomUUID(), options, effective), names, snapshot,
        NativeOutputs.Generated("0" * 64, None))
      assert(NativeManifest.read(names, bytes) == NativeOutputs.Generated("0" * 64, None))
      Triple(v1, ujson.read(new String(bytes, UTF_8)), read(rtl), snapshot)
    }

    /** Independent reading of the printed Verilog: module -> ordered input port names, and
      * module -> instances as (instance, module, port -> connected expression). */
    private def inputsOf(rtl: String): Map[String, List[String]] =
      rtl.split("\nmodule ").toList.tail.map { m =>
        val header = m.takeWhile(_ != ';')
        m.takeWhile(_ != ' ') -> """input\s+wire\s+(?:\[\d+:\d+\]\s+)?(\w+)""".r.findAllMatchIn(header).map(_.group(1)).toList
      }.toMap

    private def instancesOf(rtl: String): Map[String, List[(String, String, Map[String, String])]] =
      rtl.split("\nmodule ").toList.tail.map { m =>
        val found = """(?m)^  (\w+) (\w+) \(\n((?:\s+\.\w+\s*\([^)]*\)\s*,?\s*//[io]\n)+)""".r.findAllMatchIn(m).map { x =>
          val pins = """\.(\w+)\s*\(\s*([^)]*?)\s*\)""".r.findAllMatchIn(x.group(3)).map(p => p.group(1) -> p.group(2)).toMap
          (x.group(2), x.group(1), pins)
        }.toList
        m.takeWhile(_ != ' ') -> found
      }.toMap

    // ---- (1) clock pins ----

    for (swapped <- Seq(false, true)) test(s"SL-A6-1 tied clock pins per instance, swapped=$swapped") {
      val name = if (swapped) "swapped" else "forward"
      val t = triple("pins-" + name)(new PinRoot(swapped))
      val inputs = inputsOf(t.rtl)
      // Reference: for each child instance of the top, the child input pins wired to the top clock.
      val top = "PinRoot"
      assert(inputs(top).head == "clk")
      val reference = instancesOf(t.rtl)(top).map { case (inst, module, pins) =>
        s"$top/$inst" -> inputs(module).filter(p => pins.get(p).contains("clk"))
      }.toMap + (top -> List("clk"))
      assert(reference(s"$top/child") == List("clkA", "clkB") && reference(s"$top/single") == List("clkA"))

      val v1 = t.v1("sequential")("components").arr.map(c => c("path").str -> c("clock").str).toMap
      val v2 = t.v2("sequential")("components").arr.map(c => c("path").str -> c("clocks").arr.map(_("name").str).toList).toMap
      assert(v1.keySet == reference.keySet && v2.keySet == reference.keySet)
      for (path <- reference.keySet.toList.sorted) {
        val lost = reference(path).filterNot(_ == v1(path))
        say(s"pins $name path=$path rtl=${reference(path)} v2=${v2(path)} v1=${v1(path)} v1-omits=$lost")
        assert(v2(path) == reference(path), s"v2 must list every clock pin of $path in port order")
        assert(reference(path).contains(v1(path)), s"v1 must name a clock pin of $path")
      }
      // Both versions agree on the one root clock.
      assert(t.v1("sequential")("clock")("rtl").str == "clk" && t.v2("sequential")("clock")("name").str == "clk")

      // The public paired facade writes the same v1 sequential block. Its bytes are the pinned v1 format.
      val paired = spinallean.SpinalLean.generate(TestRun.sync(s"sla6-pins-$name-pair"))(new PinRoot(swapped))
      val public = ujson.read(read(paired.manifest))
      assert(public("sequential") == t.v1("sequential"))
      assert(read(paired.rtl).linesIterator.filterNot(_.startsWith("//")).toList ==
        t.rtl.linesIterator.filterNot(_.startsWith("//")).toList)
      val mismatches = SequentialEquivalence.check(paired, 61L)
      say(s"pins $name sequential mismatches=${mismatches.size}")
      assert(mismatches.isEmpty)
    }

    test("SL-A6-1 v1 names one clock pin by register order; v2 lists every pin") {
      // v1 has one `clock` per component. It keeps the pin of the last register that `Clocking` visits.
      // The format is pinned, so the backend documents this and points consumers to v2 `clocks`.
      def pins(t: Triple) = (
        t.v1("sequential")("components").arr.map(c => c("path").str -> c("clock").str).toMap,
        t.v2("sequential")("components").arr.map(c => c("path").str -> c("clocks").arr.map(_("name").str).toList).toMap)
      // The swapped child declares the same ports in the same order and only reorders its registers.
      val (v1, v2) = pins(triple("pins-order")(new PinRoot(false)))
      val (v1Swapped, v2Swapped) = pins(triple("pins-order-swapped")(new PinRoot(true)))
      say(s"pins order v1 forward=${v1("PinRoot/child")} swapped=${v1Swapped("PinRoot/child")} " +
        s"v2 forward=${v2("PinRoot/child")} swapped=${v2Swapped("PinRoot/child")}")
      assert(v1("PinRoot/child") == "clkB" && v1Swapped("PinRoot/child") == "clkA")
      assert(v2("PinRoot/child") == List("clkA", "clkB") && v2Swapped("PinRoot/child") == List("clkA", "clkB"))
      // A component with one pin has the same pin in both formats.
      assert(v1("PinRoot/single") == "clkA" && v2("PinRoot/single") == List("clkA"))
    }

    // ---- (2) dumpWave ----

    private val rtlDir = new File("../rtl").getCanonicalFile

    /** Runs the independent RTL frontend. Returns its exit code and JSON output. */
    private def lower(rtl: File, name: String): (Int, ujson.Value) = {
      val dir = rtl.getAbsoluteFile.getParentFile
      val binding = new File(dir, s"$name.binding.json")
      Files.write(binding.toPath,
        """{"schema": "spinallean.rtl-binding.v1", "top": "Inverter",
          | "inputs": [{"name": "x", "port": "x", "width": 2}],
          | "outputs": [{"name": "y", "port": "y", "width": 2}], "unobserved": []}
          |""".stripMargin.getBytes(UTF_8))
      val (code, out, err) = exec(Seq("python3", "-B", "-m", "spinallean_rtl", "lower", "--rtl", rtl.getAbsolutePath,
        "--binding", binding.getAbsolutePath, "--module", "InverterRtl", "--out", new File(dir, s"$name-lowered").getAbsolutePath),
        rtlDir)
      say(s"frontend $name exit=$code ${out.replaceAll("\\s+", " ")}${if (err.isEmpty) "" else " stderr: " + err}")
      (code, ujson.read(out))
    }

    private def codeLines(rtl: String): List[String] = rtl.linesIterator.filterNot(_.startsWith("//")).toList

    private def withoutWave(rtl: String): String =
      rtl.replaceAll("""\n  initial begin\n    \$dumpfile\("[^"\n]*"\);\n    \$dumpvars\(\d+, \w+\);\n  end\n""", "")

    private val wave = "SpinalLean: dumpWave is not supported"

    test("SL-A6-2 SpinalHDL alone still prints the wave block, which the independent frontend refuses") {
      // The reason for the refusal. The upstream printer is unchanged. Only the SpinalLean paths refuse.
      val plain = spinallean.SpinalLean.generate(TestRun.config("sla6-wave-plain"))(new Inverter)
      assert(ujson.read(read(plain.manifest))("status").str == "GENERATED" && Equivalence.check(plain, 7L).isEmpty)
      val config = TestRun.config("sla6-wave-hdl").dumpWave(0, "wave.vcd")
      val report = config.generateVerilog(new Inverter)
      val hdl = new File(config.targetDirectory, report.toplevelName + ".v")
      val (r0, r1) = (read(plain.rtl), read(hdl))
      assert(!r0.contains("$dump") && r1.contains("$dumpfile(\"wave.vcd\");") && r1.contains("$dumpvars(0, Inverter);"))
      // The wave block is the only code difference.
      assert(codeLines(withoutWave(r1)) == codeLines(r0))

      val (c0, j0) = lower(plain.rtl, "plain")
      assert(c0 == 0 && j0("lowering")("status").str == "LOWERED")
      val (c1, j1) = lower(hdl, "wave")
      val line = r1.linesIterator.indexWhere(_.trim == "initial begin") + 1
      assert(c1 == 2 && j1("status").str == "UNSUPPORTED" && j1("code").str == "source.keyword" &&
        j1("message").str == "keyword `initial`" && j1("where").str == s"rtl.v:$line")
    }

    test("SL-A6-2 the paired and attach entry points refuse dumpWave before elaboration") {
      val entries = Seq[(String, SpinalConfig => Unit)](
        "generate" -> (c => spinallean.SpinalLean.generate(c)(new Inverter)),
        "generateLeanWithVerilog" -> { c => import spinallean.SpinalLean._; c.generateLeanWithVerilog(new Inverter) },
        "attach" -> (c => spinallean.SpinalLean.attach(c)),
        "core attach" -> (c => spinal.core.internals.lean.SpinalLean.attach(c, LeanOptions())))
      for ((label, entry) <- entries; (how, change) <- Seq[(String, SpinalConfig => SpinalConfig)](
        "dumpWave()" -> (_.dumpWave()), "copy" -> (_.copy(dumpWave = DumpWaveConfig(1, "wave.vcd"))))) {
        val config = change(TestRun.config("sla6-wave-entry"))
        val dir = new File(config.targetDirectory)
        val error = intercept[IllegalArgumentException](entry(config))
        say(s"wave entry $label $how: ${error.getMessage}")
        assert(error.getMessage.contains(wave), s"$label $how: $error")
        assert(dir.list().isEmpty, s"$label $how wrote ${dir.list().toList}")
      }
    }

    test("SL-A6-2 an attached configuration refuses a later dumpWave and leaves no GENERATED output") {
      for ((how, change) <- Seq[(String, SpinalConfig => SpinalConfig)](
        "dumpWave()" -> (_.dumpWave(0, "wave.vcd")), "copy" -> (_.copy(dumpWave = DumpWaveConfig(0, "wave.vcd"))))) {
        val config = TestRun.config("sla6-wave-attached")
        val prior = spinallean.SpinalLean.generate(config)(new Inverter)
        val oldRtl = read(prior.rtl)
        assert(prior.lean.isFile && ujson.read(read(prior.manifest))("status").str == "GENERATED")

        val attached = spinallean.SpinalLean.attach(config)
        val error = intercept[IllegalArgumentException](change(attached.config).generateVerilog(new Inverter))
        assert(error.getMessage.contains(wave), s"$how: $error")
        // The run invalidated the previous success after naming and wrote no new manifest, Lean or wave RTL.
        assert(!prior.manifest.exists && !prior.lean.exists, s"$how: old success survived")
        val remaining = new File(config.targetDirectory).listFiles().toList
        assert(remaining.forall(f => f == prior.rtl && read(f) == oldRtl), s"$how: $remaining")
        val refused = intercept[IllegalArgumentException](attached.report(new SpinalReport[Inverter]()))
        assert(refused.getMessage.contains("SpinalLean: no design was generated"))
      }
    }

    // ---- (3) unread conditions ----

    private def verilator(rtl: File, top: String): (Int, String) = {
      val (code, out, err) = exec(Seq("verilator", "--lint-only", "-Wno-fatal", "-Wno-lint", "-Wno-style", "--top-module", top,
        rtl.getName), rtl.getAbsoluteFile.getParentFile)
      (code, out + err)
    }

    private def yosys(rtl: File, top: String): (Int, String) = {
      val (code, out, err) = exec(Seq("yosys", "-q", "-p", s"read_verilog ${rtl.getName}; hierarchy -check -top $top; proc; check -assert"),
        rtl.getAbsoluteFile.getParentFile)
      (code, out + err)
    }

    /** One design in one naming mode: the paired SpinalLean result and plain SpinalHDL Verilog of a
      * second, independent elaboration with the same configuration. */
    private case class Probe(name: String, lean: Try[LeanReport[Component]], rtl: String, verilatorExit: Int, yosysExit: Int,
                             dir: File, top: String) {
      def refusals: Seq[(String, String)] = lean.failed.toOption.collect {
        case e: UnsupportedDesignException => e.problems.map(p => p.construct -> p.detail)
      }.getOrElse(Nil)
      def generated: Boolean = lean.toOption.exists(r => ujson.read(read(r.manifest))("status").str == "GENERATED")
    }

    private def probe(name: String, byFile: Boolean)(gen: => Component): Probe = {
      val tag = s"$name-${if (byFile) "named" else "inline"}"
      val leanConfig = TestRun.config("sla6-unread-" + tag).copy(nameWhenByFile = byFile)
      val lean = Try(spinallean.SpinalLean.generate(leanConfig)(gen))
      val plainConfig = TestRun.config("sla6-unread-plain-" + tag).copy(nameWhenByFile = byFile)
      val plain = plainConfig.generateVerilog(gen)
      val file = new File(plainConfig.targetDirectory, plain.toplevelName + ".v")
      val body = read(file).linesIterator.dropWhile(!_.startsWith("module")).mkString("\n")
      val (lint, lintLog) = verilator(file, plain.toplevelName)
      val (synth, synthLog) = yosys(file, plain.toplevelName)
      val result = Probe(tag, lean, body, lint, synth, new File(leanConfig.targetDirectory), plain.toplevelName)
      val outcome = if (result.generated) "GENERATED" else result.refusals.map { case (c, d) => s"$c: $d" }.mkString("; ")
      say(s"unread $tag lean=$outcome verilator=$lint yosys=$synth")
      say(s"unread $tag plain rtl:\n$body")
      if (lint != 0) say(s"unread $tag verilator:\n$lintLog")
      if (synth != 0) say(s"unread $tag yosys:\n$synthLog")
      // The paired RTL is the plain RTL of the same configuration.
      lean.foreach(r => assert(read(r.rtl).linesIterator.dropWhile(!_.startsWith("module")).mkString("\n") == body))
      result
    }

    private val illegal = "illegal Verilog"
    private val outOfRange = "out-of-range index"
    private val division = "Operator.UInt.Div"

    test("SL-A6-3 an empty body is pruned before translation in both naming modes") {
      for (byFile <- Seq(true, false)) {
        val p = probe("empty-div", byFile)(new EmptyDiv)
        assert(p.generated && !p.rtl.contains("/") && p.verilatorExit == 0 && p.yosysExit == 0)
      }
    }

    test("SL-A6-3 empty when and switch bodies over value-level constructs are pruned in both naming modes") {
      for (byFile <- Seq(true, false); (name, gen) <- Seq[(String, () => Component)](
        ("empty-shift", () => new EmptyShift), ("empty-switch-shift", () => new EmptySwitchShift),
        ("empty-switch-index", () => new EmptySwitchIndex))) {
        val p = probe(name, byFile)(gen())
        assert(p.generated, s"${p.name}: ${p.refusals}")
        assert(!p.rtl.contains("<<<") && !p.rtl.contains("a[i]") && !p.rtl.contains("when_"), p.name)
        assert(p.verilatorExit == 0 && p.yosysExit == 0, p.name)
      }
    }

    test("SL-A6-3 named conditions are signals and keep the read-path refusals") {
      // SpinalHDL names each `when` condition `when_<file>_l<line>`. The wire is printed, and the
      // translator reads it like any other signal. Local and used conditions refuse alike.
      for ((name, gen, construct) <- Seq[(String, () => Component, String)](
        ("local-div", () => new LocalDiv, division), ("local-index", () => new LocalIndex, outOfRange),
        ("local-shift", () => new LocalShift, illegal), ("used-index", () => new UsedIndex, outOfRange),
        ("used-shift", () => new UsedShift, illegal))) {
        val p = probe(name, byFile = true)(gen())
        assert(p.refusals.map(_._1) == Seq(construct), s"${p.name}: ${p.refusals}")
        assert(p.rtl.contains("when_SLA6Spec_l"), p.name)
      }
      // A switch value is not named, but a nonliteral subject is printed as a temporary and translated.
      for ((name, gen, construct) <- Seq[(String, () => Component, String)](
        ("switch-index", () => new SwitchIndex, outOfRange), ("switch-shift", () => new SwitchShift, illegal))) {
        val p = probe(name, byFile = true)(gen())
        assert(p.refusals.map(_._1) == Seq(construct), s"${p.name}: ${p.refusals}")
      }
    }

    test("SL-A6-3 inline unread conditions: class refusals hold and unread indexes do not reach outputs") {
      val div = probe("local-div", byFile = false)(new LocalDiv)
      assert(div.refusals.map(_._1) == Seq(division) && div.rtl.contains("(a / b)"))
      for ((name, gen, construct) <- Seq[(String, () => Component, String)](
        ("used-index", () => new UsedIndex, outOfRange), ("used-shift", () => new UsedShift, illegal))) {
        val p = probe(name, byFile = false)(gen())
        assert(p.refusals.map(_._1) == Seq(construct), s"${p.name}: ${p.refusals}")
      }
      // The index reaches no output. The when is not printed. The switch subject is an unread temporary.
      // Its value can be unspecified, but no output observes it and the RTL is legal, so both stay supported.
      val index = probe("local-index", byFile = false)(new LocalIndex)
      assert(index.generated && !index.rtl.contains("a[i]"))
      val subject = probe("switch-index", byFile = false)(new SwitchIndex)
      assert(subject.generated && subject.rtl.contains("assign _zz_1 = a[i];"))
      for (p <- Seq(index, subject)) {
        assert(p.verilatorExit == 0 && p.yosysExit == 0, p.name)
        assert(Equivalence.check(p.lean.get, 9L).isEmpty, p.name)
      }
    }

    for (name <- Seq("local-shift", "switch-shift")) test(s"SL-A6-3 inline unread $name is refused like the read path") {
      def gen: Component = if (name == "local-shift") new LocalShift else new SwitchShift
      val p = probe(name, byFile = false)(gen)
      // SpinalHDL prints the condition's shift as a temporary that neither Verilator nor Yosys parses.
      assert(p.rtl.contains("{{3{4'b1101[3]}},4'b1101} <<< u") && p.verilatorExit != 0 && p.yosysExit != 0)
      // The refusal is the one of the read path: same construct and detail as in named mode.
      val named = probe(name, byFile = true)(gen)
      assert(p.refusals.map(_._1) == Seq(illegal) && p.refusals == named.refusals, s"${p.name}: ${p.refusals}")
      // No valid new manifest: a diagnostic manifest, and no Lean or RTL file.
      val manifest = ujson.read(read(new File(p.dir, p.top + ".spinallean.json")))
      assert(manifest("status").str == "UNSUPPORTED" && manifest("unsupported").arr.map(_("construct").str).toList == List(illegal))
      assert(p.dir.list().toList.sorted == List(p.top + ".spinallean.json"), p.dir.list().toList)
    }
  }
}
