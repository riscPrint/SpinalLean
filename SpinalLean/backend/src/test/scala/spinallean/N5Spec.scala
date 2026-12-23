package spinallean {
  import spinal.core._

  // Keep the fixtures outside the compiler package so provenance includes their Scala frames.
  object N5Fixtures {
    /** The N1 example. */
    class Top extends Component {
      val x = in Bool()
      val y = out Bool()
      y := !x
    }

    class Acc extends Component {
      val a = in UInt (4 bits)
      val q = out UInt (4 bits)
      val r = Reg(UInt(4 bits)) init 0
      r := r + a
      q := r
    }

    /** `cross` is a SystemVerilog keyword. Name allocation renames this top to `Cross_1`. */
    class Cross extends Component {
      val x = in Bool()
      val y = out Bool()
      y := x
    }

    /** The same definition name with and without an unmarked clock crossing. */
    class Crossing(bad: Boolean) extends Component {
      val x = in Bool()
      val y = out Bool()
      val source = RegNext(x)
      if (bad) y := ClockDomain.external("other", ClockDomainConfig(resetKind = SYNC))(RegNext(source))
      else y := RegNext(source)
    }

    /** A child whose name lookup during Lean translation leaves the DSL scope stack set once, if armed.
      * Then only the last `checkGlobalData` of `runChecked`, after the translation, can fail. */
    class Leaky(var armed: Boolean) extends Component {
      val x = in Bool()
      val y = out Bool()
      y := !x
      var fired = false
      override def getName(): String = {
        if (armed && Thread.currentThread.getStackTrace.exists(_.getClassName.startsWith("spinal.core.internals.lean.Translator"))) {
          armed = false
          fired = true
          DslScopeStack.set(dslBody)
        }
        super.getName()
      }
    }

    class Holder(armed: Boolean) extends Component {
      val x = in Bool()
      val y = out Bool()
      val leaky = new Leaky(armed)
      leaky.x := x
      y := leaky.y
    }

    /** `t := y` instead of `t := !x` makes a combinational loop that PhaseCheckCombinationalLoops refuses. */
    class Ring extends Component {
      val x = in Bool()
      val y = out Bool()
      val t = Bool()
      t := !x
      y := t
    }

    /** One assertion. SpinalHDL drops it at construction when `noAssert` is set. */
    class Asserting extends Component {
      val x = in Bool()
      val y = out Bool()
      y := !x
      assert(x, "x must be high")
    }

    /** A switch over a register: a shape that both translations of a call must agree on. */
    class Shapes extends Component {
      val sel = in UInt (2 bits)
      val a = in UInt (4 bits)
      val q = out UInt (4 bits)
      val r = Reg(UInt(4 bits)) init 3
      switch(sel) { is(0) { r := a }; is(1) { r := r + 1 }; default { r := 0 } }
      q := r
    }

    class Enumerated extends Component {
      object State extends SpinalEnum { val idle, run, done = newElement() }
      val sel = in(State())
      val q = out Bool()
      q := sel === State.run
    }

    class Memory extends Component {
      val addr = in UInt (2 bits)
      val data = in Bits (4 bits)
      val q = out Bits (4 bits)
      val mem = Mem(Bits(4 bits), 4)
      mem.write(addr, data)
      q := mem.readSync(addr)
    }

    // Fixtures for in-place edits after the checks. Each edit changes one field that the translation reads.
    class BitPick extends Component { val x = in Bits (4 bits); val y = out Bool(); y := x(0) }
    class RangePick extends Component { val x = in Bits (8 bits); val y = out Bits (4 bits); y := x(3 downto 0) }
    class Halves extends Component {
      val a, b = in Bits (2 bits)
      val y = out Bits (4 bits)
      y(1 downto 0) := a
      y(3 downto 2) := b
    }
    class Pair extends Component { val a, b = in Bool(); val y = out Bits (2 bits); y(0) := a; y(1) := b }
    class Masked extends Component {
      val x = in Bits (2 bits)
      val y = out Bool()
      switch(x) { is(M"1-") { y := True }; default { y := False } }
    }
    class Lit extends Component { val y = out UInt (4 bits); y := U(3, 4 bits) }
    class Picked extends Component {
      val sel = in UInt (2 bits)
      val a, b, c, d = in Bool()
      val y = out Bool()
      y := Vec(a, b, c, d)(sel)
    }
    class Scoped extends Component {
      val c, a = in Bool()
      val y = out Bool()
      y := False
      when(c) { y := a }
    }
    /** Two instances of `Top` that share their Lean code. */
    class Pairs extends Component {
      val x = in Bool()
      val y, z = out Bool()
      val p, q = new Top
      p.x := x
      q.x := !x
      y := p.y
      z := q.y
    }
    /** A child whose bit index is the only difference an edit makes: the parent's text and the coverage stay equal. */
    class PickPair extends Component {
      val x = in Bits (4 bits)
      val y = out Bool()
      val k = new BitPick
      k.x := x
      y := k.y
    }
    /** `randBoot` is refused. With `asserting`, the assertion is a second refused construct. */
    class Booted(asserting: Boolean) extends Component {
      val a = in UInt (4 bits)
      val q = out UInt (4 bits)
      val r = Reg(UInt(4 bits)) randBoot()
      r := r + a
      q := r
      if (asserting) assert(a =/= 0, "a must not be zero")
    }
    /** `Acc` with a register marked as a clock crossing, so that `PhaseDevice` calls the device handler. */
    class Marked extends Component {
      val a = in UInt (4 bits)
      val q = out UInt (4 bits)
      val r = Reg(UInt(4 bits)) init 0 addTag (crossClockDomain)
      r := r + a
      q := r
    }
  }

  /** `Top` with `y := x`, for the Lean of an inserter edit made before the checks. */
  object N5Same {
    class Top extends Component {
      val x = in Bool()
      val y = out Bool()
      y := x
    }
  }

  class N5Spec extends spinal.core.internals.lean.N5Checks
}

