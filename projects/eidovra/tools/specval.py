#!/usr/bin/env python3
"""Validate the Eidovra specification and regenerate its registries.

Rules: spec/traceability/identifiers.md. The rules of REQ-VER-023 (AC-VER-023.1 to AC-VER-023.5) are
specified in spec/verification/traceability.md and their negative fixtures in
spec/verification/validator-fixtures.md.

    python tools/specval.py                    validate and regenerate generated files
    python tools/specval.py --check            validate only; exit 1 on any error
    python tools/specval.py --area RIG         restrict the error listing to one area code
    python tools/specval.py --spec-root DIR    validate the specification tree at DIR instead of spec/
    python tools/specval.py --registry-out F   also write the registry JSON to F (with --check)
    python tools/specval.py --fixtures [DIR]   run every fixture tree under DIR (default
                                               tools/fixtures/specval) and compare with expected.txt
    python tools/specval.py --build-fixtures   write the fixture trees and their manifest (tools/specval_fixtures.py)
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
import sys
from collections import defaultdict
from pathlib import Path

import yaml

sys.path.insert(0, str(Path(__file__).resolve().parent))
import noema_forms  # ADR-1116: the mechanical forms
import specval_checks  # review WG-6849: derived counts, destructive guards, UI payloads
import criterion_rules  # AC-VER-023.6: anti-tautology and harness rules of the formal criteria (WG-6982)

ROOT = Path(__file__).resolve().parent.parent
SPEC = ROOT / "spec"
FIXTURES = ROOT / "tools" / "fixtures" / "specval"
CRITERION_LINE = ""

AREAS = {
    "PRD": "requirements/", "ARCH": "architecture/", "DOM": "domain/", "DATA": "data-model/",
    "SYN": "synthesis/", "GRM": "synthesis/grammars/", "GEO": "geometry/", "RAS": "raster/",
    "REN": "rendering/", "ART": "rendering/art-direction/", "ASE": "editor/pixel-editor/",
    "EDIT": "editor/non-destructive/", "RIG": "rigging/", "PHY": "physics/", "ANI": "animation/",
    "ENV": "environments/", "EXP": "export/", "MCP": "mcp/", "AUTO": "automation/",
    "PER": "persistence/", "PLAT": "platforms/", "UI": "frontend/", "DS": "frontend/design-system/",
    "SEC": "security/", "PERF": "performance/", "VER": "verification/",
    "SCN": "reference-scenarios/", "IMPL": "implementation/",
    "COL": "collaboration/", "SVC": "service/",  # WG-6871, ADR-1600
}
AREA_ALT = "|".join(sorted(AREAS, key=len, reverse=True))

NUM_ID = re.compile(
    rf"\b(?:(?P<k>REQ|INV|TEST)-(?P<a>{AREA_ALT})-(?P<n>\d{{3,}})"
    rf"|AC-(?P<aa>{AREA_ALT})-(?P<an>\d{{3,}})\.(?P<asub>\d+)"
    rf"|ADR-\d{{4}}|SCN-\d{{2}}|WP-\d{{2,}}"
    rf"|DEF-(?:{AREA_ALT})-R\d+-\d{{3,}})\b"
)
SEG = r"[a-z][a-z0-9_]*"
NAMED_ID = re.compile(
    rf"(?<![A-Za-z0-9_])(?:(?:cmd|qry|err|ui|evt):{SEG}(?:\.{SEG})+"
    rf"|type:[A-Z][A-Za-z0-9]*|eff:[A-Z][A-Za-z0-9]*|term:[a-z0-9]+(?:-[a-z0-9]+)*)"
)
HEADING = re.compile(r"^(#{1,6})\s+(.*)$")
FIELD = re.compile(r"^\s*-\s+\*\*([A-Za-z ]+?):\*\*\s*(.*)$")
TABLE_DEF = re.compile(r"^\|\s*`((?:err|eff|ui|term|evt):[^`]+)`\s*\|(.*)$")
TERM_DEF = re.compile(r"^\s*-\s+\*\*(.+?)\*\*\s+\(`(term:[a-z0-9-]+)`\):\s*(.+)$")
FORBIDDEN = re.compile(
    r"\b(TBD|TODO|to be decided|to be determined|implementation[- ]defined|left to the implementer|"
    r"at the implementer's discretion|as appropriate)\b|\betc\.|\band so on\b",
    re.IGNORECASE,
)
METHODS = {
    "unit", "property", "exhaustive", "integration", "golden-image", "snapshot", "replay",
    "numerical", "round-trip", "fuzz", "conformance", "ui-interaction", "mcp-contract",
    "perf-regression", "static-analysis", "human-visual", "inspection",
}
CLASSES = {"exact", "approximate", "subjective"}
REQUIRED = {
    "REQ": ["Statement", "Priority"],
    "AC": ["Criterion", "Verification", "Class"],
    "INV": ["Statement", "Verification"],
    "TEST": ["Verifies", "Method"],
    "ADR": ["Status", "Context", "Decision", "Consequences"],
    "cmd": ["Satisfies", "Payload", "Result", "Errors", "Undo", "Surfaces"],
    "qry": ["Satisfies", "Parameters", "Result", "Errors"],
    "type": ["Owner"],
    "SCN": ["Actors", "Preconditions", "Steps", "Expected result"],
    "WP": ["Requirements", "Depends on", "Completion gate"],
}
GENERATED = {"decisions/README.md", "traceability/registry.json", "traceability/requirements-index.md",
             "traceability/commands.md", "reviews/deficiency-summary.md"}
SKIP_FORBIDDEN = {"traceability/identifiers.md", "traceability/mechanical-forms.md", "README.md", "requirements/source-brief.md"}
EXAMPLE_FILES = {"traceability/identifiers.md", "traceability/mechanical-forms.md", "glossary.md", "requirements/source-brief.md"}  # example ids, not references

FIX_COUNTS = False
T1, T2, T3, T4, T5 = (f"AC-VER-023.{n}" for n in range(1, 6))


def kind_of(ident: str) -> str:
    if ":" in ident:
        return ident.split(":", 1)[0]
    return ident.split("-", 1)[0]


def area_of(ident: str) -> str | None:
    m = NUM_ID.fullmatch(ident)
    if not m:
        return None
    if m.group("a"):
        return m.group("a")
    if m.group("aa"):
        return m.group("aa")
    if ident.startswith("DEF-"):
        return ident.split("-")[1]
    return None


def area_of_path(path: str) -> str | None:
    """The area whose owner directory is the longest prefix of the spec-relative path."""
    best = None
    for code, d in AREAS.items():
        if path.startswith(d) and (best is None or len(d) > len(AREAS[best])):
            best = code
    return best


class Err(str):
    """An error line that knows its file, line, rule tag and the areas it concerns."""

    def __new__(cls, path, line, msg, tag=None, paths=(), areas=()):
        s = f"{path}:{line}: {msg}" + (f" ({tag})" if tag else "")
        o = str.__new__(cls, s)
        o.path, o.line, o.tag = path, line, tag
        o.paths = tuple(paths) or (path,)
        o.areas = set(areas)
        return o


def in_area(e, area: str) -> bool:
    if isinstance(e, Err):
        return area in e.areas or any(area_of_path(p) == area for p in e.paths)
    owner = AREAS.get(area, area)
    return e.startswith(owner) or f"-{area}-" in e


class Defn:
    def __init__(self, ident, path, line, how):
        self.ident, self.path, self.line, self.how = ident, path, line, how
        self.fields: dict[str, str] = {}
        self.field_line: dict[str, int] = {}
        self.body: list[str] = []
        self.rust: list[str] = []
        self.title = ""

    def to_json(self):
        j = {"id": self.ident, "kind": kind_of(self.ident), "file": self.path,
             "line": self.line, "title": self.title, "fields": self.fields}
        if kind_of(self.ident) == "type":
            j["user_authored"] = user_authored_fields(self)
        return j


def rel(p: Path) -> str:
    return p.relative_to(SPEC).as_posix()


# ---------------------------------------------------------------------------------------------
# user_authored registry key (data-model/annotations.md section 2)
# ---------------------------------------------------------------------------------------------

ATTR = "#[user_authored]"


def _balanced(code: str, i: int) -> tuple[str, int]:
    """Inner text and end index of the bracketed group that opens at code[i]."""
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


def _split_top(inner: str) -> list[str]:
    out, depth, cur, i = [], 0, [], 0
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


def _lead_attrs_removed(p: str) -> str:
    return re.sub(r"^\s*(?:#\[[^\]]*\]\s*)+", "", p).strip()


def _annotated_fields(inner: str, opener: str, prefix: str = "") -> list[str]:
    out = []
    for idx, piece in enumerate(_split_top(inner)):
        if opener == "(":
            name = str(idx)
        else:
            m = re.match(r"(?:pub(?:\([^)]*\))?\s+)?([A-Za-z_]\w*)\s*:", _lead_attrs_removed(piece))
            name = m.group(1) if m else None
        if name is not None and ATTR in piece:
            out.append(prefix + name)
    return out


def user_authored_fields(d: Defn) -> list[str]:
    """Names of the fields of the type's Rust definition annotated with #[user_authored], in declaration order."""
    code = "\n".join(re.sub(r"//.*$", "", ln) for ln in d.rust)
    wanted = d.ident.split(":", 1)[1]
    items = []
    for m in re.finditer(r"\b(struct|enum|union)\s+([A-Za-z_]\w*)\b[^;{(]*", code):
        k = m.end()
        while k < len(code) and code[k].isspace():
            k += 1
        if k < len(code) and code[k] in "({":
            items.append((m.group(1), m.group(2), code[k], k))
    if not items:
        return []
    chosen = next((it for it in items if it[1] == wanted), items[0])
    kw, _, opener, k = chosen
    inner, _ = _balanced(code, k)
    if kw != "enum":
        return _annotated_fields(inner, opener)
    out = []
    for piece in _split_top(inner):
        ps = _lead_attrs_removed(piece)
        m = re.match(r"([A-Za-z_]\w*)\s*([({])", ps)
        if m:
            sub, _ = _balanced(ps, m.end() - 1)
            out += _annotated_fields(sub, m.group(2), m.group(1) + ".")
    return out


