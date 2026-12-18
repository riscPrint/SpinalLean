package spinal.core.internals.lean

import java.nio.{ByteBuffer, CharBuffer}
import java.nio.charset.CharacterCodingException
import java.nio.charset.StandardCharsets.UTF_8
import java.util.UUID

import spinal.core.{SpinalConfig, Verilog}

/** Standalone native v2 manifests. Keep these rules apart from the permissive v1 reader.
  *
  * `read` is the reader for [[NativeOutputs]]. It checks prior bytes before any deletion and new bytes
  * before publication. It requires the exact field sets of `generated` and `unsupported` and consistent
  * metadata. It does not compare the metadata with the Lean text. */
private[lean] object NativeManifest {
  import ManifestJson._

  val schema = "spinallean.generated.v2"
  val sequentialSchema = "spinallean.generated.sequential.v2"

  /** One native call. `config` is the effective configuration of the checked phases. Supply
    * `parameters` and `sourceRevision` only if the caller knows them. Do not derive them. */
  final case class Run(id: UUID, options: LeanOptions, config: SpinalConfig,
                       parameters: Option[Seq[(String, String)]] = None, sourceRevision: Option[String] = None)

  private val common = Seq("schema", "status", "mode", "top", "runId", "tool", "options", "config", "parameters", "sourceRevision")
  private val entryPoints = Seq("eval", "step", "next", "stateAt", "observe")
  private val priority = Seq("enable", "reset", "data")
  /** The flag values that N1 requires. A manifest records them so that a reader can check them. */
  private val required = Seq("oneFilePerComponent" -> false, "mergeAsyncProcess" -> false, "svInterface" -> false,
    "emitFullComponentBindings" -> true, "singleTopLevel" -> true)

  // ---- writer ----

  def generated(run: Run, names: NativeOutputs.Names, snapshot: NativeSnapshot, hashes: NativeOutputs.Generated): Array[Byte] = {
    val top = snapshot.top
    val stateful = top.module.sequential
    def typed(name: String, lean: String, tpe: HwType): Seq[(String, Json)] =
      Seq("name" -> name, "lean" -> lean, "type" -> tpe.spinal, "width" -> tpe.width)
    def ports(entry: NativeSnapshot.Entry): Json = Arr((entry.inputs ++ entry.outputs).map(_.port).map { p =>
      Obj(typed(p.rtl, p.lean, p.tpe) ++ Seq[(String, Json)]("direction" -> (if (p.isInput) "in" else "out"),
        "leanType" -> p.tpe.lean, "lsb" -> 0, "msb" -> (p.tpe.width - 1), "source" -> frames(p.source)))
    })
    def control(x: Option[Control]): Json =
      x.fold[Json](Null)(k => obj("name" -> k.rtl, "active" -> (if (k.activeHigh) "high" else "low")))

    encode(Obj(header(run, names, if (stateful) sequentialSchema else schema, "GENERATED") ++ Seq[(String, Json)](
      "lean" -> Obj(Seq[(String, Json)]("file" -> names.lean, "sha256" -> hashes.lean) ++
        (if (stateful) entryPoints else entryPoints.take(1)).map(f => f -> Str(s"${top.module.namespace}.$f"))),
      "ports" -> ports(top),
      "components" -> Arr(snapshot.components.map(e => obj(
        "path" -> e.path, "definition" -> e.definition, "namespace" -> e.module.namespace, "class" -> e.className,
        "source" -> frames(e.source), "ports" -> ports(e),
        "instances" -> Arr(e.instances.map(i => obj("name" -> i.rtl, "lean" -> i.lean, "namespace" -> i.module.namespace))),
        "signals" -> Arr(e.signals.map(s => Obj(
          Seq[(String, Json)]("kind" -> kind(s), "instance" -> s.instance.fold[Json](Null)(Str(_))) ++
            typed(s.rtl, node(s) + s.lean, s.tpe) ++ Seq[(String, Json)](
            "source" -> frames(s.source), "assignments" -> Arr(s.assignments.map(frames)),
            "expressions" -> frames(s.expressions)))))))),
      "coverage" -> Obj(snapshot.design.coverage.toSeq.sorted.map { case (k, n) => k -> number(n) })) ++
      (if (!stateful) Nil else Seq[(String, Json)]("sequential" -> obj(
        "clock" -> obj("name" -> top.clocks.head.name, "edge" -> "rising"),
        "initialState" -> "arbitrary", "outputs" -> "before edge", "priority" -> Arr(priority.map(Str(_))),
        "components" -> Arr(snapshot.components.filter(_.module.sequential).map(e => obj(
          "path" -> e.path,
          // Several pins of a child can carry the one top clock. Record each of them.
          "clocks" -> Arr(e.clocks.map(c => obj("name" -> c.name, "source" -> frames(c.source)))),
          "state" -> s"${e.module.namespace}.State",
          "registers" -> Arr(e.registers.map(r => Obj(typed(r.rtl, r.lean, r.tpe) ++
            Seq[(String, Json)]("reset" -> control(r.reset), "enable" -> control(r.enable)))))))))))))
  }

  /** The only manifest of a refused translation. It has no artifact entries. */
  def unsupported(run: Run, names: NativeOutputs.Names, problems: Seq[Unsupported]): Array[Byte] =
    encode(Obj(header(run, names, schema, "UNSUPPORTED") :+ ("unsupported" -> Arr(problems.map(p =>
      obj("construct" -> p.construct, "where" -> p.where, "detail" -> p.detail, "source" -> frames(p.source)))))))

  private def header(run: Run, names: NativeOutputs.Names, version: String, status: String): Seq[(String, Json)] = {
    val c = run.config
    require(names.rtl.isEmpty, "SpinalLean: only standalone v2 manifests are supported")
    require(c.mode == Verilog, "SpinalLean: the lowering mode must be Verilog")
    def classes(phases: Seq[AnyRef]): Json = Arr(phases.map(p => Str(p.getClass.getName)))
    common.zip(Seq[Json](version, status, names.mode, names.top, run.id.toString,
      obj("backend" -> SpinalLean.version, "spinalhdl" -> spinal.core.Info.version,
        // Both root builds write ??? if Git is not available.
        "spinalhdlRevision" -> Option(spinal.core.Info.gitHash).filter(_ != "???").fold[Json](Null)(Str(_)),
        "scala" -> scala.util.Properties.versionNumberString),
      obj("namespace" -> run.options.namespace, "provenanceDepth" -> run.options.provenanceDepth),
      obj("mode" -> "Verilog", "dontCareGenAsZero" -> c.dontCareGenAsZero,
        "emitFullComponentBindings" -> c.emitFullComponentBindings, "mergeAsyncProcess" -> c.mergeAsyncProcess,
        "allowOutOfRangeLiterals" -> c.allowOutOfRangeLiterals, "noAssert" -> c.noAssert,
        "oneFilePerComponent" -> c.oneFilePerComponent, "svInterface" -> c.svInterface, "singleTopLevel" -> c.singleTopLevel,
        "globalPrefix" -> c.globalPrefix, "privateNamespace" -> c.privateNamespace,
        "keepAll" -> c.keepAll, "removePruned" -> c.removePruned,
        "transformationPhases" -> classes(c.transformationPhases.toList), "memBlackBoxers" -> classes(c.memBlackBoxers.toList),
        "device" -> obj("vendor" -> c.device.vendor, "family" -> c.device.family, "name" -> c.device.name,
          "supportBootResetKind" -> c.device.supportBootResetKind)),
      run.parameters.fold[Json](Null)(ps => Obj(ps.map { case (k, v) => k -> Str(v) })),
      run.sourceRevision.fold[Json](Null)(Str(_))))
  }

  private def frames(fs: Seq[SourceFrame]): Json = ManifestWriter.frames(fs)
  private def kind(s: Signal): String = if (s.isRegister) "register" else if (s.instance.isDefined) "childInput" else "signal"
  private def node(s: Signal): String = if (s.isRegister) "Next." else "Node."

  // Report malformed text instead of writing a replacement character.
  private def encode(json: Json): Array[Byte] = {
    val data = UTF_8.newEncoder().encode(CharBuffer.wrap(render(json)))
    val bytes = new Array[Byte](data.remaining)
    data.get(bytes)
    bytes
  }

  // ---- reader ----

  private def reject(at: String, reason: String): Nothing =
    throw new IllegalArgumentException(s"SpinalLean: invalid v2 manifest, $at: $reason")
  private def check(ok: Boolean, at: String, reason: => String): Unit = if (!ok) reject(at, reason)

  /** One JSON value and its place in the document. */
  private final case class At(json: Json, at: String) {
    def text: String = json match {
      // An escape can hide half of a surrogate pair from the UTF-8 decoder.
      case Str(s) if !s.exists(_.isSurrogate) || UTF_8.newEncoder().canEncode(s) => s
      case _ => reject(at, "expected a string")
    }
    def name: String = { val s = text; check(s.nonEmpty, at, "expected a nonempty string"); s }
    def is(expected: String*): String = { val s = text; check(expected.contains(s), at, "expected " + expected.mkString(" or ")); s }
    def matching(format: String, what: String): String = { val s = text; check(s.matches(format), at, "expected " + what); s }
    def identifier: String = { val s = text; check(isIdentifier(s), at, "expected a generated Lean name"); s }
    def int(min: Int): Int = json match {
      case Literal(s) if s.length <= 10 && s.forall(c => c >= '0' && c <= '9') && s.toLong >= min && s.toLong <= Int.MaxValue => s.toInt
      case _ => reject(at, s"expected an integer of at least $min")
    }
    def bool: Boolean = json match {
      case Literal("true") => true
      case Literal("false") => false
      case _ => reject(at, "expected a Boolean")
    }
    def option[A](f: At => A): Option[A] = if (json == Null) None else Some(f(this))
    def list[A](f: At => A): List[A] = json match {
      case Arr(items) => items.iterator.zipWithIndex.map { case (x, n) => f(At(x, s"$at[$n]")) }.toList
      case _ => reject(at, "expected an array")
    }
    def entries: Seq[(String, At)] = json match {
      case Obj(fields) => fields.map { case (k, v) => k -> At(v, if (at == "root") k else s"$at.$k") }
      case _ => reject(at, "expected an object")
    }
    /** An object with exactly these fields, in any order. */
    def obj(keys: String*): Map[String, At] = {
      val fields = entries.toMap
      fields.keys.find(k => !keys.contains(k)).foreach(k => reject(at, "unexpected field " + k))
      keys.find(k => !fields.contains(k)).foreach(k => reject(at, "missing field " + k))
      fields
    }
    def frames(limit: Int): List[SourceFrame] = {
      val fs = list { f =>
        val m = f.obj("file", "line", "class", "method")
        val file = m("file").name
        check(!file.exists(c => c == '/' || c == '\\'), m("file").at, "expected a bare file name")
        SourceFrame(m("class").name, m("method").name, file, m("line").int(1))
      }
      check(fs.size <= limit, at, "more frames than provenanceDepth")
      fs
    }
  }

  private val identifiers = "[A-Za-z][A-Za-z0-9_]*".r.pattern
  private def isIdentifier(s: String): Boolean = identifiers.matcher(s).matches && !LeanNames.reserved(s)
  /** The N1 rule for `LeanOptions.namespace`. Native generation checks it before elaboration. */
  private[lean] def isNamespace(s: String): Boolean = s != null && {
    val segments = s.split("\\.", -1).toList
    (if (segments.head == "SpinalLean") segments.tail else segments).forall(isIdentifier)
  }

  private def unique(at: String, names: Seq[Any]): Unit =
    check(names.distinct.size == names.size, at, "duplicate name " + names.diff(names.distinct).headOption.getOrElse(""))

  /** The local data of one instance. `signals` use Lean names without their `Node` or `Next` prefix. */
  private final case class Local(at: String, path: String, definition: String, namespace: String, ports: List[Port],
                                 instances: List[Binding], signals: List[Signal]) {
    val registers: List[Signal] = signals.filter(_.isRegister)
    /** Signals and data inputs that this component declares, without the inputs of its children. */
    val declared: List[(String, HwType)] =
      ports.filter(_.isInput).map(p => p.rtl -> p.tpe) ++ signals.filter(_.instance.isEmpty).map(s => s.rtl -> s.tpe)
    def child(i: Binding): String = path + "/" + i.name
  }
  private final case class Binding(name: String, lean: String, namespace: String)

  /** Check the complete document and return the recorded digest. Never return a name or a path. */
  val read: NativeOutputs.Reader = (names, data) => {
    check(names.rtl.isEmpty, "mode", "paired output has no v2 reader")
    val text = try UTF_8.newDecoder().decode(ByteBuffer.wrap(data)).toString catch {
      case e: CharacterCodingException => throw new IllegalArgumentException("SpinalLean: manifest is not UTF-8", e)
    }
    val root = At(strict(text), "root")
    // Identify the version, status and mode first. They select the exact set of fields.
    val fields = root.entries.toMap
    def first(key: String): At = fields.getOrElse(key, reject("root", "missing field " + key))
    val stateful = first("schema").is(schema, sequentialSchema) == sequentialSchema
    val success = first("status").is("GENERATED", "UNSUPPORTED") == "GENERATED"
    first("mode").is(names.mode)
    first("top").is(names.top)
    check(success || !stateful, "schema", "a refusal uses the base schema")
    root.obj(common ++ (
      if (!success) Seq("unsupported")
      else Seq("lean", "ports", "components", "coverage") ++ (if (stateful) Seq("sequential") else Nil)): _*)
    val options = metadata(fields)
    if (success) NativeOutputs.Generated(model(names, fields, options, stateful), None)
    else {
      val problems = fields("unsupported").list { p =>
        val m = p.obj("construct", "where", "detail", "source")
        m("construct").name
        m("where").name
        m("detail").text
        m("source").frames(options.provenanceDepth)
      }
      check(problems.nonEmpty, "unsupported", "expected at least one problem")
      NativeOutputs.Diagnostic
    }
  }

  private def metadata(root: Map[String, At]): LeanOptions = {
    root("runId").matching("[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}", "a lowercase UUID v4")
    val tool = root("tool").obj("backend", "spinalhdl", "spinalhdlRevision", "scala")
    Seq("backend", "spinalhdl", "scala").foreach(tool(_).name)
    // N1 records an unknown revision as null, never as the ??? marker of the build.
    val revision = tool("spinalhdlRevision")
    revision.option(r => check(r.name != "???", r.at, "expected null for an unknown revision"))
    val flags = Seq("dontCareGenAsZero", "allowOutOfRangeLiterals", "noAssert", "privateNamespace", "keepAll", "removePruned")
    val phases = Seq("transformationPhases", "memBlackBoxers")
    val config = root("config").obj(Seq("mode", "globalPrefix", "device") ++ flags ++ phases ++ required.map(_._1): _*)
    config("mode").is("Verilog")
    for ((key, value) <- required) check(config(key).bool == value, config(key).at, "expected " + value)
    flags.foreach(config(_).bool)
    phases.foreach(config(_).list(_.name))
    config("globalPrefix").text
    val device = config("device").obj("vendor", "family", "name", "supportBootResetKind")
    Seq("vendor", "family", "name").foreach(device(_).text)
    device("supportBootResetKind").bool
    root("parameters").option(_.entries.foreach { case (_, v) => v.text })
    root("sourceRevision").option(_.name)
    val options = root("options").obj("namespace", "provenanceDepth")
    val namespace = options("namespace").text
    check(isNamespace(namespace), options("namespace").at, "expected a Lean namespace")
    LeanOptions(namespace, options("provenanceDepth").int(0))
  }

  private def typeOf(m: Map[String, At]): HwType = {
    val tpe = HwType(m("type").is("Bool", "Bits", "UInt", "SInt"), m("width").int(1))
    check(tpe.spinal != "Bool" || tpe.width == 1, m("width").at, "a Bool has one bit")
    tpe
  }

  private def portsOf(ports: At, depth: Int): List[Port] = {
    val ps = ports.list { p =>
      val m = p.obj("name", "lean", "type", "width", "direction", "leanType", "lsb", "msb", "source")
      val tpe = typeOf(m)
      m("leanType").is(tpe.lean)
      check(m("lsb").int(0) == 0 && m("msb").int(0) == tpe.width - 1, p.at, "bit range does not match the width")
      Port(m("name").name, m("lean").identifier, tpe, m("direction").is("in", "out") == "in", m("source").frames(depth))
    }
    check(!ps.dropWhile(_.isInput).exists(_.isInput), ports.at, "expected inputs before outputs")
    ps
  }

  private def local(c: At, options: LeanOptions): Local = {
    val depth = options.provenanceDepth
    val m = c.obj("path", "definition", "namespace", "class", "source", "ports", "instances", "signals")
    m("class").name
    m("source").frames(depth)
    val namespace = m("namespace").text
    check(namespace.startsWith(options.namespace + ".") && isIdentifier(namespace.drop(options.namespace.length + 1)),
      m("namespace").at, "expected one name below options.namespace")
    val instances = m("instances").list { i =>
      val x = i.obj("name", "lean", "namespace")
      Binding(x("name").name, x("lean").identifier, x("namespace").name)
    }
    val signals = m("signals").list { s =>
      val x = s.obj("kind", "instance", "name", "lean", "type", "width", "source", "assignments", "expressions")
      val kind = x("kind").is("register", "childInput", "signal")
      val instance = x("instance").option(_.name)
      check(instance.isDefined == (kind == "childInput"), s.at, "only a child input names an instance")
      val prefix = if (kind == "register") "Next." else "Node."
      val lean = x("lean").text
      check(lean.startsWith(prefix) && isIdentifier(lean.drop(prefix.length)), x("lean").at, s"expected a $prefix name")
      Signal(x("name").name, lean.drop(prefix.length), typeOf(x), x("source").frames(depth),
        x("assignments").list(_.frames(depth)), x("expressions").frames(if (depth == 0) 0 else Int.MaxValue), instance, kind == "register")
    }
    val result = Local(c.at, m("path").name, m("definition").name, namespace, portsOf(m("ports"), depth), instances, signals)
    val (inputs, outputs) = result.ports.partition(_.isInput)
    val own = signals.filter(_.instance.isEmpty)
    unique(c.at, instances.map(_.name))
    unique(c.at, result.declared.map(_._1))
    unique(c.at, inputs.map(_.lean) ++ instances.map(_.lean) ++ signals.map(_.lean))
    val driven = own.map(s => (s.rtl, s.lean, s.tpe)).toSet
    for (p <- outputs) check(driven((p.rtl, p.lean, p.tpe)), c.at, s"output ${p.rtl} has no matching signal")
    result
  }

  private def model(names: NativeOutputs.Names, root: Map[String, At], options: LeanOptions, stateful: Boolean): String = {
    val components = root("components").list(local(_, options))
    val at = "components"
    unique(at, components.map(_.path))
    val byPath = components.map(c => c.path -> c).toMap
    // The instances must account for every component, with each parent after its children.
    def walk(path: String): List[String] = byPath.get(path) match {
      case Some(c) => c.instances.flatMap(i => walk(c.child(i))) :+ path
      case None => reject(at, "no component at " + path)
    }
    check(walk(names.top) == components.map(_.path), at, "expected each instance once, in child order with the top last")
    val top = components.last
    check(top.definition == names.top, top.at, "the top definition differs from the manifest top")
    check(portsOf(root("ports"), options.provenanceDepth) == top.ports, "ports", "differ from the top component")
    for (c <- components) {
      for (i <- c.instances) check(byPath(c.child(i)).namespace == i.namespace, c.at, s"instance ${i.name} has a different namespace")
      val expected = for (i <- c.instances; p <- byPath(c.child(i)).ports if p.isInput) yield (i.name, p.rtl, p.tpe)
      val actual = for (s <- c.signals; name <- s.instance) yield (name, s.rtl, s.tpe)
      check(actual.size == expected.size && actual.toSet == expected.toSet, c.at, "child inputs do not match the instances")
    }
    // Shared code has one interface and one state layout. Sources and clock pins can differ.
    for ((namespace, uses) <- components.groupBy(_.namespace)) {
      val shapes = uses.map(c => (c.ports.map(_.copy(source = Nil)), c.registers.map(r => (r.rtl, r.lean, r.tpe)),
        c.instances.map(i => (i.lean, i.namespace)).toSet))
      check(shapes.distinct.size == 1, at, s"users of $namespace have different interfaces")
    }

    if (stateful) sequential(root("sequential"), components, byPath, options.provenanceDepth)
    else check(components.forall(_.registers.isEmpty), "schema", "registers need the sequential schema")

    val coverage = root("coverage").entries
    for ((k, v) <- coverage) {
      check(Support.constructs(k), v.at, "unknown construct")
      v.int(1)
    }
    check(coverage.map(_._1) == coverage.map(_._1).sorted, "coverage", "expected sorted constructs")

    val functions = if (stateful) entryPoints else entryPoints.take(1)
    val lean = root("lean").obj(Seq("file", "sha256") ++ functions: _*)
    lean("file").is(names.lean)
    functions.foreach(f => lean(f).is(s"${top.namespace}.$f"))
    lean("sha256").matching("[0-9a-f]{64}", "a lowercase SHA-256 digest")
  }

  private def sequential(block: At, components: List[Local], byPath: Map[String, Local], depth: Int): Unit = {
    val m = block.obj("clock", "initialState", "outputs", "priority", "components")
    val clock = m("clock").obj("name", "edge")
    clock("edge").is("rising")
    m("initialState").is("arbitrary")
    m("outputs").is("before edge")
    check(m("priority").list(_.text) == priority, m("priority").at, "expected " + priority.mkString(", "))

    // Children come first. A component holds state if it has a register or a stateful child.
    val holders = components.foldLeft(Set.empty[String]) { (found, c) =>
      if (c.registers.nonEmpty || c.instances.exists(i => found(c.child(i)))) found + c.path else found
    }
    val entries = m("components").list(e => e.at -> e.obj("path", "clocks", "state", "registers"))
    check(entries.map(_._2("path").text) == components.map(_.path).filter(holders), m("components").at,
      "expected every component with state, in component order")
    check(holders(components.last.path), "schema", "a model without state needs the base schema")
    val layouts = for ((at, e) <- entries) yield {
      val c = byPath(e("path").text)
      e("state").is(c.namespace + ".State")
      val clocks = e("clocks").list { k =>
        val x = k.obj("name", "source")
        x("source").frames(depth)
        x("name").name
      }
      check(clocks.nonEmpty, e("clocks").at, "expected a clock pin")
      unique(e("clocks").at, clocks ++ c.declared.map(_._1))
      if (c eq components.last) check(clocks == List(clock("name").name), e("clocks").at, "the top has one clock")

      // A control is a signal of this component or a port of a child, written as child.port.
      val visible = (c.declared ++ c.instances.flatMap(i => byPath(c.child(i)).ports.map(p => s"${i.name}.${p.rtl}" -> p.tpe))).toSet
      def control(x: At): Control = {
        val k = x.obj("name", "active")
        check(visible(k("name").name -> HwType("Bool", 1)), k("name").at, "expected a visible Bool")
        Control(k("name").text, k("active").is("high", "low") == "high")
      }
      val registers = e("registers").list { r =>
        val x = r.obj("name", "lean", "type", "width", "reset", "enable")
        Register(x("name").name, x("lean").identifier, typeOf(x), x("reset").option(control), x("enable").option(control))
      }
      check(registers.map(r => (r.rtl, r.lean, r.tpe)) == c.registers.map(r => (r.rtl, r.lean, r.tpe)), at,
        "registers do not match the component signals")
      c.namespace -> registers
    }
    for ((namespace, uses) <- layouts.groupBy(_._1))
      check(uses.distinct.size == 1, m("components").at, s"users of $namespace have different registers")
  }
}
