# The three legacyQuote values the owner asked for (WG-6576), as recorded inputs for the pinned Node run.
# Usage: python make_values.py OUT.tsv
import struct
import sys

KEY = "src/fees/legacy-quote.js:legacyQuote"

def num(v):
    return "num:" + struct.pack(">d", v).hex()

rows = [
    ("v1", 1.0, 15.0, 2.0, True),
    ("v2", 0.0, 15.0, 2.0, True),
    ("v3", 0.0, 15.0, 2.0, False),
]
with open(sys.argv[1], "w", encoding="utf-8", newline="\n") as f:
    for id_, a, b, c, d in rows:
        bo = "bool:1" if d else "bool:0"
        f.write("%s\t%s\t%s\t%s\t%s\t%s\n" % (id_, KEY, num(a), num(b), num(c), bo))
print(len(rows), "rows")
