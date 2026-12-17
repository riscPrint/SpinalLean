package spinal.core.internals.lean

import scala.collection.mutable
import scala.language.implicitConversions

/** JSON text for the manifests. The v1 and native writers share the layout. Each has its own reading rules. */
private[lean] object ManifestJson {
  sealed trait Json
  final case class Obj(fields: Seq[(String, Json)]) extends Json
  final case class Arr(items: Seq[Json]) extends Json
  final case class Str(value: String) extends Json
  final case class Literal(text: String) extends Json
  val Null = Literal("null")
  def obj(fields: (String, Json)*): Obj = Obj(fields)
  implicit def string(s: String): Json = if (s == null) Null else Str(s)
  implicit def number(n: Int): Json = Literal(n.toString)
  implicit def bool(b: Boolean): Json = Literal(b.toString)

  private val escaped = "\"\\\b\f\n\r\t"
  private val escapes = "\"\\bfnrt"

  def render(root: Json): String = {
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

  /** Validate the whole v1 document before deleting anything. Only the root object and its immediate
    * child objects can contain ownership fields, so other values read as null. Duplicate keys stay. */
  def legacy(text: String): Json = new Reader(text, strict = false).read()

  /** Keep every value for a native schema check. A repeated key in any object is an error. */
  def strict(text: String): Json = new Reader(text, strict = true).read()

  private final class Reader(text: String, strict: Boolean) {
    private var pos = 0
    private val literal = """true|false|null|-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?""".r.pattern.matcher(text)

    private def invalid(reason: String = ""): Nothing =
      throw new IllegalArgumentException("Invalid manifest JSON at offset " + pos + reason)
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
              val digit = Character.digit(h, 16)
              if (h > 127 || digit < 0) invalid()
              code = code * 16 + digit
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

    // Unknown fields can be deeply nested, so use an explicit stack. For v1 keep only strings
    // and objects. Other values can never pass its ownership checks.
    private final class Container(val close: Char) {
      var key = ""
      val keys = mutable.HashSet[String]()
      val fields = Vector.newBuilder[(String, Json)]
      def result: Json =
        if (close == '}') Obj(fields.result())
        else if (strict) Arr(fields.result().map(_._2))
        else Null
    }

    def read(): Json = {
      // Preserve v1's rejection of a leading carriage return.
      while (pos < text.length && " \t\n".indexOf(text(pos)) >= 0) pos += 1
      if (!strict && pos < text.length && text(pos) == '\r') invalid()
      var stack = List.empty[Container]
      var result: Json = Null
      var done = false
      while (!done) {
        if (stack.nonEmpty && stack.head.close == '}') {
          space()
          stack.head.key = quoted()
          if (strict && !stack.head.keys.add(stack.head.key)) invalid(": duplicate key " + stack.head.key)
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
          result = if (strict) Literal(literal.group) else Null
        }
        // Attach a completed value and close parents up to the next comma.
        while (complete && stack.nonEmpty) {
          val parent = stack.head
          if (strict || (parent.close == '}' && stack.lengthCompare(2) <= 0)) parent.fields += parent.key -> result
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
