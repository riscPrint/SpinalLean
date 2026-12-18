"""Check the B0 pin of Borb. This command gives no proof, simulation or coverage result.

b0.py [PIN]              check a pin (default pin.json) offline: identity, configuration, RVFI fields, gaps
b0.py verify REPO [PIN]  check the pin against the commit objects of a Git repository. Never reads the work tree.
"""
import json
from pathlib import Path
import re
import subprocess
import sys

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here.parents[2] / "rvfi"))
from check import WIDTHS  # noqa: E402  the reviewed RV64 field list

HEX = re.compile(r"[0-9a-f]{40}")
DECLARED = re.compile(r"val (\w+) = (?:Bool\(\)|(?:UInt|Bits)\((\d+) bits\))(?:\s*//.*)?")
LITERAL = re.compile(r'(?:False|True|B"[01]+"|U\(\d+\))')
EDIT = r"\)?(?:\.[A-Za-z_]\w*)*\s*(?::=|\.(?:assign\w*|setAsReg|init|setDefault)\b)"
WORD = re.compile(r"[A-Za-z_]\w*")
UPDOWN = re.compile(r"(?<![\w.])(?:up|down)\(\s*(?:\w+\.)*(\w+)\s*\)")
PAYLOAD = re.compile(r"(?<![\w.])val\s+(\w+(?:\s*,\s*\w+)*)\s*=\s*Payload\(")
LOCAL = re.compile(r"\s*(?:val|var)\s+(\w+(?:\s*,\s*\w+)*)\s*(?::[^=]*)?=(?!=)")
STRUCTURE = re.compile(r"\b(?:class|object|trait)\b|\bnew\b[^{]*\{\s*$")
CHAIN = re.compile(r"\.?\s*(?:elsewhen\s*\(|otherwise\b|else\b)")
CONTINUED = re.compile(r"(?:[-=+*/%?|&^,(<>!~]|\bdownto)\s*$")
# Block heads that the derivation follows. Each entry reads the head text before its "{".
HEADS = {
    "when": re.compile(r"when\s*\("), "elsewhen": re.compile(r"\.?\s*elsewhen\s*\("),
    "otherwise": re.compile(r"\.?\s*otherwise\s*$"), "switch": re.compile(r"switch\s*\("),
    "is": re.compile(r"is\s*\("), "default": re.compile(r"default\s*$"), "if": re.compile(r"if\s*\("),
    "foreach": re.compile(r".*\.foreach\s*$"),
}
DIRECT = {"when"}  # the direct derivation keeps its first-round guard: only when blocks
HOP = set(HEADS)  # the one-hop derivation: the block kinds that it meets in the Borb pin. else is refused.


def load(path):
    return json.loads(Path(path).read_bytes())


def require(value, message):
    if not value:
        raise ValueError(message)


def assigns(symbol, text):
    """True if a source line assigns, defaults or registers the pipeline payload SYMBOL. Lexical only."""
    if text.strip().startswith("//"):
        return False
    return re.search(r"(?<![\w])(?:[A-Za-z_]\w*\.)*" + re.escape(symbol) + r"(?![\w])" + EDIT, text) is not None


def code(text):
    """TEXT without a line comment. Lexical: a // inside a string also ends the code."""
    return text.split("//", 1)[0]


def rhs(text):
    return code(text).split(":=", 1)[1].strip() if ":=" in code(text) else ""


def scopes(lines):
    """For each line (1-based), the lines that open the blocks around it, and the chain links.

    A line that starts with "}" and then elsewhen, otherwise or else continues the block that the "}" closes.
    LINKS maps such a line to the line that opened the closed block. A chain word without that "}" maps to
    None. Lexical brace count.
    """
    stack, out, links = [], [()], {}
    for n, line in enumerate(lines, 1):
        s, closed = code(line).lstrip(), None
        while s.startswith("}"):
            require(stack, f"line {n}: unbalanced brace")
            closed = stack.pop()
            s = s[1:].lstrip()
        if CHAIN.match(s):
            links[n] = closed
        out.append(tuple(stack))
        for ch in s:
            if ch == "{":
                stack.append(n)
            elif ch == "}":
                require(stack, f"line {n}: unbalanced brace")
                stack.pop()
    return out, links


