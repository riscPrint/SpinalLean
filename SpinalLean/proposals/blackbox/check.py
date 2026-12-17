"""Check the structure of black box contracts v1 against an instance list.

This command never proves a guarantee. It always reports `accepted: false`.
"""
import argparse
import hashlib
import json
import re
from pathlib import Path, PurePosixPath

from SpinalLean.rvfi.check import unique

CONTRACT = "spinallean.blackbox.v1"
BINDING = "spinallean.blackbox.binding.v1"
SITES = "spinallean.blackbox.sites.v1"
TOOLCHAIN = "leanprover/lean4:v4.36.0"
NAME = r"[A-Za-z_][A-Za-z0-9_']*"
TYPES = ("Bool", "Bits", "UInt", "SInt")
CLAIMS = ("guarantee", "independence", "total", "late")
METHODS = ("review", "simulation", "bounded", "proof")
PARAMETERS = {"int": int, "bool": bool, "string": str}
# Every other directive or system task can read a second file, a tool option or a hidden value.
DIRECTIVES = {"`timescale", "`default_nettype", "`resetall", "`celldefine", "`endcelldefine"}
SYSTEM = {"$signed", "$unsigned", "$clog2"}
# These words can name or change something outside the pinned files.
# `disable` can stop a named block of the caller.
OUTSIDE = {"bind", "config", "defparam", "disable", "export", "extern", "import", "include", "interface", "library", "package", "program"}
KEYWORDS = OUTSIDE | set("""
    always and assign automatic begin buf bufif0 bufif1 case casex casez cell cmos deassign default design edge else end
    endcase endconfig endfunction endgenerate endmodule endprimitive endspecify endtable endtask event for force forever fork
    function generate genvar highz0 highz1 if ifnone incdir initial inout input instance integer join large liblist localparam
    macromodule medium module nand negedge nmos nor noshowcancelled not notif0 notif1 or output parameter pmos posedge primitive
    pull0 pull1 pulldown pullup pulsestyle_ondetect pulsestyle_onevent rcmos real realtime reg release repeat rnmos rpmos rtran
    rtranif0 rtranif1 scalared showcancelled signed small specify specparam strong0 strong1 supply0 supply1 table task time tran
    tranif0 tranif1 tri tri0 tri1 triand trior trireg unsigned use uwire vectored wait wand weak0 weak1 while wire wor xnor xor
    """.split())
GATES = set("""
    and buf bufif0 bufif1 cmos nand nmos nor not notif0 notif1 or pmos pulldown pullup rcmos rnmos rpmos rtran rtranif0 rtranif1
    tran tranif0 tranif1 xnor xor""".split())
DEFINES = {"module", "macromodule", "primitive"}
# A function or task after one of these words is in the scope of the module, outside `begin`.
ITEM_END = {";", "end", "endcase", "endfunction", "endgenerate", "endspecify", "endtask", "generate"}
# A name between one of these words and `;` is a task call.
STATEMENT = ITEM_END | {"always", "begin", "default", "else", "forever", "fork", "initial", "join"}
OPERATORS = set("=+-*/%&|^~!<>?,{")
# A name after one of these words is a delay, an event or a label. It is never the module of an instance.
CONTROLS = {"#", "@", ":"}
TOKEN = re.compile(r"""//[^\r\n]*|/\*.*?\*/|"(?:\\.|[^"\\\r\n])*"|`\w*|\\\S+|[$A-Za-z_][\w$]*|'[sS]?[bodhBODH]\s*[\w?]+|\d[\w.]*|\S""",
                   re.ASCII | re.DOTALL)


def need(value, message):
    if not value:
        raise ValueError(message)


def same(a, b):
    """Compare as JSON. Python treats 1, 1.0 and True as equal."""
    return json.dumps(a, sort_keys=True) == json.dumps(b, sort_keys=True)


def record(value, keys, where):
    need(isinstance(value, dict) and value.keys() == set(keys.split()), f"{where}: expected exactly the keys {keys}")
    return value


def items(value, where):
    need(isinstance(value, list), f"{where}: expected an array")
    return value


def text(value, where):
    need(isinstance(value, str) and value.strip(), f"{where}: expected nonblank text")
    return value


def sha(value, where):
    need(isinstance(value, str) and re.fullmatch("[0-9a-f]{64}", value), f"{where}: expected a SHA-256")
    return value


