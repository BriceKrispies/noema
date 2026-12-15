"""Derived-consistency checks of the Eidovra specification (review WG-6849).

Each check removes a class of drift by making a restated fact derive from, or be validated against, the one definition.

    counts       a count written as prose is a marker followed by the literal, `<!--n:KIND:SUBJECT-->N`, and the literal
                 must equal the number derived from the definitions (S-1). `python tools/specval.py --fix-counts`
                 rewrites the literals from the definitions.
    destructive  a command classified destructive carries the guard of architecture/derived-content.md section 6.7 (S-2).
    ui payloads  a UI control row that names a command payload field uses a field of that command's payload (S-5).
"""
from __future__ import annotations

import re
from pathlib import Path

# ---------------------------------------------------------------------------------------------
# S-1: derived counts
# ---------------------------------------------------------------------------------------------

WORDS = "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty".split()
WORDS_NUM = {w: i for i, w in enumerate(WORDS)}
WORDS_NUM.update({f"twenty-{w}": 20 + i for i, w in enumerate(WORDS[1:10], 1)})
NUM_WORDS = {v: k for k, v in WORDS_NUM.items()}
MARK = re.compile(r"<!--n:(variants|fields|defs):([A-Za-z0-9_:.@/!\-]+)-->(\d+|" + "|".join(sorted(WORDS_NUM, key=len, reverse=True)) + r")\b")


def _value(lit):
    return int(lit) if lit.isdigit() else WORDS_NUM[lit]


def _balanced(code: str, i: int):
    depth = 0
    for j in range(i, len(code)):
        c = code[j]
        if c in "({[":
            depth += 1
        elif c in ")}]":
            depth -= 1
            if depth == 0:
                return code[i + 1:j], j + 1
    return code[i + 1:], len(code)


def _split_top(inner: str):
    out, depth, cur = [], 0, []
    i = 0
    while i < len(inner):
        c = inner[i]
        if c == "-" and inner[i:i + 2] == "->":
            cur.append("->")
            i += 2
            continue
        if c in "([{<":
            depth += 1
        elif c in ")]}>":
            depth -= 1
        if c == "," and depth == 0:
            out.append("".join(cur))
            cur = []
        else:
            cur.append(c)
        i += 1
    if "".join(cur).strip():
        out.append("".join(cur))
    return out


def _items(piece_list):
    out = []
    for p in piece_list:
        p = re.sub(r"^\s*(?:#\[[^\]]*\]\s*)+", "", p).strip()
        if p:
            out.append(p)
    return out


FIELD_NAMES: dict = {}


def collect_rust_items(spec: Path, generated):
    """{(name, path): (kind, count of variants or fields)} for every struct and enum in a rust block."""
    found = {}
    for p in sorted(spec.rglob("*.md")):
        r = p.relative_to(spec).as_posix()
        if r in generated or r.startswith("reviews/"):
            continue
        text = p.read_text(encoding="utf-8")
        if "```rust" not in text:
            continue
        in_rust, buf = False, []
        for raw in text.splitlines():
            s = raw.strip()
            if s.startswith("```"):
                if in_rust:
                    code = "\n".join(re.sub(r"//.*$", "", ln) for ln in buf)
                    for m in re.finditer(r"\b(enum|struct)\s+([A-Za-z_]\w*)\b[^;{(]*", code):
                        k = m.end()
                        while k < len(code) and code[k].isspace():
                            k += 1
                        if k < len(code) and code[k] == "{":
                            inner, _ = _balanced(code, k)
                            parts = _items(_split_top(inner))
                            found[(m.group(2), r)] = (m.group(1), len(parts))
                            if m.group(1) == "struct":
                                names = {re.match(r"(?:pub\s+)?([a-z_]\w*)\s*:", x).group(1) for x in parts
                                         if re.match(r"(?:pub\s+)?([a-z_]\w*)\s*:", x)}
                                FIELD_NAMES.setdefault(m.group(2), set()).update(names)
                    buf = []
                    in_rust = False
                elif s[3:].strip() == "rust":
                    in_rust = True
                continue
            if in_rust:
                buf.append(raw)
    return found


