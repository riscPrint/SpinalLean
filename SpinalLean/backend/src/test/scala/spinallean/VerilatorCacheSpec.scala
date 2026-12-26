package spinallean

import java.io.File
import java.nio.file.Files
import java.util.concurrent.Executors

import org.scalatest.funsuite.AnyFunSuite
import scala.concurrent.{Await, ExecutionContext, Future}
import scala.concurrent.duration._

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
      assert(!cache.bins.get.exists())
    }
  }

  test("concurrent builds publish one verified entry and repair damaged binaries and runtime files") {
    fixture { (root, cache) =>
      val dirs = Seq("a", "b").map(new File(root, _))
      dirs.foreach(d => prepare(d))
      val pool = Executors.newFixedThreadPool(2)
      implicit val ec: ExecutionContext = ExecutionContext.fromExecutor(pool)
      try {
        val jobs = dirs.map(d => Future(simulate(d, Some(cache), 0)))
        val results = jobs.map(j => Await.ready(j, 5.minutes).value.get).map(_.get)
        assert(results.sorted == Seq("hit", "miss"))
      } finally {
        pool.shutdown()
        assert(pool.awaitTermination(5, java.util.concurrent.TimeUnit.MINUTES))
      }

      val dir = dirs.head
      def onlyDir(parent: File) = parent.listFiles().filter(_.isDirectory).ensuring(_.length == 1).head
      val bin = new File(onlyDir(cache.bins.get), "sim")
      write(bin, "nonempty damage")
      assert(Equivalence.run(Seq(new File(dir, "obj/VBit").getAbsolutePath), dir).trim == "0")
      assert(simulate(dir, Some(cache), 0) == "miss")
      assert(simulate(dir, Some(cache), 0) == "hit")
      val runtime = onlyDir(cache.runtime)
      val pch = runtime.listFiles().find(f => f.getName.endsWith(".pch") || f.getName.endsWith(".gch")).get
      Seq("libverilated_vpi.a", "vpch.hpp", pch.getName).foreach { name =>
        val artifact = new File(runtime, name)
        write(artifact, "damaged")
        simulate(dir, Some(cache), 0)
        assert(artifact.length() > 7, name)
      }
      assert(simulate(dir, Some(cache), 0) == "hit")
      assert(simulate(dir, Some(cache), 0, Seq("--vpi", "--public-flat-rw")) == "miss")
      assert(simulate(dir, Some(cache.copy(bins = None)), 0) == "bypass")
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
      assert(simulate(dir, Some(cache), 0) == "miss")
      assert(simulate(dir, Some(cache), 0) == "hit")
      write(mask, "#define MASK 1\n")
      Files.setLastModifiedTime(mask.toPath, time)
      assert(simulate(dir, Some(cache), 1) == "miss")
      assert(simulate(dir, None, 1) == "cold")
    }
  }
}
