#!/usr/bin/env python3
"""Batches of acceptance criteria and invariants still without a formal or test form (ADR-1171, WG-6789).

    python tools/eidovra-spec/formalise_batches.py status                      counts per area and form kind
    python tools/eidovra-spec/formalise_batches.py batches [--size 150]        the batch plan (every area, files kept whole)
    python tools/eidovra-spec/formalise_batches.py list --area UI [--batch 2]  the ids of one batch, with kind and place
    python tools/eidovra-spec/formalise_batches.py defs [--grep TEXT]          the spec functions, generators and limits a form may name
    python tools/eidovra-spec/formalise_batches.py batches --json OUT.json     the plan as a file

A criterion is *done* when its section holds a `formal` block (verification word of a statement kind) or a `test`
block (verification word of a test kind), *asked* when a `- **Formal:** ? question` field stands, and *todo* otherwise.
`list` prints only todo criteria, so a writer re-running it after a commit sees exactly what is left.
"""
from __future__ import annotations

import argparse
import importlib.util
import json
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import noema_forms as nf  # noqa: E402


def load_spec(spec_dir: Path):
    spec = importlib.util.spec_from_file_location("eidovra_specval_fb", ROOT / "tools" / "specval.py")
    sv = importlib.util.module_from_spec(spec)
    sys.modules["eidovra_specval_fb"] = sv
    spec.loader.exec_module(sv)
    sv.SPEC = spec_dir.resolve()
    errors: list = []
    defs, _refs, _terms = sv.parse(errors)
    return sv, defs


def criteria(spec_dir: Path):
    """Every AC and INV: dicts with id, area, file, line, method, form (formal|test), state (done|asked|todo)."""
    sv, defs = load_spec(spec_dir)
    cache: dict = {}
    out = []
    for ident, ds in sorted(defs.items()):
        d = ds[0]
        if d.how != "heading" or not ident.startswith(("AC-", "INV-")):
            continue
        if any("Withdrawn" in b for b in d.body[:3]):
            continue
        lines = cache.get(d.path)
        if lines is None:
            lines = cache[d.path] = (spec_dir / d.path).read_text(encoding="utf-8").splitlines()
        first, end = nf.section_of(lines, d.line - 1)
        blocks = nf.criterion_blocks(lines, first, end)
        method = nf.method_of(d)
        asked = any(d.fields.get(k, "").lstrip().startswith("?") for k in ("Formal", "Test"))
        out.append({"id": ident, "area": ident.split("-")[1], "file": d.path, "line": d.line, "method": method,
                    "form": nf.form_of_method(method) or "none", "state": "done" if blocks else "asked" if asked else "todo"})
    return out


def plan(cs, size: int):
    """Batches per area: whole files in path order; a file larger than `size` is cut at criterion boundaries."""
    by_area = defaultdict(lambda: defaultdict(list))
    for c in cs:
        if c["state"] == "todo":
            by_area[c["area"]][c["file"]].append(c)
    batches = []
    for area in sorted(by_area):
        cur: list = []
        for f in sorted(by_area[area]):
            items = sorted(by_area[area][f], key=lambda c: c["line"])
            if cur and len(cur) + len(items) > size * 1.25:
                batches.append((area, cur))
                cur = []
            cur.extend(items)
            while len(cur) >= size * 1.25:
                batches.append((area, cur[:size]))
                cur = cur[size:]
        if cur:
            batches.append((area, cur))
    return [{"batch": f"{a}-{i}", "area": a, "ids": [c["id"] for c in b], "files": sorted({c["file"] for c in b}),
             "formal": sum(c["form"] == "formal" for c in b), "test": sum(c["form"] == "test" for c in b)}
            for i, (a, b) in enumerate(((a, b) for a, b in batches), 1)]


def number_batches(bs):
    seen = Counter()
    for b in bs:
        seen[b["area"]] += 1
        b["batch"] = f"{b['area']}-{seen[b['area']]}"
    return bs


