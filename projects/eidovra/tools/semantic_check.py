#!/usr/bin/env python3
"""The semantic check of the pixel-edit reference look (WG-6898).

The owner's visual target `spec/frontend/mockups/reference/pixel-edit-top-left.png` has a semantic inventory, kept as data in
`pixel-edit-top-left.yaml` next to it.  This tool fails unless every element of the inventory exists with its role, label,
icon, group and order, in two places:

  (a) the view definitions as Noema holds them.  Either the translation of the specification (`--nl DIR`, the `.nl` files that
      `translate.py roots-check --out DIR` or `translate.py check --out DIR` keeps) or the Noema store itself, queried through
      Noema's own tool (`--db DB --noema noema-lang.exe`, which runs `noema-lang show --db DB --prefix P` for the prefixes of the
      view definitions).  An element must have the node constructor of its role in the definitions, and every string the
      element names (label, text, icon, group) must occur in them as a string literal.  Wired into `tools/landing.py`.
  (b) a running application's view dump (`noema-app record --view-dump FILE`, `--dump FILE`).  An element must be a node of
      its role whose label or text, icon and enclosing group are the inventory's, and the elements of one group must appear in
      the order of the inventory.  Wired into `tools/layout_check.py`, which dumps every frame it checks.

    python tools/semantic_check.py --nl DIR            # the translation of the specification
    python tools/semantic_check.py --spec              # the specification's own definitions (landing --fast)
    python tools/semantic_check.py --db DB --noema EXE
    python tools/semantic_check.py --dump FILE [--when wide,sprite,pencil]
    python tools/semantic_check.py --selftest

`--when` lists the states the dump was taken in (the inventory's `when` field); the default is all of them.
Exit status 0 when every element passes.
"""
from __future__ import annotations

import argparse
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
INVENTORY = ROOT / "spec" / "frontend" / "mockups" / "reference" / "pixel-edit-top-left.yaml"
CTOR = {"text": "Text", "face_button": "FaceButton", "cell_button": "CellButton", "dropdown": "Dropdown", "spin": "Spin", "slider": "Slider", "checkbox": "Checkbox",
        "tab": "TabItem", "image": "Image", "panel": "Panel", "glyph_icon": "GlyphIcon", "canvas": "Canvas", "surface": "Surface", "menubar": "MenuBar"}
STORE_PREFIXES = ["view.", "ws.pixel_edit.", "preset.pixel_edit.", "ds.glyph.", "ds.ui_glyph.", "menu.title"]


def load_inventory(path: Path) -> list[dict]:
    """The inventory: a list of mappings of scalar values (the YAML subset the file uses: `- key: value`, 2-space continuation)."""
    items: list[dict] = []
    for ln in path.read_text(encoding="utf-8").splitlines():
        if not ln.strip() or ln.lstrip().startswith("#"):
            continue
        m = re.match(r"^(- |  )([a-z_]+):\s*(.*)$", ln)
        if not m:
            raise SystemExit(f"{path.name}: cannot read the line: {ln}")
        v = m.group(3).strip()
        if len(v) >= 2 and v[0] == v[-1] == "'":
            v = v[1:-1].replace("''", "'")
        if m.group(1) == "- ":
            items.append({})
        items[-1][m.group(2)] = v
    for e in items:
        for k in ("id", "role", "section"):
            if k not in e:
                raise SystemExit(f"{path.name}: an element has no `{k}`: {e}")
    ids = [e["id"] for e in items]
    if len(set(ids)) != len(ids):
        raise SystemExit(f"{path.name}: repeated element id")
    return items


def wanted(e: dict, when: set[str] | None) -> bool:
    return e.get("when") is None or when is None or e["when"] in when


# ---- (a) the view definitions -------------------------------------------------------------------------------------------

def definitions_text(args) -> str:
    if args.spec:   # the `noema` blocks of the specification text: the quick form that `landing.py --fast` uses
        return "\n".join(m for f in sorted((ROOT / "spec").rglob("*.md"))
                         for m in re.findall(r"```noema[^\n]*\n(.*?)```", f.read_text(encoding="utf-8"), re.S))
    if args.nl:
        return "\n".join(p.read_text(encoding="utf-8", errors="replace") for p in sorted(Path(args.nl).rglob("*.nl")))
    out = []
    for pre in STORE_PREFIXES:
        p = subprocess.run([args.noema, "show", "--db", args.db, "--prefix", pre], capture_output=True, text=True, encoding="utf-8", errors="replace")
        if p.returncode != 0:
            raise SystemExit(f"noema-lang show --prefix {pre} failed: {(p.stdout + p.stderr)[-400:]}")
        out.append(p.stdout)
    return "\n".join(out)


