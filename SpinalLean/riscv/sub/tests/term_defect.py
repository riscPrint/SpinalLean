"""Insert a defect in a term dump from compat/lean/Dump.lean. Usage: term_defect.py <swap|zero> <model.txt> <output>

swap: exchange the operands of the one subtraction of register values in each of the SUB and SUBW clauses.
zero: replace sign extension with zero extension in the SUBW clause.
"""
import sys

kind, source, target = sys.argv[1:]
blocks = open(source, encoding="utf-8").read().split("\n\n")


def swap(lines):
    nodes = [line.split(": ", 1)[1] for line in lines[1:] if line]
    # Follow each application of HSub.hSub to a BitVec type. It takes three types, one instance and two operands.
    start = {i for i, n in enumerate(nodes) if n.startswith("HSub.hSub ")}
    vectors = {i for i, n in enumerate(nodes) if n.startswith("app ") and nodes[int(n.split()[1])] == "BitVec []"}
    depth = {}
    found = []
    for i, node in enumerate(nodes):
        if node.startswith("app "):
            function, argument = map(int, node.split()[1:])
            if function in start and argument in vectors:
                depth[i] = 1
            elif function in depth:
                depth[i] = depth[function] + 1
                if depth[i] == 6:
                    left = int(nodes[function].split()[2])
                    if nodes[left][0] == nodes[argument][0] == "v" and left != argument:
                        found.append((function, i, left, argument))
    assert len(found) == 1, f"{len(found)} subtractions of register values"
    function, i, left, argument = found[0]
    assert argument < function, "the right operand is defined after its use"
    head = nodes[function].split()[1]
    lines[function + 1] = f"  {function}: app {head} {argument}"
    lines[i + 1] = f"  {i}: app {function} {left}"


changed = 0
for k, block in enumerate(blocks):
    lines = block.split("\n")
    name = lines[0].split()[1] if lines[0] else ""
    if kind == "swap" and name in ("LeanRV64D.Functions.execute_RTYPE", "LeanRV64D.Functions.execute_RTYPEW"):
        swap(lines)
    elif kind == "zero" and name == "LeanRV64D.Functions.execute_RTYPEW":
        hits = [i for i, line in enumerate(lines) if "Functions.sign_extend " in line]
        assert len(hits) == 1
        lines[hits[0]] = lines[hits[0]].replace("sign_extend", "zero_extend")
    else:
        continue
    blocks[k] = "\n".join(lines)
    changed += 1
assert changed == {"swap": 2, "zero": 1}[kind]
open(target, "w", encoding="utf-8").write("\n\n".join(blocks))