# ---------------------------------------------------------------------------------------------
# parsing
# ---------------------------------------------------------------------------------------------

def add_refs(refs, text, r, i, stack, cur, extra=()):
    ctx = tuple(kind_of(d.ident) for _, d in stack) + tuple(extra)
    if cur is not None:
        ctx += ("field:" + cur[1],)
    for m in list(NUM_ID.finditer(text)) + list(NAMED_ID.finditer(text)):
        refs.append((m.group(0), r, i, ctx))


def parse(errors):
    defs: dict[str, list[Defn]] = defaultdict(list)
    refs: list[tuple[str, str, int, tuple]] = []
    terms = []
    for path in sorted(SPEC.rglob("*.md")):
        r = rel(path)
        if r in GENERATED:
            continue
        lines = path.read_text(encoding="utf-8").splitlines()
        stack: list[tuple[int, Defn]] = []  # open heading definitions by level
        in_code = False
        code_lang = ""
        in_gen = False
        cur = None  # (definition, field name, first occurrence) of the bullet field being read
        for i, raw in enumerate(lines, 1):
            if r == "glossary.md":
                if "<!-- generated:terms -->" in raw:
                    in_gen = True
                    continue
                if "<!-- /generated:terms -->" in raw:
                    in_gen = False
                    continue
                if in_gen:
                    continue
            s = raw.strip()
            if s.startswith("```"):
                cur = None
                if not in_code:
                    in_code, code_lang = True, s[3:].strip()
                    for _, d in stack:
                        if code_lang == "rust":
                            d.fields.setdefault("_rust", "yes")
                else:
                    in_code = False
                continue
            if in_code:
                if code_lang == "rust":
                    for _, d in stack:
                        d.rust.append(raw)
            else:
                h = HEADING.match(raw)
                if h:
                    cur = None
                    level, text = len(h.group(1)), h.group(2).strip()
                    while stack and stack[-1][0] >= level:
                        stack.pop()
                    m = NUM_ID.match(text) or NAMED_ID.match(text)
                    if m and m.start() == 0:
                        d = Defn(m.group(0), r, i, "heading")
                        d.title = text[m.end():].strip(" —-:")
                        defs[d.ident].append(d)
                        stack.append((level, d))
                        add_refs(refs, text[m.end():], r, i, stack, None)
                        continue
                    add_refs(refs, text, r, i, stack, None)
                    continue
                f = FIELD.match(raw)
                if f and stack:
                    name = f.group(1).strip()
                    d0 = stack[-1][1]
                    first = name not in d0.fields
                    if first:
                        d0.fields[name] = f.group(2).strip()
                        d0.field_line[name] = i
                    cur = (d0, name, first)
                elif cur is not None and s and raw[:1] in (" ", "\t"):
                    if cur[2]:
                        cur[0].fields[cur[1]] += " " + s
                else:
                    cur = None
                t = TABLE_DEF.match(raw)
                if t:
                    cur = None
                    d = Defn(t.group(1), r, i, "table")
                    d.title = t.group(2).strip(" |")
                    defs[d.ident].append(d)
                    add_refs(refs, t.group(2), r, i, stack, None, ("row",))
                    continue
                td = TERM_DEF.match(raw)
                if td:
                    cur = None
                    d = Defn(td.group(2), r, i, "term")
                    d.title = td.group(1)
                    d.fields["Definition"] = td.group(3)
                    defs[d.ident].append(d)
                    terms.append(d)
                    add_refs(refs, td.group(3), r, i, stack, None, ("row",))
                    continue
                if r not in SKIP_FORBIDDEN and not s.startswith(">"):
                    fb = FORBIDDEN.search(re.sub(r"`[^`]*`", "", raw))
                    if fb:
                        errors.append(f"{r}:{i}: forbidden phrase '{fb.group(0)}'")
            for _, d in stack:
                d.body.append(raw)
            add_refs(refs, raw, r, i, stack, cur)
    return defs, refs, terms