def derive_count(kind, subject, defs, items):
    """The number a count marker must state, or an error text."""
    if kind == "defs":
        prefix, _, excl = subject.partition("!")
        n = sum(1 for k in defs if (k == prefix or k.startswith(prefix + ".") or (prefix.endswith((":", ".")) and k.startswith(prefix)))
                and k != excl)
        return (n, None) if n else (None, f"no definition matches {subject}")
    name, _, path = subject.partition("@")
    want = "enum" if kind == "variants" else "struct"
    hits = [(k, v) for k, v in items.items() if k[0] == name and v[0] == want and (not path or k[1] == path)]
    if not hits:
        return None, f"no rust {want} named {name}" + (f" in {path}" if path else "")
    if len(hits) > 1:
        return None, f"{name} is declared in {len(hits)} code blocks ({', '.join(k[1] for k, _ in hits)}); name the file with @path"
    return hits[0][1][1], None


def check_counts(spec: Path, defs, generated, errors, fix=False):
    items = collect_rust_items(spec, generated)
    for p in sorted(spec.rglob("*.md")):
        r = p.relative_to(spec).as_posix()
        if r in generated or r.startswith("reviews/"):
            continue
        text = p.read_text(encoding="utf-8")
        if "<!--n:" not in text:
            continue
        changed = False
        out = []
        for i, raw in enumerate(text.split("\n"), 1):
            def sub(m):
                nonlocal changed
                n, err = derive_count(m.group(1), m.group(2), defs, items)
                if err:
                    errors.append(f"{r}:{i}: count marker {m.group(0)[:60]}: {err}")
                    return m.group(0)
                if _value(m.group(3)) != n:
                    if fix:
                        changed = True
                        lit = NUM_WORDS[n] if (not m.group(3).isdigit() and n in NUM_WORDS) else str(n)
                        return f"<!--n:{m.group(1)}:{m.group(2)}-->{lit}"
                    errors.append(f"{r}:{i}: stale count: the text says {m.group(3)} but {m.group(2)} gives {n} "
                                  f"({m.group(1)}); run specval --fix-counts")
                return m.group(0)
            out.append(MARK.sub(sub, raw))
        if changed:
            p.write_text("\n".join(out), encoding="utf-8")


# ---------------------------------------------------------------------------------------------
# S-2: the destructive-command guard (architecture/derived-content.md section 6.7)
# ---------------------------------------------------------------------------------------------

GUARD_ERR = "err:destructive.confirm_mismatch"
GUARD_ALT = {"cmd:bake.rebake": "err:bake.confirmation_required"}
BOOL_GUARD = re.compile(r"\bdestructive\s*:\s*bool\b|\bconfirm\s*:\s*(?:bool|u32)\b")


def destructive_rows(spec: Path):
    path = spec / "architecture" / "derived-content.md"
    if not path.exists():
        return None
    text = path.read_text(encoding="utf-8")
    a = text.find("### 6.7 ")
    if a < 0:
        return None
    b = text.find("\n## ", a)
    return re.findall(r"^\|\s*`(cmd:[a-z0-9_.]+)`\s*\|", text[a:b if b > 0 else len(text)], re.M)