def lean_name(value, where, qualified=True):
    """Accept only a plain identifier, because IP2 puts it in a Lean statement."""
    need(isinstance(value, str) and re.fullmatch(rf"{NAME}(\.{NAME})*" if qualified else NAME, value),
         f"{where}: expected a Lean name")
    return value


def digest(data):
    return hashlib.sha256(data).hexdigest()


def parse(data):
    return json.loads(data, object_pairs_hook=unique)


def pinned(files, name, expected, where):
    """Return the bytes of a relative file after its digest matches."""
    text(name, where)
    path = PurePosixPath(name)
    need(not path.is_absolute() and ".." not in path.parts and "\\" not in name, f"{where}: {name} is not a plain relative path")
    data = files(name)
    need(digest(data) == sha(expected, where), f"{where}: {name} differs from its SHA-256")
    return data


def self_contained(data, where):
    """The relation digest covers one file. Refuse a relation that reads a second one.

    Search the whole text, also comments. This can refuse a harmless file. It cannot miss a
    directive. `Lean` is not permitted: metaprograms can read files that no digest covers.
    """
    source = data.decode()
    lines = [x for x in source.splitlines() if re.search(r"\bimport\b", x)]
    for line in lines:
        need(re.fullmatch(rf"import (Init|Std)(\.{NAME})*", line), f"{where}: v1 refuses the import in {line.strip()!r}")
    need(not re.search(r"\binclude_str\b", source), f"{where}: v1 refuses include_str")


def rtl_names(data, where):
    """Return the module names that a Verilog file defines and those that it instantiates.

    Refuse every construct that can make the module depend on bytes outside the pinned files.
    This reads words, not the grammar. It can refuse a harmless file. An instance is a name before
    a second name or `#`.
    """
    words, table = [], False
    for t in TOKEN.findall(data.decode("latin-1")):
        if t.startswith(("//", "/*")):
            continue
        need(t[0] != "`" or t in DIRECTIVES, f"{where}: v1 refuses the directive {t}")
        # A preprocessor can read a macro, a string or a comment in an escaped name.
        need(t[0] != "\\" or not re.search(r'[`"]|//|/\*', t), f"{where}: v1 refuses the escaped name {t}")
        need(t[0] != "$" or t in SYSTEM, f"{where}: v1 refuses the system task {t}")
        need(t not in OUTSIDE, f"{where}: v1 refuses {t}")
        table = (table or t == "table") and t != "endtable"
        if not table:
            # An escaped name is never a keyword and equals the plain name.
            words.append((t[1:] if t[0] == "\\" else t, t[0] == "\\" or bool(re.match(r"[A-Za-z_]", t)) and t not in KEYWORDS))
    defined, instances = [], set()
    for (before, name_before), (word, is_name), (after, name_after) in zip([("", False)] + words, words, words[1:] + [("", False)]):
        need(after != "." or not (is_name or word == "]"), f"{where}: v1 refuses the hierarchical name after {word}")
        if not name_before and before in DEFINES:
            need(is_name, f"{where}: cannot read a module name")
            defined.append(word)
        elif is_name and (name_after or after == "#"):
            instances.add(word)
    local_calls(words, where)
    return defined, instances


