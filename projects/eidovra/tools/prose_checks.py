#!/usr/bin/env python3
"""Typed prose checks of the specification (WG-6948): a sentence that is not a requirement becomes a check that can fail.

    python tools/prose_checks.py --check      # evaluate every builtin entry of tools/prose_checks/*.json
    python tools/prose_checks.py --selftest   # the evaluator fails on a mutated entry and passes on the intact one
    python tools/prose_checks.py --list-pending

An entry (the schema is in `tools/prose_checks/README.md`) points a sentence of the specification (`source_file:source_line`)
at the thing it refers to or restates (`target_file`, `anchor`) and names the exact substrings the target must (and must not)
contain for the sentence to be true.  The builtin evaluator passes an entry when the target file exists, the anchor is found,
every `must_contain` substring is present and no `must_not_contain` substring is.  Entries that need the application's runner
(executable examples, tables compared with translated definitions) are `evaluator: pending-runner` and are counted, never
passed.  An entry whose sentence is known to be wrong carries `expected_fail` (the defect, to be fixed in the spec); it must
still fail, and the check fails when it starts to pass without the flag being removed.  `unchecked` entries are reported.
"""
from __future__ import annotations

import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DIR = ROOT / "tools" / "prose_checks"


def load(dir_: Path = DIR):
    out = []
    for p in sorted(dir_.glob("*.json")):
        for e in json.loads(p.read_text(encoding="utf-8")):
            e["_file"] = p.name
            out.append(e)
    return out


def section(text: str, anchor: str) -> str | None:
    """The part of `text` an anchor selects: a heading's section, else the whole text when the anchor occurs in it."""
    if not anchor:
        return text
    lines = text.splitlines()
    for i, ln in enumerate(lines):
        m = re.match(r"(#+)\s", ln)
        if m and anchor in ln:
            level = len(m.group(1))
            j = i + 1
            while j < len(lines):
                m2 = re.match(r"(#+)\s", lines[j])
                if m2 and len(m2.group(1)) <= level:
                    break
                j += 1
            return "\n".join(lines[i:j])
    return text if anchor in text else None


def evaluate(e: dict, root: Path = ROOT, workgraph: bool = False):
    """('pass'|'fail'|'pending'|'unchecked', reason)."""
    if e.get("type") == "unchecked":
        return "unchecked", e.get("reason", "")
    if e.get("type") == "workgraph":
        if not workgraph:
            return "pending", "workgraph check needs --workgraph"
        r = subprocess.run(["workgraph", "--json", "task", "show", e["workgraph"]], capture_output=True, text=True)
        return ("pass", "") if r.returncode == 0 and "not_found" not in r.stdout else ("fail", f"{e['workgraph']} not found")
    if e.get("evaluator") != "builtin":
        return "pending", e.get("evaluator", "pending-runner")
    if e.get("line_regex"):
        # a line check over many files: every line of a file under `target_glob` that matches `line_regex`
        # must contain every `must_contain` and none of the `must_not_contain` substrings; at least one line must match
        rx, seen = re.compile(e["line_regex"]), 0
        for p in sorted(root.glob(e.get("target_glob", "spec/**/*.md"))):
            for n, ln in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
                if not rx.search(ln):
                    continue
                seen += 1
                for s in e.get("must_contain", []):
                    if s not in ln:
                        return "fail", f"{p.relative_to(root).as_posix()}:{n}: {s!r} not found"
                for s in e.get("must_not_contain", []):
                    if s and s in ln:
                        return "fail", f"{p.relative_to(root).as_posix()}:{n}: {s!r} is present"
        return ("pass", "") if seen else ("fail", "no line matches line_regex")
    tf = e.get("target_file", "")
    if not tf:
        return "fail", "builtin entry names no target_file"
    p = root / tf
    if not p.is_file():
        return "fail", f"target file {tf} does not exist"
    text = p.read_text(encoding="utf-8")
    sec = section(text, e.get("anchor", ""))
    if sec is None:
        return "fail", f"anchor {e['anchor']!r} not found in {tf}"
    if not e.get("must_contain") and not e.get("must_not_contain") and not e.get("anchor"):
        return "fail", "entry states nothing to compare"
    for s in e.get("must_contain", []):
        if s not in sec:
            return "fail", f"{tf}: {s!r} not found" + (f" in section {e['anchor']!r}" if e.get("anchor") else "")
    for s in e.get("must_not_contain", []):
        if s and s in sec:
            return "fail", f"{tf}: {s!r} is present"
    return "pass", ""


def run(workgraph=False, entries=None, verbose=True):
    entries = load() if entries is None else entries
    counts = {"pass": 0, "fail": 0, "pending": 0, "unchecked": 0, "expected-fail": 0}
    bad = []
    for e in entries:
        st, why = evaluate(e, workgraph=workgraph)
        if st == "fail" and e.get("expected_fail"):
            counts["expected-fail"] += 1
            continue
        if st == "pass" and e.get("expected_fail"):
            bad.append(f"{e['id']}: expected_fail is set but the check now passes; remove the flag ({e['expected_fail']})")
            continue
        counts[st] += 1
        if st == "fail":
            bad.append(f"{e['id']} ({e.get('source_file')}:{e.get('source_line')}): {why}")
    if verbose:
        for b in bad:
            print("  " + b)
        print("prose-checks: " + ", ".join(f"{k} {v}" for k, v in counts.items()))
    return bad, counts


def selftest() -> int:
    d = Path(tempfile.mkdtemp(dir=ROOT / "tools"))
    try:
        t = d / "t.md"
        t.write_text("# A\n\n## 5.2 Rule\n\nThe limit is 256 entries.\n\n## 6 Other\n\nNothing here.\n", encoding="utf-8")
        rel = t.relative_to(ROOT).as_posix()
        good = {"id": "x", "evaluator": "builtin", "target_file": rel, "anchor": "5.2 Rule", "must_contain": ["256 entries"]}
        assert evaluate(good)[0] == "pass"
        assert evaluate({**good, "must_contain": ["255 entries"]})[0] == "fail"
        assert evaluate({**good, "anchor": "6 Other"})[0] == "fail"          # the text moved to another section
        assert evaluate({**good, "anchor": "7 Gone"})[0] == "fail"
        assert evaluate({**good, "target_file": rel + ".x"})[0] == "fail"
        assert evaluate({**good, "must_not_contain": ["limit"]})[0] == "fail"
        assert evaluate({**good, "evaluator": "pending-runner"})[0] == "pending"
        assert evaluate({"id": "u", "type": "unchecked", "reason": "r"})[0] == "unchecked"
        bad, c = run(entries=[{**good, "expected_fail": "d"}], verbose=False)
        assert bad and "now passes" in bad[0]
        bad, c = run(entries=[{**good, "must_contain": ["x9"], "expected_fail": "d"}], verbose=False)
        assert not bad and c["expected-fail"] == 1
    finally:
        for f in d.iterdir():
            f.unlink()
        d.rmdir()
    print("prose-checks: selftest ok")
    return 0


def main() -> int:
    a = sys.argv[1:]
    if "--selftest" in a:
        return selftest()
    if "--list-pending" in a:
        for e in load():
            st, why = evaluate(e)
            if st in ("pending", "unchecked"):
                print(f"{e['id']}\t{st}\t{e.get('source_file')}:{e.get('source_line')}\t{why}")
        return 0
    bad, _ = run(workgraph="--workgraph" in a)
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
