#!/usr/bin/env python3
"""Mechanical forms of the Eidovra specification (ADR-1116, spec/traceability/mechanical-forms.md).

The forms are decision tables (cmd:/qry:), text tables (ui:), fenced `noema` formula blocks, the
Gating / Effects / Limits fields of a command and the Generator field of a payload or type.

Until the Noema parser exists (WG-6693) the cells and blocks are checked against a stated term
grammar: balanced Prolog terms under the fixed operator table of mechanical-forms.md section 2.
This module only checks the shape; it does not type or evaluate.

    python tools/noema_forms.py --selftest     run the built-in positive and negative cases
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

# ---------------------------------------------------------------------------------------------
# term grammar (mechanical-forms.md section 2)
# ---------------------------------------------------------------------------------------------

OPS = {  # name: (priority, type)
    ":=": (1200, "xfx"), ";": (1100, "xfy"), "::": (1099, "xfx"), "|": (1090, "xfy"),
    "->": (1050, "xfy"), ",": (1000, "xfy"), "=>": (995, "xfx"), "or": (740, "yfx"),
    "&": (730, "xfy"), "and": (720, "yfx"),
    "is": (700, "xfx"), "==": (700, "xfx"), "\\==": (700, "xfx"), "<": (700, "xfx"),
    "=<": (700, "xfx"), ">": (700, "xfx"), ">=": (700, "xfx"), "~~": (700, "xfx"),
    "+": (500, "yfx"), "-": (500, "yfx"), "/\\": (500, "yfx"), "\\/": (500, "yfx"), "xor": (500, "yfx"),
    "*": (400, "yfx"), "/": (400, "yfx"), "rem": (400, "yfx"), "<<": (400, "yfx"), ">>": (400, "yfx"),
    ":": (200, "xfy"), "@": (100, "xfx"),
}
PREFIX = {k: (1150, "fx") for k in ("type", "effect", "def", "contract", "property", "note", "command", "module", "entity")}
PREFIX.update({"-": (200, "fy"), "\\": (200, "fy"), "\\+": (900, "fy")})

TOK = re.compile(r"""
   (?P<ws>\s+)
 | (?P<str>"(?:[^"\\]|\\.)*")
 | (?P<qatom>'(?:[^'\\]|\\.)*')
 | (?P<num>0x[0-9a-fA-F]+|[0-9]+(?:\.[0-9]+)?(?:[eE][-+]?[0-9]+)?)
 | (?P<var>[A-Z_][A-Za-z0-9_]*)
 | (?P<atom>[a-z][A-Za-z0-9_]*(?:\.[A-Za-z0-9_]+)*)
 | (?P<punct>[()\[\],|])
 | (?P<end>\.(?=\s|$))
 | (?P<sym>[+\-*/\\^<>=~:?@#&;]+)
""", re.X)


class FormError(Exception):
    pass


def lex(src: str):
    pos, out = 0, []
    while pos < len(src):
        m = TOK.match(src, pos)
        if not m:
            raise FormError(f"cannot read {src[pos:pos + 12]!r}")
        pos = m.end()
        if m.lastgroup != "ws":
            out.append((m.lastgroup, m.group()))
    # a capitalised word directly followed by '(' is a functor atom
    return [("atom" if k == "var" and i + 1 < len(out) and out[i + 1][1] == "(" else k, x)
            for i, (k, x) in enumerate(out)]


class _P:
    def __init__(self, toks):
        self.t, self.i = toks, 0

    def peek(self):
        return self.t[self.i] if self.i < len(self.t) else ("eof", "")

    def take(self):
        if self.i >= len(self.t):
            raise FormError("unexpected end of term")
        x = self.t[self.i]
        self.i += 1
        return x

    def expect(self, v):
        k, x = self.take()
        if x != v:
            raise FormError(f"expected {v!r} but found {x!r}")

    def infix(self, tok):
        k, x = tok
        return k in ("sym", "atom", "punct") and x in OPS and not (k == "punct" and x not in (",", "|"))

    def term(self, maxp):
        left, lp = self.primary()
        while True:
            tok = self.peek()
            if not self.infix(tok):
                break
            op = tok[1]
            p, ty = OPS[op]
            if p > maxp:
                break
            la = p if ty.startswith("y") else p - 1
            ra = p if ty.endswith("y") else p - 1
            if lp > la:
                break
            self.take()
            left, lp = (op, left, self.term(ra)), p
        return left

    def args(self):
        if self.peek()[1] == ")":
            self.take()
            return []
        out = [self.term(999)]
        while self.peek()[1] == ",":
            self.take()
            out.append(self.term(999))
        self.expect(")")
        return out

    def primary(self):
        k, x = self.take()
        if k in ("num", "str", "var"):
            return (k, x), 0
        if k in ("atom", "qatom"):
            if k == "atom" and x in PREFIX and self.peek()[1] != "(" and not self.infix(self.peek()) \
                    and self.peek()[0] not in ("eof", "punct"):
                p, ty = PREFIX[x]
                return (x, self.term(p if ty == "fy" else p - 1)), p
            if self.peek() == ("punct", "("):
                self.take()
                return ("call", x, self.args()), 0
            return ("atom", x), 0
        if k == "sym" and x in PREFIX:
            p, ty = PREFIX[x]
            return (x, self.term(p if ty == "fy" else p - 1)), p
        if (k, x) == ("punct", "("):
            t = self.term(1200)
            self.expect(")")
            return t, 0
        if (k, x) == ("punct", "["):
            if self.peek()[1] == "]":
                self.take()
                return ("list", []), 0
            xs = [self.term(999)]
            while self.peek()[1] == ",":
                self.take()
                xs.append(self.term(999))
            self.expect("]")
            return ("list", xs), 0
        raise FormError(f"unexpected {x!r}")


def parse_term(src: str):
    """One term (no trailing end dot). Raises FormError."""
    toks = lex(src)
    if not toks:
        raise FormError("empty term")
    p = _P(toks)
    t = p.term(1200)
    if p.i != len(toks):
        raise FormError(f"unexpected {toks[p.i][1]!r} after the term")
    return t


def parse_clauses(src: str):
    """A block of clauses, each ended by a dot followed by white space or the end."""
    toks = lex(src)
    out, cur = [], []
    for k, x in toks:
        if k == "end":
            if not cur:
                raise FormError("empty clause")
            p = _P(cur)
            t = p.term(1200)
            if p.i != len(cur):
                raise FormError(f"unexpected {cur[p.i][1]!r} in a clause")
            out.append(t)
            cur = []
        else:
            cur.append((k, x))
    if cur:
        raise FormError("the last clause has no closing dot")
    return out


def atoms_of(t, acc=None):
    """Every dotted atom (and qualified atom) occurring in a term."""
    acc = set() if acc is None else acc
    if isinstance(t, tuple):
        if t and t[0] == "atom":
            acc.add(t[1])
        elif t and t[0] == "call":
            acc.add(t[1])
            for a in t[2]:
                atoms_of(a, acc)
        elif t and t[0] == "list":
            for a in t[1]:
                atoms_of(a, acc)
        else:
            for a in t[1:]:
                atoms_of(a, acc)
    return acc


def call_heads(t, acc=None):
    acc = [] if acc is None else acc
    if isinstance(t, tuple) and t:
        if t[0] == "call":
            acc.append(t[1])
            for a in t[2]:
                call_heads(a, acc)
        elif t[0] == "list":
            for a in t[1]:
                call_heads(a, acc)
        else:
            for a in t[1:]:
                call_heads(a, acc)
    return acc


def free_vars(t, bound=frozenset()):
    """Free variables of a term in first-occurrence order.

    A variable is bound (mechanical-forms.md section 3.2) by `X is Expr, Rest` (in `Rest`); by a pattern `Subject == Ctor(V, ...)`,
    whose variables not bound before are bound for the rest of the enclosing `and` chain; by a `case` alternative pattern (in the
    alternative's body) and by the variable of `each(Xs, X, Effect)` (in `Effect`). `_` is never free."""
    acc: list = []

    def vars_of(t, out):
        if isinstance(t, tuple) and t:
            if t[0] == "var":
                if t[1] != "_":
                    out.append(t[1])
            elif t[0] == "call":
                for a in t[2]:
                    vars_of(a, out)
            elif t[0] == "list":
                for a in t[1]:
                    vars_of(a, out)
            elif t[0] not in ("num", "str", "atom"):
                for a in t[1:]:
                    vars_of(a, out)

    def go(t, bound):
        """Visit t; return the variables t binds for what follows it in an `and` chain."""
        if not isinstance(t, tuple) or not t:
            return frozenset()
        k = t[0]
        if k == "var":
            if t[1] != "_" and t[1] not in bound and t[1] not in acc:
                acc.append(t[1])
        elif k in ("num", "str", "atom"):
            return frozenset()
        elif k == "call":
            if t[1] == "case" and len(t[2]) == 2 and t[2][1][0] == "list":
                go(t[2][0], bound)
                for alt in t[2][1][1]:
                    if alt[0] == "=>":
                        go(alt[2], bound | set(free_vars(alt[1], frozenset())))
                    else:
                        go(alt, bound)
            elif t[1] in LAMBDA_FNS and any(a[0] == "=>" and a[1][0] == "var" for a in t[2]):
                for a in t[2]:
                    if a[0] == "=>" and a[1][0] == "var":
                        go(a[2], bound | {a[1][1]})
                    else:
                        go(a, bound)
            elif t[1] == "each" and len(t[2]) == 3 and t[2][1][0] == "var":
                go(t[2][0], bound)
                go(t[2][2], bound | {t[2][1][1]})
            else:
                for a in t[2]:
                    go(a, bound)
        elif k == "list":
            for a in t[1]:
                go(a, bound)
        elif k == "," and len(t) == 3 and t[1][0] == "is" and t[1][1][0] == "var":
            go(t[1][2], bound)
            go(t[2], bound | {t[1][1][1]})
        elif k == "and" and len(t) == 3:
            b1 = go(t[1], bound)
            b2 = go(t[2], bound | b1)
            return b1 | b2
        elif k == "==" and len(t) == 3 and t[2][0] == "call":
            go(t[1], bound)
            fresh = []
            vars_of(t[2], fresh)
            return frozenset(v for v in fresh if v not in bound)
        else:
            for a in t[1:]:
                go(a, bound)
        return frozenset()

    go(t, frozenset(bound))
    return acc


# The context of every decision table (mechanical-forms.md section 3.2): the variables the transition binds, not the payload.
CONTEXT_VARS = {"State": "AppState", "Envelope": "CommandEnvelope", "Actor": "ActorId", "Replica": "ReplicaId", "McpHost": "HostState", "Requester": "CommandId"}
# `Payload`, the payload value as a whole, is also declared context; it is typed only when the payload is a named type.
PAYLOAD_VAR = "Payload"


def camel(s: str) -> str:
    return "".join(w[:1].upper() + w[1:] for w in s.split("_"))


def field_var(fname: str) -> str:
    """The variable of a payload field: its capitalised name, with the suffix `Arg` when that name is a context variable."""
    v = camel(fname)
    return v + "Arg" if v in CONTEXT_VARS else v


def _split_top(text: str) -> list[str]:
    """Split on commas outside any bracket pair."""
    out, depth, cur = [], 0, []
    for ch in text:
        if ch in "<([{":
            depth += 1
        elif ch in ">)]}":
            depth -= 1
        if ch == "," and depth == 0:
            out.append("".join(cur))
            cur = []
        else:
            cur.append(ch)
    out.append("".join(cur))
    return [x.strip() for x in out if x.strip()]


def _balanced(text: str, i: int, op: str, cl: str):
    """text[i] == op; the content up to the matching closer and the index after it."""
    depth = 0
    for k in range(i, len(text)):
        if text[k] == op:
            depth += 1
        elif text[k] == cl:
            depth -= 1
            if depth == 0:
                return text[i + 1:k], k + 1
    return text[i + 1:], len(text)


RUST_FENCE = re.compile(r"^```rust\b.*?^```", re.S | re.M)
STRUCT_DECL = re.compile(r"\b(struct|enum)\s+([A-Z][A-Za-z0-9_]*)\s*(?=[{(;<])")


def struct_index(spec_root: Path) -> dict:
    """Name -> ("struct", [(field, type)]) | ("enum", None) | ("tuple", None) for every Rust type of a fenced rust block."""
    out: dict = {}
    for p in sorted(spec_root.rglob("*.md")):
        text = p.read_text(encoding="utf-8")
        for blk in RUST_FENCE.findall(text):
            code = re.sub(r"/\*.*?\*/", " ", re.sub(r"//[^\n]*", "", blk), flags=re.S)
            for m in STRUCT_DECL.finditer(code):
                kind, name = m.group(1), m.group(2)
                k = m.end()
                if code[k] == "<":
                    _, k = _balanced(code, k, "<", ">")
                    while k < len(code) and code[k].isspace():
                        k += 1
                if k >= len(code):
                    continue
                if kind == "enum":
                    out.setdefault(name, ("enum", None))
                elif code[k] == "{":
                    inner, _ = _balanced(code, k, "{", "}")
                    fields = []
                    for piece in _split_top(inner):
                        piece = re.sub(r"#\[[^\]]*\]", "", piece).strip()
                        piece = re.sub(r"^(pub(\([^)]*\))?\s+)+", "", piece)
                        mm = re.match(r"^([a-z_][a-z0-9_]*)\s*:\s*(.+)$", piece, re.S)
                        if mm:
                            fields.append((mm.group(1), mm.group(2).strip()))
                    out.setdefault(name, ("struct", fields))
                else:
                    out.setdefault(name, ("tuple", None))
    return out


def payload_of(text: str):
    """Read the `Payload` of a cmd: or the `Parameters` of a qry: (mechanical-forms.md section 3.2).

    The field starts with a backtick span. That span is a record `{ f: T, ... }` (optionally after a type or variant name), or a
    type name (`FillInput`, `type:FillInput`), or a type or variant name followed by a dash and a second span that is the record.
    Returns ("record", [(field, type or None)]), ("none", []), ("type", Name), ("alias", "cmd:x.y") or None."""
    t0 = text.strip()
    low = t0.lower()
    if t0.startswith("()") or low.startswith("none") or low.startswith("-"):
        return ("none", [])
    m = re.match(r"^as `?(cmd:[a-z0-9_.]+|qry:[a-z0-9_.]+)", t0)
    if m:
        return ("alias", m.group(1))
    m = re.match(r"^`([^`]*)`(.*)$", t0, re.S)
    if not m:
        return None
    first, rest = m.group(1).strip(), m.group(2)
    rec = None
    if "{" in first:
        rec = first
    elif re.fullmatch(r"(?:type:)?[A-Z][A-Za-z0-9_]*(?:::[A-Za-z0-9_]+)?", first):
        m2 = re.match(r"^\s*[^\w`{]*\s*`(\{[^`]*\})`", rest)
        if m2:
            rec = m2.group(1)
        else:
            return ("type", first[5:] if first.startswith("type:") else first)
    else:
        return None
    i = rec.find("{")
    inner, _ = _balanced(rec, i, "{", "}")
    out = []
    for piece in _split_top(inner):
        mm = re.match(r"^([a-z_][a-z0-9_]*)\s*(?::\s*(.+))?$", piece, re.S)
        if not mm:
            return None
        out.append((mm.group(1), mm.group(2).strip() if mm.group(2) else None))
    return ("record", out)


# ---------------------------------------------------------------------------------------------
# markdown extraction
# ---------------------------------------------------------------------------------------------

HEAD = re.compile(r"^(#{1,6})\s")
ID_ANY = re.compile(r"\b(?:REQ|INV|TEST)-[A-Z]+-\d{3,}\b|\bAC-[A-Z]+-\d{3,}\.\d+\b|\bADR-\d{4}\b")
OQ = re.compile(r"\bOQ-\d{4}-\d+\b")
LIMIT_ATOM = re.compile(r"^limit\.[a-z][a-z0-9_]*$")


def section_of(lines: list[str], start: int) -> tuple[int, int]:
    """(first, end) 0-based line indices of the section whose heading is at 0-based line `start`."""
    level = len(HEAD.match(lines[start]).group(1))
    in_code = False
    end = len(lines)
    for i in range(start + 1, len(lines)):
        if lines[i].strip().startswith("```"):
            in_code = not in_code
            continue
        if in_code:
            continue
        h = HEAD.match(lines[i])
        if h and len(h.group(1)) <= level:
            end = i
            break
    return start, end


def cells(line: str) -> list[str]:
    s = line.strip()
    if s.startswith("|"):
        s = s[1:]
    if s.endswith("|"):
        s = s[:-1]
    return [c.strip() for c in s.split("|")]


def unquote(c: str) -> str:
    c = c.strip()
    if len(c) >= 2 and c[0] == "`" and c[-1] == "`" and "`" not in c[1:-1]:
        return c[1:-1]
    return c


def table_after(lines: list[str], i: int):
    """Header, rows (with 0-based line numbers) of the pipe table that starts after line i."""
    j = i + 1
    while j < len(lines) and not lines[j].strip():
        j += 1
    if j >= len(lines) or not lines[j].lstrip().startswith("|"):
        return None
    header = cells(lines[j])
    if j + 1 >= len(lines) or not re.match(r"^\s*\|[\s:|-]+\|\s*$", lines[j + 1]):
        return None
    rows = []
    k = j + 2
    while k < len(lines) and lines[k].lstrip().startswith("|"):
        rows.append((k, cells(lines[k])))
        k += 1
    return j, header, rows


def blocks(lines: list[str], first: int, end: int):
    """Fenced noema blocks of lines[first:end]: (name, text, 0-based line of the fence)."""
    out, i = [], first
    while i < end:
        m = re.match(r"^```noema(?:\s+(\S+))?\s*$", lines[i].strip())
        if m:
            j = i + 1
            while j < end and not lines[j].strip().startswith("```"):
                j += 1
            out.append((m.group(1), "\n".join(lines[i + 1:j]), i))
            i = j
        i += 1
    return out


DT_HEAD = ["#", "When", "Outcome", "Ref"]
TT_HEAD = ["#", "When", "Template", "Plural", "Ref"]
LT_HEAD = ["Name", "Value", "Unit", "Ref"]
PLURAL = re.compile(r"\{(\w+), plural, one \{([^{}]*)\} other \{([^{}]*)\}\}")
PLACEHOLDER = re.compile(r"\{(\w+)\}")
PLURAL_RULE = "en-1"


# ---------------------------------------------------------------------------------------------
# the checks (called by tools/specval.py)
# ---------------------------------------------------------------------------------------------

def _ref_check(path, ln, ref_cell, defs, errors, what):
    ids = ID_ANY.findall(ref_cell)
    oqs = OQ.findall(ref_cell)
    if not ids and not oqs:
        errors.append(f"{path}:{ln}: form: {what} has an empty Ref cell (cite the REQ or AC id)")
    for i in ids:
        if i not in defs:
            errors.append(f"{path}:{ln}: form: {what} Ref cites {i}, which is not defined")


def scan_unit(path: str, lines: list[str], d, defs, errors):
    """Check the forms inside one cmd:, qry: or ui: or type: section. Returns a summary dict."""
    start = d.line - 1
    first, end = section_of(lines, start)
    kind = d.ident.split(":", 1)[0]
    info = {"decision_rows": 0, "text_rows": 0, "oq": 0, "blocks": [], "decision": False, "text": False,
            "limit_table": [], "err_outcomes": set(), "limit_atoms": set(), "effect_heads": set()}
    ln0 = lambda k: k + 1
    def check_outcome(rk, ot):
        if ot[0] == ":" and ot[1] == ("atom", "err") and ot[2][0] == "atom":
            code = "err:" + ot[2][1]
            if code not in defs:
                errors.append(f"{path}:{ln0(rk)}: form: Outcome names {code}, which no err: definition defines")
            info["err_outcomes"].add(code)
        elif ot[0] == "call" and ot[1] == "pass" and kind == "cmd":
            if len(ot[2]) != 1:
                errors.append(f"{path}:{ln0(rk)}: form: pass(...) takes one argument, the error passed through")
        elif ot[0] == "call" and ot[1] == "ok":
            want = 3 if kind == "cmd" else 1
            if len(ot[2]) != want:
                errors.append(f"{path}:{ln0(rk)}: form: ok(...) of a {kind}: takes {want} arguments "
                              f"({'state, result, effects' if kind == 'cmd' else 'result'}); found {len(ot[2])}")
            elif kind == "cmd" and ot[2][2][0] == "list":
                for el in ot[2][2][1]:
                    if el[0] == "call" and el[1] == "each":
                        if len(el[2]) != 3 or el[2][2][0] != "call":
                            errors.append(f"{path}:{ln0(rk)}: form: each(Xs, X, Effect) takes a list, a variable and an effect constructor call")
                        else:
                            info["effect_heads"].add(el[2][2][1])
                    elif el[0] == "call":
                        info["effect_heads"].add(el[1])
                    else:
                        errors.append(f"{path}:{ln0(rk)}: form: an effect in the list must be a constructor call such as Store(...)")
            elif kind == "cmd":
                errors.append(f"{path}:{ln0(rk)}: form: the third argument of ok(...) is the effect list, a list term")
            for a in atoms_of(ot):
                if a.startswith("limit."):
                    info["limit_atoms"].add(a)
        else:
            errors.append(f"{path}:{ln0(rk)}: form: Outcome must be err:<code>, pass(...) or ok(...)")

    for k in range(first, end):
        s = lines[k].strip()
        if s == "**Effect-result table.**":
            info["effect_result"] = True
            if d.ident != "cmd:effect.result":
                errors.append(f"{path}:{ln0(k)}: form: an effect-result table belongs to cmd:effect.result")
            t = table_after(lines, k)
            if not t:
                errors.append(f"{path}:{ln0(k)}: form: the effect-result table has no pipe table after it")
                continue
            _, header, rows = t
            if header != ER_HEAD:
                errors.append(f"{path}:{ln0(k)}: form: effect-result table header must be {' | '.join(ER_HEAD)}")
                continue
            for n, (rk, c) in enumerate(rows, 1):
                if len(c) != 5:
                    errors.append(f"{path}:{ln0(rk)}: form: effect-result row must have 5 cells")
                    continue
                if c[0] != str(n):
                    errors.append(f"{path}:{ln0(rk)}: form: effect-result row numbers must run 1..n; found {c[0]!r} at row {n}")
                for cell in (c[1], c[2], c[3]):
                    try:
                        parse_term(unquote(cell))
                    except FormError as e:
                        errors.append(f"{path}:{ln0(rk)}: form: effect-result cell is not a term: {e}")
                try:
                    check_outcome(rk, parse_term(unquote(c[3])))
                except FormError:
                    pass
                _ref_check(path, ln0(rk), c[4], defs, errors, "effect-result row")
                info["oq"] += len(OQ.findall(c[4]))
            continue
        if s == "**Decision table.**":
            info["decision"] = True
            if kind not in ("cmd", "qry"):
                errors.append(f"{path}:{ln0(k)}: form: a decision table belongs to a cmd: or qry: section")
            t = table_after(lines, k)
            if not t:
                errors.append(f"{path}:{ln0(k)}: form: the decision table has no pipe table after it")
                continue
            _, header, rows = t
            if header != DT_HEAD:
                errors.append(f"{path}:{ln0(k)}: form: decision table header must be {' | '.join(DT_HEAD)}")
                continue
            info["decision_rows"] = len(rows)
            info["row_terms"] = []
            last_when = None
            for n, (rk, c) in enumerate(rows, 1):
                if len(c) != 4:
                    errors.append(f"{path}:{ln0(rk)}: form: decision row must have 4 cells")
                    continue
                if c[0] != str(n):
                    errors.append(f"{path}:{ln0(rk)}: form: decision row numbers must run 1..n; found {c[0]!r} at row {n}")
                when, out = unquote(c[1]), unquote(c[2])
                wt = ot = None
                try:
                    wt = parse_term(when)
                    last_when = when
                    for a in atoms_of(wt):
                        if a.startswith("limit."):
                            info["limit_atoms"].add(a)
                except FormError as e:
                    errors.append(f"{path}:{ln0(rk)}: form: When cell is not a term: {e}")
                try:
                    ot = parse_term(out)
                except FormError as e:
                    errors.append(f"{path}:{ln0(rk)}: form: Outcome cell is not a term: {e}")
                    continue
                check_outcome(rk, ot)
                for term in (wt, ot):
                    for msg in unreachable_problems(term):
                        errors.append(f"{path}:{ln0(rk)}: form: {msg}")
                info["row_terms"].append((rk, wt, ot))
                _ref_check(path, ln0(rk), c[3], defs, errors, "decision row")
                info["oq"] += len(OQ.findall(c[3]))
            if rows and last_when is not None and last_when.strip() != "true":
                errors.append(f"{path}:{ln0(rows[-1][0])}: form: the last decision row must have the When cell `true` (totality)")
    info["fields"] = d.fields
    return info


ER_HEAD = ["#", "Effect", "Result", "Outcome", "Ref"]
TEXT_MARK = re.compile(r"^\*\*Text table: (ui:[a-z0-9_.]+)\.\*\*$")


# ---------------------------------------------------------------------------------------------
# entity clauses (docs/design/entity-queries.md in Noema, WG-6797; Eidovra adoption WG-6827)
# ---------------------------------------------------------------------------------------------

ENTITY_MEMBERS = ("lookup", "exists", "get", "check", "ids", "all", "count", "has", "lookup_in", "get_in", "ids_in", "all_in",
                  "count_in", "find", "known", "owner", "path", "ordered", "index")   # a home name may not be one of them
ENTITY_CODE = re.compile(r"^[a-z][a-z0-9_]*\.[a-z][a-z0-9_]*$")
ENTITY_WORD = re.compile(r"^[a-z][a-z0-9_]*$")


def _entity_steps(t):
    """A path `[field, at(V), as('Ctor')]` as a list of ("field", name) / ("at", term) / ("as", ctor)."""
    if t[0] != "list":
        raise FormError("entity: a path is a list of steps")
    out = []
    for x in t[1]:
        if x[0] == "atom" and "." not in x[1] and not x[1].startswith("'"):
            out.append(("field", x[1]))
        elif x[0] == "call" and x[1] == "at" and len(x[2]) == 1:
            out.append(("at", x[2][0]))
        elif x[0] == "call" and x[1] == "as" and len(x[2]) == 1 and x[2][0][0] == "atom" and x[2][0][1].startswith("'"):
            out.append(("as", x[2][0][1][1:-1]))
        else:
            raise FormError("entity: a path step is a field name, at(Value) or as('Ctor')")
    if not out:
        raise FormError("entity: a path has at least one step")
    return out


def _entity_code(t):
    if t[0] != "call" or t[1] != "code" or len(t[2]) != 1 or t[2][0][0] != "str":
        raise FormError("entity: code(\"area.name\") takes one string")
    c = t[2][0][1][1:-1]
    if not ENTITY_CODE.match(c) or c.startswith(("err:", "hole:", "refused:")):
        raise FormError(f"entity: the code {c!r} must be <area>.<name>, lower case, without err:, hole: or refused:")
    return c


def _entity_home(t, named):
    """`in(Parent, [Path])` or `via(def, key(Ty))` (optionally `keys(def)`); returns a dict."""
    if t[0] == "call" and t[1] == "in" and len(t[2]) == 2:
        par = t[2][0]
        if par[0] != "atom" and par[0] != "call":
            raise FormError("entity: the parent of in(..) is an entity word or a type")
        return {"kind": "in", "parent": par, "path": _entity_steps(t[2][1])}
    if t[0] == "call" and t[1] == "via" and len(t[2]) in (2, 3):
        d, k = t[2][0], t[2][1]
        if d[0] != "atom" or k[0] != "call" or k[1] != "key" or len(k[2]) != 1:
            raise FormError("entity: via(def, key(Type)) names a resolver and its key type")
        keys = None
        if len(t[2]) == 3:
            kk = t[2][2]
            if kk[0] != "call" or kk[1] != "keys" or len(kk[2]) != 1 or kk[2][0][0] != "atom":
                raise FormError("entity: the third argument of via(..) is keys(def)")
            keys = kk[2][0][1]
        return {"kind": "via", "resolver": d[1], "key": k[2][0], "keys": keys}
    raise FormError("entity: a home is in(Parent, [Path]) or via(Def, key(Type))")


def parse_entity(t):
    """The `entity word :: [options].` clause of a noema block (the spec dialect of the front end's `entity`).

    Returns {word, of, home, code, unique, order, homes, distinct, except}; a malformed clause raises FormError."""
    if t[0] != "entity" or t[1][0] != "::":
        raise FormError("entity: expected `entity word :: [options]`")
    w, rhs = t[1][1], t[1][2]
    if w[0] != "atom" or not ENTITY_WORD.match(w[1]):
        raise FormError("entity: the word is one lower-case segment with no dot")
    if rhs[0] != "list":
        raise FormError("entity: the options are a list")
    out = {"word": w[1], "of": None, "home": None, "code": None, "unique": None, "order": None, "homes": [], "distinct": False,
           "except": [], "key": None}
    for it in rhs[1]:
        if it[0] == "call" and it[1] == "of" and len(it[2]) == 1:
            if out["of"] is not None:
                raise FormError("entity: of(..) twice")
            out["of"] = it[2][0]
        elif it[0] == "call" and it[1] in ("in", "via"):
            if out["home"] is not None:
                raise FormError("entity: an entity has one primary home; further homes are written home(Name, in(..))")
            out["home"] = _entity_home(it, False)
        elif it[0] == "call" and it[1] == "code":
            out["code"] = _entity_code(it)
        elif it[0] == "call" and it[1] == "unique" and len(it[2]) == 1 and it[2][0][0] == "atom":
            out["unique"] = it[2][0][1]
        elif it[0] == "call" and it[1] == "order" and len(it[2]) == 1:
            out["order"] = _entity_steps(it[2][0])
        elif it[0] == "call" and it[1] == "key" and len(it[2]) == 1:
            out["key"] = it[2][0]
        elif it[0] == "atom" and it[1] == "distinct":
            out["distinct"] = True
        elif it[0] == "call" and it[1] == "except" and len(it[2]) == 1 and it[2][0][0] == "list":
            ms = [x[1] for x in it[2][0][1] if x[0] == "atom"]
            if len(ms) != len(it[2][0][1]) or any(m not in ENTITY_MEMBERS for m in ms):
                raise FormError("entity: except([..]) lists member names (" + ", ".join(ENTITY_MEMBERS) + ")")
            out["except"] = ms
        elif it[0] == "call" and it[1] == "home" and len(it[2]) >= 2 and it[2][0][0] == "atom":
            name = it[2][0][1]
            if name in ENTITY_MEMBERS or not ENTITY_WORD.match(name) or any(h["name"] == name for h in out["homes"]):
                raise FormError(f"entity: the home name {name!r} is a member name, is not one lower-case segment, or is used twice")
            h = _entity_home(it[2][1], True)
            h["name"], h["code"] = name, None
            for o in it[2][2:]:
                if o[0] == "call" and o[1] == "code":
                    h["code"] = _entity_code(o)
                else:
                    raise FormError("entity: a further home takes code(..) only")
            out["homes"].append(h)
        else:
            raise FormError("entity: unknown option " + (it[1] if it[0] in ("call", "atom") else str(it[0])))
    if out["of"] is None or out["home"] is None:
        raise FormError("entity: of(Type) and a home (in(..) or via(..)) are required")
    return out


def entity_clauses(text: str):
    """The parsed entity declarations of a block's text; an error in any clause raises FormError."""
    return [parse_entity(t) for t in parse_clauses(text) if t[0] == "entity"]


def scan_file(path: str, lines: list[str], defs, errors, declared_limits, text_tables, all_blocks, used_limits=None, entity_words=None):
    """File-level forms: text tables, limits tables and noema blocks."""
    ln0 = lambda k: k + 1
    fenced, inside = [], False
    for raw in lines:
        if raw.strip().startswith("```"):
            inside = not inside
            fenced.append(True)
        else:
            fenced.append(inside)
    for k, raw in enumerate(lines):
        if fenced[k]:
            continue
        s = raw.strip()
        m = TEXT_MARK.match(s)
        if m:
            uid = m.group(1)
            if uid not in defs:
                errors.append(f"{path}:{ln0(k)}: form: text table names {uid}, which is not defined")
            t = table_after(lines, k)
            if not t:
                errors.append(f"{path}:{ln0(k)}: form: the text table has no pipe table after it")
                continue
            _, header, rows = t
            if header != TT_HEAD:
                errors.append(f"{path}:{ln0(k)}: form: text table header must be {' | '.join(TT_HEAD)}")
                continue
            if uid in text_tables:
                errors.append(f"{path}:{ln0(k)}: form: {uid} has a second text table")
            text_tables[uid] = {"rows": len(rows), "oq": 0, "line": ln0(k)}
            last_when = None
            for n, (rk, c) in enumerate(rows, 1):
                if len(c) != 5:
                    errors.append(f"{path}:{ln0(rk)}: form: text row must have 5 cells")
                    continue
                if c[0] != str(n):
                    errors.append(f"{path}:{ln0(rk)}: form: text row numbers must run 1..n (precedence order); found {c[0]!r}")
                try:
                    parse_term(unquote(c[1]))
                    last_when = unquote(c[1])
                except FormError as e:
                    errors.append(f"{path}:{ln0(rk)}: form: When cell is not a term: {e}")
                tpl = unquote(c[2])
                if not (len(tpl) >= 2 and tpl[0] == '"' and tpl[-1] == '"'):
                    errors.append(f"{path}:{ln0(rk)}: form: Template must be a double-quoted string")
                    continue
                body = tpl[1:-1]
                plurals = {m2.group(1) for m2 in PLURAL.finditer(body)}
                rest = PLURAL.sub("", body)
                if re.search(r"[{}]", PLACEHOLDER.sub("", rest)):
                    errors.append(f"{path}:{ln0(rk)}: form: Template has a malformed placeholder")
                listed = {}
                plural_cell = unquote(c[3])
                if plural_cell != "-":
                    for part in plural_cell.split(","):
                        m3 = re.fullmatch(rf"\s*(\w+) \(({PLURAL_RULE})\)\s*", part)
                        if not m3:
                            errors.append(f"{path}:{ln0(rk)}: form: Plural cell must be `-` or `name ({PLURAL_RULE})` entries")
                            break
                        listed[m3.group(1)] = m3.group(2)
                if set(listed) != plurals:
                    errors.append(f"{path}:{ln0(rk)}: form: the plural placeholders {sorted(plurals)} and the Plural cell "
                                  f"{sorted(listed)} differ")
                _ref_check(path, ln0(rk), c[4], defs, errors, "text row")
                text_tables[uid]["oq"] += len(OQ.findall(c[4]))
            if rows and last_when is not None and last_when.strip() != "true":
                errors.append(f"{path}:{ln0(rows[-1][0])}: form: the last text row must have the When cell `true` (totality)")
        elif s == "**Limits table.**":
            t = table_after(lines, k)
            if not t:
                errors.append(f"{path}:{ln0(k)}: form: the limits table has no pipe table after it")
                continue
            _, header, rows = t
            if header != LT_HEAD:
                errors.append(f"{path}:{ln0(k)}: form: limits table header must be {' | '.join(LT_HEAD)}")
                continue
            for rk, c in rows:
                if len(c) != 4:
                    errors.append(f"{path}:{ln0(rk)}: form: limits row must have 4 cells")
                    continue
                name = unquote(c[0])
                if not LIMIT_ATOM.match(name):
                    errors.append(f"{path}:{ln0(rk)}: form: limit name {name!r} must be limit.<snake_case>")
                try:
                    parse_term(unquote(c[1]))
                except FormError as e:
                    errors.append(f"{path}:{ln0(rk)}: form: limit value is not a term: {e}")
                _ref_check(path, ln0(rk), c[3], defs, errors, "limits row")
                if name in declared_limits:
                    errors.append(f"{path}:{ln0(rk)}: form: limit {name} is already declared at {declared_limits[name]}")
                declared_limits[name] = f"{path}:{ln0(rk)}"
    seen = {}
    for name, text, fk in blocks(lines, 0, len(lines)):
        if not name:
            errors.append(f"{path}:{ln0(fk)}: form: a noema block needs a name after the fence")
            continue
        if name in seen:
            errors.append(f"{path}:{ln0(fk)}: form: noema block {name} is already defined at line {seen[name]}")
        seen[name] = ln0(fk)
        try:
            cl = parse_clauses(text)
            if not cl:
                errors.append(f"{path}:{ln0(fk)}: form: the noema block {name} holds no clause")
            for msg in negation_problems(text):
                errors.append(f"{path}:{ln0(fk)}: form: noema block {name}: {msg}")
            for t in cl:
                if t[0] == "entity":
                    try:
                        ed = parse_entity(t)
                    except FormError as e:
                        errors.append(f"{path}:{ln0(fk)}: form: noema block {name}: {e}")
                        continue
                    if entity_words is not None:
                        if ed["word"] in entity_words:
                            errors.append(f"{path}:{ln0(fk)}: form: noema block {name}: the entity word {ed['word']} is already declared at {entity_words[ed['word']]}")
                        entity_words.setdefault(ed["word"], f"{path}:{ln0(fk)}")
                for msg in unreachable_problems(t):
                    errors.append(f"{path}:{ln0(fk)}: form: noema block {name}: {msg}")
                for a in atoms_of(t):
                    if a.startswith("limit.") and used_limits is not None:
                        used_limits.setdefault(a, f"{path}:{ln0(fk)}")
        except FormError as e:
            errors.append(f"{path}:{ln0(fk)}: form: noema block {name}: {e}")
        all_blocks.append((name, path, ln0(fk)))

UNREACHABLE = "unreachable"
REASON_TEXT = re.compile(r"^[a-z][a-z0-9_-]*(\.[a-z][a-z0-9_-]*)*$")


def unreachable_problems(t, acc=None):
    """Refusals of `unreachable(...)` in a term (mechanical-forms.md section 2, WG-6769): exactly one string literal, a
    lower-case dotted reason. A bare `unreachable` is refused. Returns the list of problems (empty when the term is well formed)."""
    acc = [] if acc is None else acc
    if not isinstance(t, tuple) or not t:
        return acc
    k = t[0]
    if k == "atom" and t[1] == UNREACHABLE:
        acc.append("unreachable must be called with its reason, unreachable(\"reason\")")
    elif k == "call":
        if t[1] == UNREACHABLE:
            args = t[2]
            if len(args) != 1 or args[0][0] != "str":
                acc.append("unreachable takes exactly one string literal, the reason")
            elif not REASON_TEXT.match(args[0][1][1:-1]):
                acc.append(f"unreachable reason {args[0][1]} must be lower-case dotted text, such as \"sim.state_after.run-failed\"")
        for a in t[2]:
            unreachable_problems(a, acc)
    elif k == "list":
        for a in t[1]:
            unreachable_problems(a, acc)
    elif k not in ("num", "str", "var"):
        for a in t[1:]:
            unreachable_problems(a, acc)
    return acc


def split_ids(text: str, pattern: re.Pattern) -> list[str]:
    return pattern.findall(text)


EFF = re.compile(r"\beff:[A-Z][A-Za-z0-9]*")
REQ_ID = re.compile(r"\bREQ-[A-Z]+-\d{3,}\b")
LIM = re.compile(r"\blimit\.[a-z][a-z0-9_]*")


def payload_fields(ident, defs, structs, seen=()):
    """The (field, type) pairs a cmd: or qry: declares, or an error string. The type of a field may be None (unstated)."""
    d = defs[ident][0]
    text = d.fields.get("Payload") if ident.startswith("cmd:") else d.fields.get("Parameters")
    if text is None:
        return f"has no {'Payload' if ident.startswith('cmd:') else 'Parameters'} field"
    got = payload_of(text)
    if got is None:
        return "states its payload in no form of mechanical-forms.md section 3.2"
    if got[0] in ("record", "none"):
        return got[1]
    if got[0] == "alias":
        if got[1] not in defs or got[1] in seen:
            return f"names {got[1]} as its payload, which is not defined"
        return payload_fields(got[1], defs, structs, seen + (ident,))
    kind = structs.get(got[1])
    if kind is None:
        return f"names the payload type {got[1]}, which no Rust block declares"
    if kind[0] != "struct":
        return f"names the payload type {got[1]}, which is not a struct with named fields"
    return kind[1]


def check_context(ident, d, info, defs, structs, errors):
    """Every variable of a decision table is declared context, a payload field, or bound in the row (section 3.2)."""
    pf = payload_fields(ident, defs, structs)
    where = f"{d.path}:{d.field_line.get('Payload', d.field_line.get('Parameters', d.line))}"
    if isinstance(pf, str):
        errors.append(f"{where}: form: {ident} {pf}")
        return
    names = set()
    for fname, ftype in pf:
        names.add(field_var(fname))
        if ftype is None:
            errors.append(f"{where}: form: payload field {fname} of {ident} has no type")
    allowed = names | set(CONTEXT_VARS) | {PAYLOAD_VAR}
    seen = set()
    for rk, wt, ot in info.get("row_terms", []):
        for term in (wt, ot):
            if term is None:
                continue
            for v in free_vars(term):
                if v not in allowed and v not in seen:
                    seen.add(v)
                    errors.append(f"{d.path}:{rk + 1}: form: {ident} uses the variable {v}, which is not declared context "
                                  f"({', '.join(sorted(CONTEXT_VARS))}), a payload field or bound in the row")


def check_forms(defs, errors, spec_root: Path, rel_fn=None) -> dict:
    """Validate every form in the spec. Returns the summaries the census reads."""
    markers = ("**Decision table.**", "**Text table: ", "**Limits table.**", "```noema", "```formal", "```test", "**Formal:**", "**Test:**")
    files = {}
    for p in sorted(spec_root.rglob("*.md")):
        text = p.read_text(encoding="utf-8")
        if any(m in text for m in markers) or "**Generator:**" in text or "**Gating:**" in text:
            files[p.relative_to(spec_root).as_posix()] = text.splitlines()
    summaries, declared_limits, text_tables, all_blocks, used_limits = {}, {}, {}, [], {}
    entity_words: dict = {}
    for path, lines in files.items():
        scan_file(path, lines, defs, errors, declared_limits, text_tables, all_blocks, used_limits, entity_words)
    for name, where in sorted(used_limits.items()):
        if name not in declared_limits:
            errors.append(f"{where}: form: a noema block uses {name}, which no Limits table declares")
    for ident, ds in defs.items():
        d = ds[0]
        if d.how != "heading" or d.path not in files or ident.split(":", 1)[0] not in ("cmd", "qry", "type"):
            continue
        lines = files[d.path]
        first, end = section_of(lines, d.line - 1)
        seg = "\n".join(lines[first:end])
        has_form = any(m in seg for m in ("**Decision table.**", "```noema"))
        if not has_form and "Gating" not in d.fields and "Limits" not in d.fields and "Generator" not in d.fields:
            continue
        info = scan_unit(d.path, lines, d, defs, errors)
        info["blocks"] = [(n, ln) for n, _, fk in blocks(lines, first, end) for ln in (fk + 1,) if n]
        for _, text, _fk in blocks(lines, first, end):
            try:
                for t in parse_clauses(text):
                    for a in atoms_of(t):
                        if a.startswith("limit."):
                            info["limit_atoms"].add(a)
            except FormError:
                pass
        summaries[d.ident] = info
    vectors = set()
    for rel in VECTOR_FILES:
        vp = spec_root / rel
        if vp.exists():
            vectors.update(VECTOR_DEF.findall(vp.read_text(encoding="utf-8")))
    summaries_crit = check_criterion_forms(files, defs, errors, vectors)
    # field rules, after all limit tables are known
    structs = struct_index(spec_root)
    for ident, info in summaries.items():
        d = defs[ident][0]
        kind = ident.split(":", 1)[0]
        f = d.fields
        if kind in ("cmd", "qry") and info["decision"]:
            check_context(ident, d, info, defs, structs, errors)
            for need in ("Gating", "Effects", "Limits") if kind == "cmd" else ("Gating", "Limits"):
                if need not in f:
                    errors.append(f"{d.path}:{d.line}: form: {ident} has a decision table but no {need} field")
            sat = set(REQ_ID.findall(f.get("Satisfies", "")))
            gate = set(REQ_ID.findall(f.get("Gating", "")))
            if "Gating" in f:
                if not sat <= gate:
                    errors.append(f"{d.path}:{d.field_line.get('Gating', d.line)}: form: Gating of {ident} misses "
                                  f"{sorted(sat - gate)} named by its Satisfies field")
                for r in sorted(gate):
                    if r not in defs:
                        errors.append(f"{d.path}:{d.field_line.get('Gating', d.line)}: form: Gating names {r}, which is not defined")
            errs_field = set(re.findall(r"\berr:[a-z][a-z0-9_]*(?:\.[a-z][a-z0-9_]*)+", f.get("Errors", "")))
            missing = errs_field - info["err_outcomes"]
            extra = info["err_outcomes"] - errs_field
            for e in sorted(missing):
                errors.append(f"{d.path}:{d.field_line.get('Errors', d.line)}: form: {ident} lists {e} in Errors but no decision "
                              f"row has it as the outcome (unreachable code)")
            for e in sorted(extra):
                errors.append(f"{d.path}:{d.line}: form: {ident} has a row with outcome {e}, which its Errors field does not list")
            if kind == "cmd" and "Effects" in f:
                eff = f["Effects"].strip().strip("`")
                declared = set(EFF.findall(eff))
                if eff.rstrip(".") != "none" and not declared:
                    errors.append(f"{d.path}:{d.field_line['Effects']}: form: Effects must be `none` or a list of eff: ids")
                for e in declared:
                    if e not in defs:
                        errors.append(f"{d.path}:{d.field_line['Effects']}: form: Effects names {e}, which is not defined")
                heads = {"eff:" + h for h in info["effect_heads"]}
                for e in sorted(heads - declared):
                    errors.append(f"{d.path}:{d.line}: form: an outcome emits {e}, which the Effects field of {ident} does not list")
            if "Limits" in f:
                lim = f["Limits"].strip().strip("`")
                names = set(LIM.findall(lim))
                if lim.rstrip(".") != "none" and not names:
                    errors.append(f"{d.path}:{d.field_line['Limits']}: form: Limits must be `none` or a list of limit.<name>")
                for n in sorted(names):
                    if n not in declared_limits:
                        errors.append(f"{d.path}:{d.field_line['Limits']}: form: {ident} names {n}, which no Limits table declares")
                for n in sorted(info["limit_atoms"] - names):
                    errors.append(f"{d.path}:{d.line}: form: the table of {ident} uses {n}, which its Limits field does not list")
                for n in sorted(names - info["limit_atoms"]):
                    errors.append(f"{d.path}:{d.field_line['Limits']}: form: Limits of {ident} lists {n}, which no row uses")
        if "Generator" in f:
            g = f["Generator"].strip().strip("`")
            if not re.fullmatch(r"gen\.[A-Za-z0-9_.]+", g):
                errors.append(f"{d.path}:{d.field_line['Generator']}: form: Generator must name a block gen.<Name>")
            elif g not in [b[0] for b in info["blocks"]]:
                errors.append(f"{d.path}:{d.field_line['Generator']}: form: {ident} names the Generator {g}, but the section has no noema block of that name")
    return {"summaries": summaries, "limits": declared_limits, "text_tables": text_tables, "blocks": all_blocks, "criteria": summaries_crit}


# ---------------------------------------------------------------------------------------------
# the formal and test forms of a criterion (ADR-1171, mechanical-forms.md section 10)
# ---------------------------------------------------------------------------------------------

# The `Verification` word of a criterion decides the form: a statement kind takes a `formal` block, a test kind a `test` block.
FORMAL_METHODS = {"property", "unit", "exhaustive", "numerical", "static-analysis", "fuzz"}
TEST_METHODS = {"integration", "golden-image", "snapshot", "replay", "round-trip", "ui-interaction", "mcp-contract",
                "perf-regression", "conformance", "inspection", "human-visual"}
# kind -> (required keys, optional keys) of the clauses `key := Term.` of a `test` block
TEST_FORMS = {
    "ui_interaction": (("given", "do", "expect"), ()),
    "golden_image": (("given", "golden", "tolerance"), ("do", "expect")),
    "snapshot": (("given", "golden"), ("do", "expect", "tolerance")),
    "integration": (("given", "do", "expect"), ()),
    "replay": (("given", "expect"), ("do",)),
    "round_trip": (("given", "forward", "backward", "expect"), ("samples",)),
    "perf_regression": (("workload", "hardware", "percentile", "threshold"), ("runs", "pass_share", "expect")),
    # ADR-1176: an exact count of work units against a threshold; no hardware, percentile or pass share
    "counted": (("workload", "unit", "threshold"), ("given", "runs", "expect")),
    "mcp_contract": (("given", "do", "expect"), ()),
    "conformance": (("given", "reference", "expect"), ("tolerance",)),
    "inspection": (("procedure", "expect"), ()),
    "human_visual": (("procedure", "expect"), ()),
}
LIST_KEYS = ("given", "do", "expect")
FORMAL_KEYS = ("statement", "evidence")
EVIDENCE_FORMS = ("sampled", "sampled_share", "sampled_each", "timed", "universal", "exhaustive", "concrete", "static")
# a `test` block of a verification word may use these kinds besides the word itself (ADR-1176)
EXTRA_KINDS = {"perf-regression": ("counted",)}
VECTOR_KEYS = ("reference", "golden", "expect")   # the keys of a `test` block that may name a `vector("V-..")`
VECTOR_FILES = ("implementation/dependency-edges.md", "verification/test-data.md")
VECTOR_DEF = re.compile(r"`(V-[A-Z0-9]+(?:-[A-Z0-9]+)*)`")
LAMBDA_FNS = ("array.all", "array.any", "array.filter", "array.count", "array.map")   # `X => P` binds X in P (section 2)
CRIT_FENCE = re.compile(r"^```(formal|test)\s*$")
CRIT_ID = re.compile(r"\b(?:AC|REQ|INV|TEST|ADR)-[A-Z]+-\d+(?:\.\d+)?\b|\b(?:AC|REQ|INV|TEST)-[A-Z]+-\d+\b|\bui:[a-z][a-z0-9_.]*[a-z0-9_]")


def method_of(d) -> str:
    """The verification word of an AC or INV (`property`, `golden-image`, ...)."""
    v = d.fields.get("Verification", "").strip().strip("`").split()[0:1]
    return v[0].rstrip(".,;").lower() if v else ""


def form_of_method(method: str):
    """`formal`, `test` or None for a verification word."""
    return "formal" if method in FORMAL_METHODS else "test" if method in TEST_METHODS else None


def criterion_blocks(lines: list[str], first: int, end: int):
    """The fenced `formal` and `test` blocks of lines[first:end]: (info, text, 0-based line of the fence)."""
    out, i = [], first
    while i < end:
        m = CRIT_FENCE.match(lines[i].strip())
        if m:
            j = i + 1
            while j < end and not lines[j].strip().startswith("```"):
                j += 1
            out.append((m.group(1), "\n".join(lines[i + 1:j]), i))
            i = j
        i += 1
    return out


def _keyed_clauses(text: str, allowed) -> dict:
    out = {}
    for t in parse_clauses(text):
        if t[0] != ":=" or t[1][0] != "atom":
            raise FormError("every clause must be `key := Term.`")
        k = t[1][1]
        if k not in allowed:
            raise FormError(f"unknown key {k!r}; the keys here are {', '.join(allowed)}")
        if k in out:
            raise FormError(f"key {k!r} written twice")
        out[k] = t[2]
    return out


def statement_problems(t, bound=frozenset(), top=True) -> list[str]:
    """Problems of a statement: `all(X, Type, S)`, `S => S`, `S & S`, `holds(Term)` or `A ~~ B`; free variables are errors."""
    if t[0] == "call" and t[1] == "all":
        a = t[2]
        if len(a) != 3 or a[0][0] != "var" or a[0][1] == "_":
            return ["all(X, Type, Statement) takes a variable, a type and a statement"]
        if a[0][1] in bound:
            return [f"the variable {a[0][1]} is quantified twice"]
        return refinement_problems(a[1]) + statement_problems(a[2], bound | {a[0][1]}, False)
    if t[0] in ("=>", "&"):
        return statement_problems(t[1], bound, False) + statement_problems(t[2], bound, False)
    if t[0] == "call" and t[1] == "holds":
        if len(t[2]) != 1:
            return ["holds(Term) takes one term"]
        return [f"the variable {v} is not quantified" for v in free_vars(t[2][0], bound)]
    if t[0] == "~~":
        return [f"the variable {v} is not quantified" for v in free_vars(t[1], bound) + free_vars(t[2], bound)]
    return ["a statement is all(X, Type, S), S => S, S & S, holds(Term) or A ~~ B"]


REFINEMENTS = ("range", "one_of")


def is_refinement(t) -> bool:
    """A bounded domain of a quantifier (WG-6982): `range(T, Lo, Hi)`, `one_of(T, [V, ..])`, `array(R, Lo, Hi)` over a type or a
    refinement `R`, or a tuple `(R1, R2, ..)` of which at least one element is a refinement."""
    if t[0] == "call" and t[1] in REFINEMENTS:
        return True
    if t[0] == "call" and t[1] == "array" and len(t[2]) == 3:
        return True
    if t[0] == ",":
        return any(is_refinement(x) for x in _commas(t))
    return False


def _commas(t):
    return _commas(t[1]) + _commas(t[2]) if t[0] == "," else [t]


def refinement_problems(t) -> list[str]:
    """Problems of a refinement type term (mechanical-forms section 10.2, bounded domains)."""
    if t[0] == "call" and t[1] == "range":
        if len(t[2]) != 3 or t[2][0][0] != "atom" or t[2][0][1] not in RANGE_BASES:
            return [f"range(T, Lo, Hi) takes an integer type or f64 ({', '.join(RANGE_BASES)}) and two bounds"]
        return []
    if t[0] == "call" and t[1] == "one_of":
        if len(t[2]) != 2 or t[2][1][0] != "list" or not t[2][1][1]:
            return ["one_of(T, [V1, ..]) takes a type and a non-empty list of values"]
        return []
    if t[0] == "call" and t[1] == "array" and len(t[2]) == 3:
        return refinement_problems(t[2][0])
    if t[0] == ",":
        return [p for x in _commas(t) for p in refinement_problems(x)]
    return []


RANGE_BASES = ("u8", "u16", "u32", "u64", "i8", "i16", "i32", "i64", "int", "f64")


def refinement_base(t):
    """The type term a refinement narrows."""
    if t[0] == "call" and t[1] in REFINEMENTS:
        return t[2][0]
    if t[0] == "call" and t[1] == "array" and len(t[2]) == 3:
        return ("call", "array", [refinement_base(t[2][0])])
    if t[0] == ",":
        xs = [refinement_base(x) for x in _commas(t)]
        out = xs[-1]
        for x in reversed(xs[:-1]):
            out = (",", x, out)
        return out
    return t


def refinement_guard(t, x, fresh):
    """The boolean term that holds when the value `x` (a term) lies in the refinement `t`, or None when `t` is a plain type.
    `fresh()` returns a new variable name."""
    if t[0] == "call" and t[1] == "range":
        lo, hi = t[2][1], t[2][2]
        return ("and", ("=<", lo, x), ("=<", x, hi))
    if t[0] == "call" and t[1] == "one_of":
        vs = t[2][1][1]
        g = ("==", x, vs[0])
        for v in vs[1:]:
            g = ("or", g, ("==", x, v))
        return g
    if t[0] == "call" and t[1] == "array" and len(t[2]) == 3:
        n = ("call", "array.len", [x])
        g = ("and", ("=<", t[2][1], n), ("=<", n, t[2][2]))
        y = ("var", fresh())
        inner = refinement_guard(t[2][0], y, fresh)
        if inner is not None:
            g = ("and", g, ("call", "array.all", [x, ("=>", y, inner)]))
        return g
    if t[0] == ",":
        parts = _commas(t)
        if len(parts) != 2:
            raise FormError("a tuple refinement is a pair; for more elements quantify each with its own all(..) (the term grammar reads (A, (B, C)) as a triple)")
        gs = [g for g in (refinement_guard(parts[0], ("call", "fst", [x]), fresh),
                          refinement_guard(parts[1], ("call", "snd", [x]), fresh)) if g is not None]
        if not gs:
            return None
        return gs[0] if len(gs) == 1 else ("and", gs[0], gs[1])
    return None


def domain_text(t) -> str:
    """The canonical text of a refinement for the evidence row, read by the runner to sample inside the domain."""
    if t[0] == "num":
        return t[1]
    if t[0] in ("atom", "var"):
        return t[1]
    if t[0] == "call":
        return f"{t[1]}({', '.join(domain_text(a) for a in t[2])})"
    if t[0] == "list":
        return "[" + ", ".join(domain_text(a) for a in t[1]) + "]"
    if t[0] == ",":
        return "(" + ", ".join(domain_text(a) for a in _commas(t)) + ")"
    if t[0] == "str":
        return t[1]
    if len(t) == 3:
        return f"{domain_text(t[1])} {t[0]} {domain_text(t[2])}"
    return str(t)


def has_all(t) -> bool:
    if t[0] == "call" and t[1] == "all":
        return True
    if t[0] in ("=>", "&"):
        return has_all(t[1]) or has_all(t[2])
    return False


def outer_all(t):
    """The outermost quantifier `(variable, type term, body)` of a statement, or None."""
    if t[0] == "call" and t[1] == "all" and len(t[2]) == 3 and t[2][0][0] == "var":
        return t[2][0][1], t[2][1], t[2][2]
    return None


def conjuncts(t) -> list:
    """The top-level conjuncts of a statement (`S1 & S2 & S3`), outside any quantifier."""
    return conjuncts(t[1]) + conjuncts(t[2]) if t[0] == "&" else [t]


def evidence_pairs(stmt, ev):
    """[(conjunct, evidence)] of a statement and its evidence: one evidence term per top-level conjunct, a list when there are several."""
    cs = conjuncts(stmt)
    evs = ev[1] if ev[0] == "list" else [ev]
    if len(cs) != len(evs):
        raise FormError(f"the statement has {len(cs)} top-level conjunct(s) and evidence has {len(evs)} entr{'y' if len(evs) == 1 else 'ies'}; "
                        "write evidence := [E1, E2] with one entry per conjunct")
    return list(zip(cs, evs))


def negation_problems(text: str) -> list[str]:
    """`\\+` binds at 900, looser than `and` and `or`: `\\+ A and B` is `\\+ (A and B)`. A negation followed by `and`, `or`, `;`, `->` or `,`
    after its operand (the operand ends at the comparison level) is refused: write `(\\+ A) and B`."""
    toks = lex(text)
    out = []
    for i, (k, x) in enumerate(toks):
        if x == "\\+" and k == "sym":
            try:
                p = _P(toks[i + 1:])
                p.term(700)
            except FormError:
                continue
            nk, nx = p.peek()
            if nx in ("and", "or", ";", "->"):
                out.append(f"a bare \\+ is followed by {nx!r}, which it absorbs: write (\\+ X) {nx} Y with the negation in its own parentheses")
    return out


def parse_formal(text: str) -> dict:
    """The clauses of a `formal` block as {key: term}; raises FormError on a malformed block."""
    c = _keyed_clauses(text, FORMAL_KEYS)
    for k in FORMAL_KEYS:
        if k not in c:
            raise FormError(f"missing clause {k}")
    return c


def evidence_problems(ev, stmt) -> list[str]:
    """Problems of an `evidence` term against the statement it covers (one conjunct)."""
    k = ev[1] if ev[0] == "call" else ev[1] if ev[0] == "atom" else None
    args = ev[2] if ev[0] == "call" else []
    if k not in EVIDENCE_FORMS:
        return [f"evidence is one of sampled(gen.Name, N), sampled(gen.Name, N, \"Key\"), sampled_share(gen.Name, N, P), sampled_each(gen.Name, N), timed(gen.Name, Seconds), universal, exhaustive, concrete, static(Tool); found {k!r}"]
    if k in ("sampled_share", "sampled_each"):
        g = args[0] if args else None
        gname = g[1] if g and g[0] in ("atom", "call") else ""
        n_ok = len(args) >= 2 and args[1][0] == "num" and args[1][1].isdigit() and int(args[1][1]) >= 1
        if k == "sampled_share":
            if len(args) not in (3, 4) or not gname.startswith("gen.") or not n_ok or (len(args) == 4 and args[3][0] != "str"):
                return ["sampled_share takes a generator gen.Name, a count N of 1 or more, a share P in percent and an optional string key"]
            if not (args[2][0] == "num" and args[2][1].isdigit() and 1 <= int(args[2][1]) <= 99):
                return ["the share of sampled_share is an integer 1..99; a statement that holds in every case is sampled(Gen, N) and 100 % is never written as a share"]
            if outer_all(stmt) is None:
                return ["sampled_share evidence needs a statement whose outermost form is all(X, Type, S)"]
            return []
        if len(args) not in (2, 3) or not gname.startswith("gen.") or not n_ok or (len(args) == 3 and args[2][0] != "str"):
            return ["sampled_each takes a generator gen.Name, a count N of 1 or more per stratum and an optional string key"]
        oa = outer_all(stmt)
        if oa is None or outer_all(oa[2]) is None:
            return ["sampled_each evidence needs a statement all(K, Stratum, all(X, Type, S)): the outer quantifier ranges over the finite stratum type"]
        return []
    if k == "sampled" and args and args[0][0] == "num":
        # sampled(N) or sampled(N, "Key") (WG-6982): N cases drawn by the runner from the quantified type or its refinement
        if not args[0][1].isdigit() or int(args[0][1]) < 1 or len(args) > 2 or (len(args) == 2 and args[1][0] != "str"):
            return ["sampled(N) takes a count N of 1 or more and an optional string key"]
        if outer_all(stmt) is None:
            return ["sampled evidence needs a statement whose outermost form is all(X, Type, S)"]
        return []
    if k in ("sampled", "timed"):
        g = args[0] if args else None
        gname = g[1] if g and g[0] in ("atom", "call") else ""
        if len(args) not in ((2, 3) if k == "sampled" else (2,)) or not gname.startswith("gen.") \
                or args[1][0] != "num" or not args[1][1].isdigit() or int(args[1][1]) < 1 or (len(args) == 3 and args[2][0] != "str"):
            return [f"{k} takes a generator gen.Name or gen.Name(Args), a count of 1 or more" + (" and an optional string key" if k == "sampled" else " (seconds)")]
        if outer_all(stmt) is None:
            return [f"{k} evidence needs a statement whose outermost form is all(X, Type, S)"]
    elif k in ("exhaustive", "universal"):
        if ev[0] != "atom":
            return [f"{k} takes no argument"]
        if outer_all(stmt) is None:
            return [f"{k} evidence needs a statement whose outermost form is all(X, Type, S)"]
    elif k == "concrete":
        if ev[0] != "atom":
            return ["concrete takes no argument"]
        if has_all(stmt):
            return ["concrete evidence is for a statement with no quantifier"]
    elif k == "static":
        if len(args) != 1 or args[0][0] not in ("atom", "str"):
            return ["static takes one tool name"]
    return []


def parse_test(text: str):
    """(kind, {key: term}) of a `test` block; raises FormError on a malformed block."""
    allowed = {"kind"} | {k for req, opt in TEST_FORMS.values() for k in req + opt}
    c = _keyed_clauses(text, sorted(allowed))
    kd = c.get("kind")
    if kd is None or kd[0] != "atom" or kd[1] not in TEST_FORMS:
        raise FormError(f"kind must be one of {', '.join(sorted(TEST_FORMS))}")
    req, opt = TEST_FORMS[kd[1]]
    for k in req:
        if k not in c:
            raise FormError(f"a {kd[1]} test needs the clause {k}")
    for k in c:
        if k != "kind" and k not in req + opt:
            raise FormError(f"a {kd[1]} test has no clause {k}")
    for k in LIST_KEYS:
        if k in c and (c[k][0] != "list" or not c[k][1]):
            raise FormError(f"{k} must be a non-empty list [..]")
    if "percentile" in c:
        pc = c["percentile"]
        ok_p = lambda n: n[0] == "num" and n[1].isdigit() and 1 <= int(n[1]) <= 100
        if pc[0] == "list":
            # ADR-1176 note: a list of percentiles pairs element-wise with a list threshold of the same length
            if not pc[1] or not all(ok_p(n) for n in pc[1]):
                raise FormError("percentile must be an integer 1..100 or a non-empty list of them")
            th = c.get("threshold")
            if th is None or th[0] != "list" or len(th[1]) != len(pc[1]):
                raise FormError("a list of percentiles needs a list threshold of the same length")
        elif not ok_p(pc):
            raise FormError("percentile must be an integer 1..100 or a non-empty list of them")
    if "samples" in c and not (c["samples"][0] == "num" and c["samples"][1].isdigit() and int(c["samples"][1]) >= 1):
        raise FormError("samples must be an integer of 1 or more")
    return kd[1], c


def _walk(t):
    """Every tuple node of a parsed term, the term itself first."""
    if isinstance(t, tuple) and t:
        yield t
        for a in t[1:]:
            yield from (_walk(a) if isinstance(a, tuple) else ())
            if isinstance(a, list):
                for b in a:
                    yield from _walk(b)
    elif isinstance(t, list):
        for b in t:
            yield from _walk(b)


def vector_problems(c: dict, vectors) -> list[str]:
    """`vector("V-ID")` names a test-data vector: it is allowed in the keys reference, golden and expect, takes one string, and the id is defined."""
    out = []
    for k, v in c.items():
        for n in _walk(v):
            if n[0] == "call" and n[1] == "vector":
                if k not in VECTOR_KEYS:
                    out.append(f"vector(..) is allowed in {', '.join(VECTOR_KEYS)}, not in {k}")
                elif len(n[2]) != 1 or n[2][0][0] != "str":
                    out.append('vector takes one string, the vector id: vector("V-ENV-FINGERPRINT")')
                elif n[2][0][1].strip('"') not in vectors:
                    out.append(f"the vector {n[2][0][1]} is not defined (the generated-vectors table of implementation/dependency-edges.md or verification/test-data.md)")
    return out


def not_err_problems(terms) -> list[str]:
    """`not_err(F, "code")`: F is a cmd: or qry: call and the code a string without the `err:` prefix; `vector` is a test-block term only."""
    out = []
    for t in terms:
        for n in _walk(t):
            if n[0] == "call" and n[1] == "not_err":
                if len(n[2]) != 2 or n[2][1][0] != "str" or n[2][1][1].strip('"').startswith("err:"):
                    out.append('not_err(Function, "code") takes a function call and the error code as a string without the err: prefix')
    return out


def formal_vector_problems(c: dict) -> list[str]:
    return ["vector(..) is a term of test blocks only"] if any(n[0] == "call" and n[1] == "vector" for v in c.values() for n in _walk(v)) else []


def check_criterion_forms(files: dict, defs, errors, vectors=frozenset()) -> dict:
    """The `formal` and `test` blocks of every AC and INV (check 11 of mechanical-forms.md section 9); returns counts."""
    counts = {"formal": 0, "test": 0, "question": 0}
    for ident, ds in sorted(defs.items()):
        d = ds[0]
        if d.how != "heading" or not ident.startswith(("AC-", "INV-")) or d.path not in files:
            continue
        lines = files[d.path]
        first, end = section_of(lines, d.line - 1)
        blocks_ = criterion_blocks(lines, first, end)
        where = f"{d.path}:{d.line}"
        method = method_of(d)
        want = form_of_method(method)
        question = [k for k in ("Formal", "Test") if d.fields.get(k, "").lstrip().startswith("?")]
        if question:
            if blocks_:
                errors.append(f"{where}: form: {ident} has both a `?` question and a block")
            counts["question"] += 1
            if not d.fields[question[0]].lstrip()[1:].strip():
                errors.append(f"{where}: form: the `?` of {ident} must be followed by the question")
            continue
        if not blocks_:
            continue
        if len(blocks_) > 1:
            errors.append(f"{where}: form: {ident} has {len(blocks_)} formal or test blocks, at most one is allowed")
            continue
        info, text, fk = blocks_[0]
        loc = f"{d.path}:{fk + 1}"
        if want is None:
            errors.append(f"{loc}: form: {ident} has the verification word {method!r}, which takes neither a formal nor a test block")
            continue
        if info != want:
            errors.append(f"{loc}: form: {ident} is verified by {method} and takes a {want} block, not a {info} block")
            continue
        try:
            probs = negation_problems(text)
            if info == "formal":
                c = parse_formal(text)
                probs += statement_problems(c["statement"]) + formal_vector_problems(c)
                for cj, ev in evidence_pairs(c["statement"], c["evidence"]):
                    probs += evidence_problems(ev, cj)
            else:
                kind, c = parse_test(text)
                probs += [] if kind == method.replace("-", "_") or kind in EXTRA_KINDS.get(method, ()) else [f"the kind {kind} does not match the verification word {method}"]
                probs += vector_problems(c, vectors)
            probs += not_err_problems([v for k_, v in c.items() if k_ != "kind"])
        except FormError as e:
            errors.append(f"{loc}: form: {ident}: {e}")
            continue
        for pr in probs:
            errors.append(f"{loc}: form: {ident}: {pr}")
        for m in sorted(set(CRIT_ID.findall(text))):
            if m not in defs:
                errors.append(f"{loc}: form: {ident} names {m}, which is not defined")
        counts[info] += 1
    return counts


# ---------------------------------------------------------------------------------------------
# self test
# ---------------------------------------------------------------------------------------------

def selftest() -> int:
    good = [
        "1 =< W and W =< 65535",
        "\\+ doc.open(D)",
        "( A -> B ; C -> D ; E )",
        "err:sprite.invalid_size",
        "ok(S2, SpriteReceipt(Id, Some(F), Some(L)), [Store(R)])",
        "case(X, [None() => 0, Some(_) => 1])",
        "N is str.byte_len(S), 1 =< N",
        "limit.sprite_dim_max",
    ]
    bad = ["1 =< ", "f(", "A and", "[1, 2", "x y", "== 1"]
    fail = 0
    for g in good:
        try:
            parse_term(g)
        except FormError as e:
            print(f"FAIL good term rejected: {g!r}: {e}")
            fail += 1
    for b in bad:
        try:
            parse_term(b)
            print(f"FAIL bad term accepted: {b!r}")
            fail += 1
        except FormError:
            pass
    try:
        parse_clauses("def f :: u8 -> u8.\nf(X) := X + 1.\n")
        parse_clauses("f(X) := X + 1")
        print("FAIL clause without closing dot accepted")
        fail += 1
    except FormError:
        pass
    # free variables and payload forms (mechanical-forms.md section 3.2)
    def fv(src):
        return free_vars(parse_term(src))
    cases = [
        ("X is f(A), X > 1", ["A"]),
        ("Target == Library(L) and \+ lib.exists(State, L)", ["Target", "State"]),
        ("Name == Some(N) and \+ name.ok(N)", ["Name"]),
        ("lib.exists(State, L)", ["State", "L"]),
        ("each(Xs, X, Job(X))", ["Xs"]),
        ("a(_, B)", ["B"]),
    ]
    for src, want in cases:
        got = fv(src)
        if got != want:
            print(f"FAIL free_vars({src!r}) = {got}, want {want}")
            fail += 1
    pcases = [
        ("`{ project: Id<Project>, document }`", ("record", [("project", "Id<Project>"), ("document", None)])),
        ("`AnimCommand::Bind` — `{ a: u8 }`.", ("record", [("a", "u8")])),
        ("`FillInput` (type:FillInput).", ("type", "FillInput")),
        ("`SheetExportRequest` (below). `base_name` is the `{ title }`", ("type", "SheetExportRequest")),
        ("none.", ("none", [])),
        ("as `cmd:color.set_foreground`, with the same rule table.", ("alias", "cmd:color.set_foreground")),
        ("`Create { project: Id<Project>, v: Vec<(u8, u8)> }`", ("record", [("project", "Id<Project>"), ("v", "Vec<(u8, u8)>")])),
        ("the payload of something", None),
    ]
    for src, want in pcases:
        got = payload_of(src)
        if got != want:
            print(f"FAIL payload_of({src!r}) = {got}, want {want}")
            fail += 1
    # unreachable("reason") (mechanical-forms.md section 2, WG-6769)
    for src in ('case(R, [Ok(P) => fst(P), Err(_) => unreachable("sim.state_after.run-failed")])', 'unreachable("a_b")', 'unreachable("a-b.c_1")'):
        if unreachable_problems(parse_term(src)):
            print("FAIL good unreachable refused:", src)
            fail += 1
    for src in ('unreachable', 'unreachable()', 'unreachable("a", "b")', 'unreachable(X)', 'unreachable("Bad Reason")', 'unreachable("")', 'unreachable("x.Y")'):
        if not unreachable_problems(parse_term(src)):
            print("FAIL bad unreachable accepted:", src)
            fail += 1
    # the formal and test forms of a criterion (ADR-1171)
    good_stmts = ['all(S, state, holds(view_kind(S) == Front()))', 'all(A, u8, all(B, u8, holds(A + B =< 510)))',
                  'all(X, u8, holds(p(X)) => holds(q(X)))', 'holds(f(1) == 2) & holds(g(3) == 4)', 'f(1) ~~ g(1)']
    bad_stmts = ['view_kind(S) == Front', 'all(S, state, holds(f(S, T)))', 'all(s, state, holds(true))', 'all(S, state)',
                 'all(S, a, all(S, a, holds(true)))', 'holds(f(Y))']
    for src in good_stmts:
        if statement_problems(parse_term(src)):
            print("FAIL good statement refused:", src, statement_problems(parse_term(src)))
            fail += 1
    for src in bad_stmts:
        if not statement_problems(parse_term(src)):
            print("FAIL bad statement accepted:", src)
            fail += 1
    st2 = parse_term('all(S, a, holds(true)) & holds(f(1) == 2)')
    if len(evidence_pairs(st2, parse_term('[sampled(gen.a, 5), concrete]'))) != 2:
        print("FAIL evidence pairs")
        fail += 1
    try:
        evidence_pairs(st2, parse_term('concrete'))
        print("FAIL evidence count mismatch accepted")
        fail += 1
    except FormError:
        pass
    for src, ok in (("(\\+ a) or b", True), ("\\+ a", True), ("\\+ (a or b)", True), ("\\+ a or b", False), ("\\+ (a) and b", False),
                    ("\\+ f(x) == 1 or b", False), ("(\\+ f(x)) and (\\+ g(y))", True), ("\\+ f(x) and \\+ g(y)", False)):
        if bool(negation_problems(src)) == ok:
            print("FAIL negation check:", src)
            fail += 1
    allx = parse_term('all(S, state, holds(true))')
    conc = parse_term('holds(f(1) == 2)')
    for ev, st, ok in (('sampled(gen.state, 1000)', allx, True), ('sampled(gen.state, 1000, "key")', allx, True), ('sampled(state, 1000)', allx, False),
                       ('sampled(gen.state, 0)', allx, False), ('sampled(gen.state, 10)', conc, False), ('sampled(gen.state(1, 2), 10)', allx, True), ('timed(gen.state, 600)', allx, True), ('timed(gen.state, 600, "k")', allx, False), ('exhaustive', allx, True),
                       ('exhaustive', conc, False), ('concrete', conc, True), ('concrete', allx, False), ('static(archlint)', conc, True),
                       ('random', allx, False),
                       ('sampled_share(gen.state, 1000, 95)', allx, True), ('sampled_share(gen.state, 1000, 100)', allx, False), ('sampled_share(gen.state, 1000, 0)', allx, False),
                       ('sampled_share(gen.state, 1000)', allx, False), ('sampled_share(gen.state, 50, 90, "k")', allx, True), ('sampled_share(gen.state, 10, 90)', conc, False),
                       ('sampled_each(gen.state, 20)', parse_term('all(K, kind, all(S, state, holds(true)))'), True), ('sampled_each(gen.state, 20)', allx, False),
                       ('sampled_each(gen.state, 0)', parse_term('all(K, kind, all(S, state, holds(true)))'), False)):
        if bool(evidence_problems(parse_term(ev), st)) == ok:
            print("FAIL evidence check:", ev, "expected", "ok" if ok else "refusal")
            fail += 1
    for txt, ok in (("kind := ui_interaction.\ngiven := [rows(20)].\ndo := [click(a)].\nexpect := [sent == 0].", True),
                    ("kind := ui_interaction.\ngiven := [rows(20)].\nexpect := [sent == 0].", False),
                    ("kind := perf_regression.\nworkload := \"WL-FOR-M\".\nhardware := \"HW-A\".\npercentile := 95.\nthreshold := bound(\"AC-PERF-018.4\").", True),
                    ("kind := perf_regression.\nworkload := \"WL-FOR-M\".\nhardware := \"HW-A\".\npercentile := 195.\nthreshold := 1.", False),
                    ("kind := perf_regression.\nworkload := \"WL-FOR-M\".\nhardware := \"HW-A\".\npercentile := [95, 99].\nthreshold := [ms(16), ms(20)].", True),
                    ("kind := perf_regression.\nworkload := \"WL-FOR-M\".\nhardware := \"HW-A\".\npercentile := [95, 99].\nthreshold := [ms(16)].", False),
                    ("kind := perf_regression.\nworkload := \"WL-FOR-M\".\nhardware := \"HW-A\".\npercentile := [95, 101].\nthreshold := [ms(16), ms(20)].", False),
                    ("kind := perf_regression.\nworkload := \"WL-FOR-M\".\nhardware := \"HW-A\".\npercentile := [].\nthreshold := [].", False),
                    ("kind := golden_image.\ngiven := [f].\ngolden := g.\ntolerance := exact.\nbogus := 1.", False),
                    ("kind := wobble.", False)):
        try:
            parse_test(txt)
            got = True
        except FormError:
            got = False
        if got != ok:
            print("FAIL test block:", txt.splitlines()[0], "expected", "ok" if ok else "refusal")
            fail += 1
    # ADR-1176: counted tests, vectors, not_err, lambdas over a list
    ok_counted = 'kind := counted.\nworkload := "WL-FOR-M".\nunit := "cell_visit".\nthreshold := at_most(4096).'
    for tx, ok in ((ok_counted, True), (ok_counted + '\nhardware := "HW-A".', False), (ok_counted + '\npercentile := 95.', False)):
        try:
            parse_test(tx)
            got = True
        except FormError:
            got = False
        if got != ok:
            print("FAIL counted test block, expected", "ok" if ok else "refusal", tx.splitlines()[-1])
            fail += 1
    vt = parse_test('kind := conformance.\ngiven := [x].\nreference := vector("V-A").\nexpect := [f(1) == vector("V-A"), g == vector("V-NOPE")].')[1]
    if len(vector_problems(vt, {"V-A"})) != 1 or vector_problems(vt, {"V-A", "V-NOPE"}):
        print("FAIL vector check", vector_problems(vt, {"V-A"}))
        fail += 1
    if not vector_problems(parse_test('kind := conformance.\ngiven := [vector("V-A")].\nreference := r.\nexpect := [e].')[1], {"V-A"}):
        print("FAIL vector in given accepted")
        fail += 1
    for tx, ok in (('not_err(cmd:sprite.new(P), "sprite.invalid_size")', True), ('not_err(cmd:sprite.new(P), "err:x")', False), ('not_err(cmd:sprite.new(P))', False)):
        if bool(not_err_problems([parse_term(tx)])) == ok:
            print("FAIL not_err check:", tx)
            fail += 1
    if statement_problems(parse_term('all(Xs, array(f64), holds(array.all(Xs, X => f64.finite(X)) and array.any(Xs, Y => Y > 0.0)))')):
        print("FAIL lambda variable of array.all not bound")
        fail += 1
    if not statement_problems(parse_term('all(Xs, array(f64), holds(array.all(Xs, X => Z > X)))')):
        print("FAIL free variable under a lambda accepted")
        fail += 1
    if field_var("state") != "StateArg" or field_var("actor") != "ActorArg" or field_var("clip") != "Clip":
        print("FAIL field_var")
        fail += 1
    # entity clauses (WG-6827)
    for src, ok in (("entity project :: [of(project), in(app_state, [project, projects]), home(open, in(app_state, [session, open_projects]), code(\"validate.project_not_open\")), code(\"project.not_found\")].", True),
                    ("entity skeleton :: [of(skeleton), in(node, [components, at(Skeleton()), as('Skeleton')]), code(\"component.not_found\")].", True),
                    ("entity document :: [of(document), via(document.view, key(id(document))), home(stored, in(project, [documents]))].", True),
                    ("entity sprite :: [of(sprite), in(document, [sprites]), unique(root), order([frame_order]), except([find])].", True),
                    ("entity a.b :: [of(x), in(y, [z])].", False),
                    ("entity a :: [of(x)].", False),
                    ("entity a :: [of(x), in(y, [z]), code(\"err:a.b\")].", False),
                    ("entity a :: [of(x), in(y, [z]), code(\"nodot\")].", False),
                    ("entity a :: [of(x), in(y, [z]), in(w, [v])].", False),
                    ("entity a :: [of(x), in(y, [z]), home(lookup, in(y, [q]))].", False),
                    ("entity a :: [of(x), in(y, [z]), except([bogus])].", False),
                    ("entity a :: [of(x), in(y, [z]), frobnicate(1)].", False)):
        try:
            parse_entity(parse_clauses(src)[0])
            got = True
        except FormError:
            got = False
        if got != ok:
            print("FAIL entity clause:", src, "expected", "ok" if ok else "refusal")
            fail += 1
    print("noema_forms selftest:", "ok" if not fail else f"{fail} failures")
    return 1 if fail else 0


if __name__ == "__main__":
    if "--selftest" in sys.argv:
        sys.exit(selftest())
    print(__doc__)