def literal_in(text: str, s: str) -> bool:
    esc = "".join(c if ord(c) < 128 else f"\\u{{{ord(c):x}}}" for c in s)
    return any(f'"{x}"' in text for x in {s, esc, esc.upper()}) or any(f"'{x}'" in text for x in {s})


def check_definitions(inv: list[dict], text: str, when) -> list[str]:
    errs = []
    for e in inv:
        if not wanted(e, when):
            continue
        ctor = CTOR.get(e["role"])
        if ctor is None:
            errs.append(f"{e['id']}: unknown role {e['role']}")
            continue
        if not re.search(r"(?<![\w.])(?:std\.ui\.)?'?" + ctor + r"'?\b", text):
            errs.append(f"{e['id']}: no `{ctor}` node in the view definitions")
        for k in ("label", "text", "icon"):
            v = e.get(k)
            if k == "icon" and v and v.startswith("ui:tool."):   # built as "ui:tool." + the serial name of the tool
                if not (literal_in(text, "ui:tool.") and literal_in(text, v[len("ui:tool."):])):
                    errs.append(f"{e['id']}: the tool name \"{v}\" is built by no view definition")
                continue
            if v and v != "-" and not literal_in(text, v):
                errs.append(f"{e['id']}: the string \"{v}\" ({k}) is in no view definition")
        g = e.get("group")
        if g and g != "-":
            for part in g.split("/"):
                if not literal_in(text, part):
                    errs.append(f"{e['id']}: the group \"{part}\" is in no view definition")
    return errs


# ---- (b) a running application's view dump -------------------------------------------------------------------------------

def unescape(s: str) -> str:
    s = re.sub(r"\\u\{([0-9a-fA-F]+)\}", lambda m: chr(int(m.group(1), 16)), s)
    return s.replace("\\'", "'").replace('\\"', '"').replace("\\\\", "\\")


def parse_dump(path: Path) -> list[dict]:
    rows = []
    for i, ln in enumerate(path.read_text(encoding="utf-8").splitlines()):
        if not ln.strip() or ln.startswith("pointer"):
            continue
        parts = ln.strip().split("\t")
        if len(parts) < 3:
            continue
        head = parts[0].split(None, 7)
        if len(head) < 7:
            continue
        # the host writes the text with Rust's escape_default: a tab inside it is the two characters \t, and a non-ASCII
        # character is \u{hex}; the real tabs only separate text, icon and group
        fields = [unescape(f) for f in (head[7] if len(head) > 7 else "").split("\\t")]
        label = fields[0]
        extra = fields[1:]
        rows.append({"line": i, "kind": head[0], "id": head[1], "flags": head[6], "label": label, "extra": extra,
                     "icon": parts[-2], "group": parts[-1], "text": extra[0] if extra else label})
    return rows


def match(e: dict, r: dict) -> bool:
    if r["kind"] != e["role"]:
        return False
    if "label" in e and r["label"].lower() != e["label"].lower():
        return False
    if "label_re" in e and not re.fullmatch(e["label_re"], r["label"], re.I):
        return False
    shown = r["text"] if e["role"] in ("face_button", "cell_button", "tab", "dropdown", "checkbox") else r["label"]
    if "text" in e and shown.lower() != e["text"].lower():
        return False
    if "text_re" in e and not re.fullmatch(e["text_re"], shown):
        return False
    if "text" in e and e["role"] == "text" and r["label"].lower() != e["text"].lower():
        return False
    if "icon" in e and r["icon"] != e["icon"]:
        return False
    if "icon_re" in e and not re.fullmatch(e["icon_re"], r["icon"]):
        return False
    if "group" in e and not (r["group"] == e["group"] or r["group"].endswith("/" + e["group"]) or e["group"] in r["group"].split("/")):
        return False
    return True


def decode(s: str) -> str:
    """The dump writes text with Rust's `escape_default`: undo `\\u{..}`, `\\\\`, `\\"`."""
    s = re.sub(r"\\u\{([0-9a-f]+)\}", lambda m: chr(int(m.group(1), 16)), s)
    return s.replace('\\"', '"').replace("\\\\", "\\")


