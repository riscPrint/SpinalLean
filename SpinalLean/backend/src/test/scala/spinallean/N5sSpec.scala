package spinallean {
  class N5sSpec extends spinal.core.internals.lean.NativeOutputTests
}

package spinal.core.internals.lean {
  import java.io.IOException
  import java.nio.charset.StandardCharsets.UTF_8
  import java.nio.file._

  import org.scalatest.funsuite.AnyFunSuite

  abstract class NativeOutputTests extends AnyFunSuite {
    import NativeOutputs._

    private val single = Names("Top", None)
    private val pair = Names("Top", Some("custom.v"))
    private val modelHash = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    private val rtlHash = "09317fe22ca2985249d900071ed1e7bba89a9eb8120d31f66e7143957e44dbcf"
    private val schema = "spinallean.generated.v2"
    private val sequential = "spinallean.generated.sequential.v2"
    private val generated = s"$schema GENERATED lean Top Top.lean $modelHash"
    private val paired = s"$sequential GENERATED lean+verilog Top Top.lean $modelHash custom.v $rtlHash"
    private val refused = s"$schema UNSUPPORTED lean Top"

    // A tiny test protocol, not the native JSON reader. No returned value can supply a path.
    private val reader: Reader = (names, data) => {
      def reject(reason: String): Nothing = throw new IOException("stub: " + reason)
      val fields = new String(data, UTF_8).split(" ", -1).toList
      fields match {
        case version :: status :: mode :: top :: files =>
          if (version != schema && version != sequential) reject("schema")
          if (mode != names.mode) reject("mode")
          if (top != names.top) reject("top")
          (status, files) match {
            case ("UNSUPPORTED", Nil) if version == schema => Diagnostic
            case ("GENERATED", file :: hash :: rest) =>
              if (file != names.lean) reject("Lean basename")
              val rtl = rest match {
                case Nil if names.rtl.isEmpty => None
                case List(name, value) if names.rtl.contains(name) => Some(value)
                case _ => reject("RTL entry")
              }
              Generated(hash, rtl)
            case _ => reject("status or entries")
          }
        case _ => reject("malformed")
      }
    }

    private def bytes(text: String): Array[Byte] = text.getBytes(UTF_8)
    private def put(path: Path, text: String): Unit = Files.write(path, bytes(text))
    private def text(path: Path): String = new String(Files.readAllBytes(path), UTF_8)
    private def entries(dir: Path): Set[String] = dir.toFile.list().toSet

    private def inTemp(test: Path => Unit): Unit = {
      val root = Files.createTempDirectory("n5s-").toRealPath()
      try test(root) finally {
        val paths = Files.walk(root)
        try paths.sorted(java.util.Comparator.reverseOrder[Path]()).forEach(p => Files.delete(p))
        finally paths.close()
      }
    }

    private def fault(message: String)(body: => Unit): Unit =
      assert(intercept[IOException](body).getMessage == message)

    private def write(stage: Path, names: Names): Unit = {
      put(stage.resolve(names.lean), "abc")
      names.rtl.foreach(name => put(stage.resolve(name), "rtl"))
    }

    private def publish(out: NativeOutputs): Unit =
      out.publish(stage => write(stage, out.names)) { hashes =>
        assert(hashes == Generated(modelHash, out.names.rtl.map(_ => rtlHash)))
        bytes(if (out.names == pair) paired else generated)
      }

    test("paired output stages locally, publishes both files before the manifest and retries") {
      inTemp { root =>
        val dir = root.resolve("new/target")
        val out = new NativeOutputs(dir, pair, (names, data) => {
          assert(!Files.exists(dir.resolve("Top.spinallean.json")))
          assert(text(dir.resolve("Top.lean")) == "abc" && text(dir.resolve("custom.v")) == "rtl")
          reader(names, data)
        })
        out.invalidate()
        out.publish { stage =>
          assert(stage.getParent == dir)
          write(stage, pair)
          assert(entries(dir) == Set(stage.getFileName.toString))
        } { hashes =>
          assert(hashes == Generated(modelHash, Some(rtlHash)))
          bytes(paired)
        }
        assert(entries(dir) == Set("Top.lean", "custom.v", "Top.spinallean.json"))
        assert(text(out.manifest) == paired)
        if (Files.getFileAttributeView(dir, classOf[attribute.PosixFileAttributeView]) != null) {
          assert(Files.getPosixFilePermissions(out.manifest) == Files.getPosixFilePermissions(out.lean))
        }
        val retry = new NativeOutputs(dir, pair, reader)
        retry.invalidate()
        assert(entries(dir).isEmpty)
        publish(retry)
        assert(text(out.manifest) == paired)
      }
    }

    test("unexpected printer output prevents publication and leaves a clean retry") {
      inTemp { dir =>
        val out = new NativeOutputs(dir, pair, reader)
        intercept[DirectoryNotEmptyException] {
          out.publish { stage =>
            write(stage, pair)
            put(stage.resolve("unexpected.v"), "extra")
          }(_ => bytes(paired))
        }
        assert(entries(dir).isEmpty)
        publish(out)
        assert(text(out.manifest) == paired)
      }
    }

    test("standalone ignores RTL even through refusal, recovery and invalidation") {
      inTemp { dir =>
        val out = new NativeOutputs(dir, single, reader)
        put(dir.resolve("Top.v"), "original")
        Files.createSymbolicLink(dir.resolve("custom.v"), dir.resolve("absent"))
        out.invalidate()
        out.diagnostic(bytes(refused))
        assert(text(out.manifest) == refused && !Files.exists(out.lean))
        out.invalidate()
        publish(out)
        assert(text(out.manifest) == generated && text(out.lean) == "abc")
        out.invalidate()
        assert(entries(dir) == Set("Top.v", "custom.v"))
        assert(text(dir.resolve("Top.v")) == "original" && Files.isSymbolicLink(dir.resolve("custom.v")))
      }
    }

    test("only a matching diagnostic without artifacts can be replaced") {
      inTemp { dir =>
        val out = new NativeOutputs(dir, single, reader)
        for ((bad, why) <- Seq(refused.replace(schema, sequential) -> "status or entries",
          refused.replace("Top", "Other") -> "top", refused.replace("lean Top", "lean+verilog Top") -> "mode",
          (refused + " Top.lean " + modelHash) -> "status or entries")) {
          put(out.manifest, bad)
          fault("stub: " + why)(out.invalidate())
          assert(text(out.manifest) == bad)
        }
        put(out.manifest, refused)
        put(out.lean, "foreign")
        fault(out.lean.toString)(out.invalidate())
        assert(text(out.manifest) == refused && text(out.lean) == "foreign")
      }
    }

    test("reject nonlocal top names and invalid printer names before any file operation") {
      for (bad <- Seq("", ".", "..", "../Top", "/Top", "a/b", "a\\b", "C:Top", "a\u0000b", "a\nb")) {
        assert(intercept[IllegalArgumentException](Names(bad, None)).getMessage.endsWith("invalid top basename"))
      }
      for (bad <- Seq("", ".v", "x.sv", "/x.v", "../x.v", "a\\x.v", "C:x.v", "a\u0000.v")) {
        assert(intercept[IllegalArgumentException](Names("Top", Some(bad))).getMessage.endsWith("invalid RTL basename"))
      }
    }

    test("malformed, legacy, mismatched and cross-mode records never authorize deletion") {
      inTemp { dir =>
        val out = new NativeOutputs(dir, pair, reader)
        publish(out)
        val other = dir.resolve("Other.v")
        put(other, "rtl")
        for ((bad, why) <- Seq("broken" -> "malformed", paired.replace(sequential, SpinalLean.schema) -> "schema",
          paired.replace("GENERATED", "UNKNOWN") -> "status or entries", generated -> "mode",
          paired.replace(" Top ", " Other ") -> "top", paired.replace("Top.lean", "../Top.lean") -> "Lean basename",
          paired.replace("custom.v", "Other.v") -> "RTL entry")) {
          put(out.manifest, bad)
          fault("stub: " + why)(out.invalidate())
          assert(text(out.manifest) == bad && text(out.lean) == "abc" && text(out.rtl.get) == "rtl")
          assert(text(other) == "rtl")
        }
        put(out.manifest, paired)
        fault("stub: mode")(new NativeOutputs(dir, single, reader).invalidate())
        val incomplete = new NativeOutputs(dir, pair, (_, _) => Generated(modelHash, None))
        fault("SpinalLean: unexpected RTL digest set")(incomplete.invalidate())
        assert(text(out.manifest) == paired && text(out.lean) == "abc" && text(out.rtl.get) == "rtl")
      }
    }

    test("check the last hash before deleting the first file, including on missing or modified input") {
      inTemp { dir =>
        val out = new NativeOutputs(dir, pair, reader)
        publish(out)
        for (file <- Seq(out.rtl.get, out.lean)) {
          put(file, "changed")
          fault("SpinalLean: SHA-256 mismatch for " + file)(out.invalidate())
          assert(text(file) == "changed" && text(out.manifest) == paired)
          assert(if (file == out.lean) text(out.rtl.get) == "rtl" else text(out.lean) == "abc")
          put(file, if (file == out.lean) "abc" else "rtl")
        }
        Files.delete(out.rtl.get)
        fault("SpinalLean: expected regular file " + out.rtl.get)(out.invalidate())
        assert(text(out.lean) == "abc" && text(out.manifest) == paired)
      }
    }

    test("refuse symlinks in target directories and each prior file, even with matching bytes") {
      inTemp { root =>
        val dir = Files.createDirectory(root.resolve("real"))
        val link = Files.createSymbolicLink(root.resolve("alias"), dir)
        fault("SpinalLean: symbolic link " + link)(new NativeOutputs(link.resolve("nested"), single, reader).invalidate())
        assert(entries(dir).isEmpty)
        val out = new NativeOutputs(dir, pair, reader)
        publish(out)
        for (path <- Seq(out.manifest, out.lean, out.rtl.get)) {
          val original = Files.move(path, root.resolve("saved"))
          Files.createSymbolicLink(path, original)
          fault("SpinalLean: expected regular file " + path)(out.invalidate())
          assert(Files.isSymbolicLink(path) && text(out.manifest) == paired)
          assert(text(out.lean) == "abc" && text(out.rtl.get) == "rtl")
          Files.delete(path)
          Files.move(original, path)
        }
      }
    }

    test("unclaimed files and dangling links block generation without running the printer") {
      inTemp { dir =>
        val out = new NativeOutputs(dir, pair, reader)
        put(out.lean, "foreign")
        fault(out.lean.toString)(out.invalidate())
        fault(out.lean.toString)(out.publish(_ => fail("printer ran"))(_ => bytes(paired)))
        assert(text(out.lean) == "foreign")
        Files.delete(out.lean)
        Files.createSymbolicLink(out.rtl.get, dir.resolve("missing"))
        fault(out.rtl.get.toString)(out.invalidate())
        assert(Files.isSymbolicLink(out.rtl.get))
      }
    }

    test("failed writes clean private output and never follow a staged link") {
      inTemp { dir =>
        val out = new NativeOutputs(dir, single, reader)
        val victim = dir.resolve("saved")
        put(victim, "abc")
        val original = new IOException("printer failed")
        assert(intercept[IOException] {
          out.publish { stage =>
            write(stage, single)
            Files.createSymbolicLink(stage.resolve("extra"), victim)
            throw original
          }(_ => bytes(generated))
        } eq original)
        var link: Path = null
        val error = intercept[IOException] {
          out.publish(stage => link = Files.createSymbolicLink(stage.resolve(single.lean), victim))(_ => bytes(generated))
        }
        assert(error.getMessage == "SpinalLean: expected regular file " + link)
        assert(entries(dir) == Set("saved") && text(victim) == "abc")
      }
    }

    test("a replaced staging directory cannot supply a foreign artifact") {
      inTemp { root =>
        val dir = root.resolve("target")
        val victim = root.resolve(single.lean)
        put(victim, "abc")
        val out = new NativeOutputs(dir, single, reader)
        var link: Path = null
        val error = intercept[IOException] {
          out.publish { stage =>
            Files.delete(stage)
            link = Files.createSymbolicLink(stage, root)
          }(_ => bytes(generated))
        }
        assert(error.getMessage == "SpinalLean: symbolic link " + link)
        assert(text(victim) == "abc" && entries(dir).isEmpty)
      }
    }

    test("a late RTL collision rolls back Lean and leaves the foreign file for the owner") {
      inTemp { dir =>
        val out = new NativeOutputs(dir, pair, reader)
        val collision = intercept[FileAlreadyExistsException] {
          out.publish(stage => write(stage, pair)) { _ =>
            put(out.rtl.get, "foreign")
            bytes(paired)
          }
        }
        assert(collision.getFile == out.rtl.get.toString)
        assert(entries(dir) == Set("custom.v") && text(out.rtl.get) == "foreign")
        Files.delete(out.rtl.get)
        publish(out)
        assert(text(out.manifest) == paired)
      }
    }

    test("a corrupt new manifest or a late manifest collision cannot seal a run") {
      inTemp { dir =>
        val out = new NativeOutputs(dir, single, reader)
        val mismatch = "SpinalLean: manifest does not match staged output"
        fault(mismatch)(out.diagnostic(bytes(generated)))
        fault(mismatch)(out.publish(stage => write(stage, single))(_ => bytes(generated.replace(modelHash, rtlHash))))
        fault("stub: malformed")(out.publish(stage => write(stage, single))(_ => bytes("bad")))
        assert(entries(dir).isEmpty)
        fault(out.manifest.toString) {
          out.publish(stage => write(stage, single)) { _ =>
            put(out.manifest, "foreign")
            bytes(generated)
          }
        }
        assert(entries(dir) == Set(single.manifest) && text(out.manifest) == "foreign")
      }
    }

    test("preserve a changed partial output, report cleanup failure and still remove the other artifact") {
      inTemp { dir =>
        val original = new IOException("manifest check failed")
        val file = dir.resolve("custom.v")
        val out = new NativeOutputs(dir, pair, (_, _) => {
          put(file, "changed")
          throw original
        })
        val error = intercept[IOException](publish(out))
        assert(error eq original)
        assert(error.getSuppressed.map(_.getMessage).toList == List("SpinalLean: SHA-256 mismatch for " + file))
        assert(entries(dir) == Set("custom.v") && text(file) == "changed")
      }
    }
  }
}
