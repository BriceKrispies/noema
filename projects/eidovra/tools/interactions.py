#!/usr/bin/env python3
"""Every interaction a drawn panel states is tied to a node and a route, or to the task that tracks its gap (WG-6947).

    python tools/interactions.py --check
    python tools/interactions.py --selftest

The defect this closes: `panels/layer-hierarchy.md` said "a row click selects one layer", while the formal view drew the
row as a plain `Panel` with no id, and nothing connected the sentence to a node and a route, so no check could see that
the row did nothing.  A panel is *drawn* when its file defines view definitions (`def view.`).  In such a file, every line
of the sections `### Controls`, `### Selection` and `### Keyboard` that states an interaction (a click, a double-click,
Ctrl- or Shift-click, a drag, F2) carries a tag `[route: R1]` (several: `[route: R1, R2]`), and the file has a section
`### Interaction routes` with one formal row per tag:

    | Row | Interaction | Ids | Handler | Status |
    |---|---|---|---|---|
    | R1 | row click, Ctrl-click, Shift-click | `34000 + R` | `ws.pixel_edit.layer_click` | routed |
    | R2 | drag a row | - | - | gap WG-6880 |

It fails when a stated interaction has no tag, a tag names no row, a row is named by no tag, a `routed` row's id
expression is not an id expression of the route table (`spec/architecture/runtime.md` section 2.2a, kind `command` or
`ui-state`) or its handler is defined by no block or not named by that route row, and when a row is neither `routed` nor
`gap WG-<n>` (an interaction that does nothing must name the task that will make it do something).
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SPEC = ROOT / "spec"
sys.path.insert(0, str(ROOT / "tools"))
import routes  # noqa: E402

STATES = re.compile(r"click|\bdrag|\bF2\b", re.I)
SECTIONS = ("### Controls", "### Selection", "### Keyboard")


def sections(text: str):
    """(line number, line) of the lines of the interaction sections."""
    out, on = [], False
    for n, ln in enumerate(text.splitlines(), 1):
        if ln.startswith("### "):
            on = ln.startswith(SECTIONS)
            continue
        if ln.startswith("## "):
            on = False
        if on:
            out.append((n, ln))
    return out


def route_rows(text: str):
    m = re.search(r"^### Interaction routes\s*$(.*?)(?=^#{2,3} |\Z)", text, re.S | re.M)
    rows = {}
    if not m:
        return None
    for ln in m.group(1).splitlines():
        if not ln.startswith("|") or ln.startswith("|---") or ln.startswith("| Row"):
            continue
        c = [x.strip() for x in ln.strip().strip("|").split("|")]
        if len(c) != 5:
            rows[f"bad:{ln[:40]}"] = None
            continue
        rows[c[0]] = c
    return rows


def check_file(path: Path, table_rows, defs) -> list[str]:
    text = path.read_text(encoding="utf-8")
    if not re.search(r"^def view\.", text, re.M):
        return []
    rel = path.relative_to(ROOT)
    errs, used = [], set()
    rows = route_rows(text)
    for n, ln in sections(text):
        if not STATES.search(ln):
            continue
        tags = re.findall(r"\[route: ([^\]]+)\]", ln)
        if not tags:
            errs.append(f"{rel}:{n}: an interaction is stated with no `[route: R..]` tag: {ln.strip()[:90]}")
            continue
        for t in tags:
            for r in (x.strip() for x in t.split(",")):
                used.add(r)
                if rows is None or r not in rows:
                    errs.append(f"{rel}:{n}: tag {r} names no row of `### Interaction routes`")
    if rows is None:
        return errs
    for key, c in rows.items():
        if c is None:
            errs.append(f"{rel}: a row of `### Interaction routes` does not have 5 cells: {key[4:]}")
            continue
        if key not in used:
            errs.append(f"{rel}: interaction route {key} is named by no stated interaction")
        status = c[4]
        if status == "routed":
            ids = [e.strip("`") for e in re.findall(r"`[^`]*`", c[2])]
            handler = [h.strip("`") for h in re.findall(r"`[^`]*`", c[3])]
            if not ids or not handler:
                errs.append(f"{rel}: routed row {key} names no id expression or no handler")
                continue
            for e in ids:
                hit = [r for r in routes.covers(table_rows, e) if r[4] in ("command", "ui-state")]
                if not hit:
                    errs.append(f"{rel}: routed row {key}: `{e}` is no command or ui-state row of the route table")
                for h in handler:
                    if h not in defs:
                        errs.append(f"{rel}: routed row {key}: handler `{h}` is defined by no block")
                    elif hit and not any(h in r[5] for r in hit):
                        errs.append(f"{rel}: routed row {key}: the route table's row for `{e}` does not name `{h}`")
        elif not re.fullmatch(r"gap WG-\d+", status):
            errs.append(f"{rel}: row {key} is neither `routed` nor `gap WG-<n>`: {status}")
    return errs


def check() -> list[str]:
    files = sorted(SPEC.rglob("*.md"))
    table_rows = routes.table(routes.TABLE_FILE.read_text(encoding="utf-8"))
    defs = routes.all_defs(files)
    errs = []
    for f in sorted((SPEC / "frontend" / "panels").glob("*.md")):
        errs += check_file(f, table_rows, defs)
    return errs


def selftest() -> int:
    import tempfile
    d = Path(tempfile.mkdtemp(dir=ROOT))
    try:
        table_rows = routes.table("### 2.2a x\n\n| Id expression | Ids | Node | Kind | Route |\n|---|---|---|---|---|\n"
                                  "| `34000 + R` | 34000..34999 | Region | command | `ws.go` |\n\n## 3. next\n")
        good = ("### Selection\n\n- A row click selects it. [route: R1]\n- Drag a row. [route: R2]\n\n"
                "### Interaction routes\n\n| Row | Interaction | Ids | Handler | Status |\n|---|---|---|---|---|\n"
                "| R1 | click | `34000 + R` | `ws.go` | routed |\n| R2 | drag | - | - | gap WG-1 |\n\n```noema v\ndef view.x :: int.\n```\n")
        (d / "good.md").write_text(good, encoding="utf-8")
        ROOT_ = ROOT
        assert check_file(d / "good.md", table_rows, {"ws.go", "view.x"}) == []
        bad = good.replace(" [route: R1]", "").replace("gap WG-1", "later")
        (d / "bad.md").write_text(bad, encoding="utf-8")
        e = check_file(d / "bad.md", table_rows, {"ws.go", "view.x"})
        assert any("no `[route" in x for x in e) and any("named by no stated" in x for x in e) and any("neither" in x for x in e), e
        unrouted = good.replace("`ws.go` | routed", "`ws.gone` | routed")
        (d / "u.md").write_text(unrouted, encoding="utf-8")
        e = check_file(d / "u.md", table_rows, {"ws.go", "view.x"})
        assert any("defined by no block" in x for x in e), e
        del ROOT_
    finally:
        for f in d.iterdir():
            f.unlink()
        d.rmdir()
    print("interactions: selftest ok")
    return 0


def main() -> int:
    if "--selftest" in sys.argv[1:]:
        return selftest()
    errs = check()
    for e in errs:
        print("  " + e)
    print("interactions: " + ("ok" if not errs else f"FAILED ({len(errs)})"))
    return 1 if errs else 0


if __name__ == "__main__":
    sys.exit(main())
