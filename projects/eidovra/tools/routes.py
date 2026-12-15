#!/usr/bin/env python3
"""Route totality of the view (WG-6872): every interactive node id has a route.

    python tools/routes.py --check          # the view definitions of the specification against the route table
    python tools/routes.py --dump FILE...   # view dumps of the running application against the route table
    python tools/routes.py --selftest

The route table is section 2.2a of `spec/architecture/runtime.md`: one row per id expression of the view, with the ids it takes,
the node, the kind of its route (`command`, `ui-state`, `disabled`, `no-op`, `menu`) and the route.

`--check` reads every `noema` block of the specification and finds the interactive nodes the view can emit: a `Button`,
`IconButton`, `GlyphButton`, `Field`, `Number`, `Canvas` or menu `Entry` whose first argument is not a bare variable (those are
patterns), and the calls of the helpers that build a button from an id argument (`HELPERS`).  It fails when
  - the id expression of a node is in no row (a literal id matches the rows written `#` whose range holds it);
  - a `command` or `ui-state` row names a definition (`ws.`, `app.`, `menu.`, `view.` followed by a dotted name) that no block defines;
  - a row has no known kind, or a range that is not `lo..hi`;
  - an id `menu.route` routes is no menu entry;
  - a row (other than `menu`) is produced by no node of the view definitions (WG-6947).
It prints the counts of menu entries routed and not routed (the not routed ones are the documented no-op of the menu section 7).

`--dump` reads dumps of `noema-app record --view-dump` (one node per line: `KIND ID X Y W H FLAGS TEXT`, flags `e` enabled, `s` selected)
and fails when an id is in no row, or when any interactive node is dumped enabled although its row is `disabled` or `no-op`
(a clickable element without a route, WG-6947).  The dumps of a run at
each window size and state are the evidence of the whole view; `--check` is the evidence of the definitions.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SPEC = ROOT / "spec"
TABLE_FILE = SPEC / "architecture" / "runtime.md"
KINDS = {"command", "ui-state", "disabled", "no-op", "menu"}
NODE_CTORS = ("Button", "IconButton", "GlyphButton", "Field", "Number", "Canvas", "Entry", "FaceButton", "CellButton", "Dropdown", "Checkbox", "Spin", "Slider", "Tab", "TabItem", "Region", "Surface")
# helper -> index of the id argument
HELPERS = {"view.modal_button": 3, "view.timeline_button": 1, "view.timeline_cell_button": 1, "view.timeline_more_entry": 1, "view.toolbar_more": 0}
DEF_PREFIXES = ("ws.", "app.", "menu.", "view.")


def blocks(text: str):
    for m in re.finditer(r"```noema[^\n]*\n(.*?)```", text, re.S):
        yield m.group(1)


def split_args(s: str, start: int):
    """Top-level arguments of the call whose `(` is at s[start-1]; returns (args, end)."""
    depth, args, cur, i = 1, [], [], start
    in_str = False
    while i < len(s):
        c = s[i]
        if in_str:
            cur.append(c)
            if c == "\\":
                i += 1
                cur.append(s[i])
            elif c == '"':
                in_str = False
        elif c == '"':
            in_str = True
            cur.append(c)
        elif c in "([":
            depth += 1
            cur.append(c)
        elif c in ")]":
            depth -= 1
            if depth == 0:
                args.append("".join(cur).strip())
                return args, i
            cur.append(c)
        elif c == "," and depth == 1:
            args.append("".join(cur).strip())
            cur = []
        else:
            cur.append(c)
        i += 1
    return args, i


def norm(e: str) -> str:
    return re.sub(r"\s+", " ", e).strip()


def id_of(first: str) -> str:
    """The routing id of a node's first argument: the fourth field of its `At(name, key, role, id)` (WG-6968), else the argument itself."""
    if first.startswith("At("):
        args, _ = split_args(first, 3)
        if len(args) == 4:
            return norm(args[3])
    return first