def check_destructive(spec: Path, defs, errors):
    rows = destructive_rows(spec)
    if rows is None:
        return
    table = set(rows)
    for ident in rows:
        d = defs.get(ident)
        if not d:
            errors.append(f"architecture/derived-content.md: destructive table row {ident} names no command")
            continue
        d = d[0]
        pl, er, gd = d.fields.get("Payload", ""), d.fields.get("Errors", ""), d.fields.get("Guard", "")
        want = GUARD_ALT.get(ident, GUARD_ERR)
        if "confirm_lose" not in pl:
            errors.append(f"{d.path}:{d.line}: {ident} is destructive (derived-content.md 6.7) but its Payload has no confirm_lose")
        if want not in er:
            errors.append(f"{d.path}:{d.line}: {ident} is destructive (derived-content.md 6.7) but its Errors lack {want}")
        if "6.7" not in gd:
            errors.append(f"{d.path}:{d.line}: {ident} is destructive (derived-content.md 6.7) but has no Guard field naming section 6.7")
    for ident, ds in defs.items():
        if not ident.startswith("cmd:") or ident in table:
            continue
        d = ds[0]
        pl = d.fields.get("Payload", "")
        if "confirm_lose" in pl or BOOL_GUARD.search(pl):
            errors.append(f"{d.path}:{d.line}: {ident} carries a destructive guard in its Payload but is not a row of "
                          f"the table of derived-content.md 6.7 (one guard, one classification)")
        if "6.7" in d.fields.get("Guard", ""):
            errors.append(f"{d.path}:{d.line}: {ident} has a Guard field naming 6.7 but is not a row of that table")
    # a UI row that sends a classified command says how the guard is met (dry run, then confirm_lose)
    ok = re.compile(r"confirm_lose|dry run|dry-run|6\.7|count")
    for f in sorted((spec / "frontend").rglob("*.md")):
        if f.name in ("_interfaces.md", "panel-registry.md"):
            continue
        for n, line in enumerate(f.read_text(encoding="utf-8").split("\n"), 1):
            if line.startswith("|") and not ok.search(line):
                for c in re.findall(r"`(cmd:[a-z_.]+)", line):
                    if c in table:
                        errors.append(f"{f.relative_to(spec)}:{n}: UI row sends {c} (derived-content.md 6.7) without naming its dry run and confirm_lose")


# ---------------------------------------------------------------------------------------------
# S-5: UI rows reference the command registry signature
# ---------------------------------------------------------------------------------------------

UI_CALL = re.compile(r"cmd:([a-z][a-z0-9_]*(?:\.[a-z][a-z0-9_]*)+)`?\s*`?\{")
FIELD_ID = re.compile(r"(?<![\w.])([a-z_][a-z0-9_]*)\s*:(?!:)")
PATH_REF = re.compile(r"\b([A-Z][A-Za-z0-9]*)\.([a-z_][a-z0-9_]*)\b")


def check_ui_payloads(spec: Path, defs, generated, errors):
    """A `cmd:ID { field: value, ... }` written in a UI row names only fields of the command's Payload, and a
    `Type.field` value names a field of that struct. The row restates no argument shape of its own (S-5)."""
    if not FIELD_NAMES:
        collect_rust_items(spec, generated)
    for p in sorted(spec.rglob("*.md")):
        r = p.relative_to(spec).as_posix()
        if r in generated or r.startswith(("reviews/", "decisions/")):
            continue
        in_code = False
        for i, raw in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
            if raw.strip().startswith("```"):
                in_code = not in_code
                continue
            if in_code or "cmd:" not in raw:
                continue
            for m in UI_CALL.finditer(raw):
                d = defs.get("cmd:" + m.group(1))
                if not d:
                    continue
                inner, _ = _balanced(raw, m.end() - 1)
                have = set(FIELD_ID.findall(d[0].fields.get("Payload", "")))
                if not have:
                    continue
                for piece in _split_top(inner):
                    fm = re.match(r"\s*([a-z_][a-z0-9_]*)\s*(?::|$)", piece)
                    if fm and fm.group(1) not in have:
                        errors.append(f"{r}:{i}: UI payload of cmd:{m.group(1)} names field '{fm.group(1)}', which the Payload "
                                      f"of the command does not have (fields: {', '.join(sorted(have))}); reference the registry signature")
                    for tm in PATH_REF.finditer(piece):
                        if tm.group(1) in FIELD_NAMES and tm.group(2) not in FIELD_NAMES[tm.group(1)]:
                            errors.append(f"{r}:{i}: UI payload of cmd:{m.group(1)} names {tm.group(1)}.{tm.group(2)}, "
                                          f"which is not a field of that struct")


# ---------------------------------------------------------------------------------------------
# S-5: a command's Surfaces claim of a menu, control or toolbar element is answered by that element
# ---------------------------------------------------------------------------------------------

SURF_UI = re.compile(r"ui:(?:menu|control|toolbar|context)\.[a-z0-9_.]+")