def load_deficiencies(errors):
    out = []
    for p in sorted((SPEC / "reviews" / "deficiencies").glob("*.yaml")):
        try:
            data = yaml.safe_load(p.read_text(encoding="utf-8")) or []
        except yaml.YAMLError as e:
            errors.append(f"{rel(p)}: YAML error: {e}")
            continue
        if not isinstance(data, list):
            errors.append(f"{rel(p)}: must be a YAML list")
            continue
        for e in data:
            e["_file"] = rel(p)
            out.append(e)
    return out


# ---------------------------------------------------------------------------------------------
# AC-VER-023.1: backtick-quoted identifier fragments
# ---------------------------------------------------------------------------------------------

FRAG = re.compile(
    r"`(?:(?:REQ|AC|INV|TEST)-[A-Z]{2,5}-?"
    r"|(?:cmd|qry|err|evt|ui):[a-z0-9_.]*\."
    r"|(?:cmd|qry|err|evt|eff|ui|type|term):)`"
)
BROKEN = re.compile(
    r"`(?:(?:REQ|AC|INV|TEST)-[A-Z]{2,5}-\d*|(?:cmd|qry|err|evt|eff|ui|type|term):[A-Za-z0-9_.\-]+)`[A-Za-z0-9_]"
)
POS_HEAD = re.compile(r"#{1,6}\s*`?(?:REQ|AC|INV|TEST|cmd|qry|err|evt|eff|ui|type|term)")
POS_FIELD = re.compile(
    r"\s*-\s+\*\*(?:Satisfies|Verifies|Errors|Requirements|Depends on|Surfaces|Result|Payload|Parameters|"
    r"Owner|Completion gate):\*\*"
)


def check_fragments(errors):
    for p in sorted(SPEC.rglob("*.md")):
        r = rel(p)
        if r in SKIP_FORBIDDEN or r in EXAMPLE_FILES or r.startswith("reviews/") or r in GENERATED:
            continue
        in_code = False
        for i, raw in enumerate(p.read_text(encoding="utf-8").splitlines(), 1):
            if raw.strip().startswith("```"):
                in_code = not in_code
                continue
            if in_code or not (POS_HEAD.match(raw) or POS_FIELD.match(raw)):
                continue
            m = FRAG.search(raw) or BROKEN.search(raw)
            if m:
                errors.append(Err(r, i, f"identifier fragment {m.group(0)} in an identifier position", T1))


# ---------------------------------------------------------------------------------------------
# AC-VER-023.4: Errors fields resolve, no err: code is orphaned
# ---------------------------------------------------------------------------------------------

def check_error_codes(defs, refs, errors):
    err_defs = {k: v for k, v in defs.items() if k.startswith("err:")}
    for ident in sorted(defs):
        if kind_of(ident) not in ("cmd", "qry"):
            continue
        for d in defs[ident]:
            if d.how != "heading" or "Errors" not in d.fields:
                continue
            for m in NAMED_ID.finditer(d.fields["Errors"]):
                code = m.group(0)
                if code.startswith("err:") and code not in err_defs:
                    errors.append(Err(d.path, d.field_line["Errors"],
                                      f"{ident}: Errors field names {code}, which no err: definition defines", T4,
                                      areas=[area_of_path(d.path)]))
    named = set()
    for ident, path, line, ctx in refs:
        if not ident.startswith("err:"):
            continue
        if "AC" in ctx or "TEST" in ctx or ("field:Errors" in ctx and ("cmd" in ctx or "qry" in ctx)):
            named.add(ident)
    for ident in sorted(err_defs):
        d = err_defs[ident][0]
        if d.path in EXAMPLE_FILES or ident in named:
            continue
        errors.append(Err(d.path, d.line,
                          f"{ident} is named by no Errors field, acceptance criterion or test (orphaned code)", T4))


