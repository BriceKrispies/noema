# Writes cases.tsv for the module-state project in the agreement format of plugins/typescript/agreement/driver.mjs.
# Usage: python -I make_cases.py [OUT.tsv]
import os
import struct
import sys


def num(x):
    if x != x:
        return "num:nan"
    return "num:" + struct.pack(">d", float(x)).hex()


def s(t):
    data = t.encode("utf-16-be", "surrogatepass")
    return "str:" + "".join("%04x" % struct.unpack(">H", data[i:i + 2])[0] for i in range(0, len(data), 2))


cases = []


def add(file, fn, *args):
    cases.append(("src/" + file + ".ts:" + fn,) + args)


for k in [0, 1, 4, -2]:
    add("counter", "countTo", num(k))
for by in [0, 5, -3]:
    add("counter", "mixed", num(by))
add("counter", "countTo", "undef")
add("counter", "current", "undef")
for t in [0, 1, 3]:
    add("a", "hit", num(t))
for e in [0, 2]:
    add("a", "tableSum", num(e))
add("b", "bTotal", "undef")
add("main", "startOrder", "undef")
for name in ["x", "", "mm"]:
    add("main", "probe", s(name))
add("main", "stampNow", "undef")
for e in [0, 7]:
    add("main", "relabel", num(e))

out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "cases.tsv")
with open(out, "w", newline="\n") as f:
    for i, c in enumerate(cases):
        f.write("\t".join(["c%04d" % i] + list(c)) + "\n")
print(len(cases), "cases")
