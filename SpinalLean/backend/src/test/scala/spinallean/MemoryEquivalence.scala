package spinallean

import java.io.File

/** Loads arbitrary contents into one memory of a Verilator model and observes every word.
  *
  * Each trace starts a new model with the clock low and evaluates it once, so initial blocks run
  * first. The driver then writes every word through VPI, evaluates again and reads every word back.
  * Each cycle settles the inputs and samples the outputs before the rising edge. It reads every word
  * after the edge and then lowers the clock. Address a is VPI index a.
  *
  * For each new model the driver checks through VPI that the clock is a 1-bit input, that each input
  * and output pin is a port of the top module with that direction and exactly that width, and that the
  * memory is an unpacked array (`vpiRegArray`) of `depth` words, declared `[0:depth-1]`, whose words
  * are `width`-bit variables (`vpiReg` or `vpiBitVar`). A packed vector such as `reg [0:3] words` or
  * a two-dimensional unpacked array is refused. Each observed output and word must fit its width.
  *
  * The driver compares nothing. It does not run Lean and it never reads or writes the memory outside
  * the declared range through VPI. It does not know which inputs are addresses. An input that fits
  * its port goes to the model even if it addresses a word that does not exist. What Verilator then
  * does is Verilator behavior, not a hardware or SpinalHDL policy. A reference model must decide such
  * addresses itself or refuse them.
  */
object MemoryEquivalence {
  final case class Pin(name: String, width: Int)
  /** `path` goes from the top module, for example `words` or `core.words`. */
  final case class Memory(path: String, depth: Int, width: Int)
  /** One initial word per address, word 0 first, and one row of input values per cycle. */
  final case class Trace(words: Seq[BigInt], inputs: Seq[Seq[BigInt]])
  /** Outputs before the edge and all words after it. */
  final case class Cycle(outputs: Seq[BigInt], words: Seq[BigInt])
  /** All words just after loading, and each cycle. */
  final case class Run(loaded: Seq[BigInt], cycles: Seq[Cycle])
  /** `cycle` is empty for the loaded state. `signal` is an output name, or `word A` for address A. */
  final case class Difference(trace: Int, cycle: Option[Int], signal: String, expected: BigInt, observed: BigInt)

  private def fits(v: BigInt, width: Int): Boolean = v >= 0 && v.bitLength <= width