def cmd_status(cs):
    areas = sorted({c["area"] for c in cs})
    print("| area | criteria | done | asked | todo | todo formal | todo test |")
    print("|---|---|---|---|---|---|---|")
    tot = Counter()
    for a in areas:
        xs = [c for c in cs if c["area"] == a]
        row = Counter(c["state"] for c in xs)
        tf = sum(c["state"] == "todo" and c["form"] == "formal" for c in xs)
        tt = sum(c["state"] == "todo" and c["form"] == "test" for c in xs)
        print(f"| {a} | {len(xs)} | {row['done']} | {row['asked']} | {row['todo']} | {tf} | {tt} |")
        tot.update({"n": len(xs), "done": row["done"], "asked": row["asked"], "todo": row["todo"], "tf": tf, "tt": tt})
    print(f"| all | {tot['n']} | {tot['done']} | {tot['asked']} | {tot['todo']} | {tot['tf']} | {tot['tt']} |")
    print()
    kinds = Counter((c["method"], c["state"]) for c in cs)
    print("| verification word | form | done | asked | todo |")
    print("|---|---|---|---|---|")
    for m in sorted({k[0] for k in kinds}):
        print(f"| {m} | {nf.form_of_method(m) or 'none'} | {kinds[(m, 'done')]} | {kinds[(m, 'asked')]} | {kinds[(m, 'todo')]} |")


def cmd_defs(spec_dir: Path, grep: str | None):
    n = 0
    for p in sorted(spec_dir.rglob("*.md")):
        rel = p.relative_to(spec_dir).as_posix()
        text = p.read_text(encoding="utf-8")
        if "```noema" not in text and "**Limits table.**" not in text:
            continue
        lines = text.splitlines()
        for name, body, fk in nf.blocks(lines, 0, len(lines)):
            for m in re.finditer(r"^def\s+(\S+)\s*::\s*(.+?)\.\s*$", body, re.M):
                row = f"{m.group(1)} :: {m.group(2)}   [{rel}:{fk + 1}]"
                if not grep or grep.lower() in row.lower():
                    print(row)
                    n += 1
        for m in re.finditer(r"^\|\s*`(limit\.[a-z0-9_.]+)`\s*\|\s*`?([^|`]+)`?\s*\|", text, re.M):
            row = f"{m.group(1)} = {m.group(2).strip()}   [{rel}]"
            if not grep or grep.lower() in row.lower():
                print(row)
                n += 1
    # the members derived from the `entity` clauses (WG-6827): they are definitions of the blocks too
    import translate
    for row in translate.ent_defs_lines(spec_dir):
        if not grep or grep.lower() in row.lower():
            print(row)
            n += 1
    print(f"-- {n} definitions", file=sys.stderr)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("cmd", choices=["status", "batches", "list", "defs"])
    ap.add_argument("--spec", default=str(ROOT / "spec"))
    ap.add_argument("--size", type=int, default=150)
    ap.add_argument("--area")
    ap.add_argument("--batch", type=int, help="the batch number within --area (from `batches`)")
    ap.add_argument("--json")
    ap.add_argument("--grep")
    a = ap.parse_args()
    spec_dir = Path(a.spec)
    if a.cmd == "defs":
        cmd_defs(spec_dir, a.grep)
        return 0
    cs = criteria(spec_dir)
    if a.cmd == "status":
        cmd_status(cs)
        return 0
    bs = number_batches(plan(cs, a.size))
    if a.cmd == "batches":
        if a.json:
            Path(a.json).write_text(json.dumps(bs, indent=1), encoding="utf-8")
        print("| batch | criteria | formal | test | files |")
        print("|---|---|---|---|---|")
        for b in bs:
            print(f"| {b['batch']} | {len(b['ids'])} | {b['formal']} | {b['test']} | {len(b['files'])} |")
        print(f"\n{len(bs)} batches, {sum(len(b['ids']) for b in bs)} criteria still without a form")
        return 0
    want = f"{a.area}-{a.batch}" if a.area and a.batch else None
    info = {c["id"]: c for c in cs}
    for b in bs:
        if (want and b["batch"] != want) or (a.area and not want and b["area"] != a.area):
            continue
        print(f"## batch {b['batch']}: {len(b['ids'])} criteria ({b['formal']} formal, {b['test']} test)")
        for i in b["ids"]:
            c = info[i]
            print(f"{i}\t{c['form']}\t{c['method']}\t{c['file']}:{c['line']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