def local_calls(words, where):
    """Refuse a function or task call if the same module does not define the name.

    Verilog searches for such a name in the modules above the instance. The caller then selects the
    body. `words` holds pairs of a word and a flag for a name.
    """
    calls, local, opened = [], set(), []
    begins, declares = 0, None
    # The number of `?` without `:` at each depth, and the position of the last closed bracket.
    choices, closed = [0], 0
    label = False

    def at(n):
        return words[n] if 0 <= n < len(words) else ("", False)

    def module(n):
        """Can the word at `n` be the module or gate of an instance? Instances are outside brackets."""
        word, is_name = at(n)
        return not opened and (is_name and at(n - 1)[0] not in CONTROLS or word in GATES)

    for n, (word, is_name) in enumerate(words):
        (before, name_before), after = at(n - 1), at(n + 1)[0]
        if is_name:
            if declares == len(opened):
                need(after in ("(", ";"), f"{where}: cannot read the name of a function or task")
                local.add(word)
                declares = None
            elif after == "(":
                # An instance, a pin or a module header. Every other name is a call.
                parameters = before == ")" and at(closed - 1)[0] == "#" and module(closed - 2)
                if not (module(n - 1) or before in DEFINES | {"."} or parameters):
                    calls.append(word)
            elif after == ";":
                if name_before:
                    # No instance has the form `A B;`. `B` follows a label, a delay or an event.
                    value = False
                elif before == "]":
                    value = not at(closed - 1)[1]
                elif before == ":":
                    value = not label
                elif before == "*":
                    value = at(n - 2)[0] != "@"
                else:
                    value = before in OPERATORS or before in KEYWORDS - STATEMENT
                if not value:
                    calls.append(word)
            continue
        if word in ("function", "task"):
            need(begins == 0 and before in ITEM_END, f"{where}: v1 refuses a {word} in an inner scope")
            declares = len(opened)
        elif word in ("begin", "fork"):
            begins += 1
        elif word in ("end", "join"):
            begins -= 1
        elif word in ("(", "[", "{"):
            opened.append(n)
            choices.append(0)
        elif word in (")", "]", "}"):
            need(opened, f"{where}: unbalanced {word}")
            closed = opened.pop()
            choices.pop()
        elif word == "?":
            choices[-1] += 1
        elif word == ":":
            # The `:` of a choice comes before a value. The `:` of a case item comes before a statement.
            label = choices[-1] == 0
            choices[-1] -= not label
        elif word == ";":
            choices[-1] = 0
        elif word in ("endmodule", "endprimitive"):
            for name in calls:
                need(name in local, f"{where}: v1 refuses the call of {name}, because its module does not define it")
            calls, local = [], set()
    need(not calls, f"{where}: a module has no end")


def late_terms(c):
    """Return each output with a latency 1 entry and the inputs that it may read at the same edge.

    Return None if no entry is 1 and an empty list if all entries are 1.
    """
    rows = c["latency"]
    entries = [v for row in rows.values() for v in row.values()]
    if 1 not in entries:
        return None
    return [] if 0 not in entries else [(o, [n for n, v in row.items() if v == 0]) for o, row in rows.items() if 1 in row.values()]


def statements(c):
    """Build the Lean statements that the named theorems must prove.

    The recipient uses these. The statement that a supplied theorem declares is not evidence.
    """
    rel = c["relation"]
    result = {"total": f"SpinalLean.BlackBox.V1.Total {rel['contract']}"}
    terms = late_terms(c)
    if terms is None:
        return result
    if not terms:
        result["late"] = f"SpinalLean.BlackBox.V1.Moore {rel['contract']}"
        return result
    field = {p["name"]: p["lean"] for p in c["ports"]}
    late = []
    for output, inputs in terms:
        same_edge = " ∧ ".join(f"i.{field[n]} = j.{field[n]}" for n in inputs) or "True"
        late.append(f"SpinalLean.BlackBox.V1.Late {rel['contract']} (fun i j => {same_edge}) (fun o => o.{field[output]})")
    result["late"] = " ∧ ".join(f"({x})" for x in late)
    return result


def ports(value, keys, where):
    result = {}
    for p in items(value, f"{where} ports"):
        record(p, keys, f"{where} port")
        name = text(p["name"], f"{where} port")
        need(name not in result, f"{where}: duplicate port {name}")
        need(p["direction"] in ("in", "out"), f"{where} port {name}: direction must be in or out")
        need(p["type"] in TYPES, f"{where} port {name}: unsupported type")
        need(type(p["width"]) is int and p["width"] > 0, f"{where} port {name}: width must be a positive integer")
        need(p["type"] != "Bool" or p["width"] == 1, f"{where} port {name}: Bool has width 1")
        result[name] = p
    need(any(p["direction"] == "out" for p in result.values()), f"{where}: no output port")
    return result


def parameters(value, where):
    need(isinstance(value, dict), f"{where}: expected a parameter object")
    for name, p in value.items():
        text(name, where)
        record(p, "type value", f"{where} parameter {name}")
        need(isinstance(p["type"], str) and type(p["value"]) is PARAMETERS.get(p["type"]),
             f"{where} parameter {name}: only an exact int, bool or string has a meaning")
    return value