# ---------------------------------------------------------------------------------------------
# AC-VER-023.5: the seven steps of TEST-IMPL-001
# ---------------------------------------------------------------------------------------------

def _section_lines(lines, number):
    """Indices (0-based, start inclusive, end exclusive) of the lines of section `## <number>.`."""
    start = None
    for idx, ln in enumerate(lines):
        if start is None:
            if re.match(rf"##\s+{number}\.", ln):
                start = idx + 1
        elif re.match(r"##\s", ln):
            return start, idx
    return (start, len(lines)) if start is not None else None


def _cells(line):
    return [c.strip() for c in line.strip().strip("|").split("|")]


def check_plan(defs, errors):
    wps = sorted((ds[0] for k, ds in defs.items()
                  if k.startswith("WP-") and ds[0].how == "heading" and ds[0].path.startswith("implementation/")),
                 key=lambda d: (d.path, d.line))
    if not wps:
        return

    def E(path, line, msg, extra_paths=()):
        errors.append(Err(path, line, msg, T5, paths=(path, *extra_paths), areas=["IMPL"]))

    def fline(wp, name):
        return wp.field_line.get(name, wp.line)

    req_re, test_re, wp_re = r"\bREQ-[A-Z]+-\d{3,}\b", r"\bTEST-[A-Z]+-\d{3,}\b", r"\bWP-\d{2,}\b"

    def distinct(pattern, text):
        return list(dict.fromkeys(re.findall(pattern, text)))

    req_set = {k for k, ds in defs.items() if k.startswith("REQ-") and ds[0].how == "heading"
               and not ds[0].path.startswith(("implementation/", "reviews/", "traceability/"))
               and area_of(k) not in ("PRD", "SCN")}
    if "REQ-IMPL-001" in defs:
        req_set.add("REQ-IMPL-001")

    # step 1: every requirement has exactly one owner; Requirements fields name only the set
    owners = defaultdict(list)
    for wp in wps:
        for rq in distinct(req_re, wp.fields.get("Requirements", "")):
            if rq in req_set:
                owners[rq].append(wp)
            else:
                E(wp.path, fline(wp, "Requirements"),
                  f"{wp.ident}: Requirements field names {rq}, which is not in the requirement set (step 1)")
    for rq in sorted(req_set):
        if not owners[rq]:
            d = defs[rq][0]
            E(d.path, d.line, f"{rq} is listed in no Requirements field of a work package (step 1)")
        for wp in owners[rq][1:]:
            E(wp.path, wp.line, f"{rq} is listed in the Requirements field of {wp.ident} and of {owners[rq][0].ident} (step 1)")

    # step 2: gate tests are defined
    gate_ids = {}
    for wp in wps:
        gate_ids[wp.ident] = distinct(test_re, wp.fields.get("Completion gate", ""))
        for t in gate_ids[wp.ident]:
            if t not in defs or defs[t][0].how != "heading":
                E(wp.path, fline(wp, "Completion gate"), f"{wp.ident}: Completion gate names {t}, which has no heading (step 2)")

    # step 3: verifying tests are in the gate of the owner
    seen3 = set()
    for t in sorted(k for k in defs if k.startswith("TEST-")):
        d = defs[t][0]
        if d.how != "heading":
            continue
        for m in re.finditer(r"\bAC-([A-Z]+)-(\d{3,})\.\d+\b", d.fields.get("Verifies", "")):
            rq = f"REQ-{m.group(1)}-{m.group(2)}"
            for wp in owners.get(rq, []):
                if t not in gate_ids[wp.ident] and (wp.ident, t) not in seen3:
                    seen3.add((wp.ident, t))
                    E(wp.path, fline(wp, "Completion gate"),
                      f"{t} verifies {m.group(0)} of {rq}, owned by {wp.ident}, but is not in its Completion gate (step 3)",
                      (d.path,))

    gpath = SPEC / "implementation" / "dependency-graph.md"
    if not gpath.exists():
        E(wps[0].path, wps[0].line, "implementation/dependency-graph.md is missing: steps 4 to 7 cannot run")
        return
    glines = gpath.read_text(encoding="utf-8").splitlines()
    grel = rel(gpath)
    sec10, sec5 = _section_lines(glines, 10), _section_lines(glines, 5)

    # step 4: one gate row per package
    rows = []  # (label, line number, packages)
    if sec10:
        for idx in range(*sec10):
            c = _cells(glines[idx]) if glines[idx].lstrip().startswith("|") else []
            if len(c) >= 2 and re.match(r"G\d+\b", c[0]):
                rows.append((c[0].split()[0], idx + 1, set(re.findall(wp_re, c[1]))))
    else:
        E(grel, 1, "dependency-graph.md has no section 10 (gate table): steps 4 to 7 cannot run")
        return
    wp_ids = {wp.ident for wp in wps}
    where = defaultdict(list)
    for n, (label, ln, pk) in enumerate(rows):
        for p in sorted(pk):
            where[p].append(n)
            if p not in wp_ids:
                E(grel, ln, f"gate row {label} names {p}, which is not a work package (step 4)")
    for wp in wps:
        if len(where[wp.ident]) == 0:
            E(wp.path, wp.line, f"{wp.ident} appears in no gate row of section 10 (step 4)")
        elif len(where[wp.ident]) > 1:
            names = ", ".join(rows[n][0] for n in where[wp.ident])
            for n in where[wp.ident]:
                E(grel, rows[n][1], f"{wp.ident} appears in more than one gate row ({names}) (step 4)")
    rowidx = {p: v[0] for p, v in where.items() if len(v) == 1}

    # step 5: dependencies lie in the same or an earlier gate
    deps = {}
    for wp in wps:
        deps[wp.ident] = [q for q in distinct(wp_re, wp.fields.get("Depends on", "")) if q in wp_ids]
        for q in deps[wp.ident]:
            if wp.ident in rowidx and q in rowidx and rowidx[q] > rowidx[wp.ident]:
                E(wp.path, fline(wp, "Depends on"),
                  f"{wp.ident} ({rows[rowidx[wp.ident]][0]}) depends on {q}, which is in the later gate "
                  f"{rows[rowidx[q]][0]} (step 5)")

    # step 6: no dependency cycle (strongly connected components)
    index, low, on, st, comps, counter = {}, {}, set(), [], [], [0]

    def strong(v):
        index[v] = low[v] = counter[0]
        counter[0] += 1
        st.append(v)
        on.add(v)
        for w in deps[v]:
            if w not in index:
                strong(w)
                low[v] = min(low[v], low[w])
            elif w in on:
                low[v] = min(low[v], index[w])
        if low[v] == index[v]:
            comp = []
            while True:
                w = st.pop()
                on.discard(w)
                comp.append(w)
                if w == v:
                    break
            comps.append(comp)

    for wp in wps:
        if wp.ident not in index:
            strong(wp.ident)
    by_id = {wp.ident: wp for wp in wps}
    order = {wp.ident: n for n, wp in enumerate(wps)}
    for comp in comps:
        if len(comp) > 1 or comp[0] in deps[comp[0]]:
            first = by_id[min(comp, key=order.get)]
            E(first.path, fline(first, "Depends on"),
              f"the Depends on fields form a cycle through {', '.join(sorted(comp, key=order.get))} (step 6)")

    # step 7: the counts of section 5 equal the counts of the fields
    if sec5 is None:
        E(grel, 1, "dependency-graph.md has no section 5 (work package table): step 7 cannot run")
        return
    head, col_req, col_gate = None, None, None
    table = {}
    for idx in range(*sec5):
        ln = glines[idx]
        if not ln.lstrip().startswith("|"):
            m = re.search(r"Requirement total:\s*\**\s*(\d+)", ln)
            if m and int(m.group(1)) != len(req_set):
                E(grel, idx + 1, f"Requirement total is {m.group(1)} but the requirement set has {len(req_set)} (step 7)")
            continue
        c = _cells(ln)
        if head is None and "Requirements" in " ".join(c) and any(x.startswith("Gate tests") for x in c):
            head = c
            col_req = next(n for n, x in enumerate(c) if x.startswith("Requirements"))
            col_gate = next(n for n, x in enumerate(c) if x.startswith("Gate tests"))
        elif head is not None and re.fullmatch(r"WP-\d{2,}", c[0] if c else ""):
            table[c[0]] = (idx + 1, c)
    for wp in wps:
        if wp.ident not in table:
            if head is not None:
                E(wp.path, wp.line, f"{wp.ident} has no row in the work package table of section 5 (step 7)")
            continue
        ln, c = table[wp.ident]
        for label, col, want in (("Requirements", col_req, len(distinct(req_re, wp.fields.get("Requirements", "")))),
                                 ("Gate tests", col_gate, len(gate_ids[wp.ident]))):
            if col >= len(c) or not c[col].isdigit() or int(c[col]) != want:
                E(grel, ln, f"{wp.ident}: {label} count is {c[col] if col < len(c) else 'missing'} "
                            f"but the field has {want} (step 7)", (wp.path,))


