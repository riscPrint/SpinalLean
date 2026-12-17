"""IO1 fixtures. Generate RTL, simulate it and replay each settled bit in Lean.

Set SPINAL_CLASSPATH, SPINAL_PLUGIN and SCALA_VERSION to test another build.
"""
from os import environ, pathsep
from pathlib import Path
from subprocess import PIPE, STDOUT, run
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
Z, X = 2, 3


def sh(*args, cwd=None, stdin=None):
    r = run([str(a) for a in args], cwd=cwd, input=stdin, stdout=PIPE, stderr=STDOUT, text=True, timeout=600)
    if r.returncode:
        raise SystemExit(f"{args} exited {r.returncode}\n{r.stdout[-4000:]}")
    return r.stdout


def need(value, message):
    if not value:
        raise SystemExit(message)


def generate(work):
    scala = environ.get("SCALA_VERSION", "2.13.14")
    coordinate = "com.github.spinalhdl:spinalhdl-{}_2.13:1.15.0"
    compiler = sh("cs", "fetch", "--classpath", f"org.scala-lang:scala-compiler:{scala}").strip()
    classes = environ.get("SPINAL_CLASSPATH") or sh("cs", "fetch", "--classpath", coordinate.format("core")).strip()
    plugin = environ.get("SPINAL_PLUGIN") or pathsep.join(
        sh("cs", "fetch", "--intransitive", coordinate.format(f"idsl-{part}")).strip() for part in ("plugin", "payload"))
    sh("java", "-cp", compiler, "scala.tools.nsc.Main", f"-Xplugin:{plugin}", "-Xplugin-require:idsl-plugin",
       "-classpath", classes, "-d", work, HERE / "Probe.scala")
    out = sh("java", "-cp", f"{work}{pathsep}{classes}", "Probe", cwd=work)
    return {tuple(line.split(" ", 3)[1:3]): line.split(" ", 3)[3]
            for line in out.splitlines() if line.startswith("RESULT ")}


# Expected drivers by hand, per bit, from the Scala source. `v` holds input bits.
# Each fixture has (input widths, net, net width, VHDL type, has an outside, drivers).
def vector(v, bit):
    return [(v["en"][0], v["d"][bit])]


def pair(v, _):
    return [(v["en"][0], v["a"][0]), (v["fn"][0], v["b"][0])]


def slices(v, bit):
    en, a = v["en"][0], v["a"]
    return [[(1, a[0]), (en, a[1])], [], [(en, a[2])]][bit]


TWO, PAIR = dict(en=1, a=1, b=1), dict(en=1, a=1, fn=1, b=1)
FIXTURES = {
    "OneBool": (dict(en=1, d=1), "p", 1, None, True, vector),
    "OneBits": (dict(en=1, d=2), "p", 2, "std_logic_vector", True, vector),
    "OneUInt": (dict(en=1, d=2), "p", 2, "unsigned", True, vector),
    "OneSInt": (dict(en=1, d=2), "p", 2, "signed", True, vector),
    "Override": (TWO, "p", 1, None, True, lambda v, _: [(1, v["a"][0]), (v["en"][0], v["b"][0])]),
    "SameScope": (TWO, "p", 1, None, True, lambda v, _: [(1, v["a"][0]), (1, v["b"][0])]),
    "Exclusive": (TWO, "p", 1, None, True, lambda v, _: [(v["en"][0], v["a"][0]), (1 - v["en"][0], v["b"][0])]),
    "Slices": (dict(en=1, a=3), "p", 3, "std_logic_vector", True, slices),
    "Children": (PAIR, "p", 1, None, True, pair),
    "Closed": (PAIR, "r", 1, None, False, pair),
    "Internal": (PAIR, "r", 1, None, False, pair),
    "CondChild": (dict(en=1), "p", 1, None, True, lambda v, _: [(1, 1)]),
    "CondAlias": (dict(en=1, a=1), "p", 1, None, True, lambda v, _: [(1, v["a"][0])]),
    "OutPort": (dict(en=1, a=1), "p", 1, None, True, lambda v, _: [(v["en"][0], v["a"][0])]),
}


def layout(name):
    inputs, net, width, _, outside, _ = FIXTURES[name]
    fields, at = {}, 0
    for field, size in [*inputs.items(), *([("xe", 1), ("xd", width)] if outside else [])]:
        fields[field] = (at, size)
        at += size
    return fields, at, net, width


def verilog_bench(name):
    fields, n, net, width = layout(name)
    ports = "".join(f".{f}(i[{at} +: {size}]), " for f, (at, size) in fields.items() if f not in ("xe", "xd"))
    outside = "" if "xe" not in fields else \
        f"assign p = i[{fields['xe'][0]}] ? i[{fields['xd'][0]} +: {width}] : {{{width}{{1'bz}}}};"
    return f"""module bench; reg [{n - 1}:0] i; wire [{width - 1}:0] p; integer k;
  {name} dut({ports}.{net}(p)); {outside}
  initial begin
    for (k = 0; k < {2 ** n}; k = k + 1) begin i = k; #1 $display("ROW %b %b", i, p); end
    $finish;
  end
endmodule
"""


