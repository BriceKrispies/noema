#!/usr/bin/env python3
"""Semantic export of the Eidovra specification (WG-6671).

Runs the specification's own validator parser (eidovra/tools/specval.py,
imported read-only) and writes every definition as a record carrying what
the committed traceability/registry.json drops: the prose body, the Rust
blocks, the reference context and #[user_authored] type fields.

    python tools/eidovra-spec/export_spec.py [--eidovra DIR] [--out FILE]

Deterministic: sorted ids, sorted JSON keys. The export is an intermediate
artifact (layer 2 of the spec dialect); load_store.py commits it into a
Noema store through the API.
"""
from __future__ import annotations

import argparse
import importlib.util
import json
import os
import re
import subprocess
import sys
from pathlib import Path


def load_specval(eidovra: Path):
    path = eidovra / "tools" / "specval.py"
    spec = importlib.util.spec_from_file_location("eidovra_specval", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    mod.SPEC = (eidovra / "spec").resolve()
    return mod


def slug(ident: str) -> str:
    s = re.sub(r"[^a-z0-9.\-]+", "-", ident.lower().replace(":", "."))
    return re.sub(r"-+", "-", s).strip("-")


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--eidovra", default=os.environ.get("EIDOVRA_REPO", str(Path(__file__).resolve().parents[2])))
    ap.add_argument("--out", default=None)
    a = ap.parse_args()
    eidovra = Path(a.eidovra).resolve()
    out = Path(a.out) if a.out else Path(__file__).resolve().parent / "out" / "spec-export.json"

    mod = load_specval(eidovra)
    parse_errors: list = []
    defs, refs, _terms = mod.parse(parse_errors)
    val_errors: list = []
    mod.validate(defs, refs, val_errors, [])
    dyaml = mod.load_deficiencies(val_errors)

    refmap: dict[str, set] = {}
    for ident, path, _line, _ctx in refs:
        refmap.setdefault(ident, set()).add(path)

    records = []
    seen_slugs: dict[str, str] = {}
    duplicates = {k: len(v) for k, v in defs.items() if len(v) > 1}
    for ident in sorted(defs):
        d = defs[ident][0]
        kind = mod.kind_of(ident)
        rec = {
            "id": ident,
            "kind": kind,
            "slug": slug(ident),
            "file": d.path,
            "line": d.line,
            "title": d.title,
            "how": d.how,
            "fields": {k: v for k, v in d.fields.items() if k != "_rust"},
            "hasRust": "_rust" in d.fields,
            "body": "\n".join(d.body).strip(),
            "rust": "\n".join(d.rust).strip(),
            "referencedFrom": sorted(refmap.get(ident, [])),
        }
        if kind == "type":
            rec["userAuthored"] = mod.user_authored_fields(d)
        if rec["slug"] in seen_slugs:
            raise SystemExit(f"slug collision: {rec['slug']} for {ident} and {seen_slugs[rec['slug']]}")
        seen_slugs[rec["slug"]] = ident
        records.append(rec)

    deficiencies = []
    for e in dyaml:
        deficiencies.append({k: v for k, v in e.items()})

    commit = subprocess.run(["git", "rev-parse", "HEAD"], cwd=eidovra,
                            capture_output=True, text=True, check=True).stdout.strip()
    doc = {
        "repo": "eidovra",
        "commit": commit,
        "definitions": records,
        "deficiencies": deficiencies,
        "duplicates": duplicates,
        "parseErrors": [str(e) for e in parse_errors],
        "validationErrors": [str(e) for e in val_errors],
    }
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(doc, sort_keys=True, ensure_ascii=False, indent=1), encoding="utf-8")

    from collections import Counter
    kinds = Counter(r["kind"] for r in records)
    print(f"export: {out}")
    print(f"commit: {commit}")
    print("definitions: " + ", ".join(f"{k}={v}" for k, v in sorted(kinds.items())))
    print(f"total: {len(records)}; deficiencies: {len(deficiencies)}; duplicates: {len(duplicates)}")
    print(f"parse errors: {len(parse_errors)}; validation errors: {len(val_errors)}")
    for e in val_errors[:5]:
        print("  validation:", e)
    return 0


if __name__ == "__main__":
    sys.exit(main())