def clocking(value, pins, where):
    """Check the v1 clock subset. Null means that the box holds no state."""
    if value is None:
        return []
    record(value, "clock edge reset enable", f"{where} clocking")
    need(value["edge"] == "rising", f"{where}: v1 supports only a rising edge")
    used = [value["clock"]]
    for control, keys in (("reset", "port kind active"), ("enable", "port active")):
        c = value[control]
        if c is not None:
            record(c, keys, f"{where} {control}")
            need(c["active"] in ("high", "low"), f"{where} {control}: active must be high or low")
            used.append(c["port"])
    need(value["reset"] is None or value["reset"]["kind"] == "sync", f"{where}: v1 supports only a synchronous reset")
    for name in used:
        need(isinstance(name, str) and name in pins and pins[name]["direction"] == "in" and pins[name]["type"] == "Bool",
             f"{where}: control {name} must be a Bool input")
    need(len(set(used)) == len(used), f"{where}: one pin has two control roles")
    return used


def contract(data, files):
    c = record(parse(data), "schema name implementation ports clocking latency relation environment evidence", "contract")
    need(c["schema"] == CONTRACT, "unexpected contract schema")
    where = text(c["name"], "contract name")

    impl = record(c["implementation"], "module language parameters sources", f"{where} implementation")
    text(impl["module"], f"{where} module")
    need(impl["language"] == "verilog", f"{where}: v1 supports only Verilog sources")
    parameters(impl["parameters"], where)
    need(items(impl["sources"], f"{where} sources"), f"{where}: a module name without source bytes identifies no implementation")
    defined, instances = {}, set()
    for s in impl["sources"]:
        record(s, "file sha256", f"{where} source")
        names, used = rtl_names(pinned(files, s["file"], s["sha256"], f"{where} source"), f"{where} source {s['file']}")
        for name in names:
            need(name not in defined, f"{where}: the sources define module {name} twice")
            defined[name] = s["sha256"]
        instances |= used
    need(impl["module"] in defined, f"{where}: the sources do not define module {impl['module']}")
    need(instances <= defined.keys(), f"{where}: no pinned source defines {', '.join(sorted(instances - defined.keys()))}")

    pins = ports(c["ports"], "name direction type width lean", where)
    controls = clocking(c["clocking"], pins, where)
    clock = controls[0] if controls else None
    data_in = [n for n, p in pins.items() if p["direction"] == "in" and n != clock]
    out = [n for n, p in pins.items() if p["direction"] == "out"]
    fields = set()
    for name, p in pins.items():
        if name == clock:
            need(p["lean"] is None, f"{where}: the clock has no value in the relation")
            continue
        field = (p["direction"], lean_name(p["lean"], f"{where} port {name} lean", qualified=False))
        need(field not in fields, f"{where}: two ports use the Lean field {p['lean']}")
        fields.add(field)

    latency = c["latency"]
    need(isinstance(latency, dict) and latency.keys() == set(out)
         and all(isinstance(r, dict) and r.keys() == set(data_in) for r in latency.values()),
         f"{where}: latency needs each output and each input except the clock")
    entries = [v for row in latency.values() for v in row.values()]
    need(all(type(v) is int and v in (0, 1) for v in entries), f"{where}: latency must be the integer 0 or 1")
    need(clock or 1 not in entries, f"{where}: latency 1 needs a clock")

    rel = record(c["relation"], "file sha256 toolchain contract total late", f"{where} relation")
    self_contained(pinned(files, rel["file"], rel["sha256"], f"{where} relation"), f"{where} relation")
    need(rel["toolchain"] == TOOLCHAIN, f"{where} relation: v1 uses only {TOOLCHAIN}")
    for key in ("contract", "total"):
        lean_name(rel[key], f"{where} relation {key}")
    if 1 in entries:
        need(rel["late"] is not None, f"{where}: latency 1 needs a Lean theorem")
        lean_name(rel["late"], f"{where} relation late")
    else:
        need(rel["late"] is None, f"{where}: no latency 1 entry for the late theorem")

    ids = set()
    for a in items(c["environment"], f"{where} environment"):
        record(a, "id inputs state text", f"{where} environment")
        name = text(a["id"], f"{where} environment id")
        need(name not in ids, f"{where}: duplicate environment condition {name}")
        ids.add(name)
        text(a["text"], f"{where} environment {name}")
        need(items(a["inputs"], f"{where} environment {name}"), f"{where} environment {name}: name at least one input")
        for port in a["inputs"]:
            need(port not in out, f"{where} environment {name}: {port} is an output. State it in the guarantee.")
            need(port in data_in, f"{where} environment {name}: {port} is not a data input")
        need(type(a["state"]) is bool and (clock or not a["state"]), f"{where} environment {name}: only a clocked box has state")

    for e in items(c["evidence"], f"{where} evidence"):
        record(e, "claim method file sha256 limits", f"{where} evidence")
        need(e["claim"] in CLAIMS and e["method"] in METHODS, f"{where} evidence: unknown claim or method")
        text(e["limits"], f"{where} evidence limits")
        pinned(files, e["file"], e["sha256"], f"{where} evidence")
    return c, pins, defined