def vhdl_bench(name):
    fields, n, net, width = layout(name)
    kind = FIXTURES[name][3]
    ports = ""
    for f, (at, size) in fields.items():
        if f not in ("xe", "xd"):
            cast = kind if f == "d" and kind else ""
            ports += f"{f} => " + (f"i({at}), " if size == 1 else f"{cast}(i({at + size - 1} downto {at})), ")
    outside = ""
    if "xe" in fields:
        e, d = fields["xe"][0], fields["xd"][0]
        value, idle = (f"i({d})", "'Z'") if width == 1 else (f"{kind}(i({d + width - 1} downto {d}))", "(others => 'Z')")
        outside = f"p <= {value} when i({e}) = '1' else {idle};"
    shape = "std_logic" if width == 1 else f"{kind}({width - 1} downto 0)"
    return f"""library ieee; use ieee.std_logic_1164.all; use ieee.numeric_std.all; use std.textio.all;
entity bench is end; architecture sim of bench is
  signal i : std_logic_vector({n - 1} downto 0); signal p : {shape};
begin
  dut : entity work.{name} port map ({ports}{net} => p);
  {outside}
  process variable l : line; begin
    for k in 0 to {2 ** n - 1} loop
      i <= std_logic_vector(to_unsigned(k, {n})); wait for 1 ns;
      write(l, string'("ROW ") & to_string(i) & " " & to_string(p)); writeline(output, l);
    end loop;
    wait;
  end process;
end;
"""


def simulate(tool, name, work):
    box = work / f"{tool}-{name}"
    box.mkdir()
    bench = box / ("bench.vhd" if tool == "ghdl" else "bench.v")
    bench.write_text(vhdl_bench(name) if tool == "ghdl" else verilog_bench(name))
    rtl = work / f"{name}{bench.suffix}"
    if tool == "ghdl":
        for args in (["-a", "--std=08", rtl, bench], ["-e", "--std=08", "bench"]):
            sh("ghdl", *args, cwd=box)
        out = sh("ghdl", "-r", "--std=08", "bench", cwd=box)
    elif tool == "iverilog":
        sh("iverilog", "-g2012", "-o", "bench.vvp", bench, rtl, cwd=box)
        out = sh("vvp", "-n", "bench.vvp", cwd=box)
    else:
        sh("verilator", "--binary", "-Wno-fatal", "--top-module", "bench", "-o", "bench", bench, rtl, cwd=box)
        out = sh(box / "obj_dir/bench", cwd=box)
    samples = [line.split()[1:] for line in out.splitlines() if line.startswith("ROW ")]
    need(len(samples) == 2 ** layout(name)[1], f"{tool} {name}: {len(samples)} samples\n{out[-2000:]}")
    return [(bits[::-1], net.replace("'", "").lower()[::-1]) for bits, net in samples]


def rows(name, samples, drivers=None, hide=False):
    fields, _, _, width = layout(name)
    drivers = drivers or FIXTURES[name][5]
    result = []
    for bits, net in samples:
        v = {f: [int(b) for b in bits[at:at + size]] for f, (at, size) in fields.items()}
        for bit in range(width):
            ds = [tuple(map(int, d)) for d in drivers(v, bit)]
            xe, xd = (0, 0) if hide or "xe" not in v else (v["xe"][0], v["xd"][bit])
            result.append((1, len(ds), *(b for d in ds for b in d), xe, xd, "01zx".index(net[bit])))
    return result


def expected(row):
    """A second definition of resolution for the test. Collect the active values."""
    pairs = list(zip(row[2:-1:2], row[3:-1:2]))
    active = {d for e, d in pairs if e}
    return X if len(active) == 2 else active.pop() if active else Z


def rejected(rs):
    out = sh("lean", "--run", HERE / "Resolution.lean", cwd=HERE, stdin="".join(" ".join(map(str, r)) + "\n" for r in rs))
    bad = [tuple(map(int, line.split()[1:])) for line in out.splitlines() if line.startswith("reject ")]
    need(bad == [r for r in rs if r[-1] != expected(r)], "Lean and the Python table disagree")
    return bad


