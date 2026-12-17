package spinallean {
  import spinal.core._

  // Keep the fixtures outside the compiler package so provenance includes their Scala frames.
  object N5mFixtures {
    class Gate extends Component {
      val x = in Bool()
      val y = out Bits (2 bits)
      y := (x ## !x)
    }

    /** One clock on one or two pins. The Lean body is the same in both cases. */
    class Pins(two: Boolean) extends Component {
      val clkA = if (two) in Bool() else null
      val clkB = in Bool()
      val a = in Bits (2 bits)
      val q = out Bits (2 bits)
      val first = new ClockingArea(ClockDomain(if (two) clkA else clkB)) { val r = RegNext(a) }
      val second = new ClockingArea(ClockDomain(clkB)) { val r = RegNext(first.r) }
      q := second.r
    }

    class MixedPins extends Component {
      val clk = in Bool()
      val a = in Bits (2 bits)
      val q = out Bits (2 bits)
      val tied = new Pins(true)
      val plain = new Pins(false)
      tied.clkA := clk
      tied.clkB := clk
      plain.clkB := clk
      tied.a := a
      plain.a := tied.q
      q := plain.q
    }

    class Divide extends Component {
      val a, b = in UInt (4 bits)
      val q = out UInt (4 bits)
      q := a / b; val line = implicitly[sourcecode.Line].value
    }
  }

  class N5mSpec extends spinal.core.internals.lean.N5mChecks
}

package spinal.core.internals.lean {
  import java.nio.charset.StandardCharsets.UTF_8
  import java.nio.file.{Files, Path, Paths}
  import java.util.UUID

  import org.scalatest.funsuite.AnyFunSuite
  import spinal.core._
  import spinal.core.internals._
  import spinallean.{Designs, Equivalence, RandomDesign, SequentialDesigns, SequentialEquivalence, TestRun}
  import spinallean.N5gFixtures._
  import spinallean.N5mFixtures._

  abstract class N5mChecks extends AnyFunSuite {
    import SequentialDesigns.StatefulHierarchy

    private val id = UUID.fromString("654168a3-7c32-4720-a438-88e330102613")
    private type Edit = ujson.Value => Unit

    /** The exact Spinal revision, or null for a source build without Git. v1 keeps the `???` marker. */
    private val revision: ujson.Value = if (Info.gitHash == "???") ujson.Null else Info.gitHash

    /** A published run. `legacy` is the v1 text for the same checked graph. */
    private case class Output(out: NativeOutputs, snapshot: NativeSnapshot, run: NativeManifest.Run, legacy: String) {
      def text: String = read(out.manifest)
      def json: ujson.Value = ujson.read(text)
    }

    private def read(path: Path): String = new String(Files.readAllBytes(path), UTF_8)
    private def write(path: Path, text: String): Unit = Files.write(path, text.getBytes(UTF_8))
    private def render(m: ujson.Value): String = ujson.write(m, indent = 1) + "\n"
    private def files(dir: Path): Map[String, String] =
      dir.toFile.listFiles().map(f => f.getName -> read(f.toPath)).toMap
    private def target(config: SpinalConfig): Path = Paths.get(config.targetDirectory).toAbsolutePath
    private def standalone(config: SpinalConfig, top: String) =
      new NativeOutputs(target(config), NativeOutputs.Names(top, None), NativeManifest.read)
    private def seal(out: NativeOutputs, snapshot: NativeSnapshot, run: NativeManifest.Run): Unit =
      out.publish(stage => LeanPrinter.write(snapshot.design)(Files.write(stage.resolve(out.names.lean), _))) { hashes =>
        NativeManifest.generated(run, out.names, snapshot, hashes)
      }

    /** Run the real checked phases and replace the printer. Public native generation does not exist yet. */
    private def checked[T <: Component](config: SpinalConfig, options: LeanOptions)(gen: => T)
                                       (body: (T, SpinalConfig, LeanTranslation) => Unit): Unit = {
      val translation = new LeanTranslation(options)
      var calls, checks = 0
      config.phasesInserters += { phases =>
        translation.installProvenance(phases)
        phases(phases.indexWhere(_.isInstanceOf[PhaseVerilog])) = new PhaseMisc {
          override def impl(pc: PhaseContext): Unit = { checks += 1; body(pc.topLevel.asInstanceOf[T], pc.config, translation) }
        }
      }
      config.generateVerilog { calls += 1; gen }
      assert(calls == 1 && checks == 1)
    }

    private def publish(name: String, depth: Int = 8, edit: NativeManifest.Run => NativeManifest.Run = identity)
                       (gen: => Component): Output = {
      var result: Output = null
      val options = LeanOptions(provenanceDepth = depth)
      checked(TestRun.sync("n5m-" + name), options)(gen) { (dut, config, translation) =>
        val snapshot = translation.snapshot(dut)
        val out = standalone(config, dut.definitionName)
        val run = edit(NativeManifest.Run(id, options, config))
        out.invalidate()
        seal(out, snapshot, run)
        assert(files(target(config)).keySet == Set(out.names.lean, out.names.manifest))
        // The v1 writer gives an independent reading of the same design.
        val rtl = Files.createTempFile("n5m-", ".v")
        try result = Output(out, snapshot, run, ManifestWriter.generated(snapshot.design, config, out.lean.toFile, rtl.toFile))
        finally Files.delete(rtl)
      }
      result
    }

    private def rejects(o: Output, why: String, bad: String): Unit = {
      val before = files(o.out.manifest.getParent)
      val original = o.text
      write(o.out.manifest, bad)
      val error = intercept[IllegalArgumentException](o.out.invalidate())
      assert(error.getMessage.contains(why), s"wrong reason, expected $why: ${error.getMessage}")
      assert(files(o.out.manifest.getParent) == before.updated(o.out.names.manifest, bad), "a refused manifest changed files")
      write(o.out.manifest, original)
    }

    private def rejectAll(o: Output)(faults: (String, Edit)*): Unit = for ((why, edit) <- faults) {
      val m = o.json
      edit(m)
      rejects(o, why, render(m))
    }

    private def digest(path: Path): String =
      sys.process.Process(Seq("shasum", "-a", "256", path.toString)).!!.take(64)

    /** Rename the graph names in v1 data. Leave out what only one version has. */
    private def agrees(o: Output): Unit = {
      val (v1, v2) = (ujson.read(o.legacy), o.json)
      def named(x: ujson.Value): Unit = x("name") = x.obj.remove("rtl").get
      def bits(p: ujson.Value): Unit = { named(p); p("lsb") = 0; p("msb") = p("width").num - 1 }
      v1("ports").arr.foreach(bits)
      for (c <- v1("components").arr) {
        c("definition") = c.obj.remove("rtlModule").get
        c("instances").arr.foreach(named)
        c("signals").arr.foreach(named)
      }
      val entries = o.snapshot.components
      assert(v2("components").arr.size == entries.size)
      for ((c, e) <- v2("components").arr.zip(entries)) {
        val pins = e.inputs ++ e.outputs
        val ports = c.obj.remove("ports").get.arr
        assert(ports.map(_("name").str).toList == pins.map(_.node.getName()))
        assert(ports.map(p => lines(p("source"))).toList == pins.map(_.port.source.map(_.line)))
        assert(lines(c.obj.remove("source").get) == e.source.map(_.line))
      }
      if (v1.obj.contains("sequential")) {
        named(v1("sequential")("clock"))
        for (c <- v1("sequential")("components").arr) {
          c.obj.remove("clock")
          for (r <- c("registers").arr) { named(r); Seq("reset", "enable").map(r(_)).filterNot(_.isNull).foreach(named) }
        }
        for (c <- v2("sequential")("components").arr) {
          val clocks = c.obj.remove("clocks").get.arr.map(_("name").str).toList
          val e = entries.find(_.path == c("path").str).get
          val data = e.ports.map(_.node)
          assert(clocks == e.component.getOrdredNodeIo.filterNot(bt => data.exists(_ eq bt)).map(_.getName()).toList, "lost a clock pin")
        }
      }
      assert(v2.obj.get("sequential") == v1.obj.get("sequential"))
      assert(v1("tool")("spinalhdlRevision").str == Info.gitHash)
      v1("tool")("spinalhdlRevision") = revision
      for (key <- Seq("top", "status", "ports", "components", "coverage", "lean")) assert(v2(key) == v1(key), key)
      for (key <- Seq("tool", "config"); (k, v) <- v1(key).obj) assert(v2(key)(k) == v, k)
      assert(v2("lean")("sha256").str == digest(o.out.lean))
    }
    private def lines(frames: ujson.Value): Seq[Int] = frames.arr.map(_("line").num.toInt).toList

    test("the complete combinational layout") {
      val o = publish("gate", depth = 0)(new Gate)
      val config = ujson.Obj("mode" -> "Verilog", "dontCareGenAsZero" -> false, "emitFullComponentBindings" -> true,
        "mergeAsyncProcess" -> false, "allowOutOfRangeLiterals" -> false, "noAssert" -> false, "oneFilePerComponent" -> false,
        "svInterface" -> false, "singleTopLevel" -> true, "globalPrefix" -> "", "privateNamespace" -> false,
        "keepAll" -> false, "removePruned" -> false, "transformationPhases" -> ujson.Arr(),
        "memBlackBoxers" -> ujson.Arr("spinal.core.internals.PhaseMemBlackBoxingDefault"),
        "device" -> ujson.Obj("vendor" -> "?", "family" -> "?", "name" -> "?", "supportBootResetKind" -> true))
      def ports = ujson.Arr(
        ujson.Obj("name" -> "x", "lean" -> "x", "type" -> "Bool", "width" -> 1, "direction" -> "in", "leanType" -> "Bool",
          "lsb" -> 0, "msb" -> 0, "source" -> ujson.Arr()),
        ujson.Obj("name" -> "y", "lean" -> "y", "type" -> "Bits", "width" -> 2, "direction" -> "out", "leanType" -> "BitVec 2",
          "lsb" -> 0, "msb" -> 1, "source" -> ujson.Arr()))
      val namespace = "SpinalLean.Generated.Gate"
      val expected = ujson.Obj("schema" -> "spinallean.generated.v2", "status" -> "GENERATED", "mode" -> "lean", "top" -> "Gate",
        "runId" -> id.toString, "tool" -> ujson.Obj("backend" -> "0.1.0", "spinalhdl" -> Info.version,
          "spinalhdlRevision" -> revision, "scala" -> scala.util.Properties.versionNumberString),
        "options" -> ujson.Obj("namespace" -> "SpinalLean.Generated", "provenanceDepth" -> 0), "config" -> config,
        "parameters" -> ujson.Null, "sourceRevision" -> ujson.Null,
        "lean" -> ujson.Obj("file" -> "Gate.lean", "sha256" -> digest(o.out.lean), "eval" -> (namespace + ".eval")), "ports" -> ports,
        "components" -> ujson.Arr(ujson.Obj("path" -> "Gate", "definition" -> "Gate", "namespace" -> namespace,
          "class" -> classOf[Gate].getName, "source" -> ujson.Arr(), "ports" -> ports, "instances" -> ujson.Arr(),
          "signals" -> ujson.Arr(ujson.Obj("kind" -> "signal", "instance" -> ujson.Null, "name" -> "y", "lean" -> "Node.y",
            "type" -> "Bits", "width" -> 2, "source" -> ujson.Arr(), "assignments" -> ujson.Arr(ujson.Arr()), "expressions" -> ujson.Arr())))),
        "coverage" -> ujson.Obj("CastBoolToBits" -> 2, "DataAssignmentStatement" -> 1, "Operator.Bits.Cat" -> 1, "Operator.Bool.Not" -> 1))
      assert(o.text == render(expected))
    }

    test("a combinational hierarchy matches v1 metadata and the paired Lean file") {
      val o = publish("hierarchy")(new Designs.Hierarchy)
      agrees(o)
      val paired = spinallean.SpinalLean.generate(TestRun.config("n5m-hierarchy-pair"))(new Designs.Hierarchy)
      assert(read(o.out.lean) == TestRun.text(paired.lean))
      assert(Equivalence.check(paired, 5L).isEmpty)
      o.out.invalidate()
      assert(files(o.out.manifest.getParent).isEmpty)
    }

    test("shared stateful siblings keep their own sources, controls and state slots") {
      var dut: Twins = null
      val o = publish("twins") { dut = new Twins; dut }
      agrees(o)
      val m = o.json
      assert(m("schema").str == "spinallean.generated.sequential.v2")
      val cs = m("components").arr.map(c => c("path").str -> c).toMap
      val (left, right) = (cs("Twins/step/cellUnit"), cs("Twins/step_1/cellUnit"))
      assert(left("namespace") == right("namespace") && left("definition") != right("definition"))
      for ((c, cell) <- Seq(left -> dut.step.cellUnit, right -> dut.step_1.cellUnit); p <- c("ports").arr if p("name").str != "reset")
        assert(lines(p("source")).contains(if (p("name").str == "x") cell.inputLine else cell.outputLine))
      assert(cs("Twins")("instances").arr.map(_("lean").str).toList == List("step_1", "step_1_1"))
      val paired = spinallean.SpinalLean.generate(TestRun.sync("n5m-twins-pair"))(new Twins)
      assert(read(o.out.lean) == TestRun.text(paired.lean))
      assert(SequentialEquivalence.check(paired, 5L).isEmpty)
      rejectAll(o)(
        "child inputs do not match" -> (_("components")(2)("ports")(0)("name") = "z"),
        "have different interfaces" -> { m =>
          val cell = m("components")(2)
          for (x <- cell("ports").arr ++ cell("signals").arr if x("name").str == "q") x("name") = "z"
        },
        "duplicate name" -> (_("components")(4)("instances")(1)("lean") = "step_1"),
        "have different registers" -> (_("sequential")("components")(2)("registers")(0)("reset")("active") = "low"))
    }

    test("each tied clock pin is recorded for its instance") {
      var dut: OneRoot = null
      val o = publish("tied") { dut = new OneRoot; dut }
      agrees(o)
      val s = o.json("sequential")
      assert(s("clock") == ujson.Obj("name" -> "clk", "edge" -> "rising"))
      assert(s("components").arr.map(c => c("path").str -> c("clocks").arr.map(_("name").str).toList).toList ==
        List("OneRoot/child" -> List("clkA", "clkB"), "OneRoot" -> List("clk")))
      assert(s("components")(0)("clocks").arr.forall(c => c("source")(0)("file").str == "N5gSpec.scala"))
      // The clocks are absent from every data port list.
      assert(o.json("components").arr.map(_("ports").arr.map(_("name").str).toList).toList == List.fill(2)(List("a", "p", "q")))
      val paired = spinallean.SpinalLean.generate(TestRun.sync("n5m-tied-pair"))(new OneRoot)
      assert(read(o.out.lean) == TestRun.text(paired.lean) && SequentialEquivalence.check(paired, 5L).isEmpty)
      def clocks(m: ujson.Value, n: Int) = m("sequential")("components")(n)("clocks")
      rejectAll(o)(
        "expected a clock pin" -> (m => clocks(m, 0).arr.clear()),
        "duplicate name clkA" -> (clocks(_, 0)(1)("name") = "clkA"),
        "duplicate name a" -> (clocks(_, 0)(1)("name") = "a"),
        "the top has one clock" -> (m => clocks(m, 1).arr += ujson.Obj("name" -> "clk2", "source" -> ujson.Arr())),
        "the top has one clock" -> (_("sequential")("clock")("name") = "clkA"),
        "expected an array" -> (_("sequential")("components")(0)("clocks") = "clkA"))
    }

    test("children with different clock pins can share code") {
      val o = publish("mixed-pins")(new MixedPins)
      agrees(o)
      val List(tied, plain, top) = o.json("sequential")("components").arr.toList
      assert(List(tied, plain, top).map(_("clocks").arr.map(_("name").str).toList) == List(List("clkA", "clkB"), List("clkB"), List("clk")))
      assert(tied("state") == plain("state"))
      val paired = spinallean.SpinalLean.generate(TestRun.sync("n5m-mixed-pins-pair"))(new MixedPins)
      assert(read(o.out.lean) == TestRun.text(paired.lean) && SequentialEquivalence.check(paired, 5L).isEmpty)
    }

    test("the reader accepts each supported fixture and the configuration metadata") {
      import Designs._
      import SequentialDesigns._
      val designs = Seq[(String, () => Component)](
        "bool" -> (() => new BoolOps), "uint" -> (() => new UIntOps(4)), "sint" -> (() => new SIntOps(4)), "bits" -> (() => new BitsOps(4)),
        "slices" -> (() => new Slices), "literals" -> (() => new Literals), "muxes" -> (() => new Muxes),
        "conditional" -> (() => new Conditional), "names" -> (() => new Names), "sharing" -> (() => new Sharing),
        "alu" -> (() => new AluShapes), "counter" -> (() => new Counter), "exchange" -> (() => new Exchange),
        "free" -> (() => new FreeRunning), "registers" -> (() => new RegisterShapes), "wide" -> (() => new WideState),
        "high" -> (() => new Controlled(HIGH, LOW)), "domains" -> (() => new Domains), "stateful" -> (() => new StatefulHierarchy),
        "state-names" -> (() => new StateNames), "resets" -> (() => new OppositeResets), "widths" -> (() => new Twins(3)),
        "random" -> (() => new RandomDesign(1, 30)), "random-state" -> (() => new RandomDesign(2, 30, registers = 8)))
      for ((name, gen) <- designs; depth <- Seq(0, 8)) agrees(publish(s"accept-$name", depth)(gen()))

      val phase = new PhaseDummy(())
      val o = publish("metadata", edit = r => r.copy(
        config = r.config.copy(globalPrefix = "p_", privateNamespace = true, keepAll = true, removePruned = true, noAssert = true,
          transformationPhases = scala.collection.mutable.ArrayBuffer[Phase](phase), device = Device.XILINX),
        parameters = Some(Seq("width" -> "4", "note" -> "λ\n\u0001")), sourceRevision = Some("rev-1")))(new Gate)
      val m = o.json
      assert(m("parameters") == ujson.Obj("width" -> "4", "note" -> "λ\n\u0001") && m("sourceRevision").str == "rev-1")
      val c = m("config")
      assert(Seq("privateNamespace", "keepAll", "removePruned", "noAssert").forall(c(_).bool) && c("globalPrefix").str == "p_")
      assert(c("transformationPhases") == ujson.Arr(classOf[PhaseDummy].getName) && c("device")("vendor").str == "xilinx")
    }

    test("named faults never replace a standalone success") {
      val o = publish("faults")(new StatefulHierarchy)
      val text = o.text
      val rtl = o.out.manifest.resolveSibling("StatefulHierarchy.v") // Never owned by a standalone run.
      write(rtl, "foreign")
      // Ownership fields: a permissive reader would take the last copy.
      val hash = o.json("lean")("sha256").str
      for (key <- Seq("sha256", "sh\\u0061256"))
        rejects(o, "duplicate key sha256", text.replace("\"sha256\": ", s""""$key": "${"0" * 64}", "sha256": """))
      rejects(o, "duplicate key top", text.replace("\"top\": ", "\"top\": \"Other\", \"top\": "))
      rejects(o, "duplicate key lean", text.replaceFirst("\"lean\": ", "\"lean\": null, \"lean\": "))
      rejects(o, "duplicate key kind", text.replaceFirst("\"kind\": ", "\"kind\": \"signal\", \"kind\": "))

      // A v1 result, also after relabelling.
      rejects(o, "schema: expected", o.legacy)
      val v1 = ujson.read(o.legacy)
      v1("schema") = NativeManifest.sequentialSchema
      rejects(o, "missing field mode", render(v1))

      // A paired result, as metadata, as an extra artifact and through the paired target.
      def pair(m: ujson.Value): Unit = m("rtl") = ujson.Obj("file" -> "StatefulHierarchy.v", "module" -> "StatefulHierarchy", "sha256" -> hash)
      rejectAll(o)(
        "mode: expected lean" -> (_("mode") = "lean+verilog"),
        "mode: expected lean" -> { m => m("mode") = "lean+verilog"; pair(m) },
        "unexpected field rtl" -> (pair(_)),
        "unexpected field rtl" -> (_("ports")(0)("rtl") = "io_x"),
        "unexpected field rtlModule" -> (_("components")(0)("rtlModule") = "Delay"))
      val paired = new NativeOutputs(o.out.manifest.getParent, NativeOutputs.Names("StatefulHierarchy", Some("StatefulHierarchy.v")), NativeManifest.read)
      assert(intercept[IllegalArgumentException](paired.invalidate()).getMessage.contains("paired output has no v2 reader"))

      // State schema and contents.
      def state(m: ujson.Value) = m("sequential")("components").arr
      def top(m: ujson.Value) = state(m).last
      def count(m: ujson.Value) = top(m)("registers")(0)
      assert(count(o.json)("name").str == "count" && state(o.json).size == 4)
      rejectAll(o)(
        "unexpected field sequential" -> (_("schema") = NativeManifest.schema),
        "registers need the sequential schema" -> { m => m("schema") = NativeManifest.schema; m.obj.remove("sequential") },
        "missing field sequential" -> (_.obj.remove("sequential")),
        "expected every component with state" -> (m => state(m).remove(0)),
        "expected every component with state" -> { m => val s = state(m); s += s.remove(0) },
        "expected every component with state" -> { m => val s = state(m); s.insert(0, ujson.copy(s(0))) },
        "registers do not match" -> (top(_)("registers").arr.clear()),
        "registers do not match" -> (count(_)("width") = 4),
        "registers do not match" -> (count(_)("lean") = "counter"),
        "registers do not match" -> (count(_)("type") = "SInt"),
        "expected a visible Bool" -> (count(_)("reset")("name") = "missing"),
        "expected a visible Bool" -> (count(_)("reset")("name") = "io_x"),
        "expected high or low" -> (count(_)("reset")("active") = "rising"),
        "missing field enable" -> (count(_).obj.remove("enable")),
        "expected SpinalLean.Generated.StatefulHierarchy.State" -> (top(_)("state") = "SpinalLean.Generated.Delay.State"),
        "expected rising" -> (_("sequential")("clock")("edge") = "falling"),
        "expected arbitrary" -> (_("sequential")("initialState") = "zero"),
        "expected before edge" -> (_("sequential")("outputs") = "after edge"),
        "expected enable, reset, data" -> (m => m("sequential")("priority") = ujson.Arr("reset", "enable", "data")),
        "missing field stateAt" -> (_("lean").obj.remove("stateAt")),
        "expected SpinalLean.Generated.StatefulHierarchy.next" -> (_("lean")("next") = "SpinalLean.Generated.StatefulHierarchy.step"))

      // The same file still belongs to its own run after all refusals.
      assert(o.text == text)
      o.out.invalidate()
      assert(files(o.out.manifest.getParent) == Map("StatefulHierarchy.v" -> "foreign"))

      val comb = publish("faults-comb")(new Gate)
      rejectAll(comb)(
        "missing field sequential" -> (_("schema") = NativeManifest.sequentialSchema),
        "a model without state needs the base schema" -> { m =>
          m("schema") = NativeManifest.sequentialSchema
          m("sequential") = ujson.Obj("clock" -> ujson.Obj("name" -> "clk", "edge" -> "rising"), "initialState" -> "arbitrary",
            "outputs" -> "before edge", "priority" -> ujson.Arr("enable", "reset", "data"), "components" -> ujson.Arr())
        })
    }

    test("identity, metadata, interface and hierarchy faults fail before deletion") {
      val o = publish("strict")(new StatefulHierarchy)
      def child(m: ujson.Value) = m("components")(0)
      def signal(m: ujson.Value) = child(m)("signals")(0)
      def port(m: ujson.Value) = m("ports").arr.find(_("name").str == "io_x").get
      def coverage(m: ujson.Value)(edit: scala.collection.mutable.ArrayBuffer[(String, ujson.Value)] => Unit): Unit = {
        val entries = scala.collection.mutable.ArrayBuffer[(String, ujson.Value)]() ++ m("coverage").obj
        edit(entries)
        m("coverage") = ujson.Obj.from(entries)
      }
      rejectAll(o)(
        "top: expected StatefulHierarchy" -> (_("top") = "Other"),
        "status: expected" -> (_("status") = "PROVED"),
        "lowercase UUID v4" -> (_("runId") = "654168a3-7c32-1720-a438-88e330102613"),
        "lowercase UUID v4" -> (m => m("runId") = m("runId").str.toUpperCase),
        "lean.file: expected" -> (_("lean")("file") = "../StatefulHierarchy.lean"),
        "lowercase SHA-256" -> (m => m("lean")("sha256") = m("lean")("sha256").str.toUpperCase + "\n"),
        "unexpected field extra" -> (_("extra") = ujson.Null),
        "unexpected field extra" -> (signal(_)("extra") = 1),
        "missing field sourceRevision" -> (_.obj.remove("sourceRevision")),
        "sourceRevision: expected a nonempty string" -> (_("sourceRevision") = ""),
        "parameters.width: expected a string" -> (m => m("parameters") = ujson.Obj("width" -> 4)),
        "missing field scala" -> (_("tool").obj.remove("scala")),
        "expected a Lean namespace" -> (_("options")("namespace") = "Demo.theorem"),
        "expected a Lean namespace" -> (_("options")("namespace") = "Demo.SpinalLean"),
        "expected one name below options.namespace" -> (_("options")("namespace") = "Demo"),
        "expected an integer" -> (_("options")("provenanceDepth") = -1),
        "more frames than provenanceDepth" -> (_("options")("provenanceDepth") = 0),
        "config.mode: expected Verilog" -> (_("config")("mode") = "SystemVerilog"),
        "config.oneFilePerComponent: expected false" -> (_("config")("oneFilePerComponent") = true),
        "config.mergeAsyncProcess: expected false" -> (_("config")("mergeAsyncProcess") = true),
        "config.svInterface: expected false" -> (_("config")("svInterface") = true),
        "config.emitFullComponentBindings: expected true" -> (_("config")("emitFullComponentBindings") = false),
        "config.singleTopLevel: expected true" -> (_("config")("singleTopLevel") = false),
        "expected a Boolean" -> (_("config")("noAssert") = "false"),
        "missing field family" -> (_("config")("device").obj.remove("family")),
        "ports: expected inputs before outputs" -> { m => val p = m("ports").arr; p += p.remove(0) },
        "ports: differ from the top component" -> { m => val p = m("ports").arr; p.insert(0, p.remove(1)) },
        "ports: differ from the top component" -> (port(_)("source") = ujson.Arr()),
        "bit range does not match the width" -> (port(_)("msb") = 3),
        "expected BitVec 3" -> (port(_)("leanType") = "Bool"),
        "expected a generated Lean name" -> (port(_)("lean") = "theorem"),
        "expected in or out" -> (port(_)("direction") = "inout"),
        "expected an integer" -> (port(_)("width") = 0),
        "expected an integer" -> (port(_)("width") = 2.5),
        "expected an integer" -> (port(_)("width") = "3"),
        "a Bool has one bit" -> (_("ports").arr.find(_("type").str == "Bool").get("width") = 2),
        "expected each instance once" -> { m => val c = m("components").arr; c.insert(0, c.remove(1)) },
        "no component at" -> (m => m("components").arr.remove(0)),
        "no component at" -> (child(_)("path") = "StatefulHierarchy/pair/other"),
        "duplicate name StatefulHierarchy/pair/first" -> { m => val c = m("components").arr; c.insert(0, ujson.copy(c(0))) },
        "the top definition differs" -> (_("components").arr.last("definition") = "Other"),
        "instance pair has a different namespace" -> (_("components").arr.last("instances")(0)("namespace") = "SpinalLean.Generated.Delay"),
        "child inputs do not match" -> { m =>
          val s = m("components").arr.last("signals").arr
          s.remove(s.indexWhere(_("kind").str == "childInput"))
        },
        "only a child input names an instance" -> (signal(_)("instance") = "first"),
        "expected a Node. name" -> (signal(_)("lean") = "Next.q"),
        "has no matching signal" -> (signal(_)("width") = 9),
        "expected a bare file name" -> (signal(_)("source")(0)("file") = "/src/Top.scala"),
        "expected an integer of at least 1" -> (signal(_)("source")(0)("line") = 0),
        "unknown construct" -> (m => coverage(m)(_ += "Operator.UInt.Div" -> 1)),
        "expected an integer of at least 1" -> (m => coverage(m)(c => c(0) = c(0)._1 -> 0)),
        "expected sorted constructs" -> (m => coverage(m)(c => c += c.remove(0))))

      // Invalid JSON, encoding and root values.
      for (bad <- Seq("", o.text + "x", "\ufeff" + o.text, o.text.replace("\"width\": 3", "\"width\": 03")))
        rejects(o, "Invalid manifest JSON", bad)
      for (bad <- Seq("[]", "null")) rejects(o, "root: expected an object", bad)
      rejects(o, "expected an integer", o.text.replaceFirst("\"width\": 3", "\"width\": 3e0"))
      rejects(o, "expected a string", o.text.replace("\"globalPrefix\": \"\"", "\"globalPrefix\": \"\\ud800\""))
      val bytes = Files.readAllBytes(o.out.manifest)
      val broken = bytes.updated(o.text.indexOf("GENERATED"), 0xff.toByte)
      Files.write(o.out.manifest, broken)
      assert(intercept[IllegalArgumentException](o.out.invalidate()).getMessage.contains("not UTF-8"))
      assert(Files.readAllBytes(o.out.manifest).sameElements(broken) && Files.exists(o.out.lean))
      Files.write(o.out.manifest, bytes)

      // Field order and whitespace carry no meaning. A modified model still stops the deletion.
      val reordered = ujson.Obj.from(o.json.obj.toSeq.reverse)
      write(o.out.manifest, "\r\n" + ujson.write(reordered))
      val model = read(o.out.lean)
      write(o.out.lean, model + "\n")
      assert(intercept[java.io.IOException](o.out.invalidate()).getMessage.contains("SHA-256 mismatch"))
      assert(Files.exists(o.out.manifest) && read(o.out.lean) == model + "\n")
      write(o.out.lean, model)
      o.out.invalidate()
      assert(files(o.out.manifest.getParent).isEmpty)
    }

    test("an unknown Spinal revision is null, never the ??? marker") {
      // A build without Git writes null. The v1 writer keeps ???.
      val o = publish("revision")(new Gate)
      assert(o.json("tool")("spinalhdlRevision") == revision && revision != ujson.Str("???"))
      rejectAll(o)(
        "tool.spinalhdlRevision: expected null for an unknown revision" -> (_("tool")("spinalhdlRevision") = "???"),
        "tool.spinalhdlRevision: expected a nonempty string" -> (_("tool")("spinalhdlRevision") = ""),
        "tool.spinalhdlRevision: expected a string" -> (_("tool")("spinalhdlRevision") = 1))
      // Null and a known revision each permit the deletion.
      for (value <- Seq[ujson.Value](ujson.Null, "05a01af3d3345aa0afcaad8e0186dde13a359db2", "???-dirty")) {
        val p = publish("revision")(new Gate)
        val m = p.json
        m("tool")("spinalhdlRevision") = value
        write(p.out.manifest, render(m))
        p.out.invalidate()
        assert(files(p.out.manifest.getParent).isEmpty, s"$value did not permit the deletion")
      }
    }

    test("the manifest of a refused design is strict, has no artifacts and permits a retry") {
      val config = TestRun.sync("n5m-refusal")
      var dut: Divide = null
      var run: NativeManifest.Run = null
      checked(config, LeanOptions()) { dut = new Divide; dut } { (top, effective, translation) =>
        val problems = intercept[UnsupportedDesignException](translation.snapshot(top)).problems
        run = NativeManifest.Run(id, LeanOptions(), effective)
        val out = standalone(effective, "Divide")
        out.invalidate()
        out.diagnostic(NativeManifest.unsupported(run, out.names, problems))
      }
      val out = standalone(config, "Divide")
      val text = read(out.manifest)
      assert(files(target(config)).keySet == Set("Divide.spinallean.json"))
      val m = ujson.read(text)
      assert(m.obj.keys.toList == List("schema", "status", "mode", "top", "runId", "tool", "options", "config", "parameters",
        "sourceRevision", "unsupported"))
      assert(m("schema").str == "spinallean.generated.v2" && m("status").str == "UNSUPPORTED" && m("mode").str == "lean")
      assert(text == render(m) && m("top").str == "Divide" && m("runId").str == id.toString)
      val problem = m("unsupported").arr.find(_("construct").str == "Operator.UInt.Div").get
      assert(problem("where").str == "Divide" && problem("detail").str == "no exact Lean meaning is defined")
      assert(problem("source")(0)("file").str == "N5mSpec.scala" && problem("source")(0)("line").num == dut.line)

      val o = Output(out, null, run, null)
      rejects(o, "duplicate key top", text.replace("\"top\": ", "\"top\": \"Divide\", \"top\": "))
      rejects(o, "schema: expected", ManifestWriter.unsupported("Divide", Nil))
      rejectAll(o)(
        "a refusal uses the base schema" -> (_("schema") = NativeManifest.sequentialSchema),
        "mode: expected lean" -> (_("mode") = "lean+verilog"),
        "top: expected Divide" -> (_("top") = "Other"),
        "unexpected field unsupported" -> (_("status") = "GENERATED"),
        "unexpected field lean" -> (_("lean") = ujson.Obj("file" -> "Divide.lean", "sha256" -> "0" * 64)),
        "unexpected field ports" -> (_("ports") = ujson.Arr()),
        "expected at least one problem" -> (_("unsupported").arr.clear()),
        "missing field detail" -> (_("unsupported")(0).obj.remove("detail")),
        "expected a nonempty string" -> (_("unsupported")(0)("construct") = ""),
        "expected an array" -> (_("unsupported")(0)("source") = ujson.Null),
        "more frames than provenanceDepth" -> (_("options")("provenanceDepth") = 0))

      // A foreign model next to a refusal blocks the retry. The owner must remove it.
      write(out.lean, "foreign")
      intercept[java.nio.file.FileAlreadyExistsException](out.invalidate())
      assert(read(out.manifest) == text && read(out.lean) == "foreign")
      Files.delete(out.lean)
      out.invalidate()
      assert(files(target(config)).isEmpty)
      // The same check guards publication.
      intercept[IllegalArgumentException](out.diagnostic(NativeManifest.unsupported(run, out.names, Nil)))
      assert(files(target(config)).isEmpty)
    }

    test("publication refuses metadata that does not describe the staged model") {
      val o = publish("seal")(new Gate)
      val directory = o.out.manifest.getParent
      o.out.invalidate()
      def fails(why: String)(edit: NativeManifest.Run => NativeManifest.Run): Unit = {
        val error = intercept[IllegalArgumentException](seal(o.out, o.snapshot, edit(o.run)))
        assert(error.getMessage.contains(why), error.getMessage)
        assert(files(directory).isEmpty, "a failed run left files")
      }
      fails("expected one name below options.namespace")(_.copy(options = LeanOptions("Demo")))
      fails("more frames than provenanceDepth")(_.copy(options = LeanOptions(provenanceDepth = 0)))
      fails("config.mergeAsyncProcess: expected false")(r => r.copy(config = r.config.copy(mergeAsyncProcess = true)))
      fails("the lowering mode must be Verilog")(r => r.copy(config = r.config.copy(mode = VHDL)))
      fails("duplicate key width")(_.copy(parameters = Some(Seq("width" -> "1", "width" -> "2"))))
      fails("lowercase UUID v4")(_.copy(id = new UUID(0, 0)))
      intercept[java.nio.charset.CharacterCodingException](seal(o.out, o.snapshot, o.run.copy(sourceRevision = Some("\ud800"))))
      val mismatch = intercept[java.io.IOException] {
        o.out.publish(stage => write(stage.resolve(o.out.names.lean), "other")) { _ =>
          NativeManifest.generated(o.run, o.out.names, o.snapshot, NativeOutputs.Generated("0" * 64, None))
        }
      }
      assert(mismatch.getMessage == "SpinalLean: manifest does not match staged output")
      val other = NativeOutputs.Names("Other", None)
      val renamed = new NativeOutputs(directory, other, NativeManifest.read)
      assert(intercept[IllegalArgumentException](seal(renamed, o.snapshot, o.run)).getMessage.contains("no component at Other"))
      assert(files(directory).isEmpty)
      seal(o.out, o.snapshot, o.run)
      assert(NativeManifest.read(o.out.names, Files.readAllBytes(o.out.manifest)) == NativeOutputs.Generated(digest(o.out.lean), None))
    }

    test("v1 reading stays permissive and separate") {
      import ManifestJson._
      val text = """{"a": [1, {"b": true}], "a": {"c": "x", "c": -2.5e+1, "d": {"e": {}}}, "a": "last"}"""
      assert(intercept[IllegalArgumentException](strict(text)).getMessage.endsWith("duplicate key a"))
      assert(legacy(text) == Obj(Seq("a" -> Null, "a" -> Obj(Seq("c" -> Str("x"), "c" -> Null, "d" -> Obj(Nil))), "a" -> Str("last"))))
      assert(strict("\r{\"a\": [1, {\"b\": true}, null, -2.5e+1]}") ==
        Obj(Seq("a" -> Arr(Seq(Literal("1"), Obj(Seq("b" -> Literal("true"))), Null, Literal("-2.5e+1"))))))
      intercept[IllegalArgumentException](legacy("\r{}"))
      val deep = "[" * 200000 + "]" * 200000
      assert(legacy(s"""{"x": $deep, "top": "T"}""") == Obj(Seq("x" -> Null, "top" -> Str("T"))))
      val names = NativeOutputs.Names("T", None)
      val error = intercept[IllegalArgumentException](NativeManifest.read(names, s"""{"schema": $deep}""".getBytes(UTF_8)))
      assert(error.getMessage.contains("schema: expected a string"))
    }
  }
}