# ---------------------------------------------------------------------------------------------
# validation
# ---------------------------------------------------------------------------------------------

def validate(defs, refs, errors, warnings):
    # AC-VER-023.2: identifiers defined twice (naming both files) and defined in a file of another area
    for ident in sorted(defs):
        ds = defs[ident]
        for d in ds[1:]:
            first = ds[0]
            ca, cb = area_of_path(first.path), area_of_path(d.path)
            errors.append(Err(d.path, d.line,
                              f"{ident} is defined again; first definition at {first.path}:{first.line} "
                              f"(area {ca}), this one in area {cb}",
                              T2, paths=(first.path, d.path), areas=[x for x in (ca, cb, area_of(ident)) if x]))
    single = {k: v[0] for k, v in defs.items()}
    for ident, d in single.items():
        a = area_of(ident)
        if a and not ident.startswith("DEF-"):
            owner = AREAS[a]
            if not d.path.startswith(owner):
                errors.append(Err(d.path, d.line,
                                  f"{ident} is defined outside its owner directory {owner} (area {a}); "
                                  f"the file is in area {area_of_path(d.path)}", T2, areas=[a]))
            if a == "UI" and d.path.startswith("frontend/design-system/"):
                errors.append(Err(d.path, d.line, f"{ident} uses UI code inside design-system (use DS)", T2, areas=[a]))
    # required fields
    for ident, d in single.items():
        k = kind_of(ident)
        if d.how != "heading":
            continue
        for f in REQUIRED.get(k, []):
            if f not in d.fields:
                errors.append(f"{d.path}:{d.line}: {ident} missing field '{f}'")
        if k == "type" and "_rust" not in d.fields:
            errors.append(f"{d.path}:{d.line}: {ident} has no ```rust block")
        if k == "AC":
            v = d.fields.get("Verification", "").strip().strip("`").split()[0:1]
            if v and v[0].rstrip(".,;").lower() not in METHODS:
                errors.append(f"{d.path}:{d.line}: {ident} unknown verification method '{v[0]}'")
            c = d.fields.get("Class", "").strip().strip("`").split()[0:1]
            if c and c[0].rstrip(".,;").lower() not in CLASSES:
                errors.append(f"{d.path}:{d.line}: {ident} unknown class '{c[0]}'")
        if k == "REQ":
            p = d.fields.get("Priority", "").strip().strip("`").lower().split()[0:1]
            if p and p[0].rstrip(".,;") not in {"must", "should"}:
                errors.append(f"{d.path}:{d.line}: {ident} priority must be must|should")
    # REQ <-> AC structure
    acs_by_req = defaultdict(list)
    for ident in single:
        m = NUM_ID.fullmatch(ident)
        if m and m.group("aa"):
            req = f"REQ-{m.group('aa')}-{m.group('an')}"
            acs_by_req[req].append(ident)
            if req not in single:
                errors.append(f"{single[ident].path}:{single[ident].line}: {ident} has no requirement {req}")
    for ident, d in single.items():
        if kind_of(ident) == "REQ" and not acs_by_req.get(ident) and \
                not any("Withdrawn" in b for b in d.body[:3]):
            errors.append(f"{d.path}:{d.line}: {ident} has no acceptance criterion")
    # subjective ACs need a measurable sibling
    for req, acs in acs_by_req.items():
        classes = [single[a].fields.get("Class", "").lower() for a in acs]
        if any(c.startswith("subjective") for c in classes) and \
                not any(c.startswith(("exact", "approximate")) for c in classes):
            d = single[acs[0]]
            errors.append(f"{d.path}:{d.line}: {req} has only subjective ACs")
    # AC-VER-023.3: every criterion and invariant is named by a TEST Verifies field
    verified = set()
    for ident, d in single.items():
        if kind_of(ident) == "TEST":
            verified.update(re.findall(r"(?:AC|INV)-[A-Z]+-\d+(?:\.\d+)?", d.fields.get("Verifies", "")))
    for ident, d in single.items():
        if kind_of(ident) in ("AC", "INV") and ident not in verified and \
                not any("Withdrawn" in b for b in d.body[:3]):
            errors.append(Err(d.path, d.line, f"{ident} is named by no TEST Verifies field", T3,
                              areas=[area_of(ident)] if area_of(ident) else []))
    # AC-VER-023.1
    check_fragments(errors)
    # AC-VER-023.4
    check_error_codes(defs, refs, errors)
    # AC-VER-023.5
    check_plan(defs, errors)
    # ADR-1116: decision tables, text tables, formula blocks, Gating / Effects / Limits / Generator fields
    noema_forms.check_forms(defs, errors, SPEC)
    specval_checks.check_counts(SPEC, defs, GENERATED, errors, fix=FIX_COUNTS)
    specval_checks.check_destructive(SPEC, defs, errors)
    specval_checks.check_ui_payloads(SPEC, defs, GENERATED, errors)
    specval_checks.check_surface_backrefs(defs, refs, errors)
    global CRITERION_LINE
    CRITERION_LINE = criterion_rules.check(SPEC, errors, Err, use_baseline=SPEC.resolve() == (ROOT / "spec").resolve())
    # dangling references (the errors of rules 4 and 5 are reported there, not twice)
    seen = set()
    for ident, path, line, ctx in refs:
        if ident in defs or ident.startswith("DEF-") or path in EXAMPLE_FILES:
            continue
        # `cmd:<id>.result` is the receipt function the translator derives from the table of `cmd:<id>` (WG-6982)
        if ident.startswith("cmd:") and ident.endswith(".result") and ident[:-len(".result")] in defs:
            continue
        if ident.startswith("err:") and "field:Errors" in ctx and ("cmd" in ctx or "qry" in ctx):
            continue
        if ident.startswith("TEST-") and "field:Completion gate" in ctx and "WP" in ctx:
            continue
        if ident.startswith("REQ-") and "field:Requirements" in ctx and "WP" in ctx:
            continue
        key = (ident, path)
        if key in seen:
            continue
        seen.add(key)
        errors.append(f"{path}:{line}: reference to undefined {ident}")
    return acs_by_req


