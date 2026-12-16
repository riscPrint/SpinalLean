package spinal.core.internals.lean

import java.io.IOException
import java.nio.file._
import java.nio.file.LinkOption.NOFOLLOW_LINKS
import java.nio.file.attribute.BasicFileAttributes
import java.security.MessageDigest

private[lean] object NativeOutputs {
  final case class Names(top: String, rtl: Option[String]) {
    private def local(s: String): Boolean =
      s != null && s.nonEmpty && s != "." && s != ".." &&
        !s.exists(c => c.isControl || "/\\:".contains(c))

    require(local(top), "SpinalLean: invalid top basename")
    require(rtl != null && rtl.forall(s => local(s) && s.length > 2 && s.endsWith(".v")), "SpinalLean: invalid RTL basename")
    val lean = top + ".lean"
    val manifest = top + ".spinallean.json"
    val mode = if (rtl.isDefined) "lean+verilog" else "lean"
  }

  sealed trait Record
  final case class Generated(lean: String, rtl: Option[String]) extends Record
  case object Diagnostic extends Record

  /** Reject invalid v2 schema, status, mode, top or file entries. Return hashes only, never paths. */
  type Reader = (Names, Array[Byte]) => Record

  private def cleanup(error: Throwable)(action: => Unit): Unit =
    try action catch { case e: Throwable => error.addSuppressed(e) }

  // Only descend into our private printer directory. Never follow links left by a failed printer.
  private def discard(stage: Path): Unit = {
    Files.walkFileTree(stage, new SimpleFileVisitor[Path] {
      override def visitFile(file: Path, attrs: BasicFileAttributes): FileVisitResult = {
        Files.delete(file)
        FileVisitResult.CONTINUE
      }
      override def postVisitDirectory(dir: Path, error: IOException): FileVisitResult = {
        if (error != null) throw error
        Files.delete(dir)
        FileVisitResult.CONTINUE
      }
    })
  }
}

/** One writer per target. Invalidate after naming and again if allocation changes the target. */
private[lean] final class NativeOutputs(directory: Path, val names: NativeOutputs.Names, read: NativeOutputs.Reader) {
  import NativeOutputs._

  private val dir = directory.toAbsolutePath
  val lean: Path = dir.resolve(names.lean)
  val rtl: Option[Path] = names.rtl.map(dir.resolve)
  val manifest: Path = dir.resolve(names.manifest)
  private val artifacts = lean :: rtl.toList

  private def prepare(): Unit = {
    def check(path: Path): Unit = if (path != null) {
      check(path.getParent)
      if (Files.isSymbolicLink(path)) throw new IOException("SpinalLean: symbolic link " + path)
    }
    check(dir)
    Files.createDirectories(dir)
  }

  private def vacant(path: Path): Unit =
    if (!Files.notExists(path, NOFOLLOW_LINKS)) throw new FileAlreadyExistsException(path.toString)

  private def bytes(path: Path): Array[Byte] = {
    if (!Files.isRegularFile(path, NOFOLLOW_LINKS)) throw new IOException("SpinalLean: expected regular file " + path)
    Files.readAllBytes(path)
  }

  private def digest(path: Path): String =
    MessageDigest.getInstance("SHA-256").digest(bytes(path)).map(b => f"${b & 0xff}%02x").mkString

  private def checkHash(path: Path, expected: String): Unit =
    if (digest(path) != expected) throw new IOException("SpinalLean: SHA-256 mismatch for " + path)

  private def checkArtifacts(record: Record): Unit = record match {
    case Diagnostic => artifacts.foreach(vacant)
    case Generated(model, verilog) =>
      if (verilog.isDefined != rtl.isDefined) throw new IOException("SpinalLean: unexpected RTL digest set")
      checkHash(lean, model)
      rtl.foreach(path => checkHash(path, verilog.get))
  }

  def invalidate(): Unit = {
    prepare()
    if (Files.notExists(manifest, NOFOLLOW_LINKS)) artifacts.foreach(vacant)
    else {
      val prior = read(names, bytes(manifest))
      checkArtifacts(prior) // Check the entire set before removing even the manifest.
      Files.delete(manifest)
      if (prior != Diagnostic) artifacts.foreach(path => Files.delete(path))
    }
  }

  /** Write and close the requested files in the supplied directory. Finish all compiler checks
    * before returning from write. Encode the manifest from the digests of those exact bytes.
    */
  def publish(write: Path => Unit)(encode: Generated => Array[Byte]): Unit = {
    prepare()
    vacant(manifest)
    artifacts.foreach(vacant)
    val stage = Files.createTempDirectory(dir, ".spinallean-")
    def staged(path: Path): Path = {
      if (Files.isSymbolicLink(stage)) throw new IOException("SpinalLean: symbolic link " + stage)
      stage.resolve(path.getFileName)
    }
    var published = List.empty[(Path, String)]
    var staging = true
    try {
      write(stage)
      val hashes = Generated(digest(staged(lean)), rtl.map(path => digest(staged(path))))
      val data = encode(hashes)
      artifacts.zip(hashes.lean :: hashes.rtl.toList).foreach { case (path, hash) =>
        Files.move(staged(path), path)
        published = (path, hash) :: published
      }
      Files.delete(stage) // An unexpected printer output must fail before commit.
      staging = false
      seal(data, hashes)
    } catch {
      case error: Throwable =>
        published.foreach { case (path, hash) => cleanup(error) {
          checkHash(path, hash)
          Files.delete(path)
        }}
        if (staging) cleanup(error)(discard(stage))
        throw error
    }
  }

  def diagnostic(data: Array[Byte]): Unit = {
    prepare()
    seal(data, Diagnostic)
  }

  // Nothing fallible may remain after the atomic rename, including removal of the staging directory.
  private def seal(data: Array[Byte], expected: Record): Unit = {
    // Use the same creation policy as the artifacts. createTempFile can leave
    // the published manifest owner-only on an otherwise shared build.
    val temp = Files.createFile(dir.resolve(".spinallean-" + java.util.UUID.randomUUID() + ".tmp"))
    try {
      Files.write(temp, data)
      if (read(names, bytes(temp)) != expected) throw new IOException("SpinalLean: manifest does not match staged output")
      checkArtifacts(expected)
      vacant(manifest)
      Files.move(temp, manifest, StandardCopyOption.ATOMIC_MOVE)
    } catch {
      case error: Throwable =>
        cleanup(error)(Files.deleteIfExists(temp))
        throw error
    }
  }
}
