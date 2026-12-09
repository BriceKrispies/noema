# Writes cases.tsv for the collections project in the agreement format of plugins/typescript/agreement/driver.mjs.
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


def arr(xs):
    return "arr:[" + ",".join(xs) + "]"


def nums(xs):
    return arr([num(x) for x in xs])


nan = float("nan")
F = "src/collections.ts:"
cases = []


def add(fn, *args):
    cases.append((F + fn,) + args)


for xs, d in [([1, 2, 3], 2), ([], 1), ([3, 3, 1], 3), ([nan, 0, -0.0], 0), ([1, 2, 3], 9), ([-0.0, nan], nan)]:
    add("setOrder", nums(xs), num(d))
for n in [0, 1, 4]:
    add("setLiveIteration", num(n))
for n in [0, 1, 2, 5]:
    add("setReAddWhileIterating", num(n))
for b in [0, 1]:
    add("setClearWhileIterating", "bool:%d" % b)
for xs in [[], [1, 1, 2], [-0.0, 0, nan, nan, 5], [3, 2, 3, 1, 2]]:
    add("mapNumberKeys", nums(xs))
for a, b in [(1, 2), (0, 0), (-3, 7)]:
    add("mapEntries", num(a), num(b))
for k in ["a", "q", ""]:
    add("mapStringKeys", s(k))
for n in [0, 1, 3]:
    add("forEachOrder", num(n))
for n in [0, 1, 7]:
    add("spreadCollections", num(n))
for n in [1, 2, 0]:
    add("copies", num(n))
for n in [1, 0]:
    add("identityKeys", num(n))
for n in [0, 1, 3]:
    add("mutateInCallee", num(n))
for xs in [[], [3], [1, 3, 3, 4]]:
    add("plainSet", nums(xs))

S = "src/statics.ts:"
for i in [-1, 0, 3, 5, 6]:
    cases.append((S + "staticBlockTable", num(i)))
for b in [0, 1, 7]:
    cases.append((S + "staticMutation", num(b)))

Y = "src/symbols.ts:"
for n in [0, 3, -2]:
    cases.append((Y + "symbolIdentity", num(n)))
    cases.append((Y + "symbolKeyed", num(n)))
for l in ["", "x", "wg.key"]:
    cases.append((Y + "symbolDescription", s(l)))

out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "cases.tsv")
with open(out, "w", newline="\n") as f:
    for i, c in enumerate(cases):
        f.write("\t".join(["c%04d" % i] + list(c)) + "\n")
print(len(cases), "cases")
