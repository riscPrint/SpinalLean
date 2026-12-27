package spinallean

import java.io.File
import java.nio.file.Files

import org.scalatest.funsuite.AnyFunSuite

class VerilatorCacheSpec extends AnyFunSuite {
  import Equivalence._

  private val driver =
    """#include "VBit.h"
      |#include <cstdio>
      |int main() { VBit t; t.eval(); printf("%d\n", int(t.y)); }
      |""".stripMargin
  private val rtl = "module Bit(output y); assign y = 1'b0; endmodule\n"

  private def fixture(testBody: (File, VerilatorCache) => Unit): Unit = {
    val root = Files.createTempDirectory("spinallean-cache-").toFile
    def remove(f: File): Unit = {
      if (!Files.isSymbolicLink(f.toPath)) Option(f.listFiles()).toSeq.flatten.foreach(remove)
      Files.delete(f.toPath)
    }
    try testBody(root, VerilatorCache(new File(root, "runtime"), Some(new File(root, "bins"))))
    finally remove(root)
  }

  private def prepare(dir: File, source: String = rtl): Unit = {
    write(new File(dir, "Bit.v"), source)
    write(new File(dir, "main.cpp"), driver)
  }

  private def simulate(dir: File, cache: Option[VerilatorCache], expected: Int, extra: Seq[String] = Nil): String = {
    val result = buildVerilatorCached("obj", "Bit", extra, "Bit.v", "main.cpp", dir, cache)
    val exe = new File(dir, "obj/VBit")
    assert(!Files.isSymbolicLink(exe.toPath))
    val observed = Equivalence.run(Seq(exe.getAbsolutePath), dir).trim
    info(s"$result, expected $expected, observed $observed")
    assert(observed == expected.toString)
    result
  }

  test("a changed included assignment agrees with a clean Verilator build") {
    fixture { (dir, cache) =>
      prepare(dir, "module Bit(output y);\n`include \"body.vh\"\nendmodule\n")
      val body = new File(dir, "body.vh")
      write(body, "assign y = 1'b0;\n")
      val time = Files.getLastModifiedTime(body.toPath)
      assert(simulate(dir, Some(cache), 0) == "bypass")
      write(body, "assign y = 1'b1;\n")
      Files.setLastModifiedTime(body.toPath, time)
      assert(simulate(dir, Some(cache), 1) == "bypass")
      assert(simulate(dir, None, 1) == "cold")
      prepare(dir, """module Bit(output y);
                     |  reg cells [0:1];
                     |  initial $readmemh("data.hex", cells);
                     |  assign y = cells[0];
                     |endmodule
                     |""".stripMargin)
      write(new File(dir, "data.hex"), "0\n1\n")
      assert(simulate(dir, Some(cache), 0) == "bypass")
      write(new File(dir, "data.hex"), "1\n0\n")
      assert(simulate(dir, Some(cache), 1) == "bypass")
      assert(simulate(dir, None, 1) == "cold")
      assert(!cache.runtime.exists() && !cache.bins.get.exists())
    }
  }

  test("assembler input changes do not reuse a simulator, even after an independent build") {
    fixture { (dir, cache) =>
      prepare(dir)
      val bit = new File(dir, "byte.bin").toPath
      write(new File(dir, "main.cpp"),
        raw"""asm(".data\n.globl mask\nmask:\n.incbin \"$bit\"\n.text");
           |extern "C" const unsigned char mask asm("mask");
           |""".stripMargin + driver.replace("int(t.y)", "int(t.y) ^ mask"))
      Files.write(bit, Array[Byte](0))
      val time = Files.getLastModifiedTime(bit)
      simulate(dir, Some(cache), 0)
      Files.write(bit, Array[Byte](1))
      Files.setLastModifiedTime(bit, time)
      simulate(dir, Some(cache), 1)
      simulate(dir, None, 1)
      simulate(dir, Some(cache), 1)
      assert(!cache.runtime.exists() && !cache.bins.get.exists())
    }
  }

  test("a transitive driver header is a build input even with unchanged length and time") {
    fixture { (dir, cache) =>
      prepare(dir)
      write(new File(dir, "main.cpp"), "#include \"outer.h\"\n" + driver.replace("int(t.y)", "int(t.y) ^ MASK"))
      write(new File(dir, "outer.h"), "#include \"mask.h\"\n")
      val mask = new File(dir, "mask.h")
      write(mask, "#define MASK 0\n")
      val time = Files.getLastModifiedTime(mask.toPath)
      simulate(dir, Some(cache), 0)
      write(mask, "#define MASK 1\n")
      Files.setLastModifiedTime(mask.toPath, time)
      simulate(dir, Some(cache), 1)
      simulate(dir, None, 1)
    }
  }

  test("RTL, top, flags, driver and static library changes reach the executable") {
    fixture { (dir, cache) =>
      prepare(dir)
      simulate(dir, Some(cache), 0)
      val exe = new File(dir, "obj/VBit")
      write(exe, "damaged")
      prepare(dir, rtl.replace("1'b0", "1'b1"))
      simulate(dir, Some(cache), 1, Seq("--vpi", "--public-flat-rw"))
      write(new File(dir, "main.cpp"), driver.replace("int(t.y)", "int(t.y) ^ MASK"))
      simulate(dir, Some(cache), 0, Seq("-CFLAGS", "-DMASK=1"))
      simulate(dir, Some(cache), 1, Seq("-CFLAGS", "-DMASK=0"))
      write(new File(dir, "Bit.v"), rtl.replace("Bit", "Other"))
      write(new File(dir, "main.cpp"), "int mask();\n" + driver.replace("VBit", "VOther").replace("int(t.y)", "int(t.y) ^ mask()"))
      for (bit <- Seq(0, 1)) {
        write(new File(dir, "mask.cpp"), s"int mask() { return $bit; }\n")
        Equivalence.run(Seq("c++", "-c", "mask.cpp", "-o", "mask.o"), dir)
        Equivalence.run(Seq("ar", "rcs", "libmask.a", "mask.o"), dir)
        val flags = Seq("-LDFLAGS", new File(dir, "libmask.a").getAbsolutePath)
        assert(buildVerilatorCached("obj", "Other", flags, "Bit.v", "main.cpp", dir, Some(cache)) == "bypass")
        assert(Equivalence.run(Seq("./obj/VOther"), dir).trim == bit.toString)
        assert(Equivalence.run(Seq("./obj/VBit"), dir).trim == "1")
      }
    }
  }