def statements(lines):
    """For each line (1-based), the first line of its statement, and for each first line, its lines.

    Lexical: a statement goes on to the next line while a parenthesis or bracket is open, or its code ends
    with an operator, "=" or ",", or the next line starts with a member selection. A line that ends with "{"
    ends the statement. Blank and comment lines in a statement belong to it.
    """
    first, parts, n = [0] * (len(lines) + 1), {}, 1
    while n <= len(lines):
        start, depth, k = n, 0, n
        while True:
            c = code(lines[k - 1]).rstrip()
            depth += c.count("(") + c.count("[") - c.count(")") - c.count("]")
            first[k] = start
            nxt = code(lines[k]).lstrip() if k < len(lines) else ""
            go_on = c.strip() and not c.endswith("{") and (
                depth > 0 or CONTINUED.search(c) or (nxt.startswith(".") and not CHAIN.match(nxt)))
            if not go_on or k == len(lines):
                break
            k += 1
        parts[start] = list(range(start, k + 1))
        n = k + 1
    return first, parts


def derive(path, lines, start, names, kinds=DIRECT, skip=()):
    """Payloads and local value lines that the statement at line START of PATH reads.

    Follows, inside PATH only: the read side of the statement; each local val or var that it names, with
    its declaration and every assignment in scope, also to a bit or member of it; each enclosing block head
    of a kind in KINDS, and for elsewhen and otherwise the heads earlier in the same chain. Any other
    enclosing block, except a class, object, trait or "new ... {" structure, is refused. A word that is the
    name of a Payload declaration (NAMES), and not of a local value or a name in SKIP, is a payload, also
    after a "." and also where it names a class. Payload assignments are not followed. Function bodies,
    local names after a ".", names from other files and the words of a foreach head are not followed.
    """
    scope, links = scopes(lines)
    first, parts = statements(lines)
    decls = {}
    for n, line in enumerate(lines, 1):
        m = None if PAYLOAD.search(code(line)) else LOCAL.match(code(line))
        for name in (m.group(1).split(",") if m else []):
            decls.setdefault(name.strip(), []).append(first[n])

    def local(name, at):
        seen = [d for d in decls.get(name, []) if d != at and scope[at][:len(scope[d])] == scope[d]]
        best = [d for d in seen if len(scope[d]) == max(len(scope[e]) for e in seen)]
        require(len(best) <= 1, f"{path}:{at}: {name} names more than one local value")
        return best[0] if best else None

    def kind(head, at):
        for k, pattern in HEADS.items():
            if pattern.match(head):
                require(k in kinds, f"{path}:{at}: the derivation does not follow this block")
                if k in ("elsewhen", "otherwise"):
                    require(links.get(at), f"{path}:{at}: the chain does not start with a closing brace")
                return k
        require(STRUCTURE.search(head + " {"), f"{path}:{at}: the derivation does not follow this block")
        return "structure"

    def reads(n):
        """The text that statement N reads. Checks the kind of a block head on it."""
        body = " ".join(code(lines[k - 1]).strip() for k in parts[n]).lstrip("} ")
        m = LOCAL.match(body)
        if m:
            return body[m.end():].removesuffix("{")
        if "{" in body:
            head, inner = body.split("{", 1)
            k = kind(head.strip(), n)
            inner = inner.strip()
            require(not inner or (inner.endswith("}") and "{" not in inner and inner.count("}") == 1),
                    f"{path}:{n}: the derivation does not read this block")
            inner = inner.removesuffix("}")
            return ("" if k in ("foreach", "structure") else head) + " " + (rhs(inner) if ":=" in inner else inner)
        return rhs(body) if ":=" in body else body

    payloads, via, todo = set(), set(), [first[start]]

    def add(n):
        if n not in via:
            via.add(n)
            todo.append(n)

    while todo:
        n = todo.pop()
        for h in scope[n]:
            h = first[h]
            head = " ".join(code(lines[k - 1]).strip() for k in parts[h]).lstrip("} ").split("{", 1)[0].strip()
            if kind(head, h) != "structure":
                add(h)
        if links.get(n):
            add(first[links[n]])
        body = reads(n)
        for w in WORD.finditer(body):
            d = None if body[w.start() - 1:w.start()] == "." else local(w.group(), n)
            if d:
                add(d)
                edit = re.compile(r"(?<![\w.])" + re.escape(w.group()) + r"(?:\([^()]*\))?" + EDIT)
                for k in range(1, len(lines) + 1):
                    if first[k] != d and scope[k][:len(scope[d])] == scope[d] and edit.search(code(lines[k - 1])):
                        add(first[k])
            elif w.group() in names and w.group() not in skip:
                payloads.add(w.group())
    via.discard(first[start])
    return payloads, {f"{path}:{n}" for n in via}


