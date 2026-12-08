# Writes the recorded inputs of the legacyQuote agreement (WG-6576).
#   e-cases: edge classes of every argument (NaN, signed zeros, out-of-domain classes and tiers, undefined, null).
#   d-cases: the in-domain inputs of corpus/CONTRACT.md's fee formula: classes 0..3, minutes 1..1440, tiers 0..2,
#            both weekend values. Minutes are fixed boundary values plus 170 draws from random.Random(20261207).
# Each argument is a js.Value in the form plugins/typescript/TypeScriptPlugin/JsAgree.lean reads.
# Usage: python make_cases.py OUT.tsv
import random
import struct
import sys

KEY = "src/fees/legacy-quote.js:legacyQuote"

def num(v):
    if v != v:
        return "num:7ff8000000000000"
    return "num:" + struct.pack(">d", v).hex()

def arg(v):
    if v is None:
        return "undef"
    if v == "null":
        return "null"
    if v is True:
        return "bool:1"
    if v is False:
        return "bool:0"
    return num(v)

NAN = float("nan")
INF = float("inf")
rows = []

# edge cases
TOOL = [0.0, 1.0, 2.0, 3.0, 7.0, -1.0, -0.0, 0.5, NAN, INF, None, "null", True]
MINUTES = [0.0, -0.0, 1.0, 7.0, 15.0, 16.0, 45.0, 60.0, 1440.0, 1441.0, -15.0, 0.5, 1e21, NAN]
TIER = [0.0, 1.0, 2.0, 5.0, None]
WEEKEND = [True, False, None, "null"]
n = 0
for a in TOOL:
    for b in MINUTES:
        for c in TIER:
            for d in WEEKEND:
                n += 1
                rows.append("e%05d\t%s\t%s" % (n, KEY, "\t".join(arg(x) for x in (a, b, c, d))))
edge_count = n

# in-domain cases
BOUNDARY = [1, 2, 14, 15, 16, 29, 30, 31, 44, 45, 46, 59, 60, 61, 89, 90, 91, 119, 120, 121,
            239, 240, 241, 479, 480, 481, 719, 720, 721, 1438, 1439, 1440]
rng = random.Random(20261207)
minutes = BOUNDARY + [rng.randint(1, 1440) for _ in range(170)]
n = 0
for cls in (0.0, 1.0, 2.0, 3.0):
    for m in minutes:
        for tier in (0.0, 1.0, 2.0):
            for wk in (True, False):
                n += 1
                rows.append("d%05d\t%s\t%s" % (n, KEY, "\t".join(arg(x) for x in (cls, float(m), tier, wk))))
domain_count = n

with open(sys.argv[1], "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join(rows) + "\n")
print(edge_count, "edge cases,", domain_count, "in-domain cases,", len(rows), "total")
