"""Writes the inputs of the fee sweep (WG-6553).

    python mkplan.py OUT/fee

  plan.txt       the cases of `noema-rust-translate corpus-run` for quarry_fees::quote, 144,200 points
  js.cases.tsv   the cases of the Node driver / `noema-ts js-agree` for legacyQuote, the weekend value being flags & 1
  js.points.txt  the point of every line of js.cases.tsv: class minutes tier flags
Files are written with LF line endings.
"""
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from spec import points  # noqa: E402

KEY = "src/fees/legacy-quote.js:legacyQuote"


def num(v):
    return "num:" + struct.pack(">d", float(v)).hex()


def main():
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    plan = ["seed 1", "fn 0 quarry_fees::quote u32,u32,u32,u32 i64"]
    for c, m, t, f in points():
        plan.append("case 0 %d %d %d %d" % (c, m, t, f))
    with open(os.path.join(out, "plan.txt"), "w", newline="\n") as fh:
        fh.write("\n".join(plan) + "\n")
    cases, pts = [], []
    for c, m, t, f in points():
        if f > 1:
            continue
        cases.append("s%06d\t%s\t%s\t%s\t%s\tbool:%d" % (len(cases), KEY, num(c), num(m), num(t), f & 1))
        pts.append("%d %d %d %d" % (c, m, t, f))
    with open(os.path.join(out, "js.cases.tsv"), "w", newline="\n") as fh:
        fh.write("\n".join(cases) + "\n")
    with open(os.path.join(out, "js.points.txt"), "w", newline="\n") as fh:
        fh.write("\n".join(pts) + "\n")
    print(len(plan) - 2, "sweep points,", len(cases), "legacy cases")


if __name__ == "__main__":
    main()