def site(s, c, pins, where):
    """Compare one elaborated instance with its contract. Nothing is inferred."""
    need(s["blackBox"] is True, f"{where}: the instance is not emitted as a black box")
    # Inline text is a second definition of the module, also when the source files are correct.
    need(s["inline"] is False, f"{where}: v1 refuses inline RTL")
    impl = c["implementation"]
    need(s["module"] == impl["module"], f"{where}: module {s['module']} differs from the contract")
    need(same(parameters(s["parameters"], where), impl["parameters"]), f"{where}: parameters differ from the contract")
    need(same(s["sources"], [x["sha256"] for x in impl["sources"]]), f"{where}: implementation sources differ from the contract")
    actual = ports(s["ports"], "name direction type width", where)
    need(actual.keys() == pins.keys(), f"{where}: port names differ from the contract")
    for name, p in pins.items():
        for key in ("direction", "type", "width"):
            need(same(actual[name][key], p[key]), f"{where} port {name}: {key} differs from the contract")

    domain = s["domain"]
    if c["clocking"] is None:
        need(s["clocking"] is None and domain is None, f"{where}: the contract has no clock")
        return False
    record(domain, "clock edge reset resetKind softReset enable", f"{where} domain")
    need(domain["clock"] is not None, f"{where}: the box clock is not a direct top-level input")
    text(domain["clock"], f"{where} domain clock")
    for key in ("reset", "softReset", "enable"):
        need(type(domain[key]) is bool, f"{where} domain {key}: expected true or false")
    need(domain["resetKind"] in ("sync", "async", "boot"), f"{where} domain: unknown resetKind")
    need(domain["resetKind"] != "boot", f"{where}: v1 refuses a boot reset")
    need(not domain["softReset"], f"{where}: v1 refuses a soft reset")
    # An asynchronous kind has no effect in a domain with no reset signal.
    need(domain["resetKind"] == "sync" or not domain["reset"], f"{where}: v1 supports only a synchronous caller reset")
    need(domain["edge"] == c["clocking"]["edge"], f"{where}: the caller domain uses another edge")
    need(same(s["clocking"], c["clocking"]), f"{where}: clock, reset or enable wiring differs from the contract")
    need(c["clocking"]["reset"] is None or domain["reset"], f"{where}: the caller domain has no reset")
    need(domain["enable"] == (c["clocking"]["enable"] is not None), f"{where}: the box must use the caller clock enable")
    return domain["reset"] and c["clocking"]["reset"] is None


def check_loops(paths, bound):
    """Reject a cycle within one edge.

    A Moore box has no arc from an input to an output. Every other box has an arc from
    each input to each output, because its outputs also wait for its environment. The
    Lean condition can read any input, and the JSON list cannot narrow it. Meeting that
    environment with those outputs would be circular, even without a loop in the logic.
    """
    edges = {}
    for path, (c, _) in bound.items():
        rows = c["latency"].values()
        if not all(v == 1 for row in rows for v in row.values()):
            for output, row in c["latency"].items():
                for port in row:
                    edges.setdefault((path, port), set()).add((path, output))
    for p in items(paths, "paths"):
        record(p, "from to", "path")
        ends = []
        for key, direction in (("from", "out"), ("to", "in")):
            end = p[key]
            need(isinstance(end, list) and len(end) == 2 and all(isinstance(x, str) for x in end)
                 and end[0] in bound and end[1] in bound[end[0]][1]
                 and bound[end[0]][1][end[1]]["direction"] == direction, f"path {key}: unknown box {direction} pin {end}")
            ends.append(tuple(end))
        path, port = ends[1]
        clock = bound[path][0]["clocking"]
        need(clock is None or port != clock["clock"], f"path to: a box output reaches the clock pin {path}/{port}")
        edges.setdefault(ends[0], set()).add(ends[1])
    done, active = set(), []

    def visit(node):
        if node in active:
            raise ValueError("same-edge cycle through " + " ".join("/".join(n) for n in active[active.index(node):]))
        if node not in done:
            active.append(node)
            for following in sorted(edges.get(node, ())):
                visit(following)
            active.pop()
            done.add(node)

    for node in sorted(edges):
        visit(node)