def validate_deficiencies(defs_yaml, errors):
    ids = set()
    req = ["id", "documents", "description", "severity", "subsystem", "required_resolution",
           "raised_by", "status"]
    for e in defs_yaml:
        f = e.get("_file")
        i = e.get("id", "?")
        for k in req:
            if not e.get(k):
                errors.append(f"{f}: {i} missing '{k}'")
        if i in ids:
            errors.append(f"{f}: duplicate deficiency id {i}")
        ids.add(i)
        if not re.fullmatch(rf"DEF-(?:{AREA_ALT})-R\d+-\d{{3,}}", str(i)):
            errors.append(f"{f}: bad deficiency id {i}")
        sev, st = e.get("severity"), e.get("status")
        if sev not in {"critical", "high", "medium", "low"}:
            errors.append(f"{f}: {i} bad severity {sev}")
        if st not in {"open", "resolved", "rejected", "accepted-risk"}:
            errors.append(f"{f}: {i} bad status {st}")
        if st != "open":
            if not e.get("resolution_evidence") or not e.get("reviewed_by"):
                errors.append(f"{f}: {i} is {st} without resolution_evidence/reviewed_by")
            if st == "resolved" and e.get("reviewed_by") == e.get("resolved_by"):
                errors.append(f"{f}: {i} reviewed_by equals resolved_by")
            if st == "accepted-risk" and sev in {"critical", "high"}:
                errors.append(f"{f}: {i} {sev} cannot be accepted-risk")


# ---------------------------------------------------------------------------------------------
# generated files
# ---------------------------------------------------------------------------------------------

