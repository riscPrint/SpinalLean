package spinallean

import java.io.File

import org.scalatest.funsuite.AnyFunSuite
import spinallean.SpinalLean._

class LeanWorkerPoolSpec extends AnyFunSuite {
  private def refused(file: File, dest: File, diagnostic: String)(run: => Unit): Unit = {
    Equivalence.write(dest, "stale")
    val message = intercept[IllegalArgumentException](run).getMessage
    assert(message.contains("request=") && message.contains(file.getName) && message.contains(diagnostic), message)
    assert(!dest.exists(), "a failed request left a usable result")
  }

  test("changing any tracked toolchain file at the same path invalidates the worker") {
    val root = new File(TestRun.config("worker-identity").targetDirectory)
    val files = Seq("bin/lean", "bin/leanc", "lib/lean/Init.olean",
      "lib/lean/" + System.mapLibraryName("leanshared")).map(path => new File(root, path))
    files.foreach { file =>
      Equivalence.write(file, "first")
      if (file.getParentFile.getName == "bin") assert(file.setExecutable(true))
    }
    val original = LeanWorkerPool.toolchain(root)
    files.foreach { file =>
      original.check(LeanWorkerPool.toolchain(root))
      Equivalence.write(file, "other")
      val error = intercept[IllegalArgumentException](original.check(LeanWorkerPool.toolchain(root)))
      assert(error.getMessage.contains("identity changed"))
      Equivalence.write(file, "first")
    }
  }

  test("a well-formed reply from another request and diagnostics on fd 2 are refused") {
    val reply = """["current",""]"""
    LeanWorkerPool.checkReply("current", reply, "")
    intercept[IllegalArgumentException](LeanWorkerPool.checkReply("next", reply, ""))
    intercept[IllegalArgumentException](LeanWorkerPool.checkReply("current", reply, "PANIC"))
    intercept[IllegalArgumentException](LeanWorkerPool.checkReply("current", null, ""))
  }

  test("stdout, stderr, a late throw, and missing or empty output each fail only their own request") {
    val dir = new File(TestRun.config("worker-replies").targetDirectory)
    val src = new File(dir, "Runner.lean")
    val vec = new File(dir, "in")
    val dest = new File(dir, "out")
    Equivalence.write(vec, "0\n")
    def run(body: String): Unit = {
      Equivalence.write(src, "def main (args : List String) : IO Unit := do\n" +
        "  let [_, result] := args | throw (IO.userError \"missing arguments\")\n" + body + "\n")
      LeanWorkerPool.run(src, vec, dest, 1)
    }
    val write = "  IO.FS.writeFile result \"42\""
    val failures = Seq(
      (write + "\n  IO.println \"OK\"\n  throw (IO.userError \"late failure\")", "late failure"),
      (write + "\n  IO.println \"OK\"", "OK"),
      (write + "\n  IO.eprintln \"unexpected diagnostic\"", "unexpected diagnostic"),
      ("  IO.FS.writeFile result (toString \"bad\".toNat!)", "PANIC"),
      ("  IO.FS.writeFile result \"\"", "missing or empty"),
      ("  if result.isEmpty then throw (IO.userError \"empty path\")", "missing or empty"))
    failures.foreach { case (body, message) =>
      refused(src, dest, message)(run(body))
      run(write)
      assert(TestRun.text(dest) == "42")
    }
  }

  test("each imported driver process exits before its result is returned") {
    val dir = new File(TestRun.config("worker-lifetime").targetDirectory)
    val model = new File(dir, "Lifetime.lean")
    val driver = new File(dir, "Read.lean")
    val dest = new File(dir, "out")
    Equivalence.write(driver, """import Lifetime
                                |def main (args : List String) : IO Unit := do
                                |  let [_, path] := args | throw (IO.userError "expected arguments")
                                |  let pid ← IO.Process.getPID
                                |  IO.FS.writeFile path s!"{value} {pid}"
                                |""".stripMargin)
    for (value <- 1 to 10) {
      Equivalence.write(model, s"def value := $value\n")
      LeanWorkerPool.compile(model, new File(dir, "Lifetime.olean"))
      LeanWorkerPool.run(driver, model, dest, 1, Some(model))
      val fields = TestRun.text(dest).split(" ")
      assert(fields.length == 2 && fields.head == value.toString)
      val process = ProcessHandle.of(fields.last.toLong)
      assert(!process.isPresent || !process.get().isAlive, s"driver ${fields.last} still alive")
    }
  }

