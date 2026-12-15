#!/usr/bin/env python3
"""The prose rule of the pilot files (WG-6948): a sentence outside a record carries the check that proves it.

    python tools/prose_rule.py --check       # landing step: refuses a pilot sentence with no tag, or a tag naming nothing
    python tools/prose_rule.py --apply       # writes the tags from docs/prose-pilot-map/*.jsonl into the source paragraphs
    python tools/prose_rule.py --selftest

The pilot manifest is `docs/prose-pilot-claims.jsonl`: every free-standing behaviour, interaction, constraint, mapping,
navigation and definition sentence of the core-workflow files, split into single claims.  Each source paragraph must end in
a tag, on its own line when the paragraph is a table or a list:

    [checks: AC-ASE-1420.1, PC-C1-4, ui-scenario#view-check]      every id exists: an AC or INV heading, a prose-check entry
                                                                 of tools/prose_checks/*.json, or `scenario#check` of a
                                                                 file under tools/eidovra-e2e/scenarios
    [unchecked: reason]                                         no check can be given; listed in docs/prose-pilot-unchecked.md

A paragraph whose text is not found any more (reworded or moved) fails: the manifest is the ratchet, so a new or changed
behaviour sentence is refused until it is given a record and a check or is marked rationale in a decision record.  The rule
for ALL files, outside this pilot, is the general landing rule that extends `tools/interactions.py` (WG-6947, branch
wg-6874): a behaviour, interaction or constraint sentence outside a record is refused unless it is rationale; this file
implements it for the pilot files only.
"""
from __future__ import annotations

import json
import re
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "docs" / "prose-pilot-claims.jsonl"
MAPDIR = ROOT / "docs" / "prose-pilot-map"
TAG = re.compile(r"\[(checks|unchecked)(?::\s*([^\]]*))?\]")


def norm(s: str) -> str:
    return re.sub(r"\s+", " ", s).strip()


def blocks(lines):
    """[(start, end)] of the blank-line separated blocks of a file (end exclusive)."""
    out, i = [], 0
    while i < len(lines):
        if not lines[i].strip():
            i += 1
            continue
        j = i
        while j < len(lines) and lines[j].strip():
            j += 1
        out.append((i, j))
        i = j
    return out


def find_block(lines, bl, verbatim: str):
    key = norm(verbatim.split("...")[0])[:48]
    if not key:
        return None
    for s, e in bl:
        if key in norm(" ".join(lines[s:e])):
            return s, e
    # a fragment can start mid-table-row or list item: try the longest line of the verbatim
    best = max((norm(x) for x in verbatim.splitlines()), key=len, default="")[:48]
    if best:
        for s, e in bl:
            if best in norm(" ".join(lines[s:e])):
                return s, e
    return None


def defined_ids():
    ids = set()
    for p in (ROOT / "spec").rglob("*.md"):
        for m in re.finditer(r"^#+ ((?:AC|INV)-[A-Z]+-\d+(?:\.\d+)?)\b", p.read_text(encoding="utf-8"), re.M):
            ids.add(m.group(1))
    for p in (ROOT / "tools" / "prose_checks").glob("*.json"):
        for e in json.loads(p.read_text(encoding="utf-8")):
            ids.add(e["id"])
    sc = ROOT / "tools" / "eidovra-e2e" / "scenarios"
    for p in sc.rglob("*.yaml"):
        t = p.read_text(encoding="utf-8")
        for m in re.finditer(r"^\s*-\s*(?:\{\s*)?id:\s*([\w.-]+)", t, re.M):
            ids.add(f"{p.stem}#{m.group(1)}")
    return ids


def manifest(path=MANIFEST):
    rows = {}
    for ln in path.read_text(encoding="utf-8").splitlines():
        if ln.strip():
            r = json.loads(ln)
            rows.setdefault((r["file"], str(r["row_id"])), r)
    return rows


def check(root=ROOT, rows=None, ids=None) -> list[str]:
    rows = manifest() if rows is None else rows
    ids = defined_ids() if ids is None else ids
    errs, cache = [], {}
    for (f, rid), r in sorted(rows.items()):
        p = root / f
        if f not in cache:
            ls = p.read_text(encoding="utf-8").splitlines()
            cache[f] = (ls, blocks(ls))
        lines, bl = cache[f]
        b = find_block(lines, bl, r["verbatim"])
        if b is None:
            errs.append(f"{f}: the sentence of row {rid} is not found (reworded or moved): {norm(r['verbatim'])[:70]}")
            continue
        text = "\n".join(lines[b[0]:b[1]])
        # a table or list paragraph is tagged on the line after it
        nxt = lines[b[1]:b[1] + 2]
        tagtext = text + "\n" + "\n".join(nxt)
        tags = TAG.findall(tagtext)
        if not tags:
            errs.append(f"{f}:{b[0] + 1}: sentence of row {rid} has no [checks: ..] or [unchecked: ..] tag: {norm(r['verbatim'])[:60]}")
            continue
        for kind, body in tags:
            if kind == "checks":
                for i in (x.strip() for x in body.split(",") if x.strip()):
                    if i not in ids:
                        errs.append(f"{f}:{b[0] + 1}: tag names {i}, which no record defines")
    return errs


