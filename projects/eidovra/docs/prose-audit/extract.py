"""Extract prose paragraphs (text outside code fences) from the Eidovra spec.

Usage: python -I extract.py <repo> <outdir>
Writes paragraphs.jsonl (id, file, line, kind_hint, text) and batches/batch-NN.jsonl
split by area so each batch is roughly equal in characters.
"""
import json, os, re, subprocess, sys

repo, out = sys.argv[1], sys.argv[2]
files = subprocess.run(["git", "-C", repo, "ls-files", "spec"], capture_output=True, text=True, check=True).stdout.split()
files = [f for f in files if f.endswith(".md")]

paras = []
for f in files:
    lines = open(os.path.join(repo, f), encoding="utf-8").read().split("\n")
    in_fence = False
    buf, start = [], None

    def flush():
        global buf, start
        if buf:
            text = "\n".join(buf).strip()
            if text:
                first = buf[0].lstrip()
                if first.startswith("#"):
                    hint = "heading"
                elif first.startswith("|"):
                    hint = "table"
                elif re.match(r"^([-*]|\d+\.)\s", first):
                    hint = "list"
                else:
                    hint = "paragraph"
                paras.append({"file": f, "line": start, "hint": hint, "text": text})
        buf, start = [], None

    for i, ln in enumerate(lines, 1):
        if ln.lstrip().startswith("```"):
            flush()
            in_fence = not in_fence
            continue
        if in_fence:
            continue
        if not ln.strip():
            flush()
            continue
        if ln.lstrip().startswith("#"):
            flush()
            buf, start = [ln], i
            flush()
            continue
        if start is None:
            start = i
        buf.append(ln)
    flush()

for n, p in enumerate(paras):
    p["id"] = n

os.makedirs(os.path.join(out, "batches"), exist_ok=True)
with open(os.path.join(out, "paragraphs.jsonl"), "w", encoding="utf-8") as fh:
    for p in paras:
        fh.write(json.dumps(p, ensure_ascii=False) + "\n")

# headings are classified mechanically; everything else goes to batches
work = [p for p in paras if p["hint"] != "heading"]
total = sum(len(p["text"]) for p in work)
nb = int(sys.argv[3]) if len(sys.argv) > 3 else 10
target = total / nb
batches, cur, size = [], [], 0
for p in work:
    cur.append(p)
    size += len(p["text"])
    if size >= target and len(batches) < nb - 1:
        batches.append(cur)
        cur, size = [], 0
batches.append(cur)
for k, b in enumerate(batches):
    with open(os.path.join(out, "batches", f"batch-{k:02d}.jsonl"), "w", encoding="utf-8") as fh:
        for p in b:
            fh.write(json.dumps({"id": p["id"], "file": p["file"], "line": p["line"], "hint": p["hint"], "text": p["text"]}, ensure_ascii=False) + "\n")
    print(f"batch-{k:02d}: {len(b)} items, {sum(len(p['text']) for p in b)} chars, {b[0]['file']} .. {b[-1]['file']}")
print("paragraphs", len(paras), "headings", len(paras) - len(work), "work chars", total)