def check_surface_backrefs(defs, refs, errors):
    """Each `ui:menu|control|toolbar|context` id in a command's Surfaces has a row or body that names the command, or
    the Surfaces text says the route is indirect (`(via ...)` or `(through ...)` right after the id)."""
    occ = {}
    for ident, path, line, _ctx in refs:
        occ.setdefault((path, line), set()).add(ident)
    uiocc, cmdocc = {}, {}
    for (path, line), ids in occ.items():
        for i in ids:
            if i.startswith("ui:"):
                uiocc.setdefault(i, set()).add((path, line))
            elif i.startswith("cmd:"):
                cmdocc.setdefault(i, set()).add((path, line))
    for u, ds in defs.items():
        if u.startswith("ui:"):
            for d in ds:
                uiocc.setdefault(u, set()).add((d.path, d.line))
    for ident, ds in defs.items():
        if not ident.startswith("cmd:"):
            continue
        d = ds[0]
        sf = d.fields.get("Surfaces", "")
        lo, hi = d.line, d.line + len(d.body) + 2
        for m in SURF_UI.finditer(sf):
            u = m.group(0)
            if u not in defs:
                continue
            if re.match(r"`?\s*\((?:via|through)\b", sf[m.end():m.end() + 12]):
                continue
            ok = any(not (pl[0] == d.path and lo <= pl[1] <= hi) and pl in cmdocc.get(ident, ())
                     for pl in uiocc.get(u, ()))
            if not ok:
                ok = any(ident in b for ud in defs[u] for b in ud.body)
            if not ok:
                errors.append(f"{d.path}:{d.line}: {ident} lists {u} in Surfaces but that element never names the command; "
                              f"name it in the element's row, or write `{u} (via ...)` for an indirect route")


# ---------------------------------------------------------------------------------------------
# self test: python tools/specval_checks.py --selftest
# ---------------------------------------------------------------------------------------------

def _selftest():
    import tempfile
    from types import SimpleNamespace as N

    def d(ident, **fields):
        return [N(ident=ident, path="x.md", line=1, body=[], fields=fields)]

    with tempfile.TemporaryDirectory() as t:
        spec = Path(t)
        (spec / "a.md").write_text("```rust\npub enum Kind { A, B, C }\n```\nThree kinds: <!--n:variants:Kind-->3.\n", encoding="utf-8")
        errs = []
        check_counts(spec, {}, set(), errs)
        assert not errs, errs
        (spec / "a.md").write_text("```rust\npub enum Kind { A, B, C }\n```\nFour kinds: <!--n:variants:Kind-->4.\n", encoding="utf-8")
        errs = []
        check_counts(spec, {}, set(), errs)
        assert len(errs) == 1 and "stale count" in errs[0], errs
        errs = []
        check_counts(spec, {}, set(), errs, fix=True)
        assert (spec / "a.md").read_text(encoding="utf-8").endswith("<!--n:variants:Kind-->3.\n")
        (spec / "architecture").mkdir()
        (spec / "architecture" / "derived-content.md").write_text(
            "### 6.7 Guard\n\n| Command | When | What |\n|---|---|---|\n| `cmd:x.del` | always | y |\n\n## 7. Next\n", encoding="utf-8")
        good = {"cmd:x.del": d("cmd:x.del", Payload="`{ confirm_lose: u32 }`", Errors="err:destructive.confirm_mismatch", Guard="6.7")}
        errs = []
        check_destructive(spec, good, errs)
        assert not errs, errs
        bad = {"cmd:x.del": d("cmd:x.del", Payload="`{ id }`", Errors="", Guard=""),
               "cmd:x.other": d("cmd:x.other", Payload="`{ destructive: bool }`", Errors="", Guard="")}
        errs = []
        check_destructive(spec, bad, errs)
        assert len(errs) == 4, errs
    defs = {"cmd:p.set": d("cmd:p.set", Payload="`{ change: Change }`")}
    with tempfile.TemporaryDirectory() as t:
        spec = Path(t)
        (spec / "u.md").write_text("| row | `cmd:p.set { key: a }` |\n| row | `cmd:p.set { change: X }` |\n", encoding="utf-8")
        errs = []
        check_ui_payloads(spec, defs, set(), errs)
        assert len(errs) == 1 and "'key'" in errs[0], errs
    print("specval_checks selftest ok")


if __name__ == "__main__":
    import sys
    if "--selftest" in sys.argv:
        _selftest()