def sites(spec_files):
    """(file, expression) of every interactive node id the definitions can emit."""
    out = []
    ctor = re.compile(r"(?<![\w.])(" + "|".join(NODE_CTORS) + r")\(")
    helper = re.compile(r"(?<![\w.])(" + "|".join(re.escape(h) for h in HELPERS) + r")\(")
    for f in spec_files:
        text = f.read_text(encoding="utf-8")
        for b in blocks(text):
            for m in ctor.finditer(b):
                args, _ = split_args(b, m.end())
                need = 7 if m.group(1) == "Entry" else 6
                if len(args) < need:
                    continue  # a value built with the same name (Number(N), Field(Name)), not a node
                first = id_of(norm(args[0]))
                if re.fullmatch(r"[A-Z]\w*|_", first):
                    continue  # a pattern or a helper parameter
                out.append((f, first))
            for m in helper.finditer(b):
                args, _ = split_args(b, m.end())
                i = HELPERS[m.group(1)]
                if len(args) <= i:
                    continue
                first = id_of(norm(args[i]))
                if re.fullmatch(r"[A-Z]\w*|_", first):
                    continue
                out.append((f, first))
    return out


def table(text: str):
    """Rows of the route table: (exprs, lo, hi, node, kind, route)."""
    m = re.search(r"^### 2\.2a .*?$(.*?)^## 3\.", text, re.S | re.M)
    if not m:
        raise SystemExit("routes: no section 2.2a in " + str(TABLE_FILE))
    rows = []
    for ln in m.group(1).splitlines():
        if not ln.startswith("|") or ln.startswith("|---") or ln.startswith("| Id expression"):
            continue
        c = [x.strip() for x in ln.strip().strip("|").split("|")]
        if len(c) != 5:
            raise SystemExit(f"routes: a table row has {len(c)} cells, not 5: {ln[:80]}")
        exprs = [e.strip().strip("`") for e in re.findall(r"`[^`]*`", c[0])]
        mm = re.fullmatch(r"(\d+)\.\.(\d+)", c[1])
        rows.append((exprs, int(mm.group(1)) if mm else None, int(mm.group(2)) if mm else None, c[2], c[3], c[4], ln))
    return rows


def all_defs(spec_files):
    defs = set()
    for f in spec_files:
        for b in blocks(f.read_text(encoding="utf-8")):
            defs.update(re.findall(r"^def ([\w.:]+) ::", b, re.M))
    return defs


def covers(rows, expr):
    n = int(expr) if re.fullmatch(r"\d+", expr) else None
    out = []
    for r in rows:
        exprs, lo, hi = r[0], r[1], r[2]
        if n is not None:
            if "#" in exprs and lo is not None and lo <= n <= hi:
                out.append(r)
        elif expr in exprs:
            out.append(r)
    return out


def check(spec_files, table_text) -> list[str]:
    errs = []
    rows = table(table_text)
    defs = all_defs(spec_files)
    for r in rows:
        exprs, lo, hi, node, kind, route, ln = r
        if kind not in KINDS:
            errs.append(f"row with unknown kind '{kind}': {ln[:90]}")
        if lo is None or hi is None or lo > hi:
            errs.append(f"row with no lo..hi range: {ln[:90]}")
        if not exprs:
            errs.append(f"row with no id expression: {ln[:90]}")
        if kind in ("command", "ui-state"):
            names = [t for t in re.findall(r"`([^`]+)`", route) if t.startswith(DEF_PREFIXES) and not t.startswith("cmd:")]
            names = [re.sub(r"\(.*", "", t) for t in names]
            if not names:
                errs.append(f"{kind} row names no definition in its route: {ln[:90]}")
            for t in names:
                if t not in defs:
                    errs.append(f"route '{t}' of row '{exprs}' is defined by no block")
        if kind in ("disabled", "no-op") and len(route) < 12:
            errs.append(f"{kind} row gives no reason: {ln[:90]}")
    seen = {}
    for f, e in sites(spec_files):
        seen.setdefault(e, f)
        if not covers(rows, e):
            errs.append(f"id expression `{e}` in {f.relative_to(ROOT)} is in no row of the route table (spec/architecture/runtime.md section 2.2a)")
    # the other way (WG-6947): every row is produced by some node of the view, so a route cannot outlive its control or
    # be written for a control the view never draws (the layer rows were described as clickable and drawn as a plain
    # Panel with no id: a route row with no node is that defect seen from the table)
    produced = set()
    for e in seen:
        for r in covers(rows, e):
            produced.add(r[6])
    for r in rows:
        if r[6] not in produced and r[4] != "menu":
            errs.append(f"route row {r[0]} {r[1]}..{r[2]} ({r[3]}) is produced by no node of the view definitions")
    # menu.route ids must be entries
    entry_ids = set()
    for f in spec_files:
        for b in blocks(f.read_text(encoding="utf-8")):
            for m in re.finditer(r"(?<![\w.])Entry\(At\(Name\(\"[a-z0-9-]+\"\), NoKey\(\), \w+\(\), (\d+)\),", b):
                entry_ids.add(int(m.group(1)))
    routed = set()
    for f in spec_files:
        for b in blocks(f.read_text(encoding="utf-8")):
            if "def menu.route ::" in b:
                routed.update(int(x) for x in re.findall(r"Id == (\d+) ->", b))
    for i in sorted(routed - entry_ids):
        errs.append(f"menu.route routes id {i}, which is no menu entry")
    print(f"routes: {len(rows)} rows, {len(seen)} distinct id expressions in the view definitions; "
          f"menu entries {len(entry_ids)}: {len(routed & entry_ids)} routed by menu.route, {len(entry_ids - routed)} the documented no-op")
    return errs


