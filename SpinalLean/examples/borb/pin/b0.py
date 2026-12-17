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


def rhs(text):
    return text.split(":=", 1)[1].split("//", 1)[0].strip()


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
        for loc in p["assignments"]:
            require(assigns(p["symbol"], text(loc, p["symbol"])), f"{p['symbol']}: {loc} does not assign it")
        payloads[p["symbol"]] = p["assignments"]
    owner = {loc: s for s, locs in payloads.items() for loc in locs}

    rv = pin["rvfi"]
    require(rv["lanes"] == 1 and "out(Rvfi())" in text(rv["port"], "port") and text(rv["connect"], "connect").startswith("io.rvfi :="),
            "the pin needs one explicit RVFI port and its connection")
    fields = [f["field"] for f in rv["fields"]]
    require(sorted(fields) == sorted(WIDTHS) and len(set(fields)) == len(fields), "the fields are not the RV64 binding fields")
    summary = {"constant": {}, "wired": []}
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
            require(f["payloads"] or f["via"], f"{name}: a wired field needs its sources")
            for s in f["payloads"]:
                require(s in payloads, f"{name}: payload {s} has no recorded assignments")
            for loc in f["via"]:
                text(loc, name)
            summary["wired"].append(name)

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
    for p in pin["payloads"]:
        found = {loc for loc, body in grep(repo, c, p["symbol"]) if assigns(p["symbol"], body)}
        require(found == set(p["assignments"]), f"{p['symbol']}: assignments at {c[:7]} are {sorted(found)}")
    for f in pin["rvfi"]["fields"]:
        found = {loc for loc, body in grep(repo, c, f["field"]) if re.search(r"rvfi\." + f["field"] + r"(?![\w])" + EDIT, body)}
        require(found == {f["driver"]}, f"{f['field']}: RVFI drivers at {c[:7]} are {sorted(found)}")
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