  /** Builds in the directory of `rtl`. The clock must not be listed among the inputs. */
  def compile(rtl: File, top: String, clock: String, inputs: Seq[Pin], outputs: Seq[Pin], memory: Memory): Simulation = {
    val names = clock +: (inputs ++ outputs).map(_.name)
    require(names.distinct.size == names.size && outputs.nonEmpty, "expected distinct ports and at least one output")
    require((top +: names).forall(_.matches("[a-zA-Z_][a-zA-Z0-9_]*")), "expected plain identifiers")
    require(memory.path.matches("[a-zA-Z_][a-zA-Z0-9_]*(\\.[a-zA-Z_][a-zA-Z0-9_]*)*"), s"expected a dotted memory path, got ${memory.path}")
    require((inputs ++ outputs).forall(_.width > 0), "expected ports of at least one bit")
    require(memory.depth > 0 && memory.width > 0, "expected at least one word of at least one bit")

    def words(w: Int) = (w + 31) / 32
    // Bytes of the C++ member that Verilator gives a port of w bits.
    def storage(w: Int) = if (w <= 8) 1 else if (w <= 16) 2 else if (w <= 32) 4 else if (w <= 64) 8 else 4 * words(w)
    def stored(p: Pin) =
      s"""static_assert(sizeof(std::declval<V$top&>().${p.name}) == ${storage(p.width)}, "port ${p.name}: storage does not match ${p.width} bits");"""
    def port(p: Pin, direction: String) = s"""port("${p.name}", ${p.width}, $direction);"""
    def set(p: Pin) =
      if (p.width <= 64) s"f >> w; t->${p.name} = strtoull(w.c_str(), 0, 16);"
      else s"f >> w; for (int i = 0; i < ${words(p.width)}; i++) t->${p.name}[i] = word(w, i);"
    def get(p: Pin) =
      if (p.width <= 64) s"""printf(" %llx", (unsigned long long)t->${p.name});"""
      else s"""printf(" "); for (int i = ${words(p.width) - 1}; i >= 0; i--) printf("%08x", t->${p.name}[i]);"""

    val dir = rtl.getAbsoluteFile.getParentFile
    require(!new File(dir, "obj-memory").exists, "use a fresh memory fixture directory")
    Equivalence.write(new File(dir, "memory.cpp"),
      s"""#include "V$top.h"
         |#include "verilated_vpi.h"
         |#include <cstdio>
         |#include <cstdlib>
         |#include <fstream>
         |#include <memory>
         |#include <string>
         |#include <utility>
         |${(inputs ++ outputs).map(stored).mkString("\n         |")}
         |static const int depth = ${memory.depth}, width = ${memory.width};
         |static int shift = 0;
         |static unsigned word(const std::string& s, int i) {
         |  int hi = (int)s.size() - 8 * i; if (hi <= 0) return 0;
         |  int lo = hi > 8 ? hi - 8 : 0; return strtoul(s.substr(lo, hi - lo).c_str(), 0, 16);
         |}
         |// Report on stdout only. Equivalence.run collects both streams into one buffer from two threads.
         |static void refuse(const std::string& what, const char* format, long a, long b) {
         |  printf("\\n%s ", what.c_str()); printf(format, a, b); printf("\\n"); fflush(stdout); exit(2);
         |}
         |static void fail(const char* format, long a = 0, long b = 0) { refuse("memory ${memory.path}", format, a, b); }
         |static long bound(vpiHandle m, PLI_INT32 which) {
         |  vpiHandle h = vpi_handle(which, m); if (!h) fail("has no declared range");
         |  s_vpi_value v; v.format = vpiIntVal; vpi_get_value(h, &v); vpi_release_handle(h); return v.value.integer;
         |}
         |// A port as the top module declares it. The static_assert lines above check the C++ member.
         |static void port(const char* name, long width, long direction) {
         |  std::string what = std::string("port ") + name;
         |  vpiHandle h = vpi_handle_by_name(const_cast<PLI_BYTE8*>((std::string("TOP.$top.") + name).c_str()), nullptr);
         |  if (!h) refuse(what, "is missing", 0, 0);
         |  long type = vpi_get(vpiType, h), size = vpi_get(vpiSize, h), dir = vpi_get(vpiDirection, h);
         |  vpi_release_handle(h);
         |  if (type == vpiRegArray) refuse(what, "is an unpacked array", 0, 0);
         |  if (dir != direction) refuse(what, direction == vpiInput ? "is not an input (VPI direction %ld)" : "is not an output (VPI direction %ld)", dir, 0);
         |  if (size != width) refuse(what, "has %ld bits, expected %ld", size, width);
         |}
         |static void ports() {
         |  ${(port(Pin(clock, 1), "vpiInput") +: inputs.map(port(_, "vpiInput")) ++: outputs.map(port(_, "vpiOutput"))).mkString("\n         |  ")}
         |}
         |// A new model gives new handles, so look the memory up again for each trace.
         |static vpiHandle memory() {
         |  vpiHandle m = vpi_handle_by_name(const_cast<PLI_BYTE8*>("TOP.$top.${memory.path}"), nullptr);
         |  if (!m) fail("is missing");
         |  if (vpi_get(vpiType, m) != vpiRegArray) fail("has VPI type %ld, expected an unpacked array (vpiRegArray %ld)", vpi_get(vpiType, m), vpiRegArray);
         |  if (vpi_get(vpiSize, m) != depth) fail("has %ld words, expected %ld", vpi_get(vpiSize, m), depth);
         |  if (bound(m, vpiLeftRange) != 0) fail("has left bound %ld, expected %ld", bound(m, vpiLeftRange), 0);
         |  if (bound(m, vpiRightRange) != depth - 1) fail("has right bound %ld, expected %ld", bound(m, vpiRightRange), depth - 1);
         |  return m;
         |}
         |// Address a is index a. Only the QA2 fault sets a nonzero shift.
         |static vpiHandle at(vpiHandle m, int a) {
         |  int index = ((a + shift) % depth + depth) % depth;
         |  vpiHandle h = vpi_handle_by_index(m, index);
         |  if (!h) fail("has no word at address %ld, index %ld", a, index);
         |  long type = vpi_get(vpiType, h);
         |  if (type != vpiReg && type != vpiBitVar) fail("has a word of VPI type %ld at index %ld, expected vpiReg or vpiBitVar", type, index);
         |  if (vpi_get(vpiSize, h) != width) fail("has %ld-bit words, expected %ld", vpi_get(vpiSize, h), width);
         |  return h;
         |}
         |static void put(vpiHandle m, int a, std::string w) {
         |  vpiHandle h = at(m, a); s_vpi_value v; v.format = vpiHexStrVal; v.value.str = &w[0];
         |  vpi_put_value(h, &v, nullptr, vpiNoDelay); vpi_release_handle(h);
         |}
         |static void show(vpiHandle m) {
         |  for (int a = 0; a < depth; a++) {
         |    vpiHandle h = at(m, a); s_vpi_value v; v.format = vpiHexStrVal; vpi_get_value(h, &v);
         |    printf(" %s", v.value.str); vpi_release_handle(h);
         |  }
         |}
         |int main(int argc, char** argv) {
         |  if (argc > 2) shift = atoi(argv[2]);
         |  std::unique_ptr<V$top> t; vpiHandle m = nullptr; std::ifstream f(argv[1]); std::string kind, w;
         |  while (f >> kind) {
         |    if (kind == "S") {
         |      if (m) vpi_release_handle(m);
         |      t.reset(); t.reset(new V$top); t->$clock = 0; t->eval();
         |      ports(); m = memory();
         |      for (int a = 0; a < depth; a++) { f >> w; put(m, a, w); }
         |      t->eval();
         |      printf("L"); show(m); printf("\\n");
         |      continue;
         |    }
         |    ${inputs.map(set).mkString("\n    ")}
         |    t->eval();
         |    printf("C");
         |    ${outputs.map(get).mkString("\n    ")}
         |    t->$clock = 1; t->eval();
         |    show(m);
         |    t->$clock = 0; t->eval();
         |    printf("\\n");
         |  }
         |  if (m) vpi_release_handle(m);
         |}
         |""".stripMargin)
    Equivalence.run(Seq("verilator", "--cc", "--exe", "--build", "-j", "2", "--vpi", "--public-flat-rw", "-Wno-fatal", "-Wno-lint", "-Wno-style",
      "-O0", "--Mdir", "obj-memory", "--top-module", top, rtl.getName, "memory.cpp"), dir)
    new Simulation(new File(dir, s"obj-memory/V$top"), inputs, outputs, memory)
  }

