"""Make the P5e inputs and negative controls. Run with python3 -I.

  externals AXIOMS.txt OUT_DIR       write execute.txt and decode.txt from the P5a axiom report
  parameters SRC DST                 P5u copy that keeps riscv_f16Add in the open bodies
  link SRC DST                       P5j copy whose original_word links a changed decoder
  axiom SRC DST NAME                 export copy in which definition NAME becomes an axiom

Each patch must apply exactly once. Every control is a valid input for the kernel.
"""
import json
import sys

FOUNDATIONS = {"propext", "Classical.choice", "Quot.sound"}


def replace_once(text, old, new):
    if text.count(old) != 1:
        sys.exit(f"patch site occurs {text.count(old)} times: {old[:60]!r}")
    return text.replace(old, new)


def externals(report, out):
    lines = open(report).read().splitlines()
    for root, name in (("LeanRV64D.Functions.execute", "execute.txt"), ("LeanRV64D.Functions.ext_decode", "decode.txt")):
        head = f"'{root}' depends on axioms: ["
        start = [i for i, line in enumerate(lines) if line.startswith(head)]
        if len(start) != 1:
            sys.exit(f"no single report for {root}")
        text = ""
        for line in lines[start[0]:]:
            text += line
            if line.endswith("]"):
                break
        names = [n.strip() for n in text[len(head):-1].split(",")]
        names = [n for n in names if n not in FOUNDATIONS]
        open(f"{out}/{name}", "w").write("".join(n + "\n" for n in names))
        print(f"{root}: {len(names)} reviewed external axioms")


# F1. The open bodies keep one original external. Its parameter stays in place,
# so every statement and the binding still have the reviewed form.
def parameters(src, dst):
    text = open(src).read()
    text = replace_once(text, "      let r := if original.contains d then instanceArgs[d]!\n",
                        "      let r := if original.contains d then (if d == `riscv_f16Add then original[d]! else instanceArgs[d]!)\n")
    text = replace_once(text, "    let axs ← collectAxioms (openName root)\n"
                        '    unless axs.all SpinalLean.Audit.foundations.contains do throwError "external leak for {root}"\n', "")
    open(dst, "w").write(text)


# F2. A valid theorem under the correct name. The decoder gets the negated original input.
# Its external axioms are the same as those of the reviewed link.
def link(src, dst):
    text = open(src).read()
    text = replace_once(text, """theorem original_word : Composes ext_decode execute selected := by
  rw [← Add.Specialize.LeanRV64D.Functions.ext_decode, ← Add.Specialize.LeanRV64D.Functions.execute]
  apply open_word
""", """theorem original_word :
    Composes (Add.Open.LeanRV64D.Functions.ext_decode fun u => !sys_enable_experimental_extensions u)
      execute selected := by
  rw [← Add.Specialize.LeanRV64D.Functions.execute]
  exact compose _ _ (fun _ _ _ => rfl) (fun _ => rfl)
""")
    open(dst, "w").write(text)


# F3. Keep the name and the type of a definition, but declare it as an axiom.
def axiom(src, dst, name):
    names = {0: ""}
    out = []
    target = None
    done = False
    with open(src) as f:
        for line in f:
            record = json.loads(line)
            if "in" in record:
                part = record.get("str") or record.get("num")
                prefix = names[part["pre"]]
                piece = part["str"] if "str" in record else str(part["i"])
                names[record["in"]] = f"{prefix}.{piece}" if prefix else piece
                if names[record["in"]] == name:
                    target = record["in"]
            if "def" in record and target is not None and record["def"]["name"] == target:
                d = record["def"]
                line = json.dumps({"axiom": {"isUnsafe": False, "levelParams": d["levelParams"],
                                             "name": d["name"], "type": d["type"]}}, separators=(",", ":")) + "\n"
                done = True
            out.append(line)
    if not done:
        sys.exit(f"no definition {name}")
    open(dst, "w").write("".join(out))


if __name__ == "__main__":
    cmd, *args = sys.argv[1:]
    {"externals": externals, "parameters": parameters, "link": link, "axiom": axiom}[cmd](*args)
