#!/usr/bin/env python3
"""Hole census of a closure of the Eidovra specification (WG-6695, ADR-1116).

A hole is one thing a translator cannot derive mechanically from the closure:
  - a required form that is missing (decision table, text table, formula block,
    Gating / Effects / Limits field, Generator field, kernel image), or
  - an open-question marker (OQ-6695-n) on a row: the specification leaves a choice open.

    python tools/eidovra-spec/census.py [--eidovra DIR] [--closure FILE] [--json]

Reads the specification of DIR (default: this repository), with the validator and the form
checker of this repository, so a past commit can be censused with today's rules.
"""
from __future__ import annotations

import argparse
import importlib.util
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import noema_forms  # noqa: E402


def load_specval():
    spec = importlib.util.spec_from_file_location("eidovra_specval_census", ROOT / "tools" / "specval.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def census(eidovra: Path, closure: dict) -> dict:
    sv = load_specval()
    sv.SPEC = (eidovra / "spec").resolve()
    errors: list = []
    defs, refs, _ = sv.parse(errors)
    form_errors: list = []
    res = noema_forms.check_forms(defs, form_errors, sv.SPEC)
    holes: list[dict] = []

    def hole(kind, unit, what):
        holes.append({"kind": kind, "unit": unit, "what": what})

    sums = res["summaries"]
    for u in closure.get("decision_tables", []):
        if not sums.get(u, {}).get("decision"):
            hole("missing_form", u, "decision table")
    for u, needed in closure.get("behaviour_fields", {}).items():
        d = defs.get(u, [None])[0]
        for f in needed:
            if d is None or f not in d.fields:
                hole("missing_form", u, f"{f} field")
    for u in closure.get("text_tables", []):
        if u not in res["text_tables"]:
            hole("missing_form", u, "text table")
    names = {n for n, _, _ in res["blocks"]}
    for b in closure.get("blocks", []):
        if b not in names:
            hole("missing_form", b, "formula block")
    for u, g in closure.get("generators", {}).items():
        d = defs.get(u, [None])[0]
        if d is None or d.fields.get("Generator", "").strip().strip("`") != g:
            hole("missing_form", u, f"Generator field {g}")
    doc = sv.SPEC / "traceability" / "mechanical-forms.md"
    doc_text = doc.read_text(encoding="utf-8") if doc.exists() else ""
    for k in closure.get("kernel_images", []):
        if f"| `{k}`" not in doc_text and f"| `{k.split('<')[0]}" not in doc_text:
            hole("missing_form", k, "kernel image")
    # open questions: distinct markers in the files that hold the closure's units and blocks
    files: set = set()
    units = set(closure.get("decision_tables", [])) | set(closure.get("behaviour_fields", {})) | set(closure.get("text_tables", [])) | set(closure.get("generators", {}))
    for u in units:
        for d in defs.get(u, []):
            files.add(str(d.path))
    for n, bpath, _ in res["blocks"]:
        if n in set(closure.get("blocks", [])):
            files.add(str(bpath))
    oq = set()
    for rel in files:
        p = Path(rel)
        if not p.is_absolute():
            p = sv.SPEC / rel
        if p.exists():
            for m in re.finditer(r"\bOQ-\d{4}-\d+\b", p.read_text(encoding="utf-8")):
                oq.add(m.group(0))
    for o in sorted(oq, key=lambda s: int(s.rsplit("-", 1)[1])):
        hole("open_question", o, "the specification leaves a choice open; the owner decides")
    return {"closure": closure["name"], "spec": str(sv.SPEC), "holes": holes, "count": len(holes),
            "form_errors": [str(e) for e in form_errors],
            "units_with_forms": sorted(sums)}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--eidovra", default=str(ROOT))
    ap.add_argument("--closure", default=str(HERE / "closure-first-slice.json"))
    ap.add_argument("--json", action="store_true")
    a = ap.parse_args()
    closure = json.loads(Path(a.closure).read_text(encoding="utf-8"))
    r = census(Path(a.eidovra), closure)
    if a.json:
        print(json.dumps(r, indent=1))
    else:
        by = {}
        for h in r["holes"]:
            by[h["kind"]] = by.get(h["kind"], 0) + 1
        print(f"census {r['closure']}: {r['count']} holes ({', '.join(f'{k}={v}' for k, v in sorted(by.items()))})")
        for h in r["holes"]:
            print(f"  {h['kind']:14} {h['unit']}: {h['what']}")
        for e in r["form_errors"]:
            print("  form error:", e)
    return 0


if __name__ == "__main__":
    sys.exit(main())