  final class Simulation private[MemoryEquivalence] (exe: File, inputs: Seq[Pin], outputs: Seq[Pin], memory: Memory) {
    def run(traces: Seq[Trace]): Seq[Run] = execute(traces, 0)

    /** The QA2 fault: address a uses index (a + shift) mod depth, both to load and to observe. */
    private[spinallean] def runShifted(traces: Seq[Trace], shift: Int): Seq[Run] = execute(traces, shift)

    private def execute(traces: Seq[Trace], shift: Int): Seq[Run] = {
      require(traces.nonEmpty, "expected at least one trace")
      for ((t, n) <- traces.zipWithIndex) {
        require(t.words.size == memory.depth, s"trace $n has ${t.words.size} words, expected ${memory.depth}")
        t.words.zipWithIndex.foreach { case (v, a) => require(fits(v, memory.width), s"trace $n word $a does not fit in ${memory.width} bits: $v") }
        for ((row, c) <- t.inputs.zipWithIndex) {
          require(row.size == inputs.size, s"trace $n cycle $c has ${row.size} inputs, expected ${inputs.size}")
          row.zip(inputs).foreach { case (v, p) => require(fits(v, p.width), s"trace $n cycle $c input ${p.name} does not fit: $v") }
        }
      }
      def line(kind: String, vs: Seq[BigInt]) = (kind +: vs.map(_.toString(16))).mkString("", " ", "\n")
      val file = new File(exe.getParentFile.getParentFile, "memory-traces.hex")
      Equivalence.write(file, traces.map(t => line("S", t.words) + t.inputs.map(line("I", _)).mkString).mkString)
      decode(traces, Equivalence.run(Seq(exe.getPath, file.getPath, shift.toString), exe.getParentFile))
    }