  test("separate JVMs bypass shared runtime and binary files even with cache settings enabled") {
    fixture { (root, cache) =>
      val artifacts = Seq("vpch.hpp", "vpch.hpp.gch", "vpch.hpp.pch", "libverilated_vpi.a", "sha256")
        .map(n => new File(cache.runtime, "old/" + n)) :+ new File(cache.bins.get, "old/sim")
      artifacts.foreach(f => write(f, "damaged"))
      val tools = new File(root, "tools")
      def script(name: String, body: String): Unit = {
        val file = new File(tools, name)
        write(file, "#!/bin/sh\nset -eu\n" + body)
        assert(file.setExecutable(true))
      }
      script("ccache", "echo used > \"$FIXTURE/used-ccache\"\nexit 1\n")
      val wrapper =
        """test "$CCACHE_DISABLE" = 1
          |case " $* " in *" OBJCACHE= "*) ;; *) exit 2 ;; esac
          |echo VERSION >> "$FIXTURE/invoked"
          |if test -f "$FIXTURE/mutate"; then
          |  echo '#define MASK 1' > "$FIXTURE/mask.h"
          |fi
          |PATH="$REAL_PATH" verilator "$@"
          |if test -f "$FIXTURE/change-driver"; then
          |  echo '// changed during build' >> "$FIXTURE/main.cpp"
          |fi
          |""".stripMargin
      script("verilator", wrapper.replace("VERSION", "one"))
      def start(dir: File, mode: String): Process = {
        val pb = new ProcessBuilder("java", "-cp", sys.props("java.class.path"), "spinallean.VerilatorBuildProbe",
          dir.getAbsolutePath, mode).inheritIO()
        val env = pb.environment()
        env.put("REAL_PATH", sys.env("PATH"))
        env.put("PATH", tools.getAbsolutePath + File.pathSeparator + sys.env("PATH"))
        env.put("FIXTURE", dir.getAbsolutePath)
        env.put("SPINALLEAN_FAST_VERILATOR", "1")
        env.put("SPINALLEAN_VERILATOR_CACHE", cache.runtime.getAbsolutePath)
        env.put("SPINALLEAN_VERILATOR_BIN_CACHE", cache.bins.get.getAbsolutePath)
        env.put("SPINALLEAN_CCACHE", "1")
        env.put("CCACHE_DISABLE", "0")
        env.put("OBJCACHE", "ccache")
        pb.start()
      }
      val a = new File(root, "a")
      val b = new File(root, "b")
      prepare(a)
      prepare(b)
      val mask = new File(a, "mask.h")
      write(mask, "#define MASK 0\n")
      write(new File(a, "main.cpp"), "#include \"mask.h\"\n" + driver.replace("int(t.y)", "int(t.y) ^ MASK"))
      val mutate = new File(a, "mutate")
      write(mutate, "yes")
      val jobs = Seq(start(a, "explicit"), start(b, "default"))
      assert(jobs.map(_.waitFor()) == Seq(0, 0))
      assert(Equivalence.run(Seq("./obj/VBit"), a).trim == "1")
      assert(Equivalence.run(Seq("./obj/VBit"), b).trim == "0")
      artifacts.foreach(f => write(f, "replaced"))
      assert(Equivalence.run(Seq("./obj/VBit"), a).trim == "1")
      Files.delete(mutate.toPath)
      write(mask, "#define MASK 0\n")
      script("verilator", wrapper.replace("VERSION", "two"))
      assert(start(a, "explicit").waitFor() == 0)
      assert(Equivalence.run(Seq("./obj/VBit"), a).trim == "0")
      write(new File(a, "change-driver"), "yes")
      assert(start(a, "reject").waitFor() == 0)
      assert(TestRun.text(new File(a, "invoked")) == "one\ntwo\ntwo\n")
      assert(TestRun.text(new File(b, "invoked")) == "one\n")
      for (dir <- Seq(a, b)) {
        assert(!new File(dir, "used-ccache").exists())
        assert(!dir.list().exists(_.startsWith(".verilator-")))
      }
      assert(cache.runtime.list().toList == List("old") && cache.bins.get.list().toList == List("old"))
      artifacts.foreach(f => assert(TestRun.text(f) == "replaced"))
    }
  }
}

object VerilatorBuildProbe {
  def main(args: Array[String]): Unit = {
    import Equivalence._
    val dir = new File(args(0))
    val cache = VerilatorCache(new File(sys.env("SPINALLEAN_VERILATOR_CACHE")),
      Some(new File(sys.env("SPINALLEAN_VERILATOR_BIN_CACHE"))))
    def build() = buildVerilatorCached("obj", "Bit", Nil, "Bit.v", "main.cpp", dir, Some(cache))
    args(1) match {
      case "default" => buildVerilator("obj", "Bit", Nil, "Bit.v", "main.cpp", dir)
      case "explicit" => require(build() == "bypass")
      case "reject" =>
        val failure = scala.util.Try(build()).failed.get
        require(failure.getMessage.contains("input changed during Verilator build"), failure.toString)
    }
  }
}
