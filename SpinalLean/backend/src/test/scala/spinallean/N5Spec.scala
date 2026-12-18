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
      assert(names == List("lean", "PhaseCreateComponent", "lean", "PhaseDummy", "PhaseMemBlackBoxingDefault") ++
        checked.take(naming + 1) ++ List("lean") ++ checked.drop(naming + 1) ++
        List("PhaseDummy", "PhaseGetInfoRTL", "lean"))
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
        ("second elaboration", "added an elaboration phase", l => l.insert(boundary(l), new PhaseCreateComponent(new Top)(null))))
      for ((name, why, edit) <- edits) {
        val target = fresh(s"n5-edit-$name")
        val config = SpinalConfig(targetDirectory = target.getPath)
        config.phasesInserters += edit
        var calls = 0
        val e = intercept[IllegalArgumentException](config.generateLean { calls += 1; new Top })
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