def check(binding_bytes, sites_bytes, files, *, top, binding_sha256):
    """`files` maps a relative name to bytes. The caller reviews the binding digest."""
    text(top, "reviewed top")
    need(digest(binding_bytes) == binding_sha256, "binding differs from reviewed SHA-256")
    binding = record(parse(binding_bytes), "schema top instances", "binding")
    need(binding["schema"] == BINDING and binding["top"] == top, "unexpected binding schema or top")
    sites = record(parse(sites_bytes), "schema top modules instances paths", "sites")
    need(sites["schema"] == SITES and sites["top"] == top, "unexpected site schema or top")
    need(isinstance(binding["instances"], dict), "binding: expected an instance object")

    emitted = [text(m, "emitted module") for m in items(sites["modules"], "modules")]
    need(top in emitted and len(set(emitted)) == len(emitted), "modules: expected each emitted module once, with the top")

    found = {}
    for s in items(sites["instances"], "sites"):
        record(s, "path module blackBox inline parameters sources ports clocking domain", "site")
        need(text(s["path"], "site path") not in found, f"duplicate site {s['path']}")
        found[s["path"]] = s
    need(found, "the design has no black box")
    for path in found:
        need(path in binding["instances"], f"unbound black box {path} ({found[path]['module']})")
    for path in binding["instances"]:
        need(path in found, f"binding for {path} matches no black box")

    bound, modules, report = {}, {}, []
    for path, pin in binding["instances"].items():
        record(pin, "contract sha256", f"binding {path}")
        c, pins, defined = contract(pinned(files, pin["contract"], pin["sha256"], f"binding {path}"), files)
        ignores_reset = site(found[path], c, pins, path)
        bound[path] = (c, pins)
        # Verilog has one global module namespace. This includes the helper modules of a box.
        for name, source in defined.items():
            need(name not in emitted, f"{path}: the compiler also emits a module {name}")
            need(modules.setdefault(name, source) == source, f"{path}: module {name} has two implementations in this design")
        report.append({
            "path": path, "contract": c["name"], "contractSha256": pin["sha256"],
            # `Late` fixes the witness. Only independence at the pins also covers its choice.
            "assumed": ["guarantee"] + (["independence"] if c["relation"]["late"] else []),
            # The whole Lean `env` is open. The JSON conditions only explain it.
            "open": ["environment", "total"] + (["late"] if c["relation"]["late"] else []),
            "describedEnvironment": [a["id"] for a in c["environment"]],
            "statements": statements(c),
            "ignoresDomainReset": ignores_reset,
            "recordedEvidence": [{k: e[k] for k in ("claim", "method", "limits")} for e in c["evidence"]]})
    clocks = {found[path]["domain"]["clock"] for path in bound if found[path]["domain"]}
    need(len(clocks) <= 1, f"v1 supports one caller clock, found {sorted(clocks)}")
    check_loops(sites["paths"], bound)
    return {"status": "STRUCTURE_ONLY", "accepted": False, "schema": CONTRACT, "top": top,
            "bindingSha256": binding_sha256, "sitesSha256": digest(sites_bytes), "instances": report}


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("--top", required=True)
    parser.add_argument("--binding-sha256", required=True)
    parser.add_argument("--binding", type=Path, required=True)
    parser.add_argument("--sites", type=Path, required=True)
    parser.add_argument("--root", type=Path, required=True, help="directory for the files that a contract names")
    args = parser.parse_args()
    try:
        report = check(args.binding.read_bytes(), args.sites.read_bytes(), lambda name: (args.root / name).read_bytes(),
                       top=args.top, binding_sha256=args.binding_sha256)
    except (ValueError, OSError) as exc:
        parser.error(str(exc))
    print(json.dumps(report, indent=1))


if __name__ == "__main__":
    main()
