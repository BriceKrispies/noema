"""The agreement matrix of the fee rule (WG-6553).

    python matrix.py OUT/fee CORPUS

Reads the results of every implementation over the contract's sweep (144,200 points) and compares each with the rule
(spec.py).  Each result file has one line per point, `0 class minutes tier flags => value`:

  rust-l3.txt       the translated definition of quarry_fees::quote on the reference machine (`corpus-run`); STUCK is a point
                    the definition does not evaluate
  native-real.txt   the built cdylib, loaded by Python's ctypes under the sandbox
  dotnet-real.txt   the built service's own FeeNative.Quote (P/Invoke into the same cdylib), run by .NET
  wasm-real.txt     the built wasm32 module under Node 24.15.0
  seedpy-real.txt   tools/seed.py fee_quote under CPython 3.10.6
  js.node.tsv + js-l3.raw    legacyQuote: Node, and the translated definition (`noema-ts js-agree`, expectation `x`, the actual
                    value read from the DISAGREE line)

Writes matrix.json and matrix.txt.
"""
import json
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from spec import TABLE, points, spec  # noqa: E402


def load_eq(path):
    r = {}
    for line in open(path, encoding="utf8"):
        p = line.split()
        if len(p) >= 7 and p[5] == "=>":
            r[(int(p[1]), int(p[2]), int(p[3]), int(p[4]))] = p[6]
    return r


def jsval(s):
    if s == "num:nan":
        return float("nan")
    return struct.unpack(">d", bytes.fromhex(s[4:]))[0]


def main():
    d, corpus = sys.argv[1], sys.argv[2]
    rule = {p: spec(*p) for p in points()}
    res = {"points": len(rule), "impl": {}}
    for name, f in [("rust-layer3", "rust-l3.txt"), ("cdylib-native", "native-real.txt"), ("dotnet-pinvoke", "dotnet-real.txt"),
                    ("wasm32-node", "wasm-real.txt"), ("python-seed", "seedpy-real.txt")]:
        got = load_eq(os.path.join(d, f))
        stuck = [p for p in rule if got.get(p) == "STUCK"]
        bad = [p for p in rule if got.get(p) not in (None, "STUCK") and int(got[p]) != rule[p]]
        missing = [p for p in rule if p not in got]
        res["impl"][name] = {"agree": len(rule) - len(stuck) - len(bad) - len(missing), "disagree": len(bad),
                             "stuck": len(stuck), "missing": len(missing), "firstDisagree": [list(p) for p in bad[:3]],
                             "stuckClasses": sorted({p[0] for p in stuck}), "stuckTiers": sorted({p[2] for p in stuck})}
        res["impl"][name]["table"] = [got.get((c, m, t, f)) for c, m, t, f, _ in TABLE]
    pts = [tuple(map(int, l.split())) for l in open(os.path.join(d, "js.points.txt"))]
    node = {}
    for l in open(os.path.join(d, "js.node.tsv")):
        i, v = l.rstrip("\n").split("\t")
        node[int(i[1:])] = v
    l3 = {}
    for l in open(os.path.join(d, "js-l3.raw")):
        if l.startswith("DISAGREE"):
            p = l.split()
            l3[int(p[1][1:])] = p[-1].split("actual=")[1]
    leg_node = {p: jsval(node[i]) for i, p in enumerate(pts)}
    leg_l3 = {p: jsval(l3[i]) for i, p in enumerate(pts)}

    def same(a, b):
        return (a != a and b != b) or a == b

    res["legacy"] = {"cases": len(pts), "layer3VsNodeDisagree": sum(1 for p in pts if not same(leg_node[p], leg_l3[p]))}
    for lname, src in (("node", leg_node), ("layer3", leg_l3)):
        dis = [p for p in rule if not (src[(p[0], p[1], p[2], p[3] & 1)] == src[(p[0], p[1], p[2], p[3] & 1)]
                                       and int(src[(p[0], p[1], p[2], p[3] & 1)]) == rule[p])]
        res["legacy"][lname + "SweepDisagree"] = len(dis)
    dom = [(c, m, t, f) for c in range(4) for t in range(3) for f in range(2) for m in range(1, 1441)]
    nd = [p for p in dom if int(leg_node[p]) != rule[p]]
    ld = [p for p in dom if int(leg_l3[p]) != rule[p]]
    res["legacy"]["domainPoints"] = len(dom)
    res["legacy"]["domainNodeDiffers"] = len(nd)
    res["legacy"]["domainLayer3Differs"] = len(ld)
    committed = json.load(open(os.path.join(corpus, "tests/acceptance/expected/legacy-divergence.json")))
    cset = {tuple(p[:4]) for p in committed["points"]}
    res["legacy"]["committedSet"] = len(cset)
    res["legacy"]["setEqualsCommitted"] = (set(nd) == cset and set(ld) == cset)
    res["legacy"]["committedValuesEqual"] = all(int(leg_node[tuple(p[:4])]) == p[5] and rule[tuple(p[:4])] == p[4]
                                                for p in committed["points"])
    res["legacy"]["first"] = [[list(p), int(leg_node[p]), rule[p]] for p in nd[:3]]
    res["legacy"]["byClassTierFlags"] = {"%d,%d,%d" % k: v for k, v in sorted(
        __import__("collections").Counter((p[0], p[2], p[3]) for p in nd).items())}
    res["legacy"]["table"] = [None if c > 3 or t > 2 else int(leg_node[(c, m, t, f & 1)]) for c, m, t, f, _ in TABLE]
    cp = os.path.join(d, "copies-real.txt")
    res["copies"] = {}
    if os.path.exists(cp):
        byname = {}
        for line in open(cp, encoding="utf8"):
            name, pt, v = line.rstrip(chr(10)).split(chr(9))
            byname.setdefault(name, []).append((tuple(map(int, pt.split())), int(float(v))))
        for name, rows in byname.items():
            res["copies"][name] = {"points": len(rows),
                                   "differsFromRule": sum(1 for p, v in rows if v != rule[p]),
                                   "differsFromLegacyQuote": sum(1 for p, v in rows if v != int(leg_node[p]))}
    res["rule"] = {"table": [r[4] for r in TABLE]}
    json.dump(res, open(os.path.join(d, "matrix.json"), "w"), indent=1)
    lines = ["fee sweep: classes 0-4, tiers 0-3, flags 0-4, minutes 0-1441 = %d points" % res["points"]]
    for k, v in res["impl"].items():
        lines.append("%-15s agree %6d  disagree %d  stuck %6d" % (k, v["agree"], v["disagree"], v["stuck"]))
    lg = res["legacy"]
    lines.append("legacy (Node)   differs from the rule on %d of %d claim-domain points (committed set %d, equal: %s)" % (
        lg["domainNodeDiffers"], lg["domainPoints"], lg["committedSet"], lg["setEqualsCommitted"]))
    lines.append("legacy layer 3  vs Node: %d disagreements on %d cases" % (lg["layer3VsNodeDisagree"], lg["cases"]))
    for name, v in res["copies"].items():
        lines.append("copy %s: differs from the rule on %d of %d points, from legacyQuote on %d" % (
            name, v["differsFromRule"], v["points"], v["differsFromLegacyQuote"]))
    open(os.path.join(d, "matrix.txt"), "w").write("\n".join(lines) + "\n")
    print("\n".join(lines))


if __name__ == "__main__":
    main()
