"""Build one module that uses every accepted operator with small, unequal and signed operands."""

WIDTHS = (1, 2, 5)  # output widths: narrower than, equal to and wider than the operands


def expressions() -> list[str]:
    out = []
    for a, b in (("io_a", "io_b"), ("$signed(io_a)", "$signed(io_b)"), ("io_b", "io_a")):
        out += [f"({a} {op} {b})" for op in "+ - & | ^ ~^ == != < <= > >= && ||".split()]
        out += [f"({op}{a})" for op in "~ - & | ^ ~^ !".split()] + [a]
    for a, b in (("io_a", "io_b"), ("$signed(io_a)", "io_b"), ("io_b", "io_a"), ("$signed(io_b)", "io_a")):
        out += [f"({a} {op} {b})" for op in "<< >> <<< >>>".split()]
    out += ["(io_b[0] ? io_a : 3'b101)", "(io_a ? io_b : 2'b10)", "{io_a[2:1],io_b,{3{io_a[0]}}}", "5'h15"]
    return out


def source() -> tuple[str, list[int]]:
    exprs = [(e, w) for e in expressions() for w in WIDTHS]
    ports = ",\n".join(f"  output wire [{w - 1}:0] io_y{k}" for k, (_, w) in enumerate(exprs))
    body = "\n".join(f"  assign io_y{k} = {e};" for k, (e, _) in enumerate(exprs))
    text = f"module Cells (\n  input wire [2:0] io_a,\n  input wire [1:0] io_b,\n{ports}\n);\n{body}\nendmodule\n"
    return text, [w for _, w in exprs]
