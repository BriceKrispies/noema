# Writes the recorded inputs of the legacyQuote agreement (WG-6576): one case per combination of the edge classes
# below, each argument as a js.Value in the form plugins/typescript/TypeScriptPlugin/JsAgree.lean reads.
# Usage: python make_cases.py OUT.tsv
import struct
import sys

KEY = "src/fees/legacy-quote.js:legacyQuote"

def num(v):
    # canonical quiet NaN for NaN; exact bits otherwise (signed zeros and infinities included)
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
TOOL = [0.0, 1.0, 2.0, 3.0, 7.0, -1.0, -0.0, 0.5, NAN, INF, None, "null", True]
MINUTES = [0.0, -0.0, 1.0, 7.0, 15.0, 16.0, 45.0, 60.0, 1440.0, 1441.0, -15.0, 0.5, 1e21, NAN]
TIER = [0.0, 1.0, 2.0, 5.0, None]
WEEKEND = [True, False, None, "null"]

rows = []
n = 0
for a in TOOL:
    for b in MINUTES:
        for c in TIER:
            for d in WEEKEND:
                n += 1
                rows.append("c%05d\t%s\t%s" % (n, KEY, "\t".join(arg(x) for x in (a, b, c, d))))
with open(sys.argv[1], "w", encoding="utf-8", newline="\n") as f:
    f.write("\n".join(rows) + "\n")
print(len(rows), "cases")
