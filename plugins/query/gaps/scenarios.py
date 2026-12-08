"""The scenario table of the Quarry gap report (WG-6553).

For each scenario file of corpus/scenarios/ : what the store holds of the files it names (`noema-query file-census`,
`noema-query constructs`), which of its constructs have a layer-3 definition, and whether the model represents it.

    python scenarios.py CORPUS OUT      reads OUT/census.tsv, OUT/constructs.tsv, OUT/layer3.txt; writes OUT/scenarios.tsv

Verdicts (a scenario is judged by its code files; documents such as CONTRACT.md are not):
  modelled        every code file has constructs or facts in the store, and the scenario is not runtime-only
  named-unknown   modelled, and the part that only a run can settle is named by an unknown fact sited in its files
  partly          some code files have constructs or facts, some do not
  layer1-only     no code file has constructs or facts: the store holds the bytes (lossless) and nothing of their meaning
A scenario that is partly or layer1-only, or runtime-only with no named unknown, is a gap: nothing in the store says
the file is not understood, so the model silently under-represents it.
"""
import glob
import json
import os
import sys


def load_census(path):
    rows = {}
    for line in open(path, encoding="utf8"):
        p = line.rstrip("\n").split("\t")
        if len(p) < 5:
            continue
        cons = {}
        if p[2]:
            for kv in p[2].split(","):
                k, _, v = kv.rpartition("=")
                cons[k] = int(v)
        rows[p[0]] = {"form": p[1], "constructs": cons, "facts": int(p[3]), "unknowns": int(p[4])}
    return rows


def load_constructs(path):
    by_file = {}
    for line in open(path, encoding="utf8"):
        p = line.rstrip("\n").split("\t")
        if len(p) >= 3 and p[2]:
            by_file.setdefault(p[2], []).append(p[0])
    return by_file


def load_layer3(path):
    return set(l.strip() for l in open(path, encoding="utf8") if l.strip())


DOC_EXT = (".md",)


def build(corpus, out):
    census = load_census(os.path.join(out, "census.tsv"))
    cons = load_constructs(os.path.join(out, "constructs.tsv"))
    l3 = load_layer3(os.path.join(out, "layer3.txt"))
    rows = []
    for f in sorted(glob.glob(os.path.join(corpus, "scenarios", "*.json"))):
        d = json.load(open(f, encoding="utf8"))
        code = [p for p in d["files"] if not p.endswith(DOC_EXT)]
        states = []
        n_model = n_unk = n_l3 = 0
        modelled_files = 0
        for p in d["files"]:
            c = census.get(p)
            if c is None:
                states.append("%s=absent" % p)
                continue
            nc = sum(c["constructs"].values())
            tag = "%s[%s" % (p, c["form"])
            if nc:
                tag += ",%d constructs" % nc
            if c["facts"] or c["unknowns"]:
                tag += ",%d facts,%d unknowns" % (c["facts"], c["unknowns"])
            tag += "]"
            states.append(tag)
            if p.endswith(DOC_EXT):
                continue
            if nc or c["facts"] or c["unknowns"]:
                modelled_files += 1
            n_unk += c["unknowns"]
            n_l3 += sum(1 for k in cons.get(p, []) if k in l3)
        if not code:
            verdict = "document-only"
        elif modelled_files == len(code):
            verdict = "modelled"
        elif modelled_files == 0:
            verdict = "layer1-only"
        else:
            verdict = "partly"
        if verdict == "modelled" and d["runtimeOnly"]:
            verdict = "named-unknown" if n_unk else "runtime-only-unnamed"
        elif verdict == "modelled" and n_unk:
            verdict = "named-unknown"
        layer = 3 if n_l3 else (2 if modelled_files else 1)
        gap = verdict in ("partly", "layer1-only", "runtime-only-unnamed")
        rows.append({
            "slug": d["slug"], "category": d["category"], "runtimeOnly": d["runtimeOnly"],
            "verdict": verdict, "layer": layer, "layer3": n_l3, "unknowns": n_unk,
            "gap": gap, "files": states, "codeFiles": code,
        })
    return rows


def main():
    corpus, out = sys.argv[1], sys.argv[2]
    rows = build(corpus, out)
    with open(os.path.join(out, "scenarios.tsv"), "w", encoding="utf8", newline="\n") as fh:
        for r in rows:
            fh.write("\t".join([r["slug"], r["category"], r["verdict"], str(r["layer"]), str(r["layer3"]),
                                str(r["unknowns"]), "gap" if r["gap"] else "ok", "; ".join(r["files"])]) + "\n")
    import collections
    print(len(rows), collections.Counter(r["verdict"] for r in rows), "gaps", sum(r["gap"] for r in rows),
          "layers", collections.Counter(r["layer"] for r in rows))


if __name__ == "__main__":
    main()