  test("a process exit leaves no result and does not retry the request") {
    val dir = new File(TestRun.config("worker-exit").targetDirectory)
    val src = new File(dir, "Exit.lean")
    val counter = new File(dir, "invocations")
    val dest = new File(dir, "out")
    Equivalence.write(counter, "")
    val main = """def main (args : List String) : IO Unit := do
                 |  let [counter, dest] := args | throw (IO.userError "expected arguments")
                 |  IO.FS.writeFile counter ((← IO.FS.readFile counter) ++ "x")
                 |  IO.FS.writeFile dest "done"
                 |""".stripMargin
    Equivalence.write(src, main + "  IO.Process.exit 17\n")
    def run(): Unit = LeanWorkerPool.run(src, counter, dest, 1)
    val worker = LeanWorkerPool.enabled && !LeanWorkerPool.forceNative && LeanWorkerPool.nativeThreshold > 1
    refused(src, dest, if (worker) "closed its control stream" else "failed (17)")(run())
    assert(TestRun.text(counter) == "x")
    Equivalence.write(src, main)
    run()
    assert(TestRun.text(counter) == "xx" && TestRun.text(dest) == "done")
  }

  test("a failed compilation cannot leave a stale module or supply declarations to its successor") {
    val dir = new File(TestRun.config("worker-compile").targetDirectory)
    val src = new File(dir, "Probe.lean")
    val dest = new File(dir, "Probe.olean")
    def compile(text: String): Unit = {
      Equivalence.write(src, text + "\n")
      LeanWorkerPool.compile(src, dest)
    }
    compile("def oldValue := 5")
    refused(src, dest, "oldValue")(compile("def value := oldValue"))
    compile("def value := 6")
    refused(src, dest, "sorry")(compile("example : False := by sorry"))
    val runner = new File(dir, "Read.lean")
    val out = new File(dir, "out")
    Equivalence.write(runner, """import Probe
                                |def main (args : List String) : IO Unit := do
                                |  let [_, path] := args | throw (IO.userError "expected arguments")
                                |  IO.FS.writeFile path (toString value)
                                |""".stripMargin)
    for (value <- Seq(7, 8)) {
      compile(s"def value := $value")
      LeanWorkerPool.run(runner, src, out, 1, Some(src))
      assert(TestRun.text(out) == value.toString)
    }
  }

  private def replay(model: File, driver: String, rows: String, result: String, good: String, expected: String,
                     failures: Seq[(String, String)]): Unit = {
    val dir = model.getParentFile
    val file = new File(dir, driver + ".lean")
    val vec = new File(dir, rows)
    val dest = new File(dir, result)
    val module = model.getName.stripSuffix(".lean")
    assert(new File(dir, module + ".olean").length() > 0)
    assert(TestRun.text(file).startsWith(s"import «$module»\n"))
    def run(text: String): Unit = {
      Equivalence.write(vec, text)
      LeanWorkerPool.run(file, vec, dest, 1, Some(model))
    }
    failures.foreach { case (text, diagnostic) =>
      refused(file, dest, diagnostic)(run(text))
      run(good)
      assert(TestRun.text(dest) == expected)
    }
  }

  test("the imported vector model rejects nondecimal, truncated, extra and oversized inputs") {
    val report = TestRun.config("worker-vectors").generateLeanWithVerilog(new Designs.BoolOps)
    val original = TestRun.text(report.lean)
    assert(Equivalence.runLean(report, Seq(Seq(0, 0, 0))) == Seq(Seq(50, 0)))
    replay(report.lean, "Run", "vectors.txt", "lean-out.txt", "0 0 0\n", "50 0\n", Seq(
      "bad 0 0\n" -> "invalid decimal", "0 0\n" -> "wrong column", "0 0 0 0\n" -> "wrong column",
      "0 2 0\n" -> "exceeds port width"))
    assert(TestRun.text(report.lean) == original)
  }

  test("the trace driver uses the custom namespace and checks state, input and tag before stepping") {
    val report = TestRun.sync("worker-traces").generateLeanWithVerilog(LeanOptions("Custom.Demo"))(new SequentialDesigns.FreeRunning)
    val inputs = report.design.top.module.inputs.map(_ => BigInt(0))
    val trace = SequentialEquivalence.Trace(Seq(7), Seq(inputs))
    assert(SequentialEquivalence.runLean(report, Seq(trace)) == Seq(Seq(7, 0)))
    val cycle = ("I" +: inputs.map(_.toString)).mkString(" ") + "\n"
    replay(report.lean, "Trace", "traces.txt", "lean-trace-out.txt", "S 7\n" + cycle, "7 0\n", Seq(
      cycle -> "before initial state", "S 7\nX\n" -> "invalid trace tag", "S bad\n" -> "invalid decimal",
      "S\n" -> "wrong column", ("S 7\n" + cycle.trim + " 0\n") -> "wrong column"))
  }
}
