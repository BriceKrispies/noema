"""Mechanical measures for the spec prose audit.

Usage:
    python -I docs/prose-audit/extract.py . <outdir>       # writes <outdir>/paragraphs.jsonl
    python -I docs/prose-audit/measure.py . <outdir>/paragraphs.jsonl [merged.tsv]

Reports, from the spec as checked out:
  - prose size: non-blank prose lines, table rows, words, headings
  - acceptance criteria: how many AC sections carry a formal/test/noema block
  - free-standing claims: behaviour/interaction/constraint items (from merged.tsv,
    the classification) that sit under an ordinary heading, outside any
    REQ/AC/TEST/ADR/INV/DEF record; written to free-claims.tsv beside merged.tsv
The classification's "backing" column is not used: batches applied it inconsistently.
"""
import collections, csv, json, os, re, subprocess, sys

repo, paras_path = sys.argv[1], sys.argv[2]
merged_path = sys.argv[3] if len(sys.argv) > 3 else None

P = {}
for line in open(paras_path, encoding="utf-8"):
    p = json.loads(line)
    P[p["id"]] = p

# Prose size.
lines = words = table_rows = headings = 0
for p in P.values():
    if p["hint"] == "heading":
        headings += 1
        continue
    ls = p["text"].split("\n")
    lines += len(ls)
    words += len(re.findall(r"\S+", p["text"]))
    if p["hint"] == "table":
        table_rows += len(ls)
print(f"prose lines (non-blank, no headings): {lines:,}  table rows: {table_rows:,}  words: {words:,}  headings: {headings:,}")

# Acceptance criteria with a formal block.
files = [f for f in subprocess.run(["git", "-C", repo, "ls-files", "spec"], capture_output=True,
                                   text=True, check=True).stdout.split() if f.endswith(".md")]
total = formal = 0
by_area = collections.Counter(); by_area_formal = collections.Counter()
for f in files:
    text = open(os.path.join(repo, f), encoding="utf-8").read()
    for sec in re.split(r"(?m)^(?=#{1,6}\s)", text):
        m = re.match(r"#{2,6}\s+AC-([A-Z0-9]+)-[0-9.]+", sec)
        if not m:
            continue
        has = bool(re.search(r"```(formal|test|noema)", sec))
        total += 1; formal += has
        by_area[m.group(1)] += 1; by_area_formal[m.group(1)] += has
print(f"acceptance criteria: {total:,}, with a formal/test/noema block: {formal:,} ({100 * formal / max(total, 1):.0f}%)")
for a, n in sorted(by_area.items(), key=lambda x: by_area_formal[x[0]] / x[1])[:10]:
    print(f"  {a:6s} {n:5d}  formal {by_area_formal[a]:5d}")

# Free-standing claims.
if merged_path:
    byfile = collections.defaultdict(list)
    for p in P.values():
        byfile[p["file"]].append(p)
    under = {}
    for f, ps in byfile.items():
        cur = "plain"
        for p in sorted(ps, key=lambda q: q["line"]):
            if p["hint"] == "heading":
                m = re.match(r"(AC|REQ|TEST|ADR|INV|DEF)-", p["text"].lstrip("#").strip())
                cur = m.group(1) if m else "plain"
            under[p["id"]] = cur
    out_path = os.path.join(os.path.dirname(merged_path), "free-claims.tsv")
    shapes = collections.Counter()
    with open(out_path, "w", encoding="utf-8", newline="") as fh:
        w = csv.writer(fh, delimiter="\t")
        w.writerow(["id", "file", "line", "class", "shape", "text"])
        for r in csv.DictReader(open(merged_path, encoding="utf-8"), delimiter="\t"):
            if r["class"] not in ("behaviour", "interaction", "constraint"):
                continue
            i = int(r["id"])
            t = P[i]["text"].lstrip()
            if re.match(r"\|\s*#\s*\|\s*When", t) or under[i] != "plain":
                continue
            if re.match(r"\|\s*(State|Tool|Key|Gesture|Event|Input)\s*\|", t):
                shape = "state/event table"
            elif t.startswith("|"):
                shape = "table"
            else:
                shape = "text"
            shapes[(r["class"], shape)] += 1
            w.writerow([r["id"], r["file"], r["line"], r["class"], shape,
                        t.replace("\t", " ").replace("\n", " ")[:400]])
    print(f"free-standing claims: {sum(shapes.values()):,} -> {out_path}")
    for k, v in shapes.most_common():
        print(f"  {k[0]:12s} {k[1]:18s} {v:,}")