def check_dump(inv: list[dict], rows: list[dict], when) -> list[str]:
    for r in rows:
        r["label"], r["text"] = decode(r["label"]), decode(r["text"])
    errs, seen = [], {}
    for e in inv:
        if not wanted(e, when):
            continue
        hits = [r for r in rows if match(e, r)]
        if not hits:
            near = [r for r in rows if r["kind"] == e["role"]][:3]
            errs.append(f"{e['id']}: no `{e['role']}` node with label {e.get('label') or e.get('label_re') or e.get('text') or e.get('text_re')!r}, "
                        f"icon {e.get('icon') or e.get('icon_re') or '(any)'}, group {e.get('group')!r}"
                        + (f"; nearest {[(r['label'], r['icon'], r['group']) for r in near]}" if near else ""))
            continue
        if "enabled" in e:
            want = e["enabled"] == "true"
            if not any(("e" in r["flags"]) == want for r in hits):
                errs.append(f"{e['id']}: enabled should be {e['enabled']} (flags {hits[0]['flags']})")
        seen.setdefault(e.get("group", "-"), []).append((e["id"], hits[0]["line"]))
    for g, items in seen.items():
        for (a, la), (b, lb) in zip(items, items[1:]):
            if la >= lb and not (g == "-" and a.startswith("tool_") != b.startswith("tool_")):
                errs.append(f"order in group {g!r}: {a} (line {la}) must come before {b} (line {lb})")
    return errs


def selftest() -> int:
    inv = [{"id": "a", "role": "face_button", "section": "x", "label": "Zoom in", "icon": "ui:glyph.plus", "group": "Viewport toolbar"},
           {"id": "b", "role": "slider", "section": "x", "label": "Zoom level", "group": "Viewport toolbar"}]
    ok = ["face_button 61004 1 2 28 24 e Zoom in\\tZoom in\tui:glyph.plus\tViewport toolbar", "slider 61003 1 2 28 24 e Zoom level\\t5 0 67\t-\tViewport toolbar"]
    tmp = Path(__import__("tempfile").mkdtemp()) / "d.txt"
    tmp.write_text("\n".join(ok) + "\n", encoding="utf-8")
    assert check_dump(inv, parse_dump(tmp), None) == [], "the dump is in the inventory's order"
    tmp.write_text("\n".join(ok[::-1]) + "\n", encoding="utf-8")
    errs = check_dump(inv, parse_dump(tmp), None)
    assert errs and "order" in errs[0], errs
    tmp.write_text(ok[0].replace("plus", "minus") + "\n", encoding="utf-8")
    errs = check_dump(inv, parse_dump(tmp), None)
    assert len(errs) == 2 and "no `face_button` node" in errs[0], errs
    assert literal_in('lit(str("Zoom in"))', "Zoom in") and not literal_in('lit(str("Zoom"))', "Zoom in")
    assert literal_in('"\\u{2022}"', "\u2022")
    # an item of a list-valued node (a TabItem of a TabStrip) is a record type: the translation writes it `con(std.ui.TabItem, ..)`
    tab = [{"id": "t", "role": "tab", "section": "x", "label": "Palettes"}]
    assert check_definitions(tab, "con(std.ui.TabItem, [], 'Mk', []) \"Palettes\"", None) == [], "a record of std.ui is found by its qualified name"
    assert check_definitions(tab, "TabItem(At(Name(\"tab\")), \"Palettes\")", None) == [], "and by its plain name in the specification text"
    assert check_definitions(tab, "view.tab_item(K)", None) != [], "a definition name that only contains the word is not the node"
    print("semantic_check: selftest ok")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--inventory", default=str(INVENTORY))
    ap.add_argument("--nl")
    ap.add_argument("--spec", action="store_true")
    ap.add_argument("--db")
    ap.add_argument("--noema")
    ap.add_argument("--dump")
    ap.add_argument("--when", default=None)
    ap.add_argument("--selftest", action="store_true")
    a = ap.parse_args()
    if a.selftest:
        return selftest()
    inv = load_inventory(Path(a.inventory))
    when = set(a.when.split(",")) if a.when else None
    errs: list[str] = []
    if a.dump:
        errs += [f"dump: {m}" for m in check_dump(inv, parse_dump(Path(a.dump)), when)]
    elif a.nl or a.db or a.spec:
        if a.db and not a.noema:
            raise SystemExit("--db needs --noema")
        errs += [f"definitions: {m}" for m in check_definitions(inv, definitions_text(a), when)]
    else:
        raise SystemExit("give --nl DIR, --db DB --noema EXE, --dump FILE or --selftest")
    for m in errs:
        print("  " + m)
    print(f"semantic_check: {'FAILED (%d)' % len(errs) if errs else 'ok'} ({len(inv)} inventory elements)")
    return 1 if errs else 0


if __name__ == "__main__":
    sys.exit(main())
