"""Bounded F0 reference probes. No Scala, generated model or solver cache."""
from pathlib import Path
import re
from subprocess import PIPE, STDOUT, run
from tempfile import TemporaryDirectory


def expect(directory, args, code, *markers):
    result = run(args, cwd=directory, stdout=PIPE, stderr=STDOUT, text=True, timeout=30)
    if result.returncode != code or any(m not in result.stdout for m in markers):
        raise RuntimeError(f"{args} expected {code}, {markers}\n{result.stdout}")
    return result.stdout


def probe(name, body, steps, status, marker, *, cover=False, constants=None):
    with TemporaryDirectory(prefix="f0-") as directory:
        Path(directory, "probe.v").write_text(
            "module probe(input clk);\n" + body + "\nendmodule\n"
        )
        script = ("read_verilog -formal probe.v; prep -top probe; "
                  "async2sync; write_smt2 -stbv -wires probe.smt2")
        if constants is not None:
            script += f"; select -assert-count {constants} t:$anyconst"
        yosys = ["yosys", "-q", "-p", script]
        if status == "REJECT":
            expect(directory, yosys, 1, marker)
        else:
            expect(directory, yosys, 0)
            mode = "-c" if cover else "--presat"
            args = ["yosys-smtbmc", "-s", "z3", mode, "-t", str(steps), "probe.smt2"]
            details = {
                "FAILED": ["Assert failed in probe"],
                "PREUNSAT": ["Assumptions are unsatisfiable!"],
                "PASSED": [],
            }
            output = expect(directory, args, int(status != "PASSED"),
                            f"Status: {status}", marker, *details[status])
            if status == "PREUNSAT":
                checks = re.findall(r"Checking assumptions in step [0-9]+", output)
                if checks[-1] != marker:
                    raise RuntimeError(f"{name} failed at the wrong step\n{output}")
        print(f"{name}: {status} ({marker})")


# The harness supplies five input vectors. The guarded block runs only on edge 4.
history = """
  wire d = $anyseq(1), en = $anyseq(1), rst = $anyseq(1);
  wire sr = $anyseq(1), g = $anyseq(1);
  reg [2:0] n;
  initial assume(n == 0);
  always @(posedge clk) begin
    n <= n + 1;
    assume(rst == (n == 0));
    assume(en == (n != 1));
    assume(sr == (n == 2));
    assume(g == (n != 3));
    assume(d == n[0]);
    assert($initstate() == (n == 0));
    if (en) begin
      if (rst || sr) begin end
      else if (g) begin
        assert(n == 4);
        assert({$past(d,4), $past(d,3), $past(d,2), $past(d,1)} == 4'b0101);
        assert($past(d,0) == d);
        assert($fell(d) && $changed(d) && !$rose(d) && !$stable(d));
        cover(!d);
      end
    end
  end
"""
probe("history", history, 6, "PASSED", "Checking assertions in step 5")
probe("hit", history, 6, "PASSED", "Reached cover statement in step 5", cover=True)
probe("wrong history", history.replace("4'b0101", "4'b0001"), 6,
      "FAILED", "Checking assertions in step 5")
probe("cold history", "always @(posedge clk) assert(!$past(1'b0));", 2,
      "FAILED", "Checking assertions in step 1")
probe("no clock", "wire x = $past(1'b0); always @(posedge clk) assert(x);", 0,
      "REJECT", r"\$past is only allowed in clocked blocks")

# Each of these operators duplicates an inline operand in the Yosys AST.
# Observe both the cell count and the consequence after one valid sample.
for operator in ("stable", "changed", "rose", "fell"):
    negation = "" if operator == "stable" else "!"
    for source, count in [("inline", 2), ("net", 1)]:
        choice = "$anyconst(1)"
        declaration = "" if source == "inline" else f"wire x = {choice};"
        operand = choice if source == "inline" else "x"
        probe(f"{operator} {source}", f"""
          {declaration}
          always @(posedge clk) if (!$initstate())
            assert({negation}${operator}({operand}));
        """, 3, "FAILED" if source == "inline" else "PASSED",
              "Checking assertions in step 2", constants=count)

# The first edge observes q before the assignment takes effect.
state = """
  reg q;
  always @(posedge clk) begin
    q <= 0;
    assert(!q);
  end
"""
probe("arbitrary q", state, 2, "FAILED", "Checking assertions in step 1")
probe("fault with simulation default", state + """
  initial begin
`ifndef SYNTHESIS
    q = 0;
`endif
  end
""", 2, "PASSED", "Checking assertions in step 1")

# The assumption needs x=1 then x=0. Check feasibility before assertions.
for kind, status, step in [("anyseq", "PASSED", 2), ("anyconst", "PREUNSAT", 2),
                           ("allseq", "PREUNSAT", 1), ("allconst", "PREUNSAT", 1)]:
    probe(kind, f"""
      wire x = ${kind}(1);
      always @(posedge clk) begin
        assume(x == $initstate());
        assert(x == $initstate());
      end
    """, 3, status, f"Checking assumptions in step {step}")

# Only a constant is stable for every permitted pair of samples.
for kind, status in [("allconst", "PASSED"), ("allseq", "PREUNSAT")]:
    probe(f"stable {kind}", f"""
      wire x = ${kind}(1);
      always @(posedge clk) begin
        if (!$initstate()) assume($stable(x));
        assert(1);
      end
    """, 3, status, "Checking assumptions in step 2")