def hop(path, lines, start, names, symbol):
    """One-hop payloads: the payloads that the assignment of SYMBOL at line START reads. SYMBOL is excluded."""
    return derive(path, lines, start, names, HOP, {symbol})[0]


def check(pin):
    """Offline rules. Return a summary. Raise ValueError on the first broken rule."""
    require(pin.get("schema") == "spinallean.b0.pin.v1", "unexpected schema")
    require(pin["repository"].startswith("https://github.com/"), "the repository is not a public URL")
    require(HEX.fullmatch(pin["commit"]) and HEX.fullmatch(pin["tree"]), "commit and tree need 40 lowercase hex digits")
    quotes = {}
    for q in pin["quotes"]:
        loc = f"{q['file']}:{q['line']}"
        require(loc not in quotes, f"{loc}: repeated quote")
        require(q["file"] in pin["blobs"] and HEX.fullmatch(pin["blobs"][q["file"]]), f"{loc}: no blob for the file")
        quotes[loc] = q["text"]
    for a in pin["absent"]:
        require(a["file"] in pin["blobs"] and a["text"], f"{a['file']}: bad absence check")

    def text(loc, what):
        require(loc in quotes, f"{what}: {loc} is not a quoted line")
        return quotes[loc]

    for name, pattern in (("spinalhdl", r'val spinalVersion = "([^"]+)"'),
                          ("scala", r'ThisBuild / scalaVersion := "([^"]+)"'), ("sbt", r"sbt\.version=(\S+)")):
        t = pin["toolchain"][name]
        m = re.fullmatch(pattern, text(t["quote"], name))
        require(m and m.group(1) == t["value"], f"{name}: {t['value']} is not the quoted value")

    gen = [text(loc, "generator") for loc in pin["top"]["generator"]]
    require(f"new {pin['top']['name']}()" in " ".join(gen) and "CpuConfig.default" in " ".join(gen),
            "the generator lines do not build the top with the default configuration")
    for loc in pin["top"]["clock"]:
        text(loc, "clock")

    for p in pin["configuration"]:
        m = re.fullmatch(re.escape(p["name"]) + r": \w+ = (\w+),?", text(p["quote"], p["name"]))
        require(m, f"{p['name']}: {p['quote']} is not its default")
        quoted = {"true": True, "false": False}.get(m.group(1), int(m.group(1)) if m.group(1).isdigit() else None)
        require(quoted == p["value"] and type(quoted) is type(p["value"]),
                f"{p['name']}: {p['value']!r} is not the quoted default {m.group(1)}")
        for loc in p["reads"]:
            require(re.search(r"config\." + re.escape(p["name"]) + r"(?![\w])", text(loc, p["name"])),
                    f"{p['name']}: {loc} does not read it")

    payloads = {}
    for p in pin["payloads"]:
        require(p["symbol"] not in payloads, f"{p['symbol']}: repeated payload")
        require(re.search(r"(?<![\w])" + re.escape(p["symbol"]) + r"(?![\w])[^=]*= Payload\(", text(p["declared"], p["symbol"])),
                f"{p['symbol']}: {p['declared']} does not declare it")
        require(p["assignments"], f"{p['symbol']}: no assignment")
        require(p["symbol"] not in p["oneHop"] and len(set(p["oneHop"])) == len(p["oneHop"]),
                f"{p['symbol']}: its oneHop list repeats a payload or names the payload itself")
        for loc in p["assignments"]:
            t = text(loc, p["symbol"])
            require(assigns(p["symbol"], t), f"{p['symbol']}: {loc} does not assign it")
            for s in UPDOWN.findall(rhs(t) if ":=" in code(t) else code(t)):
                require(s == p["symbol"] or s in p["oneHop"], f"{p['symbol']}: {loc} reads payload {s}, which its oneHop list omits")
        payloads[p["symbol"]] = p
    owner = {loc: s for s, e in payloads.items() for loc in e["assignments"]}

    rv = pin["rvfi"]
    require(rv["lanes"] == 1 and "out(Rvfi())" in text(rv["port"], "port") and text(rv["connect"], "connect").startswith("io.rvfi :="),
            "the pin needs one explicit RVFI port and its connection")
    fields = [f["field"] for f in rv["fields"]]
    require(sorted(fields) == sorted(WIDTHS) and len(set(fields)) == len(fields), "the fields are not the RV64 binding fields")
    summary = {"constant": {}, "wired": []}
    used = set()
    for f in rv["fields"]:
        name = f["field"]
        m = DECLARED.fullmatch(text(f["declared"], name))
        require(m and m.group(1) == name and int(m.group(2) or 1) == WIDTHS[name],
                f"{name}: {f['declared']} does not declare a {WIDTHS[name]}-bit field")
        drv = text(f["driver"], name)
        if not drv.startswith(f"io.rvfi.{name} :="):
            where = f" (an assignment to {owner[f['driver']]})" if f["driver"] in owner else ""
            raise ValueError(f"{name}: {f['driver']}{where} is not the RVFI driver. A value needs the driver line")
        literal = LITERAL.fullmatch(rhs(drv)) is not None
        if f["class"] == "constant":
            require(literal and rhs(drv) == f["value"], f"{name}: the driver is not the constant {f['value']}")
            summary["constant"][name] = f["value"]
        else:
            require(f["class"] == "wired" and not literal and "value" not in f,
                    f"{name}: only a constant driver can state a value")
            direct = f["payloads"]
            require(f["payloads"] or f["via"], f"{name}: a wired field needs its sources")
            require(len(set(direct)) == len(direct) and len(set(f["via"])) == len(f["via"]),
                    f"{name}: a payload or via line is repeated")
            read = set()
            for loc in [f["driver"], *f["via"]]:
                t = code(text(loc, name))
                for s in UPDOWN.findall(t):
                    require(s in direct, f"{name}: {loc} reads payload {s}, which the field does not list")
                read |= set(WORD.findall(t))
            for s in direct:
                require(s in payloads, f"{name}: payload {s} has no recorded assignments")
                require(s in read, f"{name}: payload {s} is not read on the driver or via lines")
            one = sorted({r for s in direct for r in payloads[s]["oneHop"]})
            require(f["oneHop"] == one, f"{name}: oneHop must be the oneHop lists of its direct payloads {one}")
            used.update(direct)
            summary["wired"].append(name)

    for s in payloads:
        require(s in used, f"{s}: no RVFI field reads this payload")

    ids = set()
    for g in pin["gaps"]:
        require(g["id"] not in ids and g["text"] and g["evidence"], f"{g['id']}: a gap needs a unique ID, text and evidence")
        ids.add(g["id"])
        require(set(g["fields"]) <= set(WIDTHS), f"{g['id']}: unknown field")
        for loc in g["evidence"]:
            text(loc, g["id"])
    for s in pin["submodules"]["gitlinks"]:
        require(HEX.fullmatch(s["commit"]) and s["url"].startswith("https://"), f"{s['path']}: bad gitlink")
    return {"commit": pin["commit"], "top": pin["top"]["name"], "lanes": rv["lanes"], **summary,
            "gaps": sorted(ids), "accepted": False, "coverage": []}