DUMP = re.compile(r"^\s*(button|glyph_button|icon_button|face_button|cell_button|tab|dropdown|checkbox|spin|slider|region|field|number|canvas)\s+(\d+)\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)\s+(\S+)")


def check_dump(path: Path, rows) -> list[str]:
    errs, n = [], 0
    for ln in path.read_text(encoding="utf-8").splitlines():
        m = DUMP.match(ln)
        if not m:
            continue
        kind, i, flags = m.group(1), int(m.group(2)), m.group(7)
        n += 1
        hit = [r for r in rows if r[1] is not None and r[1] <= i <= r[2]]
        if not hit:
            errs.append(f"{path.name}: {kind} id {i} is in no row of the route table")
            continue
        # a clickable element that is drawn enabled must do something (WG-6947): a row that is `disabled` or `no-op`
        # is a control a person can press with nothing happening, so it is refused, whatever the node's kind
        enabled = "e" in flags or kind in ("field", "number", "canvas", "region") and "d" not in flags
        if enabled and all(r[4] in ("disabled", "no-op") for r in hit):
            errs.append(f"{path.name}: {kind} id {i} is dumped enabled, but its route is {hit[0][4]}: "
                        f"a clickable element with no route (draw it disabled, or route it)")
    print(f"routes: {path.name}: {n} interactive nodes")
    return errs


def selftest() -> int:
    fixture = ("### 2.2a x\n\n| Id expression | Ids | Node | Kind | Route |\n|---|---|---|---|---|\n"
               "| `#` | 5..9 | Button | command | `app.go` |\n| `5 + K` | 5..9 | Button | disabled | no reason given here |\n\n## 3. next\n")
    rows = table(fixture)
    assert covers(rows, "7") and not covers(rows, "10") and covers(rows, "5 + K") and not covers(rows, "6 + K")
    sample = 'x := Button(12, Rect(0, 0, 1, 1), view.label("a"), Text("", 1.0, Proportional(), c), true, false, "", ""). y := Number(N). z := Field(Id, R, L, V, T, H).'
    ctor = re.compile(r"(?<![\w.])(Button)\(")
    found = []
    for m in ctor.finditer(sample):
        args, _ = split_args(sample, m.end())
        found.append(len(args))
    assert found == [8], found
    import tempfile
    d = Path(tempfile.mkdtemp())
    (d / "v.txt").write_text("region 30 0 0 10 10 e row\nbutton 5 0 0 24 24 e go\n", encoding="utf-8")
    extra = table("### 2.2a x\n\n| Id expression | Ids | Node | Kind | Route |\n|---|---|---|---|---|\n"
                  "| `#` | 30..30 | Region | no-op | a row that selects nothing yet |\n\n## 3. next\n")
    errs = check_dump(d / "v.txt", rows + extra)
    assert any("region id 30" in e and "no route" in e for e in errs) and not any("id 5 " in e for e in errs), errs
    hit = DUMP.match("  glyph_button 100 12 20 24 24 e select")
    assert hit and hit.group(2) == "100" and hit.group(7) == "e"
    print("routes: selftest ok")
    return 0


def main() -> int:
    a = sys.argv[1:]
    if "--selftest" in a:
        return selftest()
    files = sorted(SPEC.rglob("*.md"))
    text = TABLE_FILE.read_text(encoding="utf-8")
    if "--dump" in a:
        rows = table(text)
        errs = []
        for p in a[a.index("--dump") + 1:]:
            errs += check_dump(Path(p), rows)
    else:
        errs = check(files, text)
        if selftest():
            return 1
    for e in errs:
        print("  " + e)
    print("routes: " + ("ok" if not errs else f"FAILED ({len(errs)})"))
    return 1 if errs else 0


if __name__ == "__main__":
    sys.exit(main())
