package spinal.core.internals.lean

import java.io.File
import java.nio.charset.StandardCharsets.UTF_8
import java.nio.file.Files
import java.security.MessageDigest

import spinal.core.{Component, SpinalConfig}

/** Legacy paired v1 manifests. Field order and whitespace are part of the format. */
private[lean] object ManifestWriter {
  import ManifestJson._

  /** Accept unknown fields and take the last duplicate, as v1 always did. */
  private implicit final class Legacy(private val json: Json) extends AnyVal {
    def field(key: String): Json = json match {
      case Obj(fields) => fields.reverseIterator.find(_._1 == key).map(_._2)
        .getOrElse(throw new IllegalArgumentException("Missing manifest field: " + key))
      case _ => throw new IllegalArgumentException("Expected manifest object for " + key)
    }

    def str: String = json match {
      case Str(s) => s
      case _ => throw new IllegalArgumentException("Expected manifest string")
    }
  }

  def invalidate(dir: File, name: String, rtl: => File): Unit = {
    val manifest = new File(dir, name + ".spinallean.json")
    if (manifest.isFile) {
      val old = legacy(new String(Files.readAllBytes(manifest.toPath), UTF_8))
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

  private def sha256(file: File): String = sha256(Files.readAllBytes(file.toPath))
  private def sha256(bytes: Array[Byte]): String =
    MessageDigest.getInstance("SHA-256").digest(bytes).map(b => f"${b & 0xff}%02x").mkString

  private[lean] def frames(fs: Seq[SourceFrame]): Json =
    Arr(fs.map(f => obj("file" -> f.file, "line" -> f.line, "class" -> f.className, "method" -> f.method)))

  private def tool: Json = obj(
    "backend" -> SpinalLean.version, "spinalhdl" -> spinal.core.Info.version, "spinalhdlRevision" -> spinal.core.Info.gitHash)

  def unsupported(top: String, problems: Seq[Unsupported]): String = render(obj(
    "schema" -> SpinalLean.schema, "status" -> "UNSUPPORTED", "top" -> top, "tool" -> tool,
    "unsupported" -> Arr(problems.map(p =>
      obj("construct" -> p.construct, "where" -> p.where, "detail" -> p.detail, "source" -> frames(p.source))))))

  def generated(design: LeanDesign, config: SpinalConfig, lean: File, rtl: File): String =
    generated(design, config, lean, rtl, Files.readAllBytes(lean.toPath))

  def generated(design: LeanDesign, config: SpinalConfig, lean: File, rtl: File, model: Array[Byte]): String = {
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
      "lean" -> Obj(Seq("file" -> Str(lean.getName), "sha256" -> Str(sha256(model))) ++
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
}