def git(repo, *args):
    r = subprocess.run(["git", "-C", str(repo), *args], capture_output=True, text=True)
    require(r.returncode == 0, f"git {' '.join(args)}: {r.stderr.strip()}")
    return r.stdout


def grep(repo, commit, needle):
    """Locations of non-comment lines under src at COMMIT that contain the word NEEDLE."""
    r = subprocess.run(["git", "-C", str(repo), "grep", "-n", "-w", "-F", needle, commit, "--", "src"],
                       capture_output=True, text=True)
    require(r.returncode in (0, 1), f"git grep {needle}: {r.stderr.strip()}")
    for line in r.stdout.splitlines():
        _, path, n, body = line.split(":", 3)
        if not body.strip().startswith("//"):
            yield f"{path}:{n}", body


def verify(pin, repo):
    """Check the pin against the commit objects. Return the work-tree state for the report only."""
    c = pin["commit"]
    require(git(repo, "rev-parse", "--verify", f"{c}^{{commit}}").strip() == c, "the commit is missing")
    require(git(repo, "rev-parse", f"{c}^{{tree}}").strip() == pin["tree"], "tree differs from the pin")
    blobs = {}
    for path, sha in pin["blobs"].items():
        require(git(repo, "rev-parse", f"{c}:{path}").strip() == sha, f"{path}: blob differs from the pin")
        blobs[path] = git(repo, "cat-file", "blob", sha).splitlines()
    for q in pin["quotes"]:
        lines = blobs[q["file"]]
        require(len(lines) >= q["line"] and lines[q["line"] - 1].strip() == q["text"],
                f"{q['file']}:{q['line']} differs at {c[:7]}")
    for a in pin["absent"]:
        require(not any(a["text"] in line for line in blobs[a["file"]]), f"{a['file']}: contains {a['text']}")

    for p in pin["configuration"]:
        found = {loc for loc, body in grep(repo, c, p["name"]) if re.search(r"config\." + p["name"] + r"(?![\w])", body)}
        require(found == set(p["reads"]), f"{p['name']}: reads at {c[:7]} are {sorted(found)}")
    declared = {}
    for loc, body in grep(repo, c, "Payload"):
        for m in PAYLOAD.finditer(code(body)):
            for name in m.group(1).split(","):
                declared.setdefault(name.strip(), set()).add(loc)
    for p in pin["payloads"]:
        require(p["declared"] in declared.get(p["symbol"], ()), f"{p['symbol']}: {p['declared']} is not its Payload declaration")
        found = {loc for loc, body in grep(repo, c, p["symbol"]) if assigns(p["symbol"], body)}
        require(found == set(p["assignments"]), f"{p['symbol']}: assignments at {c[:7]} are {sorted(found)}")
        one = set()
        for loc in found:
            path, line = loc.rsplit(":", 1)
            lines = blobs.get(path) or git(repo, "cat-file", "blob", f"{c}:{path}").splitlines()
            one |= hop(path, lines, int(line), declared, p["symbol"])
        require(one == set(p["oneHop"]), f"{p['symbol']}: one-hop reads at {c[:7]} are {sorted(one)}")
    for f in pin["rvfi"]["fields"]:
        found = {loc for loc, body in grep(repo, c, f["field"]) if re.search(r"rvfi\." + f["field"] + r"(?![\w])" + EDIT, body)}
        require(found == {f["driver"]}, f"{f['field']}: RVFI drivers at {c[:7]} are {sorted(found)}")
        path, line = f["driver"].rsplit(":", 1)
        direct, via = derive(path, blobs[path], int(line), declared)
        if f["class"] == "constant":
            require(not direct and not via, f"{f['field']}: the constant driver reads {sorted(direct | via)}")
            continue
        require(set(f["payloads"]) == direct, f"{f['field']}: direct payloads at {c[:7]} are {sorted(direct)}")
        require(set(f["via"]) == via, f"{f['field']}: local value lines at {c[:7]} are {sorted(via)}")
    found = {loc for loc, body in grep(repo, c, "rvfi") if re.search(r"(?<![\w])rvfi\s*(?::=|\.assign\w*)", body)}
    require(found == {pin["rvfi"]["connect"]}, f"RVFI port connections at {c[:7]} are {sorted(found)}")

    links = []
    for line in git(repo, "ls-tree", "-r", c).splitlines():
        meta, path = line.split("\t", 1)
        if meta.startswith("160000 "):
            links.append((path, meta.split()[2]))
    require(sorted(links) == sorted((s["path"], s["commit"]) for s in pin["submodules"]["gitlinks"]), "gitlinks differ")
    has_mods = subprocess.run(["git", "-C", str(repo), "cat-file", "-e", f"{c}:.gitmodules"],
                              stderr=subprocess.DEVNULL).returncode == 0
    mods = git(repo, "config", "--blob", f"{c}:.gitmodules", "--get-regexp", r"submodule\..*\.(path|url)") if has_mods else ""
    entries = {}
    for k, v in (m.split(" ", 1) for m in mods.splitlines()):
        entries.setdefault(k[len("submodule."):k.rindex(".")], {})[k.rsplit(".", 1)[1]] = v
    urls = {e["path"]: e.get("url") for e in entries.values()}
    for s in pin["submodules"]["gitlinks"]:
        require(urls.get(s["path"]) == s["url"], f"{s['path']}: URL differs from .gitmodules")
    require(sorted(set(urls) - {p for p, _ in links}) == pin["submodules"]["unpinned"], "unpinned submodules differ")

    head = git(repo, "rev-parse", "HEAD").strip() if git(repo, "rev-parse", "--is-bare-repository").strip() == "false" else None
    dirty = sorted(line[3:] for line in git(repo, "status", "--porcelain=v1", "--untracked-files=no").splitlines()) if head else []
    return {"commit": c, "verified": len(pin["quotes"]), "head": head, "dirty": dirty,
            "dirtyPinned": sorted(set(dirty) & set(pin["blobs"])), "readFrom": "commit objects"}


def main(args):
    if args[:1] == ["verify"]:
        pin = load(args[2] if len(args) > 2 else here / "pin.json")
        check(pin)
        print(json.dumps(verify(pin, args[1])))
    else:
        print(json.dumps(check(load(args[0] if args else here / "pin.json"))))


if __name__ == "__main__":
    try:
        main(sys.argv[1:])
    except (ValueError, KeyError, OSError) as exc:
        sys.exit(f"B0: {exc}")