def dropped_drivers(work):
    # Bind each sample to the source bit before checking its driver list.
    bench = work / "loss.v"
    bench.write_text("""module loss;
  wire [2:0] a;
  wire [1:0] b;
  reg low;
  Overlap overlap(.v(2'b01), .p(a));
  SelfLink link(.p(b));
  assign b[1] = 1'b1;
  assign b[0] = low ? 1'b0 : 1'bz;
  initial begin
    low = 1; #1 $display("overlap %b linked %b", a[1], b);
    low = 0; #1 $display("released %b", b);
  end
endmodule
""")
    sh("iverilog", "-g2012", "-s", "loss", "-o", "loss.vvp", bench, "Overlap.v", "SelfLink.v", cwd=work)
    out = sh("vvp", "-n", "loss.vvp", cwd=work).splitlines()
    need(out == ["overlap 0 linked 10", "released 1z"], f"unexpected driver loss probes {out}")
    # a[1] gets v[1] and v[0]. On the linked net, b[1] drives b[0]
    # even when the external driver on b[0] releases the net.
    rs = [(1, 2, 1, 0, 1, 1, 0, 0, 0),
          (1, 1, 1, 1, 1, 0, 0),
          (1, 1, 1, 1, 0, 0, Z)]
    need([expected(r) for r in rs] == [X, X, 1] and rejected(rs) == rs, "lost source driver accepted")
    print("Overlap and SelfLink: rejected both hidden conflicts and the lost level")


def main(work):
    status = generate(work)

    def refused(name, marker):
        for ext in ("v", "vhd"):
            need(status[name, ext].startswith("refused") and marker in status[name, ext], f"{name}.{ext}: {status[name, ext]}")
        print(f"{name}: SpinalHDL refuses ({marker})")

    refusals = {
        "OneEnum": "???",
        "InferredEnum": "enumeration which has no fixed encoding",
        "PlainInout": "inout can only be used on Analog signal",
        "TwoPorts": "MULTIPLE INOUT interconnected",
        "DynamicBit": "Unsupported statement",
    }
    for name, marker in refusals.items():
        refused(name, marker)
    for (name, ext), value in status.items():
        need(value == "ok" or name in refusals, f"{name}.{ext}: {value}")

    def text(name, ext="v"):
        return " ".join((work / f"{name}.{ext}").read_text().split())

    need("inout wire [1:0] p" in text("EnumWire") and "p : inout Kind;" in text("EnumWire", "vhd"), "EnumWire ports")
    need("input wire p" in text("InPort") and "output wire p" in text("OutPort"), "port directions")
    need("assign p = _zz_p ? (! p) : 1'bz;" in text("Feedback"), "Feedback")
    need("assign r = t;" in text("CondLost") and "assign t" not in text("CondLost")
         and "assign p" not in text("CondLost"), "CondLost")
    print("EnumWire, InPort, OutPort, Feedback, CondLost: generated text as documented")

    dropped_drivers(work)
    seen = {}
    for name in FIXTURES:
        for tool in ("iverilog", "ghdl"):
            seen[name, tool] = simulate(tool, name, work)
            rs = rows(name, seen[name, tool])
            need(not rejected(rs), f"{tool} {name}: rows rejected")
            count = [sum(r[-1] == code for r in rs) for code in range(4)]
            print(f"{name} {tool}: {len(rs)} rows accepted, 0/1/z/x = {count}")

    def fault(label, name, drivers=None, hide=False, number=None):
        rs = rows(name, seen[name, "iverilog"], drivers, hide)
        bad = rejected(rs)
        need(len(bad) == number, f"{label}: {len(bad)} rejected")
        print(f"fault, {label}: {len(bad)} of {len(rs)} rows rejected, e.g. {' '.join(map(str, bad[0]))}")

    fault("last assignment wins", "Override", lambda v, _: [(1, v["b" if v["en"][0] else "a"][0])], number=6)
    fault("connection keeps its condition", "CondChild", lambda v, _: [(v["en"][0], 1)], number=3)
    fault("alias keeps its condition", "CondAlias", lambda v, _: [(v["en"][0], v["a"][0])], number=6)
    fault("external driver hidden", "OneBool", hide=True, number=6)
    fault("out port has no outside", "OutPort", hide=True, number=6)

    # A two-state simulator returns a fixed Boolean for a conflict and for a float.
    samples = simulate("verilator", "Override", work)
    bad = rejected(rows("Override", samples))
    need({(expected(r), r[-1]) for r in bad} == {(X, 0), (X, 1)} and len(bad) == 14, f"verilator Override: {bad}")
    print(f"fault, Verilator conflict: {len(bad)} of {len(samples)} rows rejected, some read 0 and some read 1")
    samples = simulate("verilator", "Internal", work)
    bad = rejected(rows("Internal", samples))
    need({(expected(r), r[-1]) for r in bad} == {(Z, 0), (X, 1)} and len(bad) == 6, f"verilator Internal: {bad}")
    print(f"fault, Verilator float and conflict: {len(bad)} of {len(samples)} rows rejected, float reads 0, conflict reads 1")


if __name__ == "__main__":
    with TemporaryDirectory(prefix="io1-") as directory:
        main(Path(directory).resolve())
    print("IO1 cases matched")