def registry_json(defs, refs):
    single = {k: v[0] for k, v in defs.items()}
    refmap = defaultdict(set)
    for ident, path, _, _ in refs:
        refmap[ident].add(path)
    reg = []
    for ident in sorted(single):
        j = single[ident].to_json()
        j["referenced_from"] = sorted(refmap.get(ident, []))
        reg.append(j)
    return json.dumps(reg, indent=1)


def write_outputs(defs, refs, terms, acs_by_req, dyaml):
    single = {k: v[0] for k, v in defs.items()}
    (SPEC / "traceability" / "registry.json").write_text(registry_json(defs, refs), encoding="utf-8")

    tests_for = defaultdict(list)
    for ident, d in single.items():
        if kind_of(ident) == "TEST":
            for m in NUM_ID.finditer(d.fields.get("Verifies", "")):
                tests_for[m.group(0)].append(ident)
    out = ["# Requirements index", "", "Generated by tools/specval.py. Do not edit.", ""]
    by_area = defaultdict(list)
    for ident in sorted(single):
        if kind_of(ident) == "REQ":
            by_area[area_of(ident)].append(ident)
    for a in sorted(by_area):
        out += [f"## {a}", "", "| Requirement | Priority | Title | ACs | Tests |", "|---|---|---|---|---|"]
        for r in by_area[a]:
            d = single[r]
            acs = sorted(acs_by_req.get(r, []))
            tests = sorted({t for ac in acs for t in tests_for.get(ac, [])})
            out.append(f"| {r} | {d.fields.get('Priority', '')} | {d.title} ([{d.path}]({'../' + d.path})) | "
                       f"{', '.join(acs)} | {', '.join(tests)} |")
        out.append("")
    (SPEC / "traceability" / "requirements-index.md").write_text("\n".join(out), encoding="utf-8")

    out = ["# Command registry", "", "Generated by tools/specval.py. Do not edit.", "",
           "| Command | Title | Satisfies | Surfaces | Defined in |", "|---|---|---|---|---|"]
    for ident in sorted(single):
        if kind_of(ident) in ("cmd", "qry"):
            d = single[ident]
            out.append(f"| `{ident}` | {d.title} | {d.fields.get('Satisfies', '')} | "
                       f"{d.fields.get('Surfaces', d.fields.get('Parameters', '') and 'query')} | {d.path}:{d.line} |")
    (SPEC / "traceability" / "commands.md").write_text("\n".join(out) + "\n", encoding="utf-8")

    gpath = SPEC / "glossary.md"
    if gpath.exists():
        g = gpath.read_text(encoding="utf-8")
        rows = ["<!-- generated:terms -->", "", "| Term | Id | Definition | Defined in |", "|---|---|---|---|"]
        for t in sorted(terms, key=lambda d: d.title.lower()):
            rows.append(f"| {t.title} | `{t.ident}` | {t.fields['Definition']} | [{t.path}]({t.path}) |")
        rows += ["", "<!-- /generated:terms -->"]
        g = re.sub(r"<!-- generated:terms -->.*<!-- /generated:terms -->", lambda _: "\n".join(rows), g, flags=re.S)
        gpath.write_text(g, encoding="utf-8")

    rows = []
    for f in sorted((SPEC / "decisions").glob("ADR-*.md")):
        first = f.read_text(encoding="utf-8").splitlines()[0]
        m = re.match(r"#+\s*(ADR-\d{4})\s*[—:-]*\s*(.*)", first)
        if m:
            rows.append(f"| {m.group(1)} | [{m.group(2)}]({f.name}) |")
    head = ("# Architecture decision records\n\nGenerated by tools/specval.py from the ADR files. Each ADR is settled; "
            "changing one needs a new ADR that supersedes it. Number ranges: traceability/identifiers.md section 1.1.\n\n"
            "| ADR | Title |\n|---|---|\n")
    (SPEC / "decisions" / "README.md").write_text(head + "\n".join(rows) + "\n", encoding="utf-8")

    cnt = defaultdict(int)
    for e in dyaml:
        cnt[(e.get("severity"), e.get("status"))] += 1
    out = ["# Deficiency summary", "", "Generated by tools/specval.py. Do not edit.", "",
           "| Severity | open | resolved | rejected | accepted-risk |", "|---|---|---|---|---|"]
    for s in ["critical", "high", "medium", "low"]:
        out.append(f"| {s} | " + " | ".join(str(cnt[(s, st)]) for st in
                                             ["open", "resolved", "rejected", "accepted-risk"]) + " |")
    openl = [e for e in dyaml if e.get("status") == "open"]
    out += ["", "## Open", "", "| Id | Severity | Subsystem | Description |", "|---|---|---|---|"]
    for e in sorted(openl, key=lambda e: (["critical", "high", "medium", "low"].index(e.get("severity", "low"))
                                          if e.get("severity") in ["critical", "high", "medium", "low"] else 9, str(e.get("id")))):
        out.append(f"| {e.get('id')} | {e.get('severity')} | {e.get('subsystem')} | "
                   f"{str(e.get('description', '')).replace('|', '/').splitlines()[0] if e.get('description') else ''} |")
    (SPEC / "reviews" / "deficiency-summary.md").write_text("\n".join(out) + "\n", encoding="utf-8")


# ---------------------------------------------------------------------------------------------
# fixture runner (spec/verification/validator-fixtures.md)
# ---------------------------------------------------------------------------------------------

REPORT_LINE = re.compile(r"^ERROR (.+?):(\d+): (.*?)(?: \((AC-VER-023\.[1-6])\))?$")


def report_set(stdout: str) -> set[str]:
    got = set()
    for ln in stdout.splitlines():
        if not ln.startswith("ERROR "):
            continue
        m = REPORT_LINE.match(ln)
        got.add(f"{m.group(1)}:{m.group(2)}: {m.group(4) or 'untagged'}" if m else f"{ln[6:]}: untagged")
    return got