package spinal.core.internals.lean {
  import java.io.{File, IOException}
  import java.nio.charset.StandardCharsets.UTF_8
  import java.nio.file.{FileAlreadyExistsException, Files, Path, Paths}
  import java.security.MessageDigest
  import java.util.UUID

  import org.scalatest.funsuite.AnyFunSuite
  import spinal.core._
  import spinal.core.internals._
  import spinallean.TestRun
  import spinallean.N5Fixtures._
  import spinallean.N5mFixtures.Divide

  import scala.collection.mutable.ArrayBuffer

  abstract class N5Checks extends AnyFunSuite {
    private def read(path: Path): String = new String(Files.readAllBytes(path), UTF_8)
    private def sha(path: Path): String =
      MessageDigest.getInstance("SHA-256").digest(Files.readAllBytes(path)).map(b => f"${b & 0xff}%02x").mkString
    private def dir(config: SpinalConfig): Path = Paths.get(config.targetDirectory).toAbsolutePath
    /** Every file name and its bytes, or an empty map for a missing directory. */
    private def files(dir: Path): Map[String, String] =
      Option(dir.toFile.listFiles()).toSeq.flatten.map(f => f.getName -> read(f.toPath)).toMap
    private def json(r: LeanOnlyReport[_]): ujson.Value = ujson.read(read(r.manifest.toPath))
    private def fresh(name: String): File = {
      val d = new File(s"target/lean-tests/$name")
      def delete(f: File): Unit = { Option(f.listFiles).toSeq.flatten.foreach(delete); f.delete() }
      delete(d)
      d
    }
    private def deleteTree(p: Path): Unit = {
      if (Files.isDirectory(p, java.nio.file.LinkOption.NOFOLLOW_LINKS)) Option(p.toFile.listFiles).toSeq.flatten.foreach(f => deleteTree(f.toPath))
      Files.deleteIfExists(p)
    }

    /** The strict reader and the report must describe the same standalone files. */
    private def published[T <: Component](r: LeanOnlyReport[T], top: String, namespace: String): ujson.Value = {
      val d = r.lean.toPath.getParent
      assert(r.manifest.toPath.getParent == d)
      assert(files(d).keySet == Set(s"$top.lean", s"$top.spinallean.json"), "standalone output wrote other files")
      assert(NativeManifest.read(NativeOutputs.Names(top, None), Files.readAllBytes(r.manifest.toPath)) ==
        NativeOutputs.Generated(sha(r.lean.toPath), None))
      val m = json(r)
      assert(m("schema").str.startsWith("spinallean.generated."))
      assert(m("schema").str.endsWith(".v2") && m("status").str == "GENERATED" && m("mode").str == "lean")
      assert(m("top").str == top && !m.obj.contains("rtl"))
      assert(m("runId").str == r.runId.toString && r.runId.version == 4 && r.runId.variant == 2)
      assert(m("lean")("eval").str == s"$namespace.$top.eval")
      assert(m("config")("mode").str == "Verilog")
      assert(r.design.top.module.namespace == s"$namespace.$top")
      // The actual Spinal report of the checked elaboration, with no RTL sources.
      val s = r.spinal
      assert(s.toplevel eq r.design.top.component)
      assert(s.toplevelName == top)
      assert(s.generatedSourcesPaths.isEmpty && s.rtlSourcesPaths.isEmpty)
      assert(s.globalData.isInstanceOf[LocatedGlobalData], "report kept the compiler state replaced by provenance")
      assert(s.toplevel.globalData eq s.globalData)
      assert(s.globalData.config.mode == Verilog)
      m
    }

    test("both overloads emit only Lean and a strict v2 manifest from one elaboration") {
      var calls = 0
      def gen: Top = { calls += 1; new Top }
      val a: LeanOnlyReport[Top] = TestRun.config("n5-default").generateLean(gen)
      assert(calls == 1)
      val b: LeanOnlyReport[Top] = TestRun.config("n5-custom").generateLean(LeanOptions("Demo", 0))(gen)
      assert(calls == 2)
      val ma = published(a, "Top", "SpinalLean.Generated")
      val mb = published(b, "Top", "Demo")
      assert(ma("options")("provenanceDepth").num == 8 && mb("options")("provenanceDepth").num == 0)
      assert(a.design.top.module.inputs.head.source.map(_.file).contains("N5Spec.scala"))
      assert(b.design.top.module.inputs.head.source.isEmpty)
      assert(a.runId != b.runId)
      assert(a.lean.getCanonicalFile == new File("target/lean-tests/n5-default/Top.lean").getCanonicalFile)
      assertTypeError("a.rtl")
      assertTypeError("val r: LeanReport[Top] = a")
    }

    test("the facade import keeps explicit pairs and loses generateLean to the native member") {
      import spinallean.SpinalLean._
      val native: LeanOnlyReport[Top] = TestRun.config("n5-member").generateLean(new Top)
      published(native, "Top", "SpinalLean.Generated")
      val pair: LeanReport[Top] = TestRun.config("n5-pair").generateLeanWithVerilog(new Top)
      assert(pair.rtl.isFile && pair.runId.isEmpty)
      assert(ujson.read(read(pair.manifest.toPath))("schema").str == "spinallean.generated.v1")
      assert(Files.readAllBytes(native.lean.toPath).sameElements(Files.readAllBytes(pair.lean.toPath)))
    }

    test("standalone Lean bytes equal the paired v1 Lean of the same design and options") {
      for ((name, options, gen) <- Seq[(String, LeanOptions, () => Component)](
        ("top", LeanOptions(), () => new Top), ("top-demo", LeanOptions("Demo", 0), () => new Top),
        ("acc", LeanOptions(), () => new Acc), ("acc-demo", LeanOptions("Demo.Sub", 2), () => new Acc))) {
        val native = TestRun.sync(s"n5-bytes-$name").generateLean(options)(gen())
        val pair = spinallean.SpinalLean.generate(TestRun.sync(s"n5-bytes-$name-v1"), options)(gen())
        val top = native.design.top.module.namespace.split('.').last
        val m = published(native, top, options.namespace)
        assert(read(native.lean.toPath) == read(pair.lean.toPath), s"$name: Lean bytes differ")
        assert(m("schema").str == (if (top == "Acc") "spinallean.generated.sequential.v2" else "spinallean.generated.v2"))
      }
    }

    test("a failing generator or compiler check runs once, keeps its error and publishes nothing") {
      val boom = new RuntimeException("generator failed")
      var calls = 0
      def failing: Top = { calls += 1; throw boom }
      val missing = fresh("n5-throw")
      val thrown = intercept[RuntimeException](SpinalConfig(targetDirectory = missing.getPath).generateLean(failing))
      assert(thrown eq boom, "the original failure was replaced")
      assert(calls == 1, "the generator ran again after a failure")
      assert(!missing.exists, "a failed elaboration created the target directory")

      // A clock crossing fails after naming. The prior result of that top is already invalid.
      val config = TestRun.sync("n5-crossing")
      published(config.generateLean(new Crossing(false)), "Crossing", "SpinalLean.Generated")
      calls = 0
      intercept[SpinalExit](config.generateLean { calls += 1; new Crossing(true) })
      assert(calls == 1, "the generator ran again after a failed check")
      assert(files(dir(config)).isEmpty, "a failed check left or published files")

      // The retrying Verilog entry point evaluates the same failing generator twice.
      calls = 0
      intercept[RuntimeException](TestRun.config("n5-retry").generateVerilog(failing))
      assert(calls == 2)
    }

    test("every invalid option is refused before the generator runs") {
      val target = fresh("n5-preflight")
      val base = SpinalConfig(targetDirectory = target.getPath)
      val bad = Seq[(String, SpinalConfig, LeanOptions)](
        ("mode", base.copy(mode = Verilog), LeanOptions()),
        ("mode", base.copy(mode = VHDL), LeanOptions()),
        ("mode", base.copy(mode = SystemVerilog), LeanOptions()),
        ("netlistFileName", base.copy(netlistFileName = "Top.v"), LeanOptions()),
        ("oneFilePerComponent", base.copy(oneFilePerComponent = true), LeanOptions()),
        ("mergeAsyncProcess", base.copy(mergeAsyncProcess = true), LeanOptions()),
        ("svInterface", base.copy(svInterface = true), LeanOptions()),
        ("emitFullComponentBindings", base.copy(emitFullComponentBindings = false), LeanOptions()),
        ("singleTopLevel", base.copy(singleTopLevel = false), LeanOptions()),
        ("noAssert", base.copy(noAssert = true), LeanOptions()),
        ("noAssert", base.withoutAssert, LeanOptions()),
        ("targetDirectory", base.copy(targetDirectory = null), LeanOptions()),
        ("targetDirectory", base.copy(targetDirectory = ""), LeanOptions()),
        ("options", base, null),
        ("namespace", base, LeanOptions(null)),
        ("namespace", base, LeanOptions("")),
        ("namespace", base, LeanOptions("Demo.")),
        ("namespace", base, LeanOptions("a..b")),
        ("namespace", base, LeanOptions("1a")),
        ("namespace", base, LeanOptions("_a")),
        ("namespace", base, LeanOptions("Démo")),
        ("namespace", base, LeanOptions("Demo.def")),
        ("namespace", base, LeanOptions("Demo.SpinalLean")),
        ("provenanceDepth", base, LeanOptions(provenanceDepth = -1)))
      for ((option, config, options) <- bad) {
        var calls = 0
        val e = intercept[IllegalArgumentException](config.generateLean(options) { calls += 1; new Top })
        assert(e.getMessage.contains(s"SpinalLean: $option "), s"wrong option for $option: ${e.getMessage}")
        assert(calls == 0, s"$option: generator ran before the check")
        assert(!target.exists, s"$option: created the target directory")
      }
      for (ok <- Seq("SpinalLean", "SpinalLean.Generated", "A.b_1.C2")) {
        val r = TestRun.config("n5-ns-" + ok).generateLean(LeanOptions(ok))(new Top)
        published(r, "Top", ok)
      }
    }

    test("the caller's configuration is copied and its policies are kept") {
      val setting = ScopeProperty("outside")
      val config = TestRun.config("n5-isolation").setScopeProperty(setting, "inside")
      config.flags += "user flag"
      var transforms, inserts, seen = 0
      config.transformationPhases += new PhaseDummy(transforms += 1)
      config.phasesInserters += { _ => inserts += 1 }
      val flags = config.flags.toSet
      for (round <- 1 to 2) {
        val r = config.generateLean { assert(setting.get == "inside"); seen += 1; new Top }
        published(r, "Top", "SpinalLean.Generated")
        assert(transforms == round && inserts == round && seen == round)
        assert(json(r)("config")("memBlackBoxers").arr.map(_.str).toList == List(classOf[PhaseMemBlackBoxingDefault].getName))
        assert(r.spinal.globalData.config ne config)
      }
      assert(config.mode == null && config.memBlackBoxers.isEmpty && config.transformationPhases.size == 1 &&
        config.phasesInserters.size == 1 && config.flags.toSet == flags && config.debugComponents.isEmpty &&
        config.scopeProperties.size == 1 && config.targetDirectory == "target/lean-tests/n5-isolation",
        "generation changed the caller's configuration")

      // A configured memory policy replaces the default one.
      val custom = TestRun.config("n5-policy").addStandardMemBlackboxing(blackboxAll)
      val user = custom.memBlackBoxers.toList
      val r = custom.generateLean(new Top)
      assert(json(r)("config")("memBlackBoxers").arr.size == 1 && custom.memBlackBoxers.toList == user)
    }

    // N4b order of the checked phases, between elaboration and PhaseGetInfoRTL.
    private val checked = """
      PhaseDeviceSpecifics PhaseApplyIoDefault PhaseNameNodesByReflection PhaseCollectAndNameEnum
      PhaseCheckIoBundle PhaseCheckHierarchy PhaseAnalog PhaseNextifyReg PhaseRemoveUselessStuff
      PhaseRemoveIntermediateUnnameds PhasePullClockDomains PhaseInferEnumEncodings PhaseInferWidth
      PhaseNormalizeNodeInputs PhaseRemoveIntermediateUnnameds PhaseSimplifyNodes PhaseCompletSwitchCases
      PhaseRemoveUselessStuff PhaseRemoveIntermediateUnnameds PhaseCheck_noLatchNoOverride
      PhaseCheck_noRegisterAsLatch PhaseCheckCombinationalLoops PhaseCheckCrossClock PhasePropagateNames
      PhaseObfuscate PhaseAllocateNames PhaseDevice
    """.trim.split("\\s+").toList

    test("no RTL printer is constructed or run, and allowed inserters see the final phase list") {
      val config = TestRun.config("n5-no-printer")
      var phases: List[Phase] = Nil
      var marks = 0
      config.phasesInserters += { list =>
        list.insert(list.indexWhere(_.isInstanceOf[PhaseGetInfoRTL]), new PhaseDummy(marks += 1))
      }
      config.phasesInserters += { list => phases = list.toList }
      val r = config.generateLean(new Top)
      published(r, "Top", "SpinalLean.Generated")
      assert(marks == 1)
      assert(!phases.exists(p => p.isInstanceOf[PhaseVerilog] || p.isInstanceOf[PhaseVhdl]), "an RTL printer was constructed")
      def native(p: Phase): Boolean = p.getClass.getName.startsWith("spinal.core.internals.lean.")
      val names = phases.map(p => if (native(p)) "lean" else p.getClass.getSimpleName)
      val naming = checked.indexOf("PhaseNameNodesByReflection")
      val crossing = checked.indexOf("PhaseCheckCrossClock")
      assert(names == List("lean", "PhaseCreateComponent", "lean", "PhaseDummy", "PhaseMemBlackBoxingDefault") ++
        checked.take(naming + 1) ++ List("lean") ++ checked.slice(naming + 1, crossing + 1) ++ List("lean") ++
        checked.drop(crossing + 1) ++ List("PhaseDummy", "PhaseGetInfoRTL", "lean"))
      assert(!files(dir(config)).keySet.exists(n => n.endsWith(".v") || n.endsWith(".sv") || n.endsWith(".vhd")))
    }

    test("inserters cannot add a printer or remove, duplicate, reorder or follow required phases") {
      def at(list: ArrayBuffer[Phase], f: Phase => Boolean): Int = { val i = list.indexWhere(f); assert(i >= 0); i }
      def cross(list: ArrayBuffer[Phase]): Int = at(list, _.isInstanceOf[PhaseCheckCrossClock])
      def boundary(list: ArrayBuffer[Phase]): Int = at(list, _.isInstanceOf[PhaseGetInfoRTL])
      val edits = Seq[(String, String, ArrayBuffer[Phase] => Unit)](
        ("printer", "added an RTL printer", l => l.insert(boundary(l), new PhaseVerilog(new PhaseContext(SpinalConfig()), new SpinalReport[Component]))),
        ("remove", "removed, duplicated or reordered", l => l.remove(cross(l))),
        ("duplicate", "removed, duplicated or reordered", l => l.insert(cross(l), l(cross(l)))),
        ("reorder", "removed, duplicated or reordered", l => l.insert(cross(l) - 1, l.remove(cross(l)))),
        ("append", "after PhaseGetInfoRTL", l => l += new PhaseDummy(())),
        ("after boundary", "after PhaseGetInfoRTL", l => l.insert(boundary(l) + 1, new PhaseDummy(()))),
        ("split provenance", "separated elaboration", l => l.insert(at(l, _.isInstanceOf[PhaseCreateComponent]) + 1, new PhaseDummy(()))),
        ("second elaboration", "added an elaboration phase", l => l.insert(boundary(l), new PhaseCreateComponent(new Top)(null))),
        ("inside the checks", "between PhaseCheckIoBundle and the end of the checks",
          l => l.insert(at(l, _.isInstanceOf[PhaseInferWidth]) + 1, new PhaseDummy(()))),
        ("before the first check", "between PhaseCheckIoBundle and the end of the checks",
          l => l.insert(at(l, _.isInstanceOf[PhaseCheckIoBundle]) + 1, new PhaseDummy(()))),
        ("directly after the last check", "between PhaseCheckIoBundle and the end of the checks",
          l => l.insert(cross(l) + 1, new PhaseDummy(()))),
        ("netlist phase after the checks", "added a netlist phase after PhaseCheckIoBundle",
          l => l.insert(boundary(l), new PhaseNetlist { override def impl(pc: PhaseContext): Unit = () })),
        ("netlist phase inside the checks", "between PhaseCheckIoBundle and the end of the checks",
          l => l.insert(cross(l), new PhaseNetlist { override def impl(pc: PhaseContext): Unit = () })))
      for ((name, why, edit) <- edits) {
        val target = fresh(s"n5-edit-$name")
        val config = SpinalConfig(targetDirectory = target.getPath)
        config.phasesInserters += edit
        var calls = 0
        val e = withClue(s"$name: ")(intercept[IllegalArgumentException](config.generateLean { calls += 1; new Top }))
        assert(e.getMessage.startsWith("SpinalLean: phasesInserters ") && e.getMessage.contains(why), s"$name: ${e.getMessage}")
        assert(calls == 0 && !target.exists, s"$name: generated before the check")
      }
    }

    test("an inserter that adds a null phase is refused before elaboration") {
      val target = fresh("n5-edit-null")
      val config = SpinalConfig(targetDirectory = target.getPath)
      config.phasesInserters += { l => l.insert(0, null) }
      var calls = 0
      val e = scala.util.Try(config.generateLean { calls += 1; new Top }).failed.getOrElse(null)
      assert(e.isInstanceOf[IllegalArgumentException] && e.getMessage == "SpinalLean: phasesInserters added a null phase",
        s"a null phase was not refused before elaboration: $e")
      assert(calls == 0 && !target.exists, "null: generated before the check")
    }

    test("a failure in the last global check after translation publishes nothing, and the next call works") {
      val config = TestRun.sync("n5-late-check")
      published(config.generateLean(new Holder(false)), "Holder", "SpinalLean.Generated")
      var holder: Holder = null
      var calls = 0
      intercept[SpinalExit](config.generateLean { calls += 1; holder = new Holder(true); holder })
      assert(calls == 1 && holder.leaky.fired, "the translation did not leave the DSL scope stack set")
      assert(files(dir(config)).isEmpty, "published before the last global check of runChecked")
      published(config.generateLean(new Holder(false)), "Holder", "SpinalLean.Generated")
    }

    test("a user phase that edits the private configuration leaves the caller's configuration alone") {
      val setting = ScopeProperty("n5-outside")
      val config = TestRun.config("n5-mutate").setScopeProperty(setting, "kept")
      config.flags += "user flag"
      var runs = 0
      config.transformationPhases += new PhaseMisc {
        override def impl(pc: PhaseContext): Unit = {
          runs += 1
          pc.config.flags += "phase flag"
          pc.config.scopeProperties.clear()
          pc.config.debugComponents += classOf[Top]
          pc.config.phasesInserters.clear()
          pc.config.memBlackBoxers.clear()
          pc.config.transformationPhases.clear()
        }
      }
      config.phasesInserters += { _ => () }
      val flags = config.flags.toSet
      for (round <- 1 to 2) {
        val r = config.generateLean { assert(setting.get == "kept"); new Top }
        published(r, "Top", "SpinalLean.Generated")
        assert(runs == round)
        assert(config.flags.toSet == flags, "a user phase changed the caller's flags")
        assert(config.scopeProperties.size == 1 && config.scopeProperties.get(setting).contains("kept"),
          "a user phase changed the caller's scope properties")
        assert(config.debugComponents.isEmpty && config.phasesInserters.size == 1 && config.memBlackBoxers.isEmpty &&
          config.transformationPhases.size == 1, "a user phase changed the caller's phase lists")
      }
    }

    test("existing directory aliases resolve, a link at the target is refused and ~ expands") {
      // Do not resolve the temporary root. On macOS it lies below the /var link.
      val root = Files.createTempDirectory("n5-dirs-")
      try {
        val real = Files.createDirectory(root.resolve("real"))
        Files.createSymbolicLink(root.resolve("alias"), real)
        val viaAlias = SpinalConfig(targetDirectory = root.resolve("alias/out").toString).generateLean(new Top)
        published(viaAlias, "Top", "SpinalLean.Generated")
        assert(viaAlias.lean.toPath == real.toRealPath().resolve("out/Top.lean"))
        assert(viaAlias.spinal.globalData.config.targetDirectory == real.toRealPath().resolve("out").toString)

        val dotted = SpinalConfig(targetDirectory = root.resolve("alias/out/../out2/.").toString).generateLean(new Top)
        assert(dotted.lean.toPath == real.toRealPath().resolve("out2/Top.lean"))

        // A link at the target directory itself is not followed.
        val elsewhere = Files.createDirectory(root.resolve("elsewhere"))
        Files.write(elsewhere.resolve("Top.lean"), "foreign".getBytes(UTF_8))
        Files.createSymbolicLink(root.resolve("link"), elsewhere)
        val e = intercept[IOException](SpinalConfig(targetDirectory = root.resolve("link").toString).generateLean(new Top))
        assert(e.getMessage.contains("symbolic link"), e.getMessage)
        assert(files(elsewhere) == Map("Top.lean" -> "foreign"))
        val dot = intercept[IOException](SpinalConfig(targetDirectory = root.resolve("link/.").toString).generateLean(new Top))
        assert(dot.getMessage.contains("symbolic link"), dot.getMessage)
        assert(files(elsewhere) == Map("Top.lean" -> "foreign"))
        assert(NativeStandalone.physical(root.resolve("link").toString) == root.toRealPath().resolve("link"))

        val home = System.getProperty("user.home")
        System.setProperty("user.home", root.toString)
        try {
          val r = SpinalConfig(targetDirectory = "~/home-out").generateLean(new Top)
          assert(r.lean.toPath == root.toRealPath().resolve("home-out/Top.lean"))
        } finally System.setProperty("user.home", home)
      } finally deleteTree(root)
    }

    test("a prior result is replaced only when the strict reader and both hashes permit it") {
      val config = TestRun.config("n5-prior")
      val d = dir(config)
      Files.write(d.resolve("Other.v"), "module Other; endmodule\n".getBytes(UTF_8))
      val first = config.generateLean(new Top)
      val second = config.generateLean(new Top)
      assert(first.runId != second.runId && json(second)("runId").str == second.runId.toString)
      assert(files(d).keySet == Set("Top.lean", "Top.spinallean.json", "Other.v"))

      def refused[E <: Throwable](why: String)(implicit tag: scala.reflect.ClassTag[E]): Unit = {
        val before = files(d)
        var calls = 0
        val e = intercept[E](config.generateLean { calls += 1; new Top })
        assert(e.getMessage.contains(why), e.getMessage)
        assert(calls == 1 && files(d) == before, s"refusal changed files: $why")
      }
      Files.write(d.resolve("Top.lean"), "edited".getBytes(UTF_8))
      refused[IOException]("SHA-256 mismatch")
      Files.delete(d.resolve("Top.spinallean.json"))
      refused[FileAlreadyExistsException]("Top.lean")
      Files.delete(d.resolve("Top.lean"))

      // A v1 pair in the same directory is foreign to native output.
      spinallean.SpinalLean.generate(config)(new Top)
      refused[IllegalArgumentException]("invalid v2 manifest")
      assert(files(d).keySet == Set("Top.lean", "Top.v", "Top.spinallean.json", "Other.v"))
    }

    test("a top renamed by name allocation is checked under both names") {
      val config = TestRun.config("n5-rename")
      val d = dir(config)
      val first = config.generateLean(new Cross)
      published(first, "Cross_1", "SpinalLean.Generated")
      // The second run invalidates the first under the allocated name before it publishes.
      val second = config.generateLean(new Cross)
      published(second, "Cross_1", "SpinalLean.Generated")
      assert(first.runId != second.runId)
      // The check after reflection naming uses the original name.
      Files.write(d.resolve("Cross.lean"), "foreign".getBytes(UTF_8))
      val before = files(d)
      val e = intercept[FileAlreadyExistsException](config.generateLean(new Cross))
      assert(e.getMessage.endsWith("Cross.lean") && files(d) == before)
    }

    /** An inserter that adds a phase running `edit` directly before PhaseGetInfoRTL, after every check. */
    private def late(config: SpinalConfig)(edit: PhaseContext => Unit): SpinalConfig = {
      config.phasesInserters += { l =>
        l.insert(l.indexWhere(_.isInstanceOf[PhaseGetInfoRTL]), new PhaseMisc { override def impl(pc: PhaseContext): Unit = edit(pc) })
      }
      config
    }
    private def assignment(pc: PhaseContext, target: BaseType): DataAssignmentStatement = {
      var found: DataAssignmentStatement = null
      pc.walkStatements { case s: DataAssignmentStatement if s.target eq target => found = s; case _ => }
      assert(found != null)
      found
    }
    /** The first statement or expression that `pick` accepts, in walk order. */
    private def first[T](pc: PhaseContext)(pick: PartialFunction[Any, T]): T = {
      var found: Option[T] = None
      pc.walkStatements { s =>
        if (found.isEmpty && pick.isDefinedAt(s)) found = Some(pick(s))
        s.walkExpression(e => if (found.isEmpty && pick.isDefinedAt(e)) found = Some(pick(e)))
      }
      found.getOrElse(fail("edit target not found"))
    }
    /** A prior result, then `edit` after the checks: the call must throw the graph diagnostic,
      * run the generator once and leave the directory empty. */
    private def refusedLate(name: String, top: String, gen: () => Component, edit: PhaseContext => Unit): Unit = {
      val config = TestRun.sync(s"n5-late-$name")
      // A prior result of the same top, or its refusal, must not survive the refused call.
      scala.util.Try(config.generateLean(gen())) match {
        case scala.util.Success(r) => published(r, top, "SpinalLean.Generated")
        case scala.util.Failure(e) =>
          assert(e.isInstanceOf[UnsupportedDesignException], s"$name: prior run: $e")
          assert(files(dir(config)).keySet == Set(s"$top.spinallean.json"), s"$name: no prior refusal manifest")
      }
      var calls = 0
      val e = withClue(s"$name: ")(intercept[IllegalStateException](late(config)(edit).generateLean { calls += 1; gen() }))
      assert(e.getMessage.startsWith("SpinalLean: a phase changed the graph after PhaseCheckCrossClock"), s"$name: ${e.getMessage}")
      assert(calls == 1, s"$name: the generator ran again")
      assert(files(dir(config)).isEmpty, s"$name: a graph edited after the checks left or published files")
    }

    test("a phase after the checks that edits the graph without declaring it publishes nothing") {
      def acc(pc: PhaseContext): Acc = pc.topLevel.asInstanceOf[Acc]
      val edits = Seq[(String, String, () => Component, PhaseContext => Unit)](
        ("source", "Top", () => new Top, pc => { val t = pc.topLevel.asInstanceOf[Top]; assignment(pc, t.y).source = t.x }),
        ("loop", "Ring", () => new Ring, pc => { val t = pc.topLevel.asInstanceOf[Ring]; assignment(pc, t.t).source = t.y }),
        ("removed statement", "Acc", () => new Acc, pc => assignment(pc, acc(pc).q).removeStatement()),
        ("register kind", "Acc", () => new Acc, pc => acc(pc).r.setAsComb()),
        ("clock domain", "Acc", () => new Acc, pc => {
          val cd = acc(pc).r.clockDomain
          acc(pc).r.clockDomain = cd.copy(config = cd.config.copy(clockEdge = FALLING))
        }))
      for ((name, top, gen, edit) <- edits) refusedLate(name, top, gen, edit)
      // The loop edit is the design that the loop check refuses when it sees the edit.
      val early = TestRun.sync("n5-early-loop")
      early.phasesInserters += { l =>
        l.insert(l.indexWhere(_.isInstanceOf[PhaseCheckIoBundle]), new PhaseNetlist {
          override def impl(pc: PhaseContext): Unit = { val t = pc.topLevel.asInstanceOf[Ring]; assignment(pc, t.t).source = t.y }
        })
      }
      intercept[SpinalExit](early.generateLean(new Ring))
      assert(files(dir(early)).isEmpty)
    }

    test("instrumentation after the checks and netlist edits before them still publish") {
      // A reading phase and a user check after the last check, and a progress phase at the boundary.
      val config = TestRun.sync("n5-instrument")
      var statements, checks = 0
      late(config)(pc => pc.walkStatements(_ => statements += 1))
      config.phasesInserters += { l =>
        l.insert(l.indexWhere(_.isInstanceOf[PhaseGetInfoRTL]), new PhaseCheck {
          override def impl(pc: PhaseContext): Unit = pc.walkComponents(_ => checks += 1)
        })
      }
      config.phasesInserters += { l => l.insert(l.indexWhere(_.isInstanceOf[PhaseGetInfoRTL]), new PhaseDummy(SpinalProgress("n5 mark"))) }
      val plain = TestRun.sync("n5-instrument-plain").generateLean(LeanOptions(provenanceDepth = 0))(new Acc)
      val r = config.generateLean(LeanOptions(provenanceDepth = 0))(new Acc)
      published(r, "Acc", "SpinalLean.Generated")
      assert(statements > 0 && checks == 1)
      assert(read(r.lean.toPath) == read(plain.lean.toPath))

      // A declared netlist edit before PhaseCheckIoBundle passes every check and reaches the model.
      val before = TestRun.config("n5-edit-early")
      before.phasesInserters += { l =>
        l.insert(l.indexWhere(_.isInstanceOf[PhaseCheckIoBundle]), new PhaseNetlist {
          override def impl(pc: PhaseContext): Unit = { val t = pc.topLevel.asInstanceOf[Top]; assignment(pc, t.y).source = t.x }
        })
      }
      val edited = before.generateLean(LeanOptions(provenanceDepth = 0))(new Top)
      published(edited, "Top", "SpinalLean.Generated")
      val same = TestRun.config("n5-edit-same").generateLean(LeanOptions(provenanceDepth = 0))(new spinallean.N5Same.Top)
      val original = TestRun.config("n5-edit-original").generateLean(LeanOptions(provenanceDepth = 0))(new Top)
      assert(read(edited.lean.toPath) == read(same.lean.toPath), "the model does not hold the edit made before the checks")
      assert(read(edited.lean.toPath) != read(original.lean.toPath))

      // Names change after the last check. The comparison must ignore them.
      val obfuscated = TestRun.sync("n5-obfuscate").copy(obfuscateNames = true).generateLean(new Acc)
      assert(json(obfuscated)("status").str == "GENERATED")
    }

    test("an in-place edit after the checks of any field that the translation reads publishes nothing") {
      // Each case changes a value inside an existing node. Literal value, width and arity, scope,
      // hierarchy, offsets, switch keys, clock domain settings and tags that the translation reads.
      val edits = Seq[(String, String, () => Component, PhaseContext => Unit)](
        ("bit index", "BitPick", () => new BitPick, pc => first(pc) { case b: BitVectorBitAccessFixed => b }.bitId = 3),
        ("bit index out of range", "BitPick", () => new BitPick, pc => first(pc) { case b: BitVectorBitAccessFixed => b }.bitId = 9),
        ("range", "RangePick", () => new RangePick, pc => { val a = first(pc) { case b: BitVectorRangedAccessFixed => b }; a.hi = 7; a.lo = 4 }),
        ("ranged assignment", "Halves", () => new Halves, pc => {
          val a = first(pc) { case b: RangedAssignmentFixed if b.lo == 0 => b }; a.hi = 3; a.lo = 2
        }),
        ("bit assignment", "Pair", () => new Pair, pc => {
          var seen = List[BitAssignmentFixed]()
          pc.walkStatements(_.walkExpression { case b: BitAssignmentFixed => seen ::= b; case _ => })
          assert(seen.size == 2)
          seen.foreach(b => b.bitId = 1 - b.bitId)
        }),
        ("switch key", "Masked", () => new Masked, pc => first(pc) { case k: SwitchStatementKeyBool => k }.key = new MaskedLiteral(0, 2, 2)),
        ("literal value", "Lit", () => new Lit, pc => first(pc) { case l: UIntLiteral => l }.value = 5),
        ("literal width", "Lit", () => new Lit, pc => first(pc) { case l: UIntLiteral => l }.bitCount = 3),
        ("mux arity", "Picked", () => new Picked, pc => { val m = first(pc) { case m: Multiplexer => m }; m.inputs.remove(m.inputs.size - 1) }),
        ("scope", "Scoped", () => new Scoped, pc => {
          val t = pc.topLevel.asInstanceOf[Scoped]
          val s = first(pc) { case s: DataAssignmentStatement if (s.target eq t.y) && (s.source eq t.a) => s }
          s.removeStatementFromScope()
          t.dslBody.append(s)
        }),
        ("child source", "Pairs", () => new Pairs, pc => { val q = pc.topLevel.asInstanceOf[Pairs].q; assignment(pc, q.y).source = q.x }),
        ("child bit index", "PickPair", () => new PickPair, pc => first(pc) { case b: BitVectorBitAccessFixed => b }.bitId = 3),
        ("child order", "Pairs", () => new Pairs, pc => {
          val t = pc.topLevel
          val order = t.children.reverse
          t.children.clear()
          t.children ++= order
        }),
        ("reset level", "Acc", () => new Acc, pc => {
          val r = pc.topLevel.asInstanceOf[Acc].r
          r.clockDomain = r.clockDomain.copy(config = r.clockDomain.config.copy(resetActiveLevel = LOW))
        }),
        // The prior run of these is a refusal. Removing the tag must not turn it into a model.
        ("random boot", "Booted", () => new Booted(false), pc => pc.topLevel.asInstanceOf[Booted].r.removeTag(randomBoot)),
        ("refused design", "Booted", () => new Booted(true), pc => pc.topLevel.asInstanceOf[Booted].r.removeTag(randomBoot)))
      for ((name, top, gen, edit) <- edits) refusedLate(name, top, gen, edit)

      // The same out-of-range index made before the checks fails in SpinalHDL's own checks.
      val early = TestRun.sync("n5-early-bit")
      early.phasesInserters += { l =>
        l.insert(l.indexWhere(_.isInstanceOf[PhaseCheckIoBundle]), new PhaseNetlist {
          override def impl(pc: PhaseContext): Unit = first(pc) { case b: BitVectorBitAccessFixed => b }.bitId = 9
        })
      }
      intercept[SpinalExit](early.generateLean(new BitPick))
      assert(files(dir(early)).isEmpty)
    }

    test("changes after the checks that the translation does not read still publish") {
      val options = LeanOptions(provenanceDepth = 0)
      def plain(gen: => Component, name: String): String = read(TestRun.sync(s"n5-benign-$name-plain").generateLean(options)(gen).lean.toPath)
      def acc(pc: PhaseContext): Acc = pc.topLevel.asInstanceOf[Acc]
      // An equal clock domain object, an attribute and tags that the translation ignores.
      for ((name, edit) <- Seq[(String, PhaseContext => Unit)](
        ("domain copy", pc => acc(pc).r.clockDomain = acc(pc).r.clockDomain.copy()),
        ("attributes and tags", pc => { acc(pc).r.addAttribute("keep"); acc(pc).q.addTag(crossClockDomain); acc(pc).r.addTag(new SpinalTag {}) }))) {
        val r = late(TestRun.sync(s"n5-benign-$name"))(edit).generateLean(options)(new Acc)
        published(r, "Acc", "SpinalLean.Generated")
        assert(read(r.lean.toPath) == plain(new Acc, name), name)
      }
      // A name changed after the last check reaches the model as a name only.
      val renamed = late(TestRun.sync("n5-benign-rename"))(pc => acc(pc).r.overrideLocalName("renamed")).generateLean(options)(new Acc)
      published(renamed, "Acc", "SpinalLean.Generated")
      val text = read(renamed.lean.toPath)
      assert(text.contains("Next.renamed") && text.replace("renamed", "r") == plain(new Acc, "rename"), text)
      // A device handler that adds an attribute in PhaseDevice, after the checks.
      var calls = 0
      val device = TestRun.sync("n5-benign-device").copy(device = Device.XILINX, devicePhaseHandler = new PhaseDeviceDefault {
        override def onCrossClockBuffer(config: SpinalConfig, that: BaseType): Unit = { calls += 1; that.addAttribute("probe", "1") }
      })
      val r = device.generateLean(options)(new Marked)
      published(r, "Marked", "SpinalLean.Generated")
      assert(calls == 1 && read(r.lean.toPath) == plain(new Marked, "device"))
    }

    test("the checked translation accepts unchanged designs of every supported shape") {
      for ((name, gen) <- Seq[(String, () => Component)](
        ("conditional", () => new spinallean.Designs.Conditional), ("muxes", () => new spinallean.Designs.Muxes), ("slices", () => new spinallean.Designs.Slices),
        ("literals", () => new spinallean.Designs.Literals), ("hierarchy", () => new spinallean.Designs.Hierarchy), ("sharing", () => new spinallean.Designs.Sharing),
        ("alu", () => new spinallean.Designs.AluShapes), ("domains", () => new spinallean.SequentialDesigns.Domains),
        ("stateful", () => new spinallean.SequentialDesigns.StatefulHierarchy), ("shapes", () => new Shapes))) {
        val native = TestRun.sync(s"n5-shape-$name").generateLean(gen())
        val pair = spinallean.SpinalLean.generate(TestRun.sync(s"n5-shape-$name-v1"))(gen())
        assert(json(native)("status").str == "GENERATED", name)
        assert(read(native.lean.toPath) == read(pair.lean.toPath), s"$name: Lean bytes differ")
      }
      // Memories and enumerations are refused by the translation, after the checked translation agreed.
      for ((name, gen) <- Seq[(String, () => Component)](("memory", () => new Memory), ("enum", () => new Enumerated))) {
        val e = intercept[UnsupportedDesignException](TestRun.sync(s"n5-shape-$name").generateLean(gen()))
        assert(e.problems.nonEmpty, name)
      }
    }

    test("assertions are refused, and noAssert cannot hide them on either path") {
      // Native: an assertion is an unsupported statement with a strict refusal manifest.
      val native = TestRun.config("n5-assert")
      val e = intercept[UnsupportedDesignException](native.generateLean(new Asserting))
      assert(e.problems.exists(_.construct == "AssertStatement"), e.getMessage)
      assert(files(dir(native)).keySet == Set("Asserting.spinallean.json"))
      assert(NativeManifest.read(NativeOutputs.Names("Asserting", None),
        Files.readAllBytes(dir(native).resolve("Asserting.spinallean.json"))) == NativeOutputs.Diagnostic)
      // Native with noAssert: refused before the generator runs.
      val target = fresh("n5-noassert")
      var calls = 0
      val n = scala.util.Try(SpinalConfig(targetDirectory = target.getPath, noAssert = true).generateLean { calls += 1; new Asserting })
      assert(n.isFailure, "noAssert was accepted on the native path")
      assert(n.failed.get.isInstanceOf[IllegalArgumentException] && n.failed.get.getMessage.startsWith("SpinalLean: noAssert must be false"),
        n.failed.get.toString)
      assert(calls == 0 && !target.exists, "native noAssert: generated before the check")

      // Legacy paired v1: the same assertion is refused, and noAssert is refused before elaboration.
      val pair = TestRun.config("n5-assert-v1")
      val p = intercept[UnsupportedDesignException](spinallean.SpinalLean.generate(pair)(new Asserting))
      assert(p.problems.exists(_.construct == "AssertStatement"))
      val legacy = fresh("n5-noassert-v1")
      for ((entry, call) <- Seq[(String, SpinalConfig => Any)](
        ("generate", c => spinallean.SpinalLean.generate(c)(new Asserting)),
        ("attach", c => spinallean.SpinalLean.attach(c)),
        ("generateLeanWithVerilog", c => { import spinallean.SpinalLean._; c.generateLeanWithVerilog { calls += 1; new Asserting } }))) {
        calls = 0
        val l = scala.util.Try(call(SpinalConfig(targetDirectory = legacy.getPath).withoutAssert))
        assert(l.isFailure, s"noAssert was accepted on the legacy paired path by $entry")
        assert(l.failed.get.isInstanceOf[IllegalArgumentException] && l.failed.get.getMessage.contains("SpinalLean: noAssert must be false"),
          s"$entry: ${l.failed.get}")
        assert(calls == 0 && !legacy.exists, s"$entry: generated before the check")
      }
      // A copy of an attached configuration with noAssert passes attach. The attached Translate phase
      // refuses it after the generator ran, before the printer and before any file is written.
      val attached = spinallean.SpinalLean.attach(SpinalConfig(targetDirectory = fresh("n5-noassert-attach").getPath))
      calls = 0
      val a = scala.util.Try(attached.config.copy(noAssert = true).generateVerilog { calls += 1; new Asserting })
      assert(a.isFailure, "noAssert was accepted in a copy of an attached configuration")
      assert(a.failed.get.isInstanceOf[IllegalArgumentException] && a.failed.get.getMessage.contains("SpinalLean: noAssert must be false"),
        a.failed.get.toString)
      assert(calls == 1, "the generator did not run once before the attached check")
      assert(files(dir(attached.config)).isEmpty, "a refused attached copy left files")
      // Without assertions, noAssert = false is the only accepted setting and publishes normally.
      published(TestRun.config("n5-assert-free").generateLean(new Top), "Top", "SpinalLean.Generated")
    }

    test("an unsupported design writes only a strict refusal manifest and keeps the error") {
      val config = TestRun.sync("n5-refusal")
      val ids = for (_ <- 1 to 2) yield {
        var calls = 0
        val e = intercept[UnsupportedDesignException](config.generateLean { calls += 1; new Divide })
        assert(calls == 1 && e.problems.nonEmpty)
        assert(files(dir(config)).keySet == Set("Divide.spinallean.json"))
        val bytes = Files.readAllBytes(dir(config).resolve("Divide.spinallean.json"))
        assert(NativeManifest.read(NativeOutputs.Names("Divide", None), bytes) == NativeOutputs.Diagnostic)
        val m = ujson.read(bytes)
        assert(m("status").str == "UNSUPPORTED" && m("unsupported").arr.nonEmpty && !m.obj.contains("lean"))
        UUID.fromString(m("runId").str)
      }
      assert(ids.distinct.size == 2)
    }
  }
}
