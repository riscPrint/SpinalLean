"""Compare two term dumps from lean/Dump.lean. Usage: compare.py <dir A> <dir B> <title> [<output prefix>]"""
import sys


def load(path):
    out = {}
    for block in open(path, encoding="utf-8").read().split("\n\n"):
        if block.strip():
            head = block.split("\n", 1)[0].split()
            if head[1] in out:
                sys.exit(f"FAIL: {path} names {head[1]} twice")
            out[head[1]] = (head[0], block.strip())
    if not out:
        sys.exit(f"FAIL: {path} is empty")
    return out


def kind(name, a, b):
    """Kind of a declaration. If the two sides disagree, `<kind A>-><kind B>`, which lean/Transport.lean rejects."""
    return "->".join(dict.fromkeys(side[name][0] for side in (a, b) if name in side))


a_dir, b_dir, title = sys.argv[1:4]
print(f"{title}:")
for part, label in (("model", "Sail, generated and support constants"), ("core", "Lean toolchain constants")):
    a, b = load(f"{a_dir}/{part}.txt"), load(f"{b_dir}/{part}.txt")
    both = sorted(a.keys() & b.keys())
    differ = [n for n in both if a[n] != b[n]]
    only_a, only_b = sorted(a.keys() - b.keys()), sorted(b.keys() - a.keys())
    print(f"  {label}: {len(both) - len(differ)} identical, {len(differ)} different, "
          f"{len(only_a)} only in A, {len(only_b)} only in B")
    if len(sys.argv) > 4:
        with open(f"{sys.argv[4]}-{part}.txt", "w", encoding="utf-8") as f:
            for tag, names in (("different", differ), ("only-A", only_a), ("only-B", only_b)):
                f.writelines(f"{tag} {kind(n, a, b)} {n}\n" for n in names)