def manifest_of(base: Path) -> dict[str, str]:
    out = {}
    for p in sorted(base.rglob("*")):
        if p.is_file() and p.name != "manifest.sha256":
            out[p.relative_to(base).as_posix()] = hashlib.sha256(p.read_bytes()).hexdigest()
    return out


def run_fixtures(base: Path) -> int:
    me = str(Path(__file__).resolve())
    failed = passed = 0

    def fail(name, why):
        nonlocal failed
        failed += 1
        print(f"FAIL {name}: {why}")

    mf = base / "manifest.sha256"
    if not mf.exists():
        fail("manifest", "manifest.sha256 is missing")
    else:
        want = {}
        for ln in mf.read_text(encoding="utf-8").splitlines():
            if ln.strip():
                h, _, p = ln.partition("  ")
                want[p] = h
        have = manifest_of(base)
        diff = sorted(set(want) ^ set(have)) + sorted(p for p in want if p in have and want[p] != have[p])
        if diff:
            fail("manifest", f"hash differences: {', '.join(diff[:10])}")
        else:
            passed += 1
            print(f"PASS manifest ({len(want)} files)")
    for rule in sorted(p for p in base.iterdir() if p.is_dir()):
        for fx in sorted(p for p in rule.iterdir() if p.is_dir()):
            name = f"{rule.name}/{fx.name}"
            exp_file = fx / "expected.txt"
            if not exp_file.exists():
                fail(name, "expected.txt is missing")
                continue
            want = {ln.strip() for ln in exp_file.read_text(encoding="utf-8").splitlines() if ln.strip()}
            run_file = fx / "run.txt"
            runs = run_file.read_text(encoding="utf-8").split() if run_file.exists() else []
            if "@real" in runs:
                plans = [(["--check"], "real tree")]
            else:
                if not (fx / "spec").is_dir():
                    fail(name, "spec/ is missing")
                    continue
                plans = [(["--check", "--spec-root", str(fx / "spec"), "--area", a], f"area {a}") for a in runs]
                plans.append((["--check", "--spec-root", str(fx / "spec")], "whole tree"))
            problems = []
            for args, label in plans:
                cp = subprocess.run([sys.executable, me, *args, "--max", "100000"], capture_output=True, text=True,
                                    encoding="utf-8")
                got = report_set(cp.stdout)
                if cp.returncode not in (0, 1):
                    problems.append(f"{label}: validator crashed: {cp.stderr.strip()[-300:]}")
                elif got != want:
                    problems.append(f"{label}: missing {sorted(want - got)} extra {sorted(got - want)}")
            if problems:
                fail(name, "; ".join(problems))
            else:
                passed += 1
                print(f"PASS {name} ({len(want)} expected)")
    import e2e_inventory
    ep, ef = e2e_inventory.selftest()
    passed, failed = passed + ep, failed + ef
    print(f"fixtures: {passed} passed, {failed} failed")
    return 1 if failed else 0


# ---------------------------------------------------------------------------------------------

def main():
    global SPEC, FIX_COUNTS
    ap = argparse.ArgumentParser()
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--area")
    ap.add_argument("--max", type=int, default=400)
    ap.add_argument("--spec-root")
    ap.add_argument("--registry-out")
    ap.add_argument("--fixtures", nargs="?", const="", default=None)
    ap.add_argument("--build-fixtures", action="store_true")
    ap.add_argument("--fix-counts", action="store_true", help="rewrite every <!--n:KIND:SUBJECT-->N literal from the definitions")
    a = ap.parse_args()
    FIX_COUNTS = a.fix_counts
    if a.build_fixtures:
        sys.path.insert(0, str(Path(__file__).resolve().parent))
        import specval_fixtures
        specval_fixtures.build(FIXTURES)
        return
    if a.fixtures is not None:
        sys.exit(run_fixtures(Path(a.fixtures) if a.fixtures else FIXTURES))
    if a.spec_root:
        SPEC = Path(a.spec_root).resolve()
    errors, warnings = [], []
    defs, refs, terms = parse(errors)
    acs_by_req = validate(defs, refs, errors, warnings)
    dyaml = load_deficiencies(errors)
    validate_deficiencies(dyaml, errors)
    # spec/verification/e2e.md: the capability inventory and the primary scenario of each capability.  A tree given by
    # --spec-root is checked against the scenarios beside it (`<root>/../e2e-scenarios`) when that directory exists.
    import e2e_inventory
    e2e_line = None
    if not a.spec_root:
        e2e_line = e2e_inventory.check(defs, SPEC, errors)
    elif (Path(a.spec_root).resolve().parent / "e2e-scenarios").is_dir():
        e2e_line = e2e_inventory.check(defs, SPEC, errors, scenarios=Path(a.spec_root).resolve().parent / "e2e-scenarios")
    if not a.check:
        write_outputs(defs, refs, terms, acs_by_req, dyaml)
    if a.registry_out:
        Path(a.registry_out).write_text(registry_json(defs, refs), encoding="utf-8")
    if a.area:
        errors = [e for e in errors if in_area(e, a.area)]
    kinds = defaultdict(int)
    for ident in defs:
        kinds[kind_of(ident)] += 1
    print("definitions: " + ", ".join(f"{k}={v}" for k, v in sorted(kinds.items())))
    open_ch = sum(1 for e in dyaml if e.get("status") == "open" and e.get("severity") in ("critical", "high"))
    print(f"deficiencies: {len(dyaml)} total, {open_ch} open critical/high")
    if e2e_line:
        print(e2e_line)
    if CRITERION_LINE:
        print(CRITERION_LINE)
    for e in errors[: a.max]:
        print("ERROR", e)
    if len(errors) > a.max:
        print(f"... {len(errors) - a.max} more errors")
    print(f"{len(errors)} errors")
    sys.exit(1 if errors else 0)


if __name__ == "__main__":
    main()