    /** Parses the driver's output. Each output and word must fit its declared width. */
    private[spinallean] def decode(traces: Seq[Trace], text: String): Seq[Run] = {
      val rows = text.linesIterator.map(_.trim).filter(_.nonEmpty).map(_.split(" +").toList).toList
      val columns = outputs.size + memory.depth
      def values(vs: Seq[String]) = vs.map(BigInt(_, 16))
      def checked(where: String, vs: Seq[BigInt]) = {
        vs.zipWithIndex.foreach { case (v, a) => require(fits(v, memory.width), s"$where word $a does not fit in ${memory.width} bits: $v") }
        vs
      }
      val expected = traces.map(1 + _.inputs.size).sum
      require(rows.size == expected, s"expected $expected rows, got ${rows.size}")
      var rest = rows
      traces.zipWithIndex.map { case (t, n) =>
        val loaded = rest.head
        require(loaded.head == "L" && loaded.size == 1 + memory.depth, s"bad loaded row: ${loaded.mkString(" ")}")
        val cycles = rest.tail.take(t.inputs.size).zipWithIndex.map { case (r, c) =>
          require(r.head == "C" && r.size == 1 + columns, s"bad cycle row: ${r.mkString(" ")}")
          val out = values(r.slice(1, 1 + outputs.size))
          out.zip(outputs).foreach { case (v, p) => require(fits(v, p.width), s"trace $n cycle $c output ${p.name} does not fit in ${p.width} bits: $v") }
          Cycle(out, checked(s"trace $n cycle $c", values(r.drop(1 + outputs.size))))
        }
        rest = rest.drop(1 + t.inputs.size)
        Run(checked(s"trace $n loaded", values(loaded.tail)), cycles)
      }
    }
  }

  /** The first difference in trace order: loaded words, then for each cycle the outputs and the words.
    * Runs of different shape are a harness error, not a difference. */
  def firstDifference(outputs: Seq[String], expected: Seq[Run], observed: Seq[Run]): Option[Difference] = {
    require(expected.size == observed.size, s"expected ${expected.size} runs, got ${observed.size}")
    def shape(r: Run) = (r.loaded.size, r.cycles.map(c => (c.outputs.size, c.words.size)))
    for (((e, o), n) <- expected.zip(observed).zipWithIndex) {
      require(shape(e) == shape(o), s"trace $n has a different shape")
      require(e.cycles.forall(_.outputs.size == outputs.size), s"trace $n does not have ${outputs.size} outputs per cycle")
    }
    // Each sample is (trace, cycle, signal names, expected values, observed values), in trace order.
    def words(vs: Seq[BigInt]): Seq[String] = vs.indices.map(a => s"word $a")
    val samples: Iterator[(Int, Option[Int], Seq[String], Seq[BigInt], Seq[BigInt])] =
      expected.zip(observed).zipWithIndex.iterator.flatMap { case ((e, o), n) =>
        Iterator((n, Option.empty[Int], words(e.loaded), e.loaded, o.loaded)) ++
          e.cycles.zip(o.cycles).zipWithIndex.iterator.flatMap { case ((ec, oc), c) =>
            Iterator((n, Option(c), outputs, ec.outputs, oc.outputs), (n, Option(c), words(ec.words), ec.words, oc.words))
          }
      }
    val differences = samples.flatMap { case (n, cycle, names, es, os) =>
      names.zip(es).zip(os).collect { case ((name, x), y) if x != y => Difference(n, cycle, name, x, y) }
    }
    if (differences.hasNext) Some(differences.next()) else None
  }
}