def apply(root=ROOT, mapdir=MAPDIR, rows=None, ids=None) -> int:
    rows = manifest() if rows is None else rows
    by = {}
    for p in sorted(mapdir.glob("*.jsonl")):
        for ln in p.read_text(encoding="utf-8").splitlines():
            if ln.strip():
                m = json.loads(ln)
                by.setdefault(str(m["row_id"]), []).append(m)
    # confirmed duplicates point at the AC they were checked against
    for r in rows.values():
        if r.get("disposition") in ("duplicate", "exact-duplicate") and r.get("dup_verdict", "confirmed") == "confirmed":
            ac = re.findall(r"(?:AC|INV)-[A-Z]+-\d+(?:\.\d+)?", r.get("covering_ac") or "")
            if ac:
                by.setdefault(str(r["row_id"]), []).append({"kind": "formal", "id": ac[0]})
    files = {}
    for (f, rid), r in rows.items():
        files.setdefault(f, []).append((rid, r))
    n = 0
    known = defined_ids() if ids is None else ids
    for f, items in files.items():
        p = root / f
        lines = p.read_text(encoding="utf-8").splitlines()
        bl = blocks(lines)
        want = {}
        for rid, r in items:
            ms = by.get(rid, [])
            if not ms:
                continue
            b = find_block(lines, bl, r["verbatim"])
            if b is None:
                continue
            ids = [m["id"] for m in ms if m.get("id") and m.get("kind") != "unchecked" and m["id"] in known]
            unch = any(m.get("kind") == "unchecked" for m in ms) and not ids
            d = want.setdefault(b, {"ids": [], "unch": False})
            d["ids"] += [i for i in ids if i not in d["ids"]]
            d["unch"] = d["unch"] or unch
        for (s, e), d in sorted(want.items(), reverse=True):
            block = lines[s:e]
            old = TAG.search("\n".join(block + lines[e:e + 1]))
            if old and not (old.group(1) == "unchecked" and d["ids"]):
                continue
            if old:  # a placeholder tag becomes the real one once a check exists
                for k in range(s, min(e + 1, len(lines))):
                    lines[k] = lines[k].replace(old.group(0), "").rstrip()
                lines[s:e + 1] = [x for x in lines[s:e + 1] if x != "" or True]
            tag = f"[checks: {', '.join(d['ids'])}]" if d["ids"] else "[unchecked: see docs/prose-pilot-unchecked.md]"
            if block[0].lstrip().startswith("|") or block[0].lstrip().startswith(("- ", "* ", "1.")):
                lines[e:e] = [tag]
            else:
                lines[e - 1] = lines[e - 1] + " " + tag
            n += 1
        p.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return n


def selftest() -> int:
    d = Path(tempfile.mkdtemp(dir=ROOT / "tools"))
    try:
        (d / "a.md").write_text("# A\n\nA click selects the row. [checks: AC-X-1.1]\n\nA drag moves it.\n", encoding="utf-8")
        rel = (d / "a.md").relative_to(ROOT).as_posix()
        rows = {(rel, "1"): {"file": rel, "row_id": 1, "verbatim": "A click selects the row."},
                (rel, "2"): {"file": rel, "row_id": 2, "verbatim": "A drag moves it."},
                (rel, "3"): {"file": rel, "row_id": 3, "verbatim": "Gone text here."}}
        e = check(root=ROOT, rows=rows, ids={"AC-X-1.1"})
        assert any("no [checks" in x and "row 2" in x for x in e) and any("not found" in x for x in e) and len(e) == 2, e
        e = check(root=ROOT, rows={k: v for k, v in rows.items() if k[1] == "1"}, ids=set())
        assert e and "defines" in e[0], e
        m = d / "map"
        m.mkdir()
        (m / "g.jsonl").write_text(json.dumps({"row_id": 2, "kind": "formal", "id": "AC-X-1.2"}) + "\n", encoding="utf-8")
        apply(root=ROOT, mapdir=m, rows={k: v for k, v in rows.items() if k[1] == "2"}, ids={"AC-X-1.2"})
        assert "[checks: AC-X-1.2]" in (d / "a.md").read_text(encoding="utf-8")
        assert check(root=ROOT, rows={k: v for k, v in rows.items() if k[1] in "12"}, ids={"AC-X-1.1", "AC-X-1.2"}) == []
    finally:
        for f in sorted(d.rglob("*"), reverse=True):
            f.unlink() if f.is_file() else f.rmdir()
        d.rmdir()
    print("prose-rule: selftest ok")
    return 0


def main() -> int:
    a = sys.argv[1:]
    if "--selftest" in a:
        return selftest()
    if "--apply" in a:
        print(f"prose-rule: {apply()} paragraphs tagged")
        return 0
    errs = check()
    for e in errs[:200]:
        print("  " + e)
    print("prose-rule: " + ("ok" if not errs else f"FAILED ({len(errs)})"))
    return 1 if errs else 0


if __name__ == "__main__":
    sys.exit(main())
