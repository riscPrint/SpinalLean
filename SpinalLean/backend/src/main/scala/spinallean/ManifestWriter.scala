package spinallean

import java.io.File
import java.nio.charset.StandardCharsets.UTF_8
import java.nio.file.Files
import java.security.MessageDigest

import spinal.core.{Component, SpinalConfig}

import scala.language.implicitConversions

/** Legacy paired v1 manifests. Field order and whitespace are part of the format. */
private[spinallean] object ManifestWriter {
  def invalidate(dir: File, name: String, rtl: => File): Unit = {
    val manifest = new File(dir, name + ".spinallean.json")
    if (manifest.isFile) {
      val old = new Reader(new String(Files.readAllBytes(manifest.toPath), UTF_8)).read()
      if (Set(SpinalLean.schema, SpinalLean.sequentialSchema)(old.field("schema").str) &&
          old.field("top").str == name && old.field("status").str == "GENERATED") {
        // Keep the v1 order. Only inspect metadata for files that actually exist.
        Files.delete(manifest.toPath)
        for ((key, file) <- Seq("lean" -> new File(dir, name + ".lean"), "rtl" -> rtl) if file.isFile) {
          val entry = old.field(key)
          if (entry.field("file").str == file.getName && entry.field("sha256").str == sha256(file))
            Files.delete(file.toPath)
        }
      }
    }
  }

  private def sha256(file: File): String =
    MessageDigest.getInstance("SHA-256").digest(Files.readAllBytes(file.toPath)).map(b => f"${b & 0xff}%02x").mkString

  private def frames(fs: Seq[SourceFrame]): Json =
    Arr(fs.map(f => obj("file" -> f.file, "line" -> f.line, "class" -> f.className, "method" -> f.method)))

  private def tool: Json = obj(
    "backend" -> SpinalLean.version, "spinalhdl" -> spinal.core.Info.version, "spinalhdlRevision" -> spinal.core.Info.gitHash)

  def unsupported(top: String, problems: Seq[Unsupported]): String = render(obj(
    "schema" -> SpinalLean.schema, "status" -> "UNSUPPORTED", "top" -> top, "tool" -> tool,
    "unsupported" -> Arr(problems.map(p =>
      obj("construct" -> p.construct, "where" -> p.where, "detail" -> p.detail, "source" -> frames(p.source))))))

  def generated(design: LeanDesign, config: SpinalConfig, lean: File, rtl: File): String = {
    val top = design.top
    def path(c: Component): String = if (c.parent == null) c.definitionName else path(c.parent) + "/" + c.getName()
    val stateful = top.module.sequential
    val entries = if (stateful) Seq("eval", "step", "next", "stateAt", "observe") else Seq("eval")
    val m = obj(
      "schema" -> (if (stateful) SpinalLean.sequentialSchema else SpinalLean.schema),
      "status" -> "GENERATED",
      "top" -> top.component.definitionName,
      "tool" -> tool,
      "config" -> obj("mode" -> "Verilog", "dontCareGenAsZero" -> config.dontCareGenAsZero,
        "emitFullComponentBindings" -> config.emitFullComponentBindings, "mergeAsyncProcess" -> config.mergeAsyncProcess,
        "allowOutOfRangeLiterals" -> config.allowOutOfRangeLiterals, "noAssert" -> config.noAssert),
      "lean" -> Obj(Seq("file" -> Str(lean.getName), "sha256" -> Str(sha256(lean))) ++
        entries.map(f => f -> Str(s"${top.module.namespace}.$f"))),
      "rtl" -> obj("file" -> rtl.getName, "sha256" -> sha256(rtl), "module" -> top.component.definitionName),
      "ports" -> Arr((top.module.inputs ++ top.module.outputs).map(p => obj(
        "rtl" -> p.rtl, "lean" -> p.lean, "direction" -> (if (p.isInput) "in" else "out"),
        "type" -> p.tpe.spinal, "width" -> p.tpe.width, "leanType" -> p.tpe.lean, "source" -> frames(p.source)))),
      "components" -> Arr(design.components.map(e => obj(
        "path" -> path(e.component), "rtlModule" -> e.component.definitionName, "namespace" -> e.module.namespace,
        "class" -> e.component.getClass.getName,
        "instances" -> Arr(e.instances.map(i => obj("rtl" -> i.rtl, "lean" -> i.lean, "namespace" -> i.module.namespace))),
        "signals" -> Arr(e.signals.map(s => obj(
          "kind" -> (if (s.isRegister) "register" else if (s.instance.isDefined) "childInput" else "signal"),
          "instance" -> s.instance.fold[Json](Null)(Str(_)),
          "rtl" -> s.rtl, "lean" -> s"${if (s.isRegister) "Next" else "Node"}.${s.lean}", "type" -> s.tpe.spinal, "width" -> s.tpe.width,
          "source" -> frames(s.source), "assignments" -> Arr(s.assignments.map(frames)),
          "expressions" -> frames(s.expressions))))))),
      "coverage" -> Obj(design.coverage.toSeq.sorted.map { case (k, n) => k -> number(n) }))
    render(if (stateful) Obj(m.fields :+ ("sequential" -> sequential(design, path))) else m)
  }

  private def sequential(design: LeanDesign, path: Component => String): Json = {
    def control(x: Option[Control]): Json =
      x.fold[Json](Null)(k => obj("rtl" -> k.rtl, "active" -> (if (k.activeHigh) "high" else "low")))
    obj(
      "clock" -> obj("rtl" -> design.top.module.clock.get, "edge" -> "rising"),
      "initialState" -> "arbitrary", "outputs" -> "before edge", "priority" -> Arr(Seq("enable", "reset", "data")),
      "components" -> Arr(design.components.filter(_.module.sequential).map(e => obj(
        "path" -> path(e.component), "clock" -> e.module.clock.get, "state" -> s"${e.module.namespace}.State",
        "registers" -> Arr(e.module.registers.map(r => obj(
          "rtl" -> r.rtl, "lean" -> r.lean, "type" -> r.tpe.spinal, "width" -> r.tpe.width,
          "reset" -> control(r.reset), "enable" -> control(r.enable))))))))
  }

  private sealed trait Json {
    def field(key: String): Json = this match {
      case Obj(fields) => fields.reverseIterator.find(_._1 == key).map(_._2)
        .getOrElse(throw new IllegalArgumentException("Missing manifest field: " + key))
      case _ => throw new IllegalArgumentException("Expected manifest object for " + key)
    }

    def str: String = this match {
      case Str(s) => s
      case _ => throw new IllegalArgumentException("Expected manifest string")
    }
  }
  private case class Obj(fields: Seq[(String, Json)]) extends Json
  private case class Arr(items: Seq[Json]) extends Json
  private case class Str(value: String) extends Json
  private case class Literal(text: String) extends Json
  private val Null = Literal("null")
  private def obj(fields: (String, Json)*): Obj = Obj(fields)
  private implicit def string(s: String): Json = if (s == null) Null else Str(s)
  private implicit def number(n: Int): Json = Literal(n.toString)
  private implicit def bool(b: Boolean): Json = Literal(b.toString)

  private val escaped = "\"\\\b\f\n\r\t"
  private val escapes = "\"\\bfnrt"

  private def render(root: Json): String = {
    val out = new StringBuilder
    def quote(s: String): Unit = {
      out += '"'
      s.foreach { c =>
        val i = escaped.indexOf(c)
        if (i >= 0) out.append('\\').append(escapes(i))
        else if (c < ' ') out.append(f"\\u${c.toInt}%04x")
        else out += c
      }
      out += '"'
    }
    def group[A](open: Char, items: Seq[A], close: Char, indent: String)(emit: A => Unit): Unit = {
      out += open
      if (items.nonEmpty) {
        val before = indent + " "
        var comma = false
        items.foreach { item =>
          if (comma) out += ','
          out.append(before)
          emit(item)
          comma = true
        }
        out.append(indent)
      }
      out += close
    }
    def write(v: Json, indent: String): Unit = v match {
      case Str(s) => quote(s)
      case Literal(s) => out.append(s)
      case Arr(xs) => group('[', xs, ']', indent)(write(_, indent + " "))
      case Obj(xs) => group('{', xs, '}', indent) { case (k, x) =>
        quote(k)
        out.append(": ")
        write(x, indent + " ")
      }
    }
    write(root, "\n")
    out.append('\n').toString
  }

  /** Validate the whole document before deleting anything. Only the root object and
    * its immediate child objects can contain ownership fields. Never follow paths in JSON. */
  private final class Reader(text: String) {
    private var pos = 0
    private val literal = """true|false|null|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?""".r.pattern.matcher(text)

    private def invalid(): Nothing = throw new IllegalArgumentException("Invalid manifest JSON at offset " + pos)
    private def next(): Char = {
      if (pos == text.length) invalid()
      pos += 1
      text(pos - 1)
    }
    private def space(): Unit =
      while (pos < text.length && " \t\r\n".indexOf(text(pos)) >= 0) pos += 1
    private def take(c: Char): Boolean = {
      space()
      if (pos == text.length || text(pos) != c) false
      else {
        pos += 1
        true
      }
    }
    private def quoted(): String = {
      if (next() != '"') invalid()
      val out = new StringBuilder
      var c = next()
      while (c != '"') {
        if (c < ' ') invalid()
        if (c != '\\') out += c
        else next() match {
          case '/' => out += '/'
          case 'u' =>
            var code = 0
            for (_ <- 1 to 4) {
              val h = next()
              // The v1 reader treated non-hex ASCII digits as zero nibbles.
              if (h > 127) invalid()
              code = code * 16 + math.max(0, Character.digit(h, 16))
            }
            out += code.toChar
          case ch =>
            val i = escapes.indexOf(ch)
            if (i < 0) invalid()
            out += escaped(i)
        }
        c = next()
      }
      out.toString
    }

    // Unknown fields can be deeply nested. Use an explicit stack and keep only
    // strings and objects. Other values can never pass the ownership checks.
    private final class Container(val close: Char) {
      var key = ""
      val fields = Vector.newBuilder[(String, Json)]
      def result: Json = if (close == '}') Obj(fields.result()) else Null
    }

    def read(): Json = {
      // Only before the root value, v1 skipped literal 'r' instead of carriage return.
      while (pos < text.length && " \t\nr".indexOf(text(pos)) >= 0) pos += 1
      if (pos < text.length && text(pos) == '\r') invalid()
      var stack = List.empty[Container]
      var result: Json = Null
      var done = false
      while (!done) {
        if (stack.nonEmpty && stack.head.close == '}') {
          space()
          stack.head.key = quoted()
          if (!take(':')) invalid()
        }
        var complete = true
        if (take('{') || take('[')) {
          val child = new Container(if (text(pos - 1) == '{') '}' else ']')
          if (take(child.close)) result = child.result
          else {
            stack = child :: stack
            complete = false
          }
        } else if (pos < text.length && text(pos) == '"') result = Str(quoted())
        else {
          if (!literal.region(pos, text.length).lookingAt()) invalid()
          pos = literal.end()
          result = Null
        }
        // Attach a completed value and close parents up to the next comma.
        while (complete && stack.nonEmpty) {
          val parent = stack.head
          if (parent.close == '}' && stack.lengthCompare(2) <= 0) parent.fields += parent.key -> result
          if (take(',')) complete = false
          else {
            if (!take(parent.close)) invalid()
            result = parent.result
            stack = stack.tail
          }
        }
        done = stack.isEmpty
      }
      space()
      if (pos != text.length) invalid()
      result
    }
  }
}
