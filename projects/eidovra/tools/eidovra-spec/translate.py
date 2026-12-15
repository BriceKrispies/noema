#!/usr/bin/env python3
"""Eidovra specification to Noema language translator (WG-6705).

Walks the specification (every form of ADR-1116 / spec/traceability/mechanical-forms.md) with the parser of
`tools/noema_forms.py` and `tools/specval.py`, and writes one Noema language file (`.nl`, Tier 1 of
`docs/design/noema-lang-tier1.md` in Noema) per specification file that holds a translatable unit:

  type:X sections          -> `type` declarations (Rust shapes through the kernel images of mechanical-forms section 8)
  Limits tables            -> `def $limit.x :: int` with the stated value
  decision tables          -> one definition per row guard / result, and the ordered chain `cmd:x` / `qry:x`
  text tables, noema blocks-> definitions (a function of the stated signature)
  AC- and INV- ids         -> `property` claims; TEST- ids -> `verifies` notes
  Gating / Satisfies       -> `gate` and `satisfies` notes
  Generator blocks         -> ordinary definitions

Whatever cannot be expressed is emitted as `hole(Ty, "<slug>")` with a stable slug and counted.  The slug prefix says
whose gap it is: `lang.` (the Noema language or kernel cannot say it), `spec.` (the specification does not state it)
and `tr.` (the translator does not translate it yet).  Nothing is invented: a definition whose meaning is not fully
translated is one hole, never a guess.

    python tools/eidovra-spec/translate.py translate --out DIR [--only PATH-PREFIX]...
    python tools/eidovra-spec/translate.py check  --out DIR --db DB --noema EXE
    python tools/eidovra-spec/translate.py commit --out DIR --db DB --noema EXE
"""
from __future__ import annotations

import argparse
import importlib.util
import json
import math
import os
import re
import struct
import subprocess
import sys
from collections import Counter, defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import noema_forms as nf  # noqa: E402


def _load(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    sys.modules[name] = mod
    spec.loader.exec_module(mod)
    return mod


ls = _load("eidovra_load_store", HERE / "load_store.py")  # only its Rust text helpers are used


class Hole(Exception):
    def __init__(self, reason: str):
        reason = slug_reason(reason)
        super().__init__(reason)
        self.reason = reason


# ------------------------------------------------------------------------------------------------
# kernel types
# ------------------------------------------------------------------------------------------------

FIXED = {"u8", "u16", "u32", "u64", "i8", "i16", "i32", "i64", "u128", "i128"}
FLOATS = {"f32", "f64"}
BASE = FIXED | FLOATS | {"int", "bool", "str", "unit", "char", "bytes"}
SIGNED = {"i8", "i16", "i32", "i64", "i128"}
RANGE = {"u8": (0, 2**8 - 1), "u16": (0, 2**16 - 1), "u32": (0, 2**32 - 1), "u64": (0, 2**64 - 1),
         "i8": (-2**7, 2**7 - 1), "i16": (-2**15, 2**15 - 1), "i32": (-2**31, 2**31 - 1),
         "i64": (-2**63, 2**63 - 1), "u128": (0, 2**128 - 1), "i128": (-2**127, 2**127 - 1)}
WIDTH64 = {"u8", "u16", "u32", "u64", "i8", "i16", "i32", "i64"}  # the widths whose literals and operations are translated


def tyt(t) -> str:
    """Text of a type in the canonical clause form."""
    if isinstance(t, str):
        return t
    k = t[0]
    if k == "array":
        return f"array({tyt(t[1])})"
    if k == "adt":
        return f"adt({t[1]}, [{', '.join(tyt(a) for a in t[2])}])"
    if k == "arrow":
        return f"arrow({tyt(t[1])}, [], {tyt(t[2])})"
    if k == "tvar":
        return t[1]
    raise AssertionError(t)


def ty_refs(t, acc):
    if isinstance(t, tuple):
        if t[0] == "adt":
            acc.add(t[1])
            for a in t[2]:
                ty_refs(a, acc)
        elif t[0] == "array":
            ty_refs(t[1], acc)
        elif t[0] == "arrow":
            ty_refs(t[1], acc)
            ty_refs(t[2], acc)
    return acc


def subst(t, mp):
    if isinstance(t, str):
        return t
    if t[0] == "tvar":
        return mp.get(t[1], t)
    if t[0] == "array":
        return ("array", subst(t[1], mp))
    if t[0] == "adt":
        return ("adt", t[1], tuple(subst(a, mp) for a in t[2]))
    if t[0] == "arrow":
        return ("arrow", subst(t[1], mp), subst(t[2], mp))
    return t


def has_tvar(t) -> bool:
    if isinstance(t, str):
        return False
    if t[0] == "tvar":
        return True
    if t[0] == "array":
        return has_tvar(t[1])
    if t[0] == "adt":
        return any(has_tvar(a) for a in t[2])
    if t[0] == "arrow":
        return has_tvar(t[1]) or has_tvar(t[2])
    return False


def unify(pat, t, mp):
    """Bind the type variables of `pat` so that it equals `t`; False when the shapes differ."""
    if isinstance(pat, tuple) and pat[0] == "tvar":
        if pat[1] in mp:
            return mp[pat[1]] == t
        mp[pat[1]] = t
        return True
    if isinstance(pat, str) or isinstance(t, str):
        return pat == t
    if pat[0] != t[0]:
        return False
    if pat[0] == "array":
        return unify(pat[1], t[1], mp)
    if pat[0] == "adt":
        return pat[1] == t[1] and len(pat[2]) == len(t[2]) and all(unify(a, b, mp) for a, b in zip(pat[2], t[2]))
    if pat[0] == "arrow":
        return unify(pat[1], t[1], mp) and unify(pat[2], t[2], mp)
    return False


def arrows(t):
    """(parameter types, result type) of a curried arrow type."""
    ps = []
    while isinstance(t, tuple) and t[0] == "arrow":
        ps.append(t[1])
        t = t[2]
    return ps, t


def mk_arrow(ps, r):
    for p in reversed(ps):
        r = ("arrow", p, r)
    return r


def camel(s: str) -> str:
    return "".join(w[:1].upper() + w[1:] for w in s.split("_"))


PROMOTE_CONCRETE = False   # `--promote-concrete`: a `concrete` formal statement is a protected `contract` with `decide` evidence


def crit_atom(ident: str) -> str:
    """`AC-UI-503.3` as the atom segment `ac_ui_503_3`."""
    return re.sub(r"[^a-z0-9]+", "_", ident.lower()).strip("_")


def show_term(t) -> str:
    """The canonical text of a parsed term: every operator application parenthesised, one space after each comma."""
    k = t[0]
    if k in ("num", "var", "str", "atom"):
        return t[1]
    if k == "call":
        return f"{t[1]}({', '.join(show_term(a) for a in t[2])})"
    if k == "list":
        return "[" + ", ".join(show_term(a) for a in t[1]) + "]"
    if len(t) == 3:
        return f"({show_term(t[1])} {k} {show_term(t[2])})"
    return f"{k}({show_term(t[1])})"


def row_lit(row: str) -> str:
    """A Tier 1 string literal of a row text."""
    return '"' + row.replace("\\", "\\\\").replace('"', '\\"') + '"'


def slug_reason(s: str) -> str:
    return re.sub(r"[^A-Za-z0-9._:/-]+", "-", s).strip("-")[:90]


# ------------------------------------------------------------------------------------------------
# type declarations from Rust shapes (mechanical-forms section 8 images)
# ------------------------------------------------------------------------------------------------

OPT = ("eid.Option", ["A"], [("None", []), ("Some", [(None, ("tvar", "A"))])])
RES = ("eid.Result", ["A", "B"], [("Ok", [(None, ("tvar", "A"))]), ("Err", [(None, ("tvar", "B"))])])
ID_NAME = "type:Id"
# canonical encoders (serialization.md section 2.5, WG-6781): a field of a primitive row is its row block
CANON_PRIM = {"str": "canon.str({})", "bool": "canon.bool({})", "u8": "[{}]", "u16": "canon.varint({})",
              "u32": "canon.varint({})", "u64": "canon.varint({})", "u128": "canon.varint({})",
              "i8": "canon.zigzag({})", "i16": "canon.zigzag({})", "i32": "canon.zigzag({})", "i64": "canon.zigzag({})",
              "i128": "canon.zigzag({})", "bytes": "canon.bytes({})", "unit": "[]", "f32": "canon.f32({})",
              "f64": "canon.f64({})", "char": "canon.char({})"}   # the rows of serialization.md sections 2, 2.4 and 2.6 (ADR-1173)
CANON_ROW_ADT = {"Id": "canon.id", "ContentHash": "canon.hash", "ReplicaId": "canon.replica", "Timestamp": "canon.timestamp",
                 "ActorId": "canon.actor"}
CANON_ROWS = ("canon.varint", "canon.zigzag", "canon.str", "canon.bytes", "canon.bool", "canon.f64", "canon.f32", "canon.char",
              "canon.id", "canon.hash", "canon.replica", "canon.timestamp", "canon.actor", "canon.list", "canon.join")
# shapes of Rust types for the derivation (serialization.md section 2.5): filled by rust_decl, keyed by the declared name
DECL_SHAPES: dict = {}
CANON_BUILTIN = ("eid.Option", "eid.Result", "std.Map", "std.Set", "std.Ordering")   # plus std.TupleN, see canon_enc


PRELUDE = "_prelude.md"   # the manifest key of the prelude unit (no specification file has this name)
ALIASES: dict = {}   # `pub type Name = Rust type;` of the specification's Rust blocks: Name -> the type text
INLINE_NAMES: set = set()   # types declared in a Rust block outside any `type:` section (named `$'X'`, not `type:X`)


def tname(n: str) -> str:
    return "$'" + n + "'" if n in INLINE_NAMES else "type:" + n


def base_of(adt_name: str):
    if adt_name.startswith("type:"):
        return adt_name[5:]
    if adt_name.startswith("$'"):
        return adt_name[2:-1]
    return None
RUST_PRIMS = {"u8", "u16", "u32", "u64", "u128", "i8", "i16", "i32", "i64", "i128", "bool", "char", "f32", "f64"}
MAPS = {"OrdMap", "BTreeMap", "HashMap", "IndexMap"}
SETS = {"OrdSet", "BTreeSet", "HashSet"}
INTERIOR = {"Cell", "RefCell", "Mutex", "RwLock", "OnceCell", "AtomicU64", "AtomicBool"}


def tup_id(n):
    """The Noema standard library's tuple type of arity n (std.Tuple2 ... std.Tuple8; one constructor `Mk`)."""
    return f"std.Tuple{n}"


def std_ty(name, args):
    return ("adt", name, tuple(args))


def flat_and(t):
    """The conjuncts of an `and` chain, left to right (`and` is yfx: `A and B and C` is `(A and B) and C`)."""
    return flat_and(t[1]) + flat_and(t[2]) if t[0] == "and" else [t]


def flat_comma(t):
    """A right-nested `,` term as the list of its items."""
    out = []
    while t[0] == ",":
        out.append(t[1])
        t = t[2]
    out.append(t)
    return out


def rust_ty(s: str, params: dict, census: set):
    s = ls._strip_attrs(s)
    s = re.sub(r"^(pub(\([^)]*\))?\s+)+", "", s).strip()
    if not s:
        raise Hole("tr.rust-empty-type")
    # kernel images of mechanical-forms.md section 8: a `'static` borrow is its value (`&'static str` is `str`, `&'static [T]` is `Vec<T>`)
    s = re.sub(r"&\s*'static\s+str"+chr(92)+"b", "str", s)
    for _ in range(3):
        s = re.sub(r"&\s*'static\s*\[((?:[^\[\]]|\[[^\[\]]*\])*)\]", r"Vec<\1>", s)
    s = re.sub(r"&\s*'static\s+", "", s)
    if re.search(r"'[a-zA-Z_]", s):
        raise Hole("spec.rust-lifetime-in-type")
    if s.startswith("&"):
        raise Hole("lang.no-reference-type")
    if "->" in s or s.startswith("dyn ") or s.startswith("impl ") or s.startswith("fn(") or "+" in s:
        raise Hole("lang.no-function-or-trait-object-in-data")
    if s == "()":
        return "unit"
    if s in RUST_PRIMS:
        return s
    if s == "usize":
        return "u64"
    if s == "isize":
        return "i64"
    if s in ("String", "str", "SmolStr", "ArcStr"):
        return "str"
    if re.fullmatch(r"(?:std::path::)?(?:PathBuf|Path)", s):
        return "str"   # forms section 8: a path is its text
    if s.startswith("["):
        inner, end = ls._balanced(s, 0, "[", "]")
        if end != len(s):
            raise Hole("tr.rust-array-shape")
        depth, cut = 0, -1
        for i, c in enumerate(inner):
            if c in "([<":
                depth += 1
            elif c in ")]>":
                depth -= 1
            elif c == ";" and depth == 0:
                cut = i
        if cut < 0:
            # `[T]` is unsized: it is reached through `Box`, `Arc` or `Rc` and is the sequence of its elements (forms section 8)
            return ("array", rust_ty(inner, params, census))
        return ("array", rust_ty(inner[:cut], params, census))
    if s.startswith("("):
        inner, end = ls._balanced(s, 0, "(", ")")
        parts = [p for p in ls._split_top(inner) if p.strip()]
        if end != len(s) or not 2 <= len(parts) <= 8:
            raise Hole("lang.no-tuple-type")
        return std_ty(tup_id(len(parts)), [rust_ty(p, params, census) for p in parts])
    body = s[2:] if s.startswith("::") else s
    if "::" in body:
        lt = body.find("<")
        head = body if lt < 0 else body[:lt]
        body = head.rsplit("::", 1)[-1] + ("" if lt < 0 else body[lt:])
    if "<" in body:
        lt = body.index("<")
        if not body.endswith(">"):
            raise Hole("tr.rust-malformed-generic")
        base = body[:lt].strip()
        args = [rust_ty(p, params, census) for p in ls._split_top(body[lt + 1:-1])]
        if base == "Id":
            return ("adt", ID_NAME, ())
        if base in ("Vec", "Vector", "VecDeque"):
            return ("array", args[0]) if len(args) == 1 else _raise("tr.rust-vec-arity")
        if base == "Option" and len(args) == 1:
            return ("adt", "eid.Option", tuple(args))
        if base == "Result" and len(args) == 2:
            return ("adt", "eid.Result", tuple(args))
        if base in ("Box", "Arc", "Rc") and len(args) == 1:
            return args[0]
        if base in MAPS and len(args) == 2:
            return std_ty("std.Map", args)
        if base in SETS and len(args) == 1:
            return std_ty("std.Set", args)
        if base in MAPS or base in SETS:
            raise Hole(f"spec.type-arity:{base}")
        if base in INTERIOR:
            raise Hole("lang.no-interior-mutability")
        if base in params:
            raise Hole("tr.rust-generic-param-applied")
        if base[:1].isupper() and base in census:
            return ("adt", tname(base), tuple(args))
        raise Hole(f"spec.unknown-type:{base}")
    name = body.strip()
    if name in params:
        return ("tvar", params[name])
    if name == "Id":
        return ("adt", ID_NAME, ())
    if name in ALIASES:
        return rust_ty(ALIASES[name], params, census)
    if name in census:
        return ("adt", tname(name), ())
    if name in INTERIOR:
        raise Hole("lang.no-interior-mutability")
    raise Hole(f"spec.unknown-type:{name}")


def _raise(r):
    raise Hole(r)


def rust_decl(rust: str, want: str, census: set):
    """Rust text of a type: section -> (params, ctors) where ctors is [(name, [(field name or None, Ty)])]."""
    code = "\n".join(ln for ln in rust.splitlines() if not ln.strip().startswith("//"))
    code = re.sub(r"/\*.*?\*/", "", code, flags=re.S)   # a `/* sealed */` body is a boundary value without fields
    code = ls._strip_attrs(code)
    m = re.search(rf"\b(struct|enum|union)\s+{re.escape(want)}\b", code)
    if not m:
        if re.search(rf"\btrait\s+{re.escape(want)}\b|\bfn\s+\w+", code):
            raise Hole("spec.type-section-declares-no-data-type")   # the section states a trait or functions, not a value
        raise Hole("spec.no-rust-declaration")
    kw, k = m.group(1), m.end()
    if kw == "union":
        raise Hole("lang.no-union-type")
    params: dict = {}
    while k < len(code) and code[k].isspace():
        k += 1
    if k < len(code) and code[k] == "<":
        inner, k = ls._balanced(code, k, "<", ">")
        pieces = ls._split_top(inner)
        for i, piece in enumerate(pieces):
            # a trait bound (`V: CurvePoint`) constrains the parameter and carries no data: it is erased
            if piece.strip().startswith("'"):
                raise Hole("spec.rust-lifetime-in-type")   # an `Input<'a>` bundle is a function-argument bundle, not data
            mm = re.match(r"^\s*([A-Z][A-Za-z0-9_]*)\s*(:[^=]*)?(=.*)?$", piece.strip())
            if not mm:
                raise Hole("tr.rust-generic-bounds")
            params[mm.group(1)] = mm.group(1)
    while k < len(code) and code[k].isspace():
        k += 1
    if code.startswith("where", k):
        raise Hole("tr.rust-where-clause")
    if k >= len(code):
        raise Hole("tr.rust-no-body")

    def named_fields(inner, tuple_style=False):
        """The fields of one constructor: (name, translated type) pairs, and their canonical shapes (canon_sh) in the same order."""
        out, shs = [], []
        for piece in ls._split_top(inner):
            piece = ls._strip_attrs(piece)
            piece = re.sub(r"^(pub(\([^)]*\))?\s+)+", "", piece)
            if not piece.strip():
                continue
            if tuple_style:
                out.append((None, rust_ty(piece, params, census)))
                shs.append(canon_sh(piece, params))
                continue
            mm = re.match(r"^([A-Za-z_]\w*)\s*:\s*(.+)$", piece, re.S)
            ftext = piece if not mm else mm.group(2)
            out.append((None if not mm else mm.group(1), rust_ty(ftext, params, census)))
            shs.append(canon_sh(ftext, params))
        return out, shs

    ctors, shapes = [], []
    if code[k] == "{":
        inner, _ = ls._balanced(code, k, "{", "}")
        if kw == "struct":
            fields, sh = named_fields(inner)
            ctors, shapes = [("Mk", fields)], [sh]
        else:
            for piece in ls._split_top(inner):
                piece = ls._strip_attrs(piece)
                piece = re.split(r"\s+as\s+", piece)[0]
                head = re.split(r"\s*=\s*", piece)[0].strip()
                if not head:
                    continue
                mm = re.match(r"^([A-Za-z_]\w*)\s*(\((.*)\)|\{(.*)\})?$", head, re.S)
                if not mm:
                    raise Hole("tr.rust-enum-variant-shape")
                payload = mm.group(3) if mm.group(3) is not None else mm.group(4)
                fields, sh = named_fields(payload, mm.group(3) is not None) if payload else ([], [])
                ctors.append((mm.group(1), fields))
                shapes.append(sh)
    elif code[k] == "(":
        inner, _ = ls._balanced(code, k, "(", ")")
        fields, sh = named_fields(inner, True)
        ctors, shapes = [("Mk", fields)], [sh]
    elif code[k] == ";":
        ctors, shapes = [("Mk", [])], [[]]
    else:
        raise Hole("tr.rust-declaration-shape")
    DECL_SHAPES[want] = shapes   # the canonical shapes of the fields, per constructor (serialization.md section 2.5)
    # an enum with no variants stays `[]`: Tier 1 declares it as `type T :: .` (WG-6720)
    return list(params.values()), ctors


def canon_sh(s: str, params) -> object:
    """The canonical shape of a Rust type (serialization.md section 2.5): None where the translated type alone says how the
    value is encoded; else a node that mirrors the children of the translated type. ("f", child) is a fixed array `[T; N]`,
    which has no count; ("c", [children]) is any other constructor (its children are the element, argument or field types
    in the order of rust_ty); ("p", P) is the type parameter P, substituted by the arguments of an instance."""
    s = ls._strip_attrs(s).strip()
    s = re.sub(r"^(pub(\([^)]*\))?\s+)+", "", s).strip()
    for _ in range(3):
        s = re.sub(r"&\s*'static\s*\[((?:[^\[\]]|\[[^\[\]]*\])*)\]", r"Vec<\1>", s)
    s = re.sub(r"&\s*'static\s+", "", s)
    if s.startswith("["):
        inner, end = ls._balanced(s, 0, "[", "]")
        if end != len(s):
            return None
        depth, cut = 0, -1
        for i, c in enumerate(inner):
            if c in "([<":
                depth += 1
            elif c in ")]>":
                depth -= 1
            elif c == ";" and depth == 0:
                cut = i
        if cut < 0:
            return _canon_children([canon_sh(inner, params)])
        return ("f", canon_sh(inner[:cut], params))
    if s.startswith("("):
        inner, end = ls._balanced(s, 0, "(", ")")
        return _canon_children([canon_sh(p, params) for p in ls._split_top(inner) if p.strip()]) if end == len(s) else None
    body = s[2:] if s.startswith("::") else s
    if "::" in body:
        lt = body.find("<")
        head = body if lt < 0 else body[:lt]
        body = head.rsplit("::", 1)[-1] + ("" if lt < 0 else body[lt:])
    if "<" in body:
        lt = body.index("<")
        base = body[:lt].strip()
        args = [canon_sh(p, params) for p in ls._split_top(body[lt + 1:-1])] if body.endswith(">") else []
        if base in ("Box", "Arc", "Rc") and len(args) == 1:
            return args[0]   # transparent, as rust_ty takes the inner type
        if base == "Id":
            return None
        return _canon_children(args)
    name = body.strip()
    if name in params:
        return ("p", name)
    if name in ALIASES:
        return canon_sh(ALIASES[name], params)
    return None


def _canon_children(children: list):
    return ("c", children) if any(c is not None for c in children) else None


def subst_sh(sh, mp: dict):
    """A shape with its parameters replaced by the shapes of the arguments of an instance (None for an argument with no shape)."""
    if sh is None:
        return None
    if sh[0] == "p":
        return mp.get(sh[1])
    if sh[0] == "f":
        return ("f", subst_sh(sh[1], mp))
    return ("c", [subst_sh(c, mp) for c in sh[1]])


def canon_kids(sh, n: int) -> list:
    """The shapes of the `n` children of a translated type of shape `sh` (None where the shape says nothing)."""
    if sh is not None and sh[0] == "f":
        return ([sh[1]] + [None] * n)[:n]
    if sh is not None and sh[0] == "c":
        return (list(sh[1]) + [None] * n)[:n]
    return [None] * n


def canon_key(t, sh) -> str:
    """The name of an argument in the name of an instance of a canonical encoder (serialization.md section 2.5)."""
    if isinstance(t, str):
        return t
    if t[0] == "array":
        return ("Arr" if sh is not None and sh[0] == "f" else "Vec") + "_" + canon_key(t[1], canon_kids(sh, 1)[0])
    if t[0] != "adt":
        raise Hole("tr.canon-type-shape")
    if t[1] == ID_NAME:
        head = "Id"
    else:
        head = base_of(t[1]) or {"eid.Option": "Option", "eid.Result": "Result", "std.Map": "Map", "std.Set": "Set"}.get(
            t[1]) or (f"Tuple{len(t[2])}" if t[1].startswith("std.Tuple") else t[1].replace(".", "_"))
    return head + "".join("_" + canon_key(a, k) for a, k in zip(t[2], canon_kids(sh, len(t[2]))))


class TypeInfo:
    def __init__(self, name, params, ctors):
        self.name, self.params, self.ctors = name, params, ctors  # ctors: [(cname, [(fname, Ty)])]
        self.field_sh = None   # the canonical shapes of the fields, per constructor (canon_sh); None for a built-in type

    def ctor_index(self, c):
        for i, (n, _) in enumerate(self.ctors):
            if n == c:
                return i
        return -1

    def fields_of(self, ci, args):
        mp = dict(zip(self.params, args))
        return [(f, subst(t, mp)) for f, t in self.ctors[ci][1]]


# ------------------------------------------------------------------------------------------------
# Tier 1 text helpers
# ------------------------------------------------------------------------------------------------

BARE = re.compile(r"^[a-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)*$")


SPEC_IDS: set = set()   # the specification's own ids, set by `Builder`: a name that is one is a spec id, one that is not is derived


def rel_atom(name: str) -> str:
    if re.fullmatch(r"(cmd|qry):[a-z0-9_.]+", name):
        # `cmd:<id>.result` is the receipt function derived from the table of `cmd:<id>` (WG-6982, WG-6998): the store holds no
        # spec id of that name, so it is a derived name of the table, written like its `.when.N`, unless a spec id has it (`cmd:effect.result`)
        if name.endswith(".result") and name not in SPEC_IDS and name[:-len(".result")] in SPEC_IDS:
            return rel_atom(name.replace(":", ".", 1))
        return name        # a decision table's function has its spec id (`cmd:x.y` is `eid.cmd.x.y`), as its `def` line writes it
    if BARE.match(name):
        return "$" + name
    return "$'" + name.replace("\\", "\\\\").replace("'", "\\'") + "'"


def str_lit_text(raw: str) -> str:
    """The body of a spec string token (without quotes) as the Tier 1 string it denotes."""
    body = raw[1:-1]
    i = 0
    while i < len(body):
        c = body[i]
        if c == "\\":
            n = body[i + 1:i + 2]
            if n in ('"', "\\", "n", "t", "r"):
                i += 2
                continue
            if n == "x" and re.match(r"[0-9a-fA-F]{2}", body[i + 2:i + 4]) and int(body[i + 2:i + 4], 16) < 128:
                i += 4
                continue
            raise Hole("spec.string-escape-not-in-grammar")
        if ord(c) < 32 or ord(c) == 127:
            raise Hole("spec.control-character-in-string")
        i += 1
    return '"' + body + '"'


def f64_bits(text: str) -> int:
    return struct.unpack("<Q", struct.pack("<d", float(text)))[0]


# ------------------------------------------------------------------------------------------------
# the translation universe
# ------------------------------------------------------------------------------------------------

SEED_CTX = '"eidovra.seed.v1"'   # SEED_DERIVE_CONTEXT of seeds.md
FLOAT_FNS = {"sin", "cos", "tan", "atan", "atan2", "acos", "exp", "ln", "log", "pow", "floor", "ceil", "trunc", "fract",
             "round_half_even", "round"}
TO_INT = {"floor_to_u64": ("floor", "u64"), "floor_to_i64": ("floor", "i64"), "floor_to_i32": ("floor", "i32"),
          "ceil_to_u64": ("ceil", "u64"), "to_i64": ("trunc", "i64"), "to_int": ("trunc", None)}
INT_BIT = {"/\\": "and", "\\/": "or", "xor": "xor", "<<": "shl", ">>": "shr"}

GAP_PREFIXES = [  # (function name regex, reason)
    (r"^(map|ordmap|ord_map|set|ordset)\.", "lang.no-map-type"),
    (r"^(rand|seed)\.|^draw_|^noise\.hash", "lang.no-prng-primitive"),
    (r"^(math|f64|float)\.(sin|cos|tan|atan|atan2|asin|acos|exp|ln|log|pow|floor|ceil|round|round_half_even|trunc|fract|cbrt)", "lang.no-float-function"),
    (r"^(math|f64)\.(round_half_even_div|powi)", "lang.no-float-function"),
    (r"^(char|str)\.(is_|first_char|last_char|printable_ascii|to_)", "lang.no-unicode-text-primitive"),
    (r"^array\.(tabulate|range|iota)$", "lang.no-array-tabulate"),
    (r"^(pair|triple|fst|snd)$", "lang.no-tuple-type"),
    (r"^char\.scalar$", "tr.no-kernel-mapping"),   # no char scalar in the translator's kernel table (ADR-1174)
]


class Universe:
    def __init__(self):
        self.types: dict[str, TypeInfo] = {}
        self.variants: dict[str, list] = defaultdict(list)  # ctor name -> [(type name, index)]
        self.fields: dict[str, list] = defaultdict(list)    # field name -> [(type name, ctor idx, field idx)]
        self.defs: dict[str, dict] = {}                     # name -> {"ty": Ty or None, "hole": reason or None, "file": path}
        self.limits: dict[str, str] = {}
        self.snake: dict[str, str] = {}                     # snake_case type name -> type:Name
        self.needs: set = set()                             # ids referenced while translating the current file
        self.type_root: dict[str, str] = {}                 # untranslatable type name -> root cause reason

    def add_type(self, ti: TypeInfo, rust_name: str | None):
        self.types[ti.name] = ti
        for i, (c, fs) in enumerate(ti.ctors):
            self.variants[c].append((ti.name, i))
            for j, (fn_, _) in enumerate(fs):
                if fn_:
                    self.fields[fn_].append((ti.name, i, j))
        if rust_name:
            self.snake[re.sub(r"(?<!^)(?=[A-Z])", "_", rust_name).lower()] = ti.name


def arity_mismatch(ctors, kept) -> str | None:
    """The name of a translated type used in these constructors' fields with the wrong number of type arguments
    (`Polyline` for the generic `Polyline<V>`), or None."""
    def walk(t):
        if isinstance(t, tuple) and t:
            if t[0] == "adt" and isinstance(t[1], str):
                nm = t[1][5:] if t[1].startswith("type:") else (t[1][2:-1] if t[1].startswith("$'") else None)
                if nm in kept and len(t[2]) != len(kept[nm][0]):
                    return nm
            for x in t[1:]:
                r = walk(x)
                if r:
                    return r
        return None
    for _, fs in ctors:
        for _, t in fs:
            r = walk(t)
            if r:
                return r
    return None


def build_builtins(u: Universe):
    for nm, params, ctors in (OPT, RES):
        u.add_type(TypeInfo(nm, params, ctors), None)
    # the Noema standard library's types, so that constructors and `case` resolve (`noema-lang std` prints them)
    u.add_type(TypeInfo("std.Ordering", [], [("Lt", []), ("Eq", []), ("Gt", [])]), None)
    # `std.Option`, the option the derived entity members return; its constructors are not entered in `u.variants` (a bare `None()`
    # stays the spec's `eid.Option`), they resolve where the expected type or the scrutinee is a `std.Option`
    u.types[STD_OPTION] = TypeInfo(STD_OPTION, ["A"], ENT_STD_OPT[2])
    for n in range(2, 9):
        ps = [f"A{i}" for i in range(n)]
        u.add_type(TypeInfo(tup_id(n), ps, [("Mk", [(None, ("tvar", p)) for p in ps])]), None)
    u.add_type(TypeInfo("std.Map", ["K", "V"], [("Mk", [(None, ("array", std_ty(tup_id(2), [("tvar", "K"), ("tvar", "V")])))])]), None)
    u.add_type(TypeInfo("std.Set", ["K"], [("Mk", [(None, ("array", ("tvar", "K")))])]), None)
    # the application and frame types (`std.ui.*`, `std.app.*`), read from the library's own printout so they cannot
    # drift; a block names them `ui.<snake>` / `app.<snake>` and builds them only where the expected type is known
    for nm, ctors in std_ui_types():
        u.types[nm] = TypeInfo(nm, [], ctors)
        short = nm.split(".", 1)[1]                                   # ui.Rect, app.Event
        u.snake[short.split(".")[0] + "." + re.sub(r"(?<!^)(?=[A-Z])", "_", short.split(".")[1]).lower()] = nm


STD_UI_FILE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "std-ui-types.txt")
STD_UI_LINE = re.compile(r"^(?:object\((std\.(?:ui|app)\.[A-Za-z]+), type\(|type (std\.(?:ui|app)\.[A-Za-z]+) ::)")


def std_ui_decls(text):
    """The std.ui/std.app type declarations of a `noema-lang std` printout, each as one line: the printer breaks a long
    Tier 1 declaration over several lines, so the lines from a matching head to the one ending in `.` are joined."""
    out, cur = [], None
    for line in text.splitlines():
        if cur is None:
            if STD_UI_LINE.match(line):
                cur = line.strip()
                if cur.endswith("."):
                    out.append(cur); cur = None
            continue
        piece = line.strip()
        cur += piece if (cur.endswith("(") or piece.startswith(")")) else " " + piece
        if piece.endswith("."):
            out.append(cur); cur = None
    if cur is not None:
        out.append(cur)
    return out


def do_std_ui(a) -> int:
    """Write std-ui-types.txt from the std printout of the noema-lang that will commit the translation."""
    import tempfile
    with tempfile.TemporaryDirectory() as td:
        std_out = Path(td) / "std.txt"
        rc, _so, se = run_capped([a.noema, "std", "--out", str(std_out)], timeout=120)
        if rc != 0 or not std_out.exists():
            print(f"REFUSED translate.std-unreadable: `{a.noema} std` failed (rc {rc}): {se.strip()[:300]}", flush=True)
            return 2
        decls = std_ui_decls(std_out.read_text(encoding="utf-8"))
    Path(STD_UI_FILE).write_text("\n".join(decls) + "\n", encoding="utf-8", newline="\n")
    print(f"wrote {len(decls)} declarations to {STD_UI_FILE}")
    return 0


def tier1_alternatives(body):
    """The alternatives of a Tier 1 sum body `A(..) | (B(..)) | C()`: split at the `|` outside parentheses, each with
    the parentheses the printer may put around a whole alternative removed."""
    alts, depth, cur = [], 0, ""
    for ch in body:
        if ch == "|" and depth == 0:
            alts.append(cur.strip()); cur = ""
            continue
        depth += {"(": 1, ")": -1}.get(ch, 0)
        cur += ch
    alts.append(cur.strip())
    out = []
    for a in alts:
        while a.startswith("(") and a.endswith(")") and wraps_whole(a):
            a = a[1:-1].strip()
        out.append(a)
    return out


def wraps_whole(a):
    """Does the `(` at the start of `a` close at its last character?"""
    depth = 0
    for i, ch in enumerate(a):
        depth += {"(": 1, ")": -1}.get(ch, 0)
        if depth == 0:
            return i == len(a) - 1
    return False


def std_ui_types():
    """[(type id, [(ctor, [(None, Ty)])])] from `std-ui-types.txt`, the std.ui/std.app type declarations of `noema-lang
    std`, one per line (`std_ui_decls`; regenerate it with `translate.py std-ui --noema <noema-lang>` when the library's
    frame types change)."""
    def ty(tok):
        t = tok.pop(0)
        if t == "array":
            tok.pop(0); e = ty(tok); tok.pop(0)
            return ("array", e)
        if t == "adt":
            tok.pop(0); n = tok.pop(0); tok.pop(0); tok.pop(0); tok.pop(0); tok.pop(0)   # adt ( N , [ ] )
            return ("adt", n, ())
        return t
    def fields(text):
        tok = re.findall(r"[A-Za-z0-9_.]+|[()\[\],]", text)
        fs = []
        while tok:
            fs.append((None, ty(tok)))
            if tok and tok[0] == ",":
                tok.pop(0)
        return fs
    out = []
    with open(STD_UI_FILE, encoding="utf-8") as f:
        for line in f:
            t1 = re.match(r"type (std\.[A-Za-z.]+) :: (.*)\.$", line.strip())
            if t1:                                                    # the Tier 1 form: `A(t, ...) | B()`
                ctors = []
                for alt in tier1_alternatives(t1.group(2)):
                    am = re.match(r"([A-Za-z]+)\((.*)\)$", alt)
                    if not am:
                        raise SystemExit(f"std-ui-types.txt: unreadable alternative {alt[:80]!r}")
                    ctors.append((am.group(1), fields(am.group(2))))
                out.append((t1.group(1), ctors))
                continue
            m = re.match(r"object\((std\.[A-Za-z.]+), type\(typeDecl\(0, \[(.*)\]\)\)\)\.$", line.strip())
            if not m:
                raise SystemExit(f"std-ui-types.txt: unreadable line {line[:80]!r}")
            ctors = []
            for cm in re.finditer(r'ctorDecl\("([A-Za-z]+)", \[(.*?)\]\)(?=, ctorDecl|$)', m.group(2)):
                ctors.append((cm.group(1), fields(cm.group(2))))
            out.append((m.group(1), ctors))
    return out


# ------------------------------------------------------------------------------------------------
# expression translation
# ------------------------------------------------------------------------------------------------

def is_num(t):
    return t[0] == "num"


free_vars = nf.free_vars   # the one definition of a bound variable is in noema_forms (mechanical-forms.md section 3.2)


class Tr:
    """Translates the terms of one file; `u` is the shared universe."""

    def __init__(self, u: Universe):
        self.u = u

    # --- types of the block language -------------------------------------------------------
    def ty_of_term(self, t):
        if t[0] == "var":
            raise Hole("tr.polymorphic-definition")
        if t[0] == ",":
            items = flat_comma(t)
            if not 2 <= len(items) <= 8:
                raise Hole("lang.no-tuple-type")
            return std_ty(tup_id(len(items)), [self.ty_of_term(x) for x in items])
        if t[0] == "call" and t[1] == "id" and len(t[2]) == 1:
            return ("adt", ID_NAME, ()) if ID_NAME in self.u.types else _raise("spec.unknown-type:Id")
        if t[0] == "->":
            return ("arrow", self.ty_of_term(t[1]), self.ty_of_term(t[2]))
        if t[0] == "atom":
            return self.ty_name(t[1], [])
        if t[0] == "call":
            return self.ty_name(t[1], [self.ty_of_term(a) for a in t[2]])
        raise Hole("tr.signature-type-shape")

    def ty_name(self, n, args):
        if n in BASE and not args:
            return n
        if n == "usize":
            return "u64"
        if n == "isize":
            return "i64"
        if n == "option" and len(args) == 1:
            return ("adt", "eid.Option", tuple(args))
        if n == "result" and len(args) == 2:
            return ("adt", "eid.Result", tuple(args))
        if n == "std.option" and len(args) == 1:
            return ("adt", STD_OPTION, tuple(args))   # the option of Noema's library, as an entity resolver returns it
        if n == "array" and len(args) == 1:
            return ("array", args[0])
        if n == "id" and len(args) == 1:
            return ("adt", ID_NAME, ()) if ID_NAME in self.u.types else _raise("spec.unknown-type:Id")
        if n in ("map", "ord_map") and len(args) == 2:
            return std_ty("std.Map", args)
        if n in ("set", "ord_set") and len(args) == 1:
            return std_ty("std.Set", args)
        if n in ("pair", "triple", "tuple") and 2 <= len(args) <= 8:
            return std_ty(tup_id(len(args)), args)
        if n in ("map", "ord_map", "ord_set", "set"):
            raise Hole(f"spec.type-arity:{n}")
        if n in ("pair", "triple", "tuple"):
            raise Hole("lang.no-tuple-type")
        if n == "ordering" and not args:
            return std_ty("std.Ordering", [])
        if n == "v3" and not args:
            n = "vec3"   # forms section 2: the physics blocks write `Vec3` as `v3`
        if n == "any":
            raise Hole("spec.signature-type-any")
        tn = self.u.snake.get(n)
        if tn is None:
            tn = tname(camel(n))
            if tn not in self.u.types:
                root = self.u.type_root.get(camel(n))
                raise Hole(root if root else f"spec.unknown-type:{n}")
        self.u.needs.add(tn)
        ti = self.u.types[tn]
        if len(args) != len(ti.params):
            raise Hole(f"spec.type-arity:{n}")
        return ("adt", tn, tuple(args))

    # --- coercions ---------------------------------------------------------------------------
    def coerce(self, x, frm, to):
        if frm == to:
            return x
        if frm in FIXED and to == "int":
            return f"prim(iToInt({frm}), [{x}])"
        if frm == "int" and to in FIXED:     # every width, 128-bit ones included: iOfInt checks the bounds
            return f"prim(iOfInt({to}), [{x}])"
        seed = ("adt", tname("Seed"), ())
        if seed in (frm, to) and {frm, to} == {seed, "u64"}:
            self.u.needs.add("type:Seed")
        if frm == seed and to == "u64":
            return f"case({x}, [[V] => V])"      # `Seed(pub u64)`: the field, as a generator's `u64` seed parameter takes it
        if frm == "u64" and to == seed:
            return f"con({tname('Seed')}, [], 'Mk', [{x}])"
        raise Hole(f"spec.ill-typed:{tyt(frm)}-vs-{tyt(to)}".replace(" ", ""))

    # --- literals ----------------------------------------------------------------------------
    def num(self, text, exp, neg=False):
        if re.fullmatch(r"[0-9]+\.[0-9]+(?:[eE][-+]?[0-9]+)?|[0-9]+[eE][-+]?[0-9]+", text):
            if exp == "f32":
                raise Hole("lang.no-f32-literal-translation")
            return f"lit(f64({f64_bits(('-' if neg else '') + text)}))", "f64"
        n = int(text, 16) if text.startswith("0x") else int(text)
        if neg:
            n = -n
        if exp in FIXED:
            lo, hi = RANGE[exp]
            if not lo <= n <= hi:
                raise Hole("spec.literal-out-of-range")
            if exp not in WIDTH64:   # 128-bit: no 128-bit literal form; the checked conversion of the exact int (WG-6744)
                return f"prim(iOfInt({exp}), [lit(int({n}))])", exp
            bits = int(exp[1:])
            return f"lit({exp}({n % (1 << bits)}))", exp
        if exp == "f64":
            raise Hole("spec.integer-literal-where-float-expected")
        return f"lit(int({n}))", "int"

    # --- expressions -------------------------------------------------------------------------
    def tr(self, t, env, exp=None):
        k = t[0]
        if k == "num":
            return self.num(t[1], exp)
        if k == "str":
            return f"lit(str({str_lit_text(t[1])}))", "str"
        if k == "var":
            if t[1] == "_":
                raise Hole("spec.wildcard-used-as-value")
            if t[1] not in env:
                raise Hole(f"spec.free-variable-undeclared:{t[1]}")
            return t[1], env[t[1]]
        if k == "atom":
            return self.atom(t[1], env, exp)
        if k == "call":
            return self.call(t[1], t[2], env, exp)
        if k == "list":
            return self.list_literal(t[1], env, exp)
        if k == "and" and any(self.binding_pattern(it, env) for it in flat_and(t)):
            return self.and_binding(flat_and(t), env), "bool"
        if k in ("and", "or"):
            ta = self.expect(self.tr(t[1], env, "bool"), "bool")
            tb = self.expect(self.tr(t[2], env, "bool"), "bool")
            if k == "and":
                return f"( {ta} -> {tb} ; lit(bool(false)) )", "bool"
            return f"( {ta} -> lit(bool(true)) ; {tb} )", "bool"
        if k == "\\+":
            a = self.expect(self.tr(t[1], env, "bool"), "bool")
            return f"prim(boolNot, [{a}])", "bool"
        if k == "-" and len(t) == 2:
            if t[1][0] == "num":
                return self.num(t[1][1], exp, True)
            x, ty = self.tr(t[1], env, exp)
            if ty == "int":
                return f"prim(intNeg, [{x}])", "int"
            if ty in FLOATS:
                return f"prim(fUn(neg, {ty}), [{x}])", ty
            raise Hole(f"tr.negation-of:{tyt(ty)}")
        if k in ("<", "=<", ">", ">=", "==", "\\=="):
            return self.compare(k, t[1], t[2], env)
        if k in ("+", "-", "*", "/", "rem", "/\\", "\\/", "xor", "<<", ">>"):
            return self.arith(k, t[1], t[2], env, exp)
        if k == ";":
            return self.chain(t, env, exp)
        if k == "->":
            raise Hole("spec.conditional-without-else")
        if k == ",":
            if t[1][0] == "is" and t[1][1][0] == "var":
                return self.seq(t, env, exp)
            if exp == "bool":
                # in a boolean position `(A, B)` is the conjunction of Prolog, not a pair
                items = flat_comma(t)
                acc = self.expect(self.tr(items[-1], env, "bool"), "bool")
                for it in reversed(items[:-1]):
                    acc = f"( {self.expect(self.tr(it, env, 'bool'), 'bool')} -> {acc} ; lit(bool(false)) )"
                return acc, "bool"
            return self.tuple_term(t, env, exp)
        if k == ":":
            if t[1] in (("atom", "cmd"), ("atom", "qry")) and t[2][0] in ("atom", "call"):
                return self.table_call(t[1][1], t[2], env)
            raise Hole("tr.qualified-term-in-expression")
        if k == "=>":
            raise Hole("tr.lambda-outside-array-function")
        if k in ("is", "::", ":=", "~~", "@", "|"):
            raise Hole(f"tr.operator-in-expression:{k}")
        raise Hole(f"tr.term-form:{k}")

    # --- pattern binding in an `and` chain (mechanical-forms.md section 3.2) ----------------------------------------------
    # `Subject == Ctor(V1, ...)` whose variables are not all bound binds them for the rest of the enclosing `and` chain:
    # the conjunct and the rest are the alternative `Ctor(V1, ...) => Rest` of a `case` on `Subject`, every other value
    # is `false`.  A variable of the pattern that is already bound is compared, not rebound: it is renamed in the pattern
    # and an equality with the bound value joins the rest.  `_` matches anything.
    def binding_pattern(self, t, env):
        if t[0] != "==" or t[2][0] != "call" or not t[2][1][:1].isupper():
            return None
        def binds(a):
            if a[0] == "var":
                return a[1] == "_" or a[1] not in env
            return a[0] == "call" and a[1][:1].isupper() and any(binds(x) for x in a[2])
        return t if any(binds(a) for a in t[2][2]) else None

    def and_binding(self, items, env):
        it, rest = items[0], items[1:]
        if self.binding_pattern(it, env) is None:
            a = self.expect(self.tr(it, env, "bool"), "bool")
            return a if not rest else f"( {a} -> {self.and_binding(rest, env)} ; lit(bool(false)) )"
        subj, (_, ctor, args) = it[1], it[2]
        pat_args, eqs = [], []
        for a in args:
            if a[0] == "var" and (a[1] == "_" or a[1] not in env):
                pat_args.append(a)
            else:
                # a bound variable is compared, a nested pattern is matched by the conjunct after it, and any other
                # term is compared: each takes a fresh variable here and a conjunct `Fresh == a` joins the rest
                self.pat_fresh = getattr(self, "pat_fresh", 0) + 1
                v = f"Pat{self.pat_fresh}"
                pat_args.append(("var", v))
                eqs.append(("==", ("var", v), a))
        tail = eqs + rest
        body = ("atom", "true") if not tail else tail[0]
        for x in tail[1:]:
            body = ("and", body, x)
        term = ("call", "case", [subj, ("list", [("=>", ("call", ctor, pat_args), body), ("=>", ("var", "_"), ("atom", "false"))])])
        return self.expect(self.tr(term, env, "bool"), "bool")

    def tuple_term(self, t, env, exp):
        items = flat_comma(t)
        if not 2 <= len(items) <= 8:
            raise Hole("lang.no-tuple-type")
        want = exp[2] if isinstance(exp, tuple) and exp[:2] == ("adt", tup_id(len(items))) else [None] * len(items)
        xs, ts = [], []
        for it, w in zip(items, want):
            x, ty = self.tr(it, env, w)
            if w is not None and not has_tvar(w):
                x, ty = self.coerce(x, ty, w), w
            xs.append(x)
            ts.append(ty)
        n = len(items)
        return f"con({tup_id(n)}, [{', '.join(tyt(a) for a in ts)}], 'Mk', [{', '.join(xs)}])", std_ty(tup_id(n), ts)

    def expect(self, xt, ty):
        x, got = xt
        return self.coerce(x, got, ty)

    def atom(self, name, env, exp):
        if name == "true":
            return "lit(bool(true))", "bool"
        if name == "false":
            return "lit(bool(false))", "bool"
        if name in self.u.limits:
            self.u.needs.add("limit:" + name)
            return f"ref({rel_atom(name)})", self.u.limits[name]
        if name.startswith("limit."):
            raise Hole("spec.limit-undeclared")
        d = self.u.defs.get(name)
        if d is not None:
            if d["ty"] is None:
                raise Hole(f"tr.uses-untyped-definition:{name}")
            self.u.needs.add("def:" + name)
            return f"ref({rel_atom(name)})", d["ty"]
        if name == "unit":
            return "lit(unit)", "unit"
        if name == "math.pi":
            # "the f64 nearest to the real number pi" (environments/commands-scatter.md)
            return f"lit(f64({f64_bits(repr(math.pi))}))", "f64"
        if re.match(r"^[A-Z]", name):
            return self.ctor(name, [], env, exp)
        raise Hole(f"spec.unknown-name:{name}")

    def gap(self, name):
        for rx, reason in GAP_PREFIXES:
            if re.search(rx, name):
                return reason
        return None

    def unreachable(self, args, exp):
        """`unreachable(\"reason\")` (mechanical-forms.md section 2, WG-6769): a named failure of the type the position expects."""
        if len(args) != 1 or args[0][0] != "str":
            raise Hole("spec.unreachable-form")
        if exp is None or has_tvar(exp):
            raise Hole("tr.unreachable-without-type")
        return f"fail({tyt(exp)}, {args[0][1]})", exp

    def call(self, name, args, env, exp):
        if name == "case":
            return self.case(args, env, exp)
        if name == "unreachable":
            return self.unreachable(args, exp)
        if name in ("min", "max") and len(args) == 1 and name in self.u.fields:
            return self.accessor(name, args[0], env)   # the field `min` or `max` of a record, not the two-argument function
        b = self.builtin(name, args, env, exp)
        if b is not None:
            return b
        d = self.u.defs.get(name)
        if d is not None:
            return self.call_def(name, d, args, env)
        if name[:1].isupper():
            return self.ctor(name, args, env, exp)
        if name in self.u.fields and len(args) == 1:
            return self.accessor(name, args[0], env)
        g = self.gap(name)
        if g:
            raise Hole(f"{g}:{name}")
        raise Hole(f"spec.unknown-function:{name}")

    def call_def(self, name, d, args, env):
        if d["ty"] is None:
            raise Hole(f"tr.uses-untyped-definition:{name}")
        ps, r = arrows(d["ty"])
        if len(args) > len(ps):
            raise Hole(f"spec.call-arity:{name}")
        self.u.needs.add("def:" + name)
        xs = []
        for a, p in zip(args, ps):
            x, ty = self.tr(a, env, p)
            xs.append(self.coerce(x, ty, p))
        res = mk_arrow(ps[len(args):], r)
        if not xs:
            return f"ref({rel_atom(name)})", res
        return f"app(ref({rel_atom(name)}), {', '.join(xs)})", res

    def accessor(self, name, arg, env):
        x, ty = self.tr(arg, env, None)
        if not (isinstance(ty, tuple) and ty[0] == "adt"):
            raise Hole(f"spec.accessor-on-non-record:{name}")
        for tn, ci, fi in self.u.fields[name]:
            if tn == ty[1]:
                ti = self.u.types[tn]
                fts = ti.fields_of(ci, ty[2])
                if len(ti.ctors) != 1:
                    raise Hole(f"spec.accessor-on-sum-type:{name}")
                binders = ", ".join("V" if i == fi else "_" for i in range(len(fts)))
                return f"case({x}, [[{binders}] => V])", fts[fi][1]
        raise Hole(f"spec.unknown-function:{name}")

    def ctor_name_text(self, tn, c):
        return "'" + c + "'"

    def ctor(self, name, args, env, exp):
        cands = []
        if isinstance(exp, tuple) and exp[0] == "adt" and exp[1] in self.u.types:
            ti = self.u.types[exp[1]]
            i = ti.ctor_index(name)
            if i >= 0:
                cands = [(exp[1], i)]
            elif len(ti.ctors) == 1 and ti.ctors[0][0] == "Mk" and (exp[1] == tname(name) or
                                                                     (exp[1].startswith("std.") and exp[1].rsplit(".", 1)[1] == name)):
                cands = [(exp[1], 0)]
        if not cands:
            cands = list(self.u.variants.get(name, []))
            if tname(name) in self.u.types and any(c[0] == "Mk" for c in self.u.types[tname(name)].ctors[:1]):
                cands.append((tname(name), 0))
        if not cands:
            raise Hole(f"spec.unknown-constructor:{name}")
        if len(cands) > 1:
            raise Hole(f"spec.ambiguous-constructor:{name}")
        tn, ci = cands[0]
        ti = self.u.types[tn]
        if base_of(tn) is not None:
            self.u.needs.add("type:" + base_of(tn))
        fts = ti.ctors[ci][1]
        if len(fts) != len(args):
            raise Hole(f"spec.constructor-arity:{name}")
        mp = {}
        if isinstance(exp, tuple) and exp[0] == "adt" and exp[1] == tn:
            mp = dict(zip(ti.params, exp[2]))
        xs = []
        for a, (fname, fty) in zip(args, fts):
            want = subst(fty, mp)
            x, ty = self.tr(a, env, None if has_tvar(want) else want)
            if has_tvar(want):
                if not unify(want, ty, mp):
                    raise Hole("tr.type-mismatch:constructor-argument")
            else:
                x = self.coerce(x, ty, want)
            xs.append(x)
        if any(p not in mp for p in ti.params):
            raise Hole(f"tr.cannot-infer-type-arguments:{name}")
        targs = [mp[p] for p in ti.params]
        cn = "Mk" if ti.ctors[ci][0] == "Mk" else ti.ctors[ci][0]
        return (f"con({tn}, [{', '.join(tyt(a) for a in targs)}], '{cn}', [{', '.join(xs)}])",
                ("adt", tn, tuple(targs)))

    # --- list literals, higher-order array functions, text conversions (WG-6737) ---------------
    def fresh(self, base):
        self._fresh = getattr(self, "_fresh", 0) + 1
        return f"{base}{self._fresh}"

    def list_literal(self, items, env, exp):
        """`[A, B, C]` outside a pattern: the array of its elements, built from the empty array by `arrPush`."""
        want = exp[1] if isinstance(exp, tuple) and exp[0] == "array" else None
        if not items:
            if want is None:
                raise Hole("tr.cannot-infer-type-arguments:list.empty")
            return f"prim(arrEmpty({tyt(want)}), [])", ("array", want)
        elem = want
        xs = []
        for it in items:
            x, ty = self.tr(it, env, elem)
            if elem is None:
                elem = ty
            xs.append(self.coerce(x, ty, elem))
        acc = f"prim(arrEmpty({tyt(elem)}), [])"
        for x in xs:
            acc = f"prim(arrPush({tyt(elem)}), [{acc}, {x}])"
        return acc, ("array", elem)

    @staticmethod
    def is_array(ty):
        return isinstance(ty, tuple) and ty[0] == "array"

    @staticmethod
    def is_arrow(ty):
        return isinstance(ty, tuple) and ty[0] == "arrow"

    def array_higher_order(self, name, args, env, exp):
        """`array.concat`, `array.filter`, `array.any`, `array.all`, `array.fold` and `array.sort`.  The specification writes
        the function and the array in either order (`array.any(Es, F)`, `array.filter(F, Xs)`); the argument of arrow type is the
        function.  A function argument is a named definition, a partial application or (ADR-1176) a lambda `X => P`, which becomes the
        language's own function value `fn(_, X, Elem, [], Cod, P)`; the free variables of `P` are the enclosing scope's."""
        if name not in ("array.concat", "array.filter", "array.any", "array.all", "array.count", "array.fold", "array.sort"):
            return None

        def arity(*ns):
            if len(args) not in ns:
                raise Hole(f"spec.call-arity:{name}")

        def fn_and_array(f_ty_of):
            arity(2)
            lam = [i for i, g in enumerate(args) if g[0] == "=>"]
            if lam:
                li = lam[0]
                if len(lam) != 1:
                    raise Hole(f"tr.lambda-needs-array:{name}")
                xs, at = self.tr(args[1 - li], env, None)
                if not self.is_array(at):
                    raise Hole(f"tr.lambda-needs-array:{name}")
                f_ty = f_ty_of(at[1])
                f, _ = self.lambda_fn(args[li], at[1], env, f_ty[2])
                return f, xs, at
            x0, t0 = self.tr(args[0], env, None)
            x1, t1 = self.tr(args[1], env, None)
            if self.is_arrow(t0) and self.is_array(t1):
                f, ft, xs, at = x0, t0, x1, t1
            elif self.is_array(t0) and self.is_arrow(t1):
                f, ft, xs, at = x1, t1, x0, t0
            else:
                raise Hole(f"tr.type-mismatch:{name}")
            if ft != f_ty_of(at[1]):
                raise Hole(f"tr.type-mismatch:{name}")
            return f, xs, at

        if name == "array.concat":
            arity(2)
            want = exp if self.is_array(exp) else None
            x, ty = self.tr(args[0], env, want)
            if not self.is_array(ty):
                raise Hole("spec.array-function-on-non-array")
            y = self.expect(self.tr(args[1], env, ty), ty)
            return self.std_call("std.array.concat", [ty[1]], [x, y]), ty
        if name in ("array.filter", "array.any", "array.all", "array.count"):
            f, xs, at = fn_and_array(lambda e: ("arrow", e, "bool"))
            if name == "array.count":
                kept = self.std_call("std.array.filter", [at[1]], [f, xs])
                return f"prim(arrLen({tyt(at[1])}), [{kept}])", "int"
            res = at if name == "array.filter" else "bool"
            return self.std_call(f"std.{name}", [at[1]], [f, xs]), res
        if name == "array.fold":
            arity(3)
            x0, t0 = self.tr(args[0], env, None)
            x2, t2 = self.tr(args[2], env, None)
            if self.is_arrow(t0) and self.is_array(t2):
                f, ft, xs, at, ia = x0, t0, x2, t2, args[1]
            elif self.is_array(t0) and self.is_arrow(t2):
                f, ft, xs, at, ia = x2, t2, x0, t0, args[1]
            else:
                raise Hole(f"tr.type-mismatch:{name}")
            if not (self.is_arrow(ft[2]) and ft[1] == ft[2][2] and ft[2][1] == at[1]):
                raise Hole(f"tr.type-mismatch:{name}")
            acc_ty = ft[1]
            init = self.expect(self.tr(ia, env, acc_ty), acc_ty)
            return f"prim(arrFold({tyt(at[1])}, {tyt(acc_ty)}), [{xs}, {init}, {f}])", acc_ty
        # array.sort: a stable insertion sort over the library's `insert_at`; `Before` is a strict order, one argument sorts by `cmp(T)`
        arity(1, 2)
        if len(args) == 1:
            xs, at = self.tr(args[0], env, exp)
            if not self.is_array(at):
                raise Hole("spec.array-function-on-non-array")
            before = lambda a, b: (f"case(app(cmp({tyt(at[1])}), {a}, {b}), [[] => lit(bool(true)), [] => lit(bool(false)), [] => lit(bool(false))])")
        else:
            f, xs, at = fn_and_array(lambda e: ("arrow", e, ("arrow", e, "bool")))
            before = lambda a, b: f"app({f}, {a}, {b})"
        t = at[1]
        acc, x, e, c = self.fresh("SortAcc"), self.fresh("SortX"), self.fresh("SortE"), self.fresh("SortC")
        pos = (f"prim(arrFold({tyt(t)}, int), [{acc}, lit(int(0)), fn(_, {c}, int, [], {tyt(('arrow', t, 'int'))}, "
               f"fn(_, {e}, {tyt(t)}, [], int, ( {before(x, e)} -> {c} ; prim(intAdd, [{c}, lit(int(1))]) )))])")
        step = (f"fn(_, {acc}, {tyt(at)}, [], {tyt(('arrow', t, at))}, "
                f"fn(_, {x}, {tyt(t)}, [], {tyt(at)}, {self.std_call('std.array.insert_at', [t], [acc, pos, x])}))")
        return f"prim(arrFold({tyt(t)}, {tyt(at)}), [{xs}, prim(arrEmpty({tyt(t)}), []), {step}])", at

    def lambda_fn(self, lam, elem, env, cod):
        """ADR-1176 `X => P` as a function value over `elem`; `cod` is the expected result type (None: taken from `P`)."""
        v = lam[1]
        if v[0] != "var" or v[1] == "_":
            raise Hole("tr.lambda-parameter-not-a-variable")
        body, bt = self.tr(lam[2], {**env, v[1]: elem}, cod)
        if cod is not None:
            body, bt = self.expect((body, bt), cod), cod
        return f"fn(_, {v[1]}, {tyt(elem)}, [], {tyt(bt)}, {body})", ("arrow", elem, bt)

    def tabulate_function(self, args, env, exp):
        """`array.tabulate(N, F)`: the array `F(0), ..., F(N - 1)`; the library's function takes an `int`, so an index of fixed width is narrowed."""
        n = self.expect(self.tr(args[0], env, "int"), "int")
        f, ft = self.tr(args[1], env, None)
        if not self.is_arrow(ft):
            raise Hole("spec.tabulate-needs-function")
        iv = self.fresh("TabI")
        arg = self.coerce(iv, "int", ft[1])
        if self.is_arrow(ft[2]):
            raise Hole("tr.type-mismatch:array.tabulate")
        return (self.std_call("std.array.tabulate", [ft[2]], [n, f"fn(_, {iv}, int, [], {tyt(ft[2])}, app({f}, {arg}))"]),
                ("array", ft[2]))

    def text_conversion(self, name, args, env, exp):
        """`str.slice(S, Off, Len)` (bytes `[Off, Off + Len)`, on character boundaries) and `int.to_text(N)` (decimal text)."""
        def arity(n):
            if len(args) != n:
                raise Hole(f"spec.call-arity:{name}")

        if name == "str.slice":
            arity(3)
            s = self.expect(self.tr(args[0], env, "str"), "str")
            off = self.expect(self.tr(args[1], env, "int"), "int")
            ln = self.expect(self.tr(args[2], env, "int"), "int")
            return f"prim(strSlice, [{s}, {off}, {ln}])", "str"
        m = re.fullmatch(r"(int|[iu](?:8|16|32|64))\.to_text|str\.of_(u64)", name)
        if m:
            arity(1)
            ty = m.group(1) or m.group(2)
            return f"prim(strOfInt, [{self.expect(self.tr(args[0], env, ty), 'int')}])", "str"
        return None

    # --- builtins ----------------------------------------------------------------------------
    def builtin(self, name, args, env, exp):
        def a(i, ty=None):
            return self.tr(args[i], env, ty)

        def need(n):
            if len(args) != n:
                raise Hole(f"spec.call-arity:{name}")

        if name in OPTION_BUILTINS:
            return self.option_builtin(name, args, env, exp)
        if name == "ui.lazy":
            # `std.ui.lazy(F, A)` is `F(A)`; the Rust target keeps the result per call site and recomputes it only when `A` is
            # not the same as at the last call there (Noema `docs/design/app-runtime.md` section 5.1, WG-6874)
            need(2)
            f, fty = a(0)
            if not self.is_arrow(fty):
                raise Hole("spec.ui-lazy-needs-function")
            x = self.expect(a(1, fty[1]), fty[1])
            return self.std_call("std.ui.lazy", [fty[1], fty[2]], [f, x]), fty[2]
        if name == "f64.bits":
            need(1)   # the IEEE 754 binary64 bit pattern as a u64 (encoding.md section 1: `f64`)
            return f"prim(fToBits(f64), [{self.expect(a(0, 'f64'), 'f64')}])", "u64"
        if name == "f32.bits":
            need(1)   # the IEEE 754 binary32 bit pattern as a u32 (the kernel's `fToBits` at width f32; serialization.md section 2.5)
            return f"prim(fToBits(f32), [{self.expect(a(0, 'f32'), 'f32')}])", "u32"
        if name == "str.byte_len":
            need(1)
            return f"prim(strByteLen, [{self.expect(a(0, 'str'), 'str')}])", "int"
        if name == "str.byte_at":
            need(2)
            return (f"prim(strByteAt, [{self.expect(a(0, 'str'), 'str')}, {self.expect(a(1, 'int'), 'int')}])", "u8")
        if name == "str.concat":
            need(2)
            return (f"prim(strAppend, [{self.expect(a(0, 'str'), 'str')}, {self.expect(a(1, 'str'), 'str')}])", "str")
        if name in ("array.len",):
            need(1)
            x, ty = a(0)
            if not (isinstance(ty, tuple) and ty[0] == "array"):
                raise Hole("spec.array-function-on-non-array")
            return f"prim(arrLen({tyt(ty[1])}), [{x}])", "int"
        if name in ("array.at", "array.get"):
            need(2)
            x, ty = a(0)
            if not (isinstance(ty, tuple) and ty[0] == "array"):
                raise Hole("spec.array-function-on-non-array")
            return f"prim(arrGet({tyt(ty[1])}), [{x}, {self.expect(a(1, 'int'), 'int')}])", ty[1]
        if name == "array.empty":
            need(0)
            if not (isinstance(exp, tuple) and exp[0] == "array"):
                raise Hole("tr.cannot-infer-type-arguments:array.empty")
            return f"prim(arrEmpty({tyt(exp[1])}), [])", exp
        if name in ("set.empty", "ordset.empty", "ord_set.empty"):
            need(0)
            if not (isinstance(exp, tuple) and exp[:2] == ("adt", "std.Set")):
                raise Hole("tr.cannot-infer-type-arguments:set.empty")
            (k,) = exp[2]
            return f"con(std.Set, [{tyt(k)}], 'Mk', [prim(arrEmpty({tyt(k)}), [])])", exp
        if name == "array.push":
            need(2)
            x, ty = a(0)
            if not (isinstance(ty, tuple) and ty[0] == "array"):
                raise Hole("spec.array-function-on-non-array")
            e = self.expect(a(1, ty[1]), ty[1])
            return f"prim(arrPush({tyt(ty[1])}), [{x}, {e}])", ty
        if name == "array.set":
            need(3)
            x, ty = a(0)
            if not (isinstance(ty, tuple) and ty[0] == "array"):
                raise Hole("spec.array-function-on-non-array")
            e = self.expect(a(2, ty[1]), ty[1])
            return f"prim(arrSet({tyt(ty[1])}), [{x}, {self.expect(a(1, 'int'), 'int')}, {e}])", ty
        if name == "array.map":
            need(2)
            li = [i for i, g in enumerate(args) if g[0] == "=>"]
            if li:
                x, ty = a(1 - li[0])
                if not self.is_array(ty):
                    raise Hole("tr.lambda-needs-array:array.map")
                f, fty = self.lambda_fn(args[li[0]], ty[1], env, None)
                return f"prim(arrMap({tyt(ty[1])}, {tyt(fty[2])}), [{x}, {f}])", ("array", fty[2])
            f, fty = a(0)
            if not (isinstance(fty, tuple) and fty[0] == "arrow"):
                raise Hole("spec.array-map-needs-function")
            x, ty = a(1)
            if not (isinstance(ty, tuple) and ty[0] == "array") or ty[1] != fty[1]:
                raise Hole("tr.type-mismatch:array.map")
            return f"prim(arrMap({tyt(ty[1])}, {tyt(fty[2])}), [{x}, {f}])", ("array", fty[2])
        r = self.array_higher_order(name, args, env, exp)
        if r is not None:
            return r
        if name in ("array.fold1", "array.find", "array.sum"):
            raise Hole(f"tr.array-higher-order:{name}")
        r = self.text_conversion(name, args, env, exp)
        if r is not None:
            return r
        if name in ("f64.sqrt", "math.sqrt"):
            need(1)
            return f"prim(fUn(sqrt, f64), [{self.expect(a(0, 'f64'), 'f64')}])", "f64"
        if name in ("f64.abs", "math.abs", "float.abs") and exp in (None, "f64"):
            need(1)
            return f"prim(fUn(abs, f64), [{self.expect(a(0, 'f64'), 'f64')}])", "f64"
        if name == "f64.neg":
            need(1)
            return f"prim(fUn(neg, f64), [{self.expect(a(0, 'f64'), 'f64')}])", "f64"
        if name == "u64.to_i64":
            # exact in the domain the block states beside it (the value is at most i64::MAX); outside it the narrowing fails by name
            need(1)
            return f"prim(iOfInt(i64), [prim(iToInt(u64), [{self.expect(a(0, 'u64'), 'u64')}])])", "i64"
        if name in ("f64.of_int", "f64.from_int", "u64.to_f64", "float.of"):
            need(1)
            x, ty = a(0)
            return f"prim(fOfInt(f64), [{self.coerce(x, ty, 'int')}])", "f64"
        if name in ("min", "max", "math.min", "math.max", "int.min", "int.max"):
            need(2)
            x, tx = a(0, exp if exp in FIXED else None)
            y, ty = a(1, tx)
            t = tx if tx == ty else "int"
            x, y = self.coerce(x, tx, t), self.coerce(y, ty, t)
            op = "lt" if name.endswith("min") else "gt"
            if t == "int":
                c = f"prim(intLt, [{x}, {y}])" if op == "lt" else f"prim(intLt, [{y}, {x}])"
            elif t in FIXED:
                c = f"prim(iCmp({op}, {t}), [{x}, {y}])"
            else:
                raise Hole("tr.min-max-type")
            return f"( {c} -> {x} ; {y} )", t
        return self.std_builtin(name, args, env, exp)

    # --- the function of a decision table (WG-6739) -------------------------------------------
    def table_call(self, kind, rest, env):
        """`cmd:<ns>.<verb>(Args)` / `qry:<ns>.<verb>(Args)` in a block: the application of the table's function (mechanical-forms section 3.3)."""
        name = f"{kind}:{rest[1]}"
        args = rest[2] if rest[0] == "call" else []
        d = self.u.defs.get(name)
        if d is None:
            raise Hole(f"spec.unknown-table:{name}")
        return self.call_def(name, d, args, env)

    # --- the option idiom of the cells (WG-6739) ---------------------------------------------
    def option_builtin(self, name, args, env, exp):
        """`option.is_some(O)`, `option.is_none(O)` and `option.value(O)`, as the cells of the specification write them. `option.value` of a
        `None` is outside its domain (a named failure, as `map.get` of an absent key); a table that uses it states the `Some` in an earlier row."""
        if len(args) != 1:
            raise Hole(f"spec.call-arity:{name}")
        x, ty = self.tr(args[0], env, None)
        if not (isinstance(ty, tuple) and ty[:2] in (("adt", "eid.Option"), ("adt", STD_OPTION))):
            raise Hole(f"tr.type-mismatch:{name}")
        (inner,) = ty[2]
        if name == "option.is_some":
            return f"case({x}, [[] => lit(bool(false)), [_] => lit(bool(true))])", "bool"
        if name == "option.is_none":
            return f"case({x}, [[] => lit(bool(true)), [_] => lit(bool(false))])", "bool"
        return f"case({x}, [[] => fail({tyt(inner)}, \"domain:option.value-of-none\"), [V] => V])", inner

    # --- the Noema standard library (`noema-lang std`) ---------------------------------------
    def std_call(self, d, targs, xs):
        ref = f"ref({d}, [{', '.join(tyt(t) for t in targs)}])" if targs else f"ref({d})"
        return f"app({ref}, {', '.join(xs)})" if xs else ref

    def seed_value(self, xt):
        """A `Seed` (the spec's `struct Seed(pub u64)`) or a bare u64 as the u64 the std.rand functions take."""
        x, ty = xt
        if ty == "u64":
            return x
        if ty == ("adt", tname("Seed"), ()):
            self.u.needs.add("type:Seed")
            return f"case({x}, [[V] => V])"
        raise Hole(f"spec.ill-typed:{tyt(ty)}-vs-Seed".replace(" ", ""))

    def seed_of(self, x):
        """A u64 from the std.rand functions as the spec's `Seed`."""
        if tname("Seed") not in self.u.types:
            return x, "u64"
        self.u.needs.add("type:Seed")
        return f"con({tname('Seed')}, [], 'Mk', [{x}])", ("adt", tname("Seed"), ())

    def std_builtin(self, name, args, env, exp):
        def a(i, ty=None):
            return self.tr(args[i], env, ty)

        def arity(*ns):
            if len(args) not in ns:
                raise Hole(f"spec.call-arity:{name}")

        def coll(i, kind):
            x, ty = a(i)
            if not (isinstance(ty, tuple) and ty[:2] == ("adt", kind)):
                raise Hole(f"tr.type-mismatch:{name}")
            return x, ty

        def is_adt(ty, nm):
            return isinstance(ty, tuple) and ty[:2] == ("adt", nm)

        # tuples
        if name in ("pair", "triple"):
            arity(2 if name == "pair" else 3)
            return self.tuple_term(self.comma_of(args), env, exp)
        if name in ("fst", "snd"):
            arity(1)
            x, ty = a(0)
            if not is_adt(ty, tup_id(2)):
                raise Hole(f"tr.type-mismatch:{name}")
            return self.std_call(f"std.{name}", ty[2], [x]), ty[2][0 if name == "fst" else 1]
        # maps and sets: the key's order is passed explicitly as `cmp(K)`
        if name.startswith(("map.", "ordmap.", "ord_map.")):
            op = name.split(".", 1)[1]
            if op == "empty":
                arity(0)
                if not is_adt(exp, "std.Map"):
                    raise Hole("tr.cannot-infer-type-arguments:map.empty")
                return self.std_call("std.map.empty", exp[2], []), exp
            if op == "singleton" and is_adt(exp, "std.Map"):
                arity(2)
                k, v = exp[2]
                return self.std_call("std.map.singleton", exp[2], [self.expect(a(0, k), k), self.expect(a(1, v), v)]), exp
            m, ty = coll(0, "std.Map")
            k, v = ty[2]
            cmp = f"cmp({tyt(k)})"
            if op in ("has", "contains_key"):
                arity(2)
                return self.std_call("std.map.has", ty[2], [cmp, m, self.expect(a(1, k), k)]), "bool"
            if op == "get":
                arity(2)
                # `map.get(M, K)` of a cell is the value at a key the table's earlier rows established (Rust `m[&k]`):
                # the library's lookup, and outside the domain (an absent key) a named failure, as an array index
                look = self.std_call("std.map.get", ty[2], [cmp, m, self.expect(a(1, k), k)])
                return f"case({look}, [[] => fail({tyt(v)}, \"domain:map.get-key-absent\"), [MapGetV] => MapGetV])", v
            if op == "find":
                arity(2)
                # `map.find(M, K)` is the total lookup (WG-6877): `Some(V)` at a present key, `None()` at an absent one, as Noema's `std.map.get`, in the specification's `option`
                look = self.std_call("std.map.get", ty[2], [cmp, m, self.expect(a(1, k), k)])
                return (f"case({look}, [[] => con(eid.Option, [{tyt(v)}], 'None', []), [MapFindV] => con(eid.Option, [{tyt(v)}], 'Some', [MapFindV])])",
                        ("adt", "eid.Option", (v,)))
            if op == "get_or":
                arity(3)
                return self.std_call("std.map.get_or", ty[2], [cmp, m, self.expect(a(1, k), k), self.expect(a(2, v), v)]), v
            if op in ("size", "len"):
                arity(1)
                return self.std_call("std.map.size", ty[2], [m]), "int"
            if op in ("values", "keys", "entries"):
                arity(1)
                res = ("array", v) if op == "values" else ("array", k) if op == "keys" else ("array", std_ty(tup_id(2), [k, v]))
                return self.std_call(f"std.map.{op}", ty[2], [m]), res
            if op == "insert":
                arity(3)
                return self.std_call("std.map.insert", ty[2], [cmp, m, self.expect(a(1, k), k), self.expect(a(2, v), v)]), ty
            if op == "remove":
                arity(2)
                return self.std_call("std.map.remove", ty[2], [cmp, m, self.expect(a(1, k), k)]), ty
            if op in ("merge", "union"):
                arity(2)
                return self.std_call("std.map.union", ty[2], [cmp, m, self.expect(a(1, ty), ty)]), ty
            raise Hole(f"lang.no-map-function:{name}")
        if name.startswith(("set.", "ordset.", "ord_set.")):
            op = name.split(".", 1)[1]
            s_, ty = coll(0, "std.Set")
            (k,) = ty[2]
            cmp = f"cmp({tyt(k)})"
            if op in ("has", "contains"):
                arity(2)
                return self.std_call("std.set.has", ty[2], [cmp, s_, self.expect(a(1, k), k)]), "bool"
            if op in ("size", "len"):
                arity(1)
                return self.std_call("std.set.size", ty[2], [s_]), "int"
            if op == "insert":
                arity(2)
                return self.std_call("std.set.insert", ty[2], [cmp, s_, self.expect(a(1, k), k)]), ty
            if op == "remove":
                arity(2)
                return self.std_call("std.set.remove", ty[2], [cmp, s_, self.expect(a(1, k), k)]), ty
            if op in ("elements", "to_array", "iter"):
                arity(1)   # the elements in ascending key order (the canonical order of an `OrdSet`, serialization.md section 2.5)
                return self.std_call("std.set.elements", ty[2], [s_]), ("array", k)
            if op in ("union", "inter", "intersection", "diff", "difference"):
                arity(2)
                fn = {"intersection": "inter", "difference": "diff"}.get(op, op)
                return self.std_call(f"std.set.{fn}", ty[2], [cmp, s_, self.expect(a(1, ty), ty)]), ty
            raise Hole(f"lang.no-set-function:{name}")
        # BLAKE3 (WG-6753): std.hash.blake3(Bytes), std.hash.blake3_keyed(Key32, Bytes), std.hash.blake3_derive_key(Context, Bytes);
        # each gives the 32 bytes of the hash as array(u8)
        if name in ("std.hash.blake3", "std.hash.blake3_keyed", "std.hash.blake3_derive_key"):
            u8s = ("array", "u8")
            if name == "std.hash.blake3":
                arity(1)
                xs = [self.expect(a(0, u8s), u8s)]
            elif name == "std.hash.blake3_keyed":
                arity(2)
                xs = [self.expect(a(0, u8s), u8s), self.expect(a(1, u8s), u8s)]
            else:
                arity(2)
                xs = [self.expect(a(0, "str"), "str"), self.expect(a(1, u8s), u8s)]
            return self.std_call(name, [], xs), u8s
        # the PRNG (mechanical-forms section 7, seeds.md): a stream is the spec's `Seed`, the std.rand functions work on its u64
        if name == "seed.derive":
            arity(2, 3)
            sd = self.seed_value(a(0, "u64"))
            key = self.expect(a(1, "str"), "str")
            if len(args) == 2:
                r = self.std_call("std.rand.derive", [], [f"lit(str({SEED_CTX}))", sd, key])
            else:
                r = self.std_call("std.rand.derive_indexed", [], [f"lit(str({SEED_CTX}))", sd, key, self.expect(a(2, "u64"), "u64")])
            return self.seed_of(r)
        if name in ("draw_u64", "rand.u64"):
            arity(2)
            return self.std_call("std.rand.draw_u64", [], [self.seed_value(a(0, "u64")), self.expect(a(1, "u64"), "u64")]), "u64"
        if name == "draw_unit_f64":
            arity(2)
            return self.std_call("std.rand.unit_f64", [], [self.seed_value(a(0, "u64")), self.expect(a(1, "u64"), "u64")]), "f64"
        if name == "rand.range":
            arity(4)
            return self.std_call("std.rand.range", [], [self.seed_value(a(0, "u64")), self.expect(a(1, "u64"), "u64"),
                                                         self.expect(a(2, "int"), "int"), self.expect(a(3, "int"), "int")]), "int"
        if name == "rand.pick":
            arity(3)
            x, ty = a(2)
            if not (isinstance(ty, tuple) and ty[0] == "array"):
                raise Hole("spec.array-function-on-non-array")
            return self.std_call("std.rand.pick", [ty[1]], [self.seed_value(a(0, "u64")), self.expect(a(1, "u64"), "u64"), x]), ty[1]
        # floats
        m = re.match(r"^(math|f64|float)\.([a-z0-9_]+)$", name)
        if m:
            fn = m.group(2)
            if fn == "is_finite":
                arity(1)
                return self.std_call("std.f64.is_finite", [], [self.expect(a(0, "f64"), "f64")]), "bool"
            if fn == "pow":
                # mechanical-forms section 2: f64 -> int -> f64, the left-to-right product of N factors, each product rounded separately
                arity(2)
                return self.std_call("std.f64.powi", [], [self.expect(a(0, "f64"), "f64"), self.expect(a(1, "int"), "int")]), "f64"
            if fn == "pow2":
                arity(1)
                return self.std_call("std.f64.pow2", [], [self.expect(a(0, "int"), "int")]), "f64"
            if fn in TO_INT:
                arity(1)
                base, w = TO_INT[fn]
                x = f"prim(fToInt(f64), [{self.std_call(f'std.f64.{base}', [], [self.expect(a(0, 'f64'), 'f64')])}])"
                return (x, "int") if w is None else (f"prim(iOfInt({w}), [{x}])", w)
            if fn == "round_half_even_div":
                arity(2)
                return self.std_call("std.int.div_round_half_even", [], [self.expect(a(0, "int"), "int"), self.expect(a(1, "int"), "int")]), "int"
            if fn == "round_half_even" and m.group(1) in ("f64", "math"):
                arity(1)
                return f"prim(fToInt(f64), [{self.std_call('std.f64.round_half_even', [], [self.expect(a(0, 'f64'), 'f64')])}])", "int"
            if fn in FLOAT_FNS:
                n = 2 if fn in ("atan2", "pow") else 1
                arity(n)
                d = "ln" if fn == "log" else fn
                return self.std_call(f"std.f64.{d}", [], [self.expect(a(i, "f64"), "f64") for i in range(n)]), "f64"
        # text
        if name == "char.is_whitespace":
            arity(1)
            return self.std_call("std.char.is_whitespace", [], [self.expect(a(0, "char"), "char")]), "bool"
        if name == "str.prefix_chars":
            arity(2)
            return self.std_call("std.str.prefix_chars", [], [self.expect(a(0, "str"), "str"), self.expect(a(1, "int"), "int")]), "str"
        if name == "str.is_nfc":
            arity(1)
            return self.std_call("std.str.is_nfc", [], [self.expect(a(0, "str"), "str")]), "bool"
        if name == "str.printable_ascii":
            arity(1)
            return self.std_call("std.str.is_printable_ascii", [], [self.expect(a(0, "str"), "str")]), "bool"
        # arrays
        if name == "array.range":
            arity(2)
            return self.std_call("std.array.range", [], [self.expect(a(0, "int"), "int"), self.expect(a(1, "int"), "int")]), ("array", "int")
        if name == "array.tabulate" and len(args) == 2:
            return self.tabulate_function(args, env, exp)
        if name == "array.tabulate":
            arity(3)
            if args[1][0] != "var":
                raise Hole("spec.tabulate-index-not-a-variable")
            n = self.expect(a(0, "int"), "int")
            iv = args[1][1]
            env2 = dict(env)
            env2[iv] = "int"
            want = exp[1] if isinstance(exp, tuple) and exp[0] == "array" else None
            body, bt = self.tr(args[2], env2, want)
            return self.std_call("std.array.tabulate", [bt], [n, f"fn(_, {iv}, int, [], {tyt(bt)}, {body})"]), ("array", bt)
        return None

    @staticmethod
    def comma_of(items):
        t = items[-1]
        for x in reversed(items[:-1]):
            t = (",", x, t)
        return t

    # --- operators ---------------------------------------------------------------------------
    def lit_hint(self, t, env, ty):
        """A numeric literal takes the type of its sibling when it fits, else it is an unbounded integer."""
        try:
            return self.tr(t, env, ty if ty in FIXED or ty in FLOATS else None)
        except Hole as h:
            if h.reason == "spec.literal-out-of-range":
                return self.tr(t, env, None)
            raise

    def pair(self, l, r, env, hint=None):
        """Translate two operands of one operator; a numeric literal takes the type of the other operand."""
        if is_num(l) and not is_num(r):
            y, ty = self.tr(r, env, hint)
            x, tx = self.lit_hint(l, env, ty)
        else:
            x, tx = self.tr(l, env, hint)
            # a bare constructor on the right (`colour_mode(S) == Rgba()`) takes the type of the left operand, as a numeral does
            ctor_r = r[0] in ("call", "atom") and isinstance(r[1], str) and r[1][:1].isupper()
            rh = tx if ctor_r and isinstance(tx, tuple) and tx[0] == "adt" else None
            y, ty = self.lit_hint(r, env, tx) if is_num(r) else self.tr(r, env, rh)
        return x, tx, y, ty

    def common(self, x, tx, y, ty):
        if tx == ty:
            return x, y, tx
        if (tx in FIXED and ty == "int") or (tx == "int" and ty in FIXED):
            return self.coerce(x, tx, "int"), self.coerce(y, ty, "int"), "int"
        raise Hole(f"spec.ill-typed:{tyt(tx)}-vs-{tyt(ty)}".replace(" ", ""))

    def compare(self, op, l, r, env):
        x, tx, y, ty = self.pair(l, r, env)
        x, y, t = self.common(x, tx, y, ty)
        if t in FIXED and t not in WIDTH64:   # 128-bit: compared exactly as integers (the widening is exact)
            x, y, t = self.coerce(x, t, "int"), self.coerce(y, t, "int"), "int"
        if op in ("==", "\\=="):
            if t == "int":
                c = f"prim(intEq, [{x}, {y}])"
            elif t == "bool":
                c = f"prim(boolEq, [{x}, {y}])"
            elif t == "str":
                c = f"prim(strEq, [{x}, {y}])"
            elif t in FIXED and t in WIDTH64:
                c = f"prim(iCmp(eq, {t}), [{x}, {y}])"
            elif t in FLOATS:
                c = f"prim(fCmp(eq, {t}), [{x}, {y}])"
            else:
                c = f"app(eq({tyt(t)}), {x}, {y})"   # derived structural equality (std.eq.*)
            return (c if op == "==" else f"prim(boolNot, [{c}])"), "bool"
        name = {"<": "lt", "=<": "le", ">": "gt", ">=": "ge"}[op]
        if t == "int":
            c = {"lt": f"prim(intLt, [{x}, {y}])", "le": f"prim(intLe, [{x}, {y}])",
                 "gt": f"prim(intLt, [{y}, {x}])", "ge": f"prim(intLe, [{y}, {x}])"}[name]
        elif t in FIXED and t in WIDTH64:
            c = f"prim(iCmp({name}, {t}), [{x}, {y}])"
        elif t in FLOATS:
            c = f"prim(fCmp({name}, {t}), [{x}, {y}])"
        elif t == "str" or (isinstance(t, tuple) and t[0] == "adt"):
            # the derived total order of the type (`Ord`, the order of `array.sort(Xs)`): lt, eq, gt
            alts = {"lt": "true, false, false", "le": "true, true, false", "gt": "false, false, true", "ge": "false, true, true"}[name]
            a1, a2, a3 = [f"[] => lit(bool({b}))" for b in alts.split(", ")]
            c = f"case(app(cmp({tyt(t)}), {x}, {y}), [{a1}, {a2}, {a3}])"
        else:
            raise Hole(f"tr.comparison-on:{tyt(t)}")
        return c, "bool"

    def arith(self, op, l, r, env, exp):
        """Spec arithmetic is exact (mechanical-forms section 2): + - * / rem work on unbounded integers; a fixed-width
        operand is widened with iToInt and a result that goes into a fixed width is narrowed by the use site (iOfInt).
        The bitwise operators work on the width of their operands.  Floats are binary64 operations (ADR-1160)."""
        bitwise = op in ("/\\", "\\/", "xor", "<<", ">>")
        if exp in FLOATS:
            x, tx, y, ty = self.pair(l, r, env, exp)
            if tx != ty:
                raise Hole(f"spec.ill-typed:{tyt(tx)}-vs-{tyt(ty)}".replace(" ", ""))
            x, y, t = x, y, tx
        elif bitwise:
            hint = exp if exp in FIXED else None
            x, tx, y, ty = self.pair(l, r, env, hint)
            x, y, t = self.common(x, tx, y, ty)
            if t == "int":
                return self.std_call(f"std.int.{INT_BIT[op]}", [], [x, y]), "int"
        else:
            x, tx, y, ty = self.pair(l, r, env)
            if tx in FIXED or ty in FIXED or tx == "int" or ty == "int":
                x, y, t = self.coerce(x, tx, "int") if tx in FIXED else x, self.coerce(y, ty, "int") if ty in FIXED else y, "int"
                if tx not in FIXED and tx != "int" or ty not in FIXED and ty != "int":
                    raise Hole(f"spec.ill-typed:{tyt(tx)}-vs-{tyt(ty)}".replace(" ", ""))
            else:
                x, y, t = self.common(x, tx, y, ty)
        if t == "int":
            nm = {"+": "intAdd", "-": "intSub", "*": "intMul", "/": "intDiv", "rem": "intMod"}[op]
            return f"prim({nm}, [{x}, {y}])", "int"
        if t in FIXED and t in WIDTH64:
            nm = {"/\\": "and", "\\/": "or", "xor": "xor", "<<": "shl", ">>": "shr"}[op]
            return f"prim(iBin({nm}, {t}), [{x}, {y}])", t
        if t in FLOATS:
            nm = {"+": "add", "-": "sub", "*": "mul", "/": "div"}.get(op)
            if not nm:
                raise Hole(f"tr.float-operator:{op}")
            return f"prim(fBin({nm}, {t}), [{x}, {y}])", t
        raise Hole(f"tr.arithmetic-on:{tyt(t)}")

    def chain(self, t, env, exp):
        # t = (";", ("->", C, T), Rest)
        if t[1][0] != "->":
            raise Hole("spec.disjunction-in-expression")
        c = self.expect(self.tr(t[1][1], env, "bool"), "bool")
        th, tt = self.tr(t[1][2], env, exp)
        rest = t[2]
        el, te = self.tr(rest, env, exp if exp is not None else tt)
        if tt != te:
            try:
                el, te = self.coerce(el, te, tt), tt
            except Hole:
                th, tt = self.coerce(th, tt, te), te
        return f"( {c} -> {th} ; {el} )", tt

    def seq(self, t, env, exp):
        if t[1][0] != "is" or t[1][1][0] != "var":
            raise Hole("tr.sequence-form")
        name = t[1][1][1]
        v, tv = self.tr(t[1][2], env, None)
        env2 = dict(env)
        env2[name] = tv
        b, tb = self.tr(t[2], env2, exp)
        return f"( {name} is {v}, {b} )", tb

    def case(self, args, env, exp):
        if len(args) != 2 or args[1][0] != "list":
            raise Hole("spec.case-form")
        s, ts = self.tr(args[0], env, None)
        if not (isinstance(ts, tuple) and ts[0] == "adt" and ts[1] in self.u.types):
            raise Hole("spec.case-on-non-algebraic-value")
        ti = self.u.types[ts[1]]
        alts = {}
        fallback = None
        for alt in args[1][1]:
            if alt[0] != "=>":
                raise Hole("spec.case-alternative-form")
            pat, body = alt[1], alt[2]
            if pat[0] == "var":
                # a bare name that is a constructor of the scrutinee's type is that constructor written without its
                # `()`; read as a fallback it would take every value and drop the later alternatives, so it is
                # refused, never reinterpreted (WG-6817)
                if ti.ctor_index(pat[1]) >= 0:
                    raise Hole(f"spec.bare-constructor-pattern:{pat[1]}")
                if pat[1] != "_" and pat[1] in free_vars(body):
                    raise Hole("tr.case-fallback-binds-value")
                if fallback is None:
                    fallback = body
                continue
            nm, subs = self.pat_ctor(pat)
            ci = ti.ctor_index(nm)
            if ci < 0 and len(ti.ctors) == 1 and ti.ctors[0][0] == "Mk" and ts[1] == tname(nm):
                ci = 0
            if ci < 0:
                raise Hole(f"spec.unknown-constructor:{nm}")
            if ci not in alts:
                alts[ci] = (subs, body)
        out, rty = [], exp
        for ci, (cname, _) in enumerate(ti.ctors):
            fts = ti.fields_of(ci, ts[2])
            if ci in alts:
                subs, body = alts[ci]
                if len(subs) != len(fts):
                    raise Hole(f"spec.constructor-arity:{cname}")
                env2 = dict(env)
                names = []
                for p, (_, fty) in zip(subs, fts):
                    if p[0] != "var":
                        raise Hole("tr.nested-pattern-in-case")
                    names.append(p[1])
                    if p[1] != "_":
                        env2[p[1]] = fty
            elif fallback is not None:
                body, env2, names = fallback, env, ["_"] * len(fts)
            else:
                raise Hole("spec.non-exhaustive-case")
            x, tx = self.tr(body, env2, rty)
            if rty is None:
                rty = tx
            else:
                x = self.coerce(x, tx, rty)
            out.append(f"[{', '.join(names)}] => {x}")
        return f"case({s}, [{', '.join(out)}])", rty

    def pat_ctor(self, pat):
        if pat[0] == "call":
            return pat[1], pat[2]
        if pat[0] == "atom":
            return pat[1], []
        raise Hole("tr.pattern-form")


# ------------------------------------------------------------------------------------------------
# entity clauses (WG-6827): the Python copy of the family `Noema/Lang/Entity.lean` derives from an `entity` clause
# (docs/design/entity-queries.md in Noema, section 4).  `translate.py` emits the clause as a Tier 1 `entity` declaration and
# registers every derived member's name and signature in `u.defs`, so that the blocks and criteria that call them type-check;
# the front end derives the same members.  `translate.py entities` lists them, one `id :: type` per line, for a diff against
# Noema's own listing; the `check` stage is the final authority (a disagreement is a kernel type error).
# ------------------------------------------------------------------------------------------------

STD_OPTION = "std.Option"
ENT_STD_OPT = ("std.Option", ["A"], [("None", []), ("Some", [(None, ("tvar", "A"))])])


def opt_ty(t):
    return ("adt", STD_OPTION, (t,))


class EntErr(Exception):
    """An entity clause that cannot be resolved: `reason` is a hole slug (the front end's refusal code names the same fault)."""
    def __init__(self, reason: str):
        super().__init__(reason)
        self.reason = slug_reason(reason)


class EntHome:
    def __init__(self):
        self.name = ""            # "" for the primary home
        self.kind = ""            # map | set | single | via
        self.parent = None        # parent entity word, or None for a root type
        self.parent_ty = None
        self.parent_keys: list = []
        self.ancs: list = []      # [(word, number of keys)], outermost first
        self.root_ty = None
        self.key_ty = None        # own key type (map, set, via)
        self.code = ""
        self.steps: list = []     # [("field", name) | ("at", text) | ("as", ctor)]
        self.resolver = None
        self.keys_def = None
        self.keys: list = []      # parent_keys + own key
        self.key_words: list = []  # the entity word each key of `keys` belongs to (for the listing of `defs`)


class Ent:
    def __init__(self, decl, rel, fk):
        self.decl, self.rel, self.fk = decl, rel, fk
        self.word = decl["word"]
        self.of_ty = None
        self.root_ty = None
        self.primary: EntHome | None = None
        self.others: list = []
        self.members: list = []   # [(name, type)]
        self.pwords: dict = {}    # member name -> the entity word of each key parameter (after the root), for display


def ent_adt(u, ty, what):
    if not (isinstance(ty, tuple) and ty[0] == "adt" and ty[1] in u.types):
        raise EntErr(f"lang.entity_home:{what}-on-non-algebraic-type")
    return u.types[ty[1]], ty[2]


def ent_walk(u, tr, cur, steps):
    """Follow a path from a type: the end type and the Tier 1 text of each step (the front end's `stepsR`)."""
    out, i = [], 0
    while i < len(steps):
        st = steps[i]
        i += 1
        if st[0] == "field":
            ti, args = ent_adt(u, cur, "field")
            if len(ti.ctors) != 1:
                raise EntErr(f"lang.entity_home:sum-type-crossed-without-as:{st[1]}")
            mp = dict(zip(ti.params, args))
            hit = [ft for fn_, ft in ti.ctors[0][1] if fn_ == st[1]]
            if not hit:
                raise EntErr(f"lang.entity_home:no-field:{st[1]}")
            cur = subst(hit[0], mp)
            out.append(("field", st[1]))
        elif st[0] == "at":
            if not (isinstance(cur, tuple) and cur[0] == "adt" and cur[1] == "std.Map"):
                raise EntErr("lang.entity_home:at-on-non-map")
            kt, vt = cur[2]
            x, ty = tr.tr(st[1], {}, kt)
            out.append(("at", tr.coerce(x, ty, kt)))
            cur = vt
        else:
            ti, args = ent_adt(u, cur, "as")
            ci = ti.ctor_index(st[1])
            if ci < 0:
                raise EntErr(f"lang.entity_home:no-constructor:{st[1]}")
            mp = dict(zip(ti.params, args))
            fs = ti.ctors[ci][1]
            if len(fs) == 1:
                cur = subst(fs[0][1], mp)
            elif len(fs) == 0:
                raise EntErr(f"lang.entity_home:constructor-without-field:{st[1]}")
            else:
                if i >= len(steps) or steps[i][0] != "field":
                    raise EntErr("lang.entity_home:as-needs-a-field")
                hit = [ft for fn_, ft in fs if fn_ == steps[i][1]]
                if not hit:
                    raise EntErr(f"lang.entity_home:no-field:{steps[i][1]}")
                cur = subst(hit[0], mp)
                i += 1
            out.append(("as", st[1]))
    return cur, out


def ent_home(u, tr, ents, e, hd, name, code):
    h = EntHome()
    h.name = name
    word = e.decl["word"]
    h.code = code or (f"{word}.not_found" if not name else f"{word}.{name}_not_found")
    if hd["kind"] == "via":
        d = u.defs.get(hd["resolver"])
        if d is None or d["ty"] is None:
            raise EntErr(f"lang.entity_home:resolver-not-declared:{hd['resolver']}")
        ps, r = arrows(d["ty"])
        kt = tr.ty_of_term(hd["key"])
        if not (len(ps) == 2 and r == opt_ty(e.of_ty) and ps[1] == kt):
            raise EntErr(f"lang.entity_home:resolver-type:{hd['resolver']}")
        if hd["keys"]:
            kd = u.defs.get(hd["keys"])
            if kd is None or kd["ty"] is None or arrows(kd["ty"]) != ([ps[0]], ("array", kt)):
                raise EntErr(f"lang.entity_key:keys-type:{hd['keys']}")
            h.keys_def = hd["keys"]
        h.kind, h.resolver, h.root_ty, h.parent_ty, h.key_ty = "via", hd["resolver"], ps[0], ps[0], kt
        h.keys = [kt]
        h.key_words = [word]
        return h
    par = hd["parent"]
    pw = par[1] if par[0] == "atom" else None
    if pw is not None and pw in ents:
        pe = ents[pw]
        if pe.primary is None:
            raise EntErr("lang.entity_cycle")
        if pe.primary.kind == "set":
            raise EntErr("lang.entity_home:parent-is-a-set")
        h.parent, h.parent_ty, h.parent_keys = pw, pe.of_ty, list(pe.primary.keys)
        h.parent_words = list(pe.primary.key_words)
        h.ancs = pe.primary.ancs + [(pw, len(pe.primary.keys), pe.primary.code)]
        h.root_ty = pe.root_ty
    else:
        ty = tr.ty_of_term(par)
        h.parent_ty, h.root_ty = ty, ty
    end, steps = ent_walk(u, tr, h.parent_ty, hd["path"])
    h.steps = steps
    if isinstance(end, tuple) and end[0] == "adt" and end[1] == "std.Map":
        if end[2][1] != e.of_ty:
            raise EntErr("lang.entity_home:path-ends-on-another-type")
        h.kind, h.key_ty = "map", end[2][0]
    elif isinstance(end, tuple) and end[0] == "adt" and end[1] == "std.Set":
        h.kind, h.key_ty = "set", end[2][0]
    elif isinstance(end, tuple) and end[0] == "array":
        raise EntErr("tr.entity-array-home")
    elif end == e.of_ty:
        h.kind = "single"
    elif isinstance(end, tuple) and end[0] == "adt" and end[1] in ("eid.Option", STD_OPTION):
        raise EntErr("tr.entity-option-home")
    else:
        raise EntErr("lang.entity_home:path-ends-on-another-type")
    h.keys = h.parent_keys + ([h.key_ty] if h.kind != "single" else [])
    h.key_words = getattr(h, "parent_words", []) + ([word] if h.kind != "single" else [])
    return h


def ent_build(decls, u, tr):
    """Resolve the parsed entity declarations `decls` ([(decl, rel, fk)]) against the universe.  Returns ({word: Ent},
    {word: reason}); an entity that cannot be resolved has a reason and no members."""
    ents: dict = {}
    errs: dict = {}
    pending = {}
    for decl, rel, fk in decls:
        w = decl["word"]
        if w in pending:
            errs[w + "@" + rel] = "spec.duplicate-entity-word"
            continue
        pending[w] = Ent(decl, rel, fk)
    todo = sorted(pending)
    progress = True
    while todo and progress:
        progress = False
        for w in list(todo):
            e = pending[w]
            d = e.decl
            deps = set()
            for hd in [d["home"]] + d["homes"]:
                if hd["kind"] == "in" and hd["parent"][0] == "atom" and hd["parent"][1] in pending:
                    deps.add(hd["parent"][1])
            if w in deps:
                errs[w] = "lang.entity_cycle"
            elif any(x in errs for x in deps):
                errs[w] = "tr.entity-parent-unresolved"
            elif any(x not in ents for x in deps):
                continue
            todo.remove(w)
            progress = True
            if w in errs:
                continue
            try:
                e.of_ty = tr.ty_of_term(d["of"])
                e.primary = ent_home(u, tr, ents, e, d["home"], "", d["code"])
                e.root_ty = e.primary.root_ty
                if e.primary.kind == "set" and e.of_ty != e.primary.key_ty:
                    raise EntErr("lang.entity_key:set-home-of-other-than-its-key")
                for h in d["homes"]:
                    oh = ent_home(u, tr, ents, e, h, h["name"], h["code"])
                    if oh.kind != "single" and e.primary.kind != "single" and oh.key_ty != e.primary.key_ty:
                        raise EntErr("lang.entity_key:further-home-key-differs")
                    e.others.append(oh)
                e.members = ent_members(e, ents)
                ents[w] = e
            except (EntErr, Hole) as x:
                errs[w] = x.reason
    for w in todo:
        errs[w] = "lang.entity_cycle"
    # the unique-key members need every entity resolved
    for w, e in list(ents.items()):
        try:
            e.members = ent_members(e, ents)
        except EntErr as x:
            ents.pop(w, None)
            errs[w] = x.reason
    return ents, errs


def ent_rooted(e, h, pfx):
    """The rooted members of a home (section 4.1)."""
    R, E, K = e.root_ty, e.of_ty, h.key_ty
    own = [] if h.kind == "single" else [K]
    sig_all = [R] + h.parent_keys + own
    sig_par = [R] + h.parent_keys
    out = []
    lookup = (pfx + ".lookup", mk_arrow(sig_all, opt_ty(E)))
    exists = (pfx + ".exists", mk_arrow(sig_all, "bool"))
    get = (pfx + ".get", mk_arrow(sig_all, E))
    check = (pfx + ".check", mk_arrow(sig_all, opt_ty("str")))
    ids = (pfx + ".ids", mk_arrow(sig_par, ("array", K)) if K is not None else None)
    alls = (pfx + ".all", mk_arrow(sig_par, ("array", E)))
    count = (pfx + ".count", mk_arrow(sig_par, "int"))
    if h.kind == "set":
        return [exists, check, ids, count]
    if h.kind == "single":
        return [lookup, exists, get, check]
    if h.kind == "via":
        return [lookup, exists, get, check] + ([ids, count] if h.keys_def else [])
    return [lookup, exists, get, check, ids, alls, count]


def ent_local(e, h, pfx):
    """The local members of the primary home (section 4.2)."""
    P, E, K = h.parent_ty, e.of_ty, h.key_ty
    if h.kind == "via":
        return []
    if h.kind == "single":
        return [(pfx + ".lookup_in", mk_arrow([P], opt_ty(E))), (pfx + ".get_in", mk_arrow([P], E))]
    if h.kind == "set":
        return [(pfx + ".has", mk_arrow([P, K], "bool")), (pfx + ".ids_in", mk_arrow([P], ("array", K))),
                (pfx + ".count_in", mk_arrow([P], "int"))]
    return [(pfx + ".has", mk_arrow([P, K], "bool")), (pfx + ".lookup_in", mk_arrow([P, K], opt_ty(E))),
            (pfx + ".get_in", mk_arrow([P, K], E)), (pfx + ".ids_in", mk_arrow([P], ("array", K))),
            (pfx + ".all_in", mk_arrow([P], ("array", E))), (pfx + ".count_in", mk_arrow([P], "int"))]


def ent_enum_home(e):
    """The home a unique-key search enumerates through (section 4.3, C9)."""
    if e.primary.kind == "map":
        return e.primary
    for h in e.others:
        if h.kind == "map":
            return h
    if e.primary.kind == "via" and e.primary.keys_def:
        return e.primary
    return None


def ent_levels(ents, A, h, fuel=12):
    """The key types of the levels enumerated between ancestor `A` and the home `h`, outermost first (or None)."""
    if fuel == 0:
        return None
    if not h.ancs:
        return [] if A == "root" else None
    a = h.ancs[-1][0]
    if a == A:
        return []
    ai = ents[a]
    ha = ent_enum_home(ai)
    if ha is None:
        return None
    inner = ent_levels(ents, A, ha, fuel - 1)
    if inner is None:
        return None
    return inner + [ai.primary.keys[-1] if ai.primary.keys else "unit"]


def ent_unique(e, ents):
    A = e.decl["unique"]
    if A is None:
        return []
    h = e.primary
    if h.kind != "map":
        raise EntErr("lang.entity_unique:needs-an-own-key-in-a-stored-container")
    if A == "root":
        akeys = []
    else:
        hit = [a for a in h.ancs if a[0] == A]
        if not hit:
            raise EntErr(f"lang.entity_unique:{A}-is-not-an-ancestor")
        akeys = list(ents[A].primary.keys)
    lv = ent_levels(ents, A, h)
    if lv is None:
        raise EntErr("lang.entity_unique:an-ancestor-has-no-enumerable-home")
    R, E, K = e.root_ty, e.of_ty, h.key_ty
    sig = [R] + akeys + [K]
    pfx = e.word
    out = [(pfx + ".find", mk_arrow(sig, opt_ty(E))), (pfx + ".known", mk_arrow(sig, "bool"))]
    if not lv:
        return out
    owner = lv[-1]
    out.append((pfx + ".owner", mk_arrow(sig, opt_ty(owner))))
    if len(lv) <= 8:
        path = lv[0] if len(lv) == 1 else std_ty(tup_id(len(lv)), lv)
        out.append((pfx + ".path", mk_arrow(sig, opt_ty(path))))
    return out


def ent_members(e, ents):
    """Every derived member of an entity, in the front end's order: [(name, type)]."""
    pfx = e.word
    p = e.primary
    ms = ent_local(e, p, pfx) + ent_rooted(e, p, pfx)
    for h in e.others:
        ms += ent_rooted(e, h, pfx + "." + h.name)
    if e.decl["order"] is not None and p.kind in ("map",):
        K = p.key_ty
        ms += [(pfx + ".ordered", mk_arrow([e.root_ty] + p.parent_keys, ("array", K))),
               (pfx + ".index", mk_arrow([e.root_ty] + p.parent_keys + [K], opt_ty("int")))]
    ms += ent_unique(e, ents)
    exc = set(e.decl["except"])
    return [(n, t) for n, t in ms if n[len(pfx) + 1:] not in exc]


def ent_steps_text(steps):
    return "[" + ", ".join(s[1] if s[0] == "field" else (f"at({s[1]})" if s[0] == "at" else f"as('{s[1]}')") for s in steps) + "]"


def ent_home_text(h, in_parent_text):
    if h.kind == "via":
        return f"via({rel_atom(h.resolver)}, key({tyt(h.key_ty)})" + (f", keys({rel_atom(h.keys_def)})" if h.keys_def else "") + ")"
    return f"in({in_parent_text}, {ent_steps_text(h.steps)})"


def ent_clause_text(e, tr):
    """The Tier 1 `entity` clause (ids resolved) of a resolved entity, and the ids it needs."""
    d = e.decl

    def parent_text(h):
        return rel_atom(h.parent) if h.parent else tyt(h.parent_ty)
    opts = [f"of({tyt(e.of_ty)})", ent_home_text(e.primary, parent_text(e.primary)), f'code("{e.primary.code}")']
    if d["unique"] is not None:
        opts.append("unique(root)" if d["unique"] == "root" else f"unique({rel_atom(d['unique'])})")
    if d["order"] is not None:
        opts.append(f"order({ent_steps_text([('field', s[1]) for s in d['order']])})")
    for h in e.others:
        opts.append(f"home({h.name}, {ent_home_text(h, parent_text(h))}, code(\"{h.code}\"))")
    if d["distinct"]:
        opts.append("distinct")
    if d["except"]:
        opts.append(f"except([{', '.join(d['except'])}])")
    return f"entity {rel_atom(e.word)} :: [{', '.join(opts)}]."



def ent_dialect_ty(u, ents, t, word=None):
    """A type in the spec dialect (snake names; `id(x)` for a key, named after the entity word `word` it belongs to)."""
    if isinstance(t, str):
        return t
    if t[0] == "array":
        return f"array({ent_dialect_ty(u, ents, t[1], word)})"
    if t[0] == "adt":
        n, args = t[1], t[2]
        if n == ID_NAME:
            e = ents.get(word) if word else None
            return f"id({ent_dialect_ty(u, ents, e.of_ty)})" if e is not None else "id(any)"
        if n == "eid.Option":
            return f"option({ent_dialect_ty(u, ents, args[0])})"
        if n == STD_OPTION:
            return f"std.option({ent_dialect_ty(u, ents, args[0])})"
        if n == "std.Map":
            return f"map({', '.join(ent_dialect_ty(u, ents, a) for a in args)})"
        if n == "std.Set":
            return f"set({ent_dialect_ty(u, ents, args[0])})"
        if n.startswith("std.Tuple"):
            return f"tuple({', '.join(ent_dialect_ty(u, ents, a) for a in args)})"
        rev = {v: k for k, v in u.snake.items()}
        return rev.get(n, base_of(n) or n)
    return str(t)


def ent_sig_text(u, ents, e, name, ty):
    """The signature of a derived member in the spec dialect's arrow notation, as `formalise_batches.py defs` lists it."""
    ps, r = arrows(ty)
    suffix = name[len(e.word) + 1:]
    home = e.primary
    pre = []
    for h in e.others:
        if suffix.startswith(h.name + "."):
            home, suffix = h, suffix[len(h.name) + 1:]
    kw = home.key_words
    nparent = len(home.parent_keys)
    if suffix in ("lookup", "exists", "get", "check", "index"):
        words = kw
    elif suffix in ("ids", "all", "count", "ordered"):
        words = kw[:nparent]
    elif suffix in ("has", "lookup_in", "get_in"):
        words = [e.word] if home.kind != "single" else []
    elif suffix in ("find", "known", "owner", "path"):
        A = e.decl["unique"]
        words = (ents[A].primary.key_words if A not in (None, "root") else []) + [e.word]
    else:
        words = []
    out = []
    for i, p in enumerate(ps):
        if i == 0 and suffix not in ("has", "lookup_in", "get_in", "ids_in", "all_in", "count_in"):
            out.append(ent_dialect_ty(u, ents, p))      # the root
        elif i == 0:
            out.append(ent_dialect_ty(u, ents, p))      # the parent value
        else:
            j = i - 1 if suffix not in ("has", "lookup_in", "get_in") else i - 1
            out.append(ent_dialect_ty(u, ents, p, words[j] if j < len(words) else None))
    out.append(ent_dialect_ty(u, ents, r, e.word if suffix in ("ids", "ids_in") else None))
    return " -> ".join(out)


def ent_defs_lines(spec_dir):
    """`name :: signature   [entity word]` for every derived member of the specification's entities (for `defs`)."""
    sp = Spec(Path(spec_dir))
    b = Builder(sp)
    b.pass1()
    rows = []
    for w, e in sorted(b.ents.items()):
        for n, t in e.members:
            rows.append(f"{n} :: {ent_sig_text(b.u, b.ents, e, n, t)}   [entity {w}: {e.rel}:{e.fk + 1}]")
    return sorted(rows)


def ent_listing(ents) -> str:
    """One `id :: type` per derived member and per declaration note, sorted: the text `noema-lang entities` is to print."""
    rows = []
    for e in ents.values():
        for n, t in e.members:
            rows.append(f"{n} :: {tyt(t)}")
    return "\n".join(sorted(rows)) + "\n"


# ------------------------------------------------------------------------------------------------
# definitions: signatures, equations, patterns
# ------------------------------------------------------------------------------------------------

# The nesting depth a value of a recursive type reaches, which the derived encoder's `bounded(depth(N))` note declares
# (WG-6877, Noema `docs/design/app-runtime.md` 7.1); N counts the encoder's nested entries, with room for the closure
# of an array's elements.  The reason is the rule of the specification that bounds the value.
CANON_DEPTH = {
    "StoreLocation": (4, "CacheOf wraps a Native or Opfs location only (persistence/store-api.md): 2 levels"),
    "ProceduralDriver": (4, "Components and Euler hold a Sine or a Noise only (animation/drivers.md): 2 levels"),
    "Command": (8, "a transaction holds no transaction (architecture/commands.md, ADR-0101) and a geometry submit_job wraps no submit_job: 2 + 2 levels"),
    "GeometryCommand": (8, "submit_job wraps any geometry command but submit_job (geometry/commands.md): 2 levels, within a transaction's"),
    "DetailValue": (8, "a DetailValue nests at most 8 levels (architecture/commands.md)"),
    "GenType": (16, "List and Option nest at most 8 levels together (synthesis/language/types.md)"),
    "GenValue": (16, "the value of a GenType: the same nesting"),
}


class DefText:
    def __init__(self, ident, ty, text, hole=None):
        self.ident, self.ty, self.text, self.hole = ident, ty, text, hole


def norm_pat(tr: Tr, pat, ty):
    """A pattern against a type: ('v', name) | ('c', ctor index, [sub patterns])."""
    if pat[0] == "var":
        return ("v", pat[1])
    if pat[0] in ("num", "str"):
        raise Hole("tr.literal-pattern")
    nm, subs = tr.pat_ctor(pat)
    if not (isinstance(ty, tuple) and ty[0] == "adt" and ty[1] in tr.u.types):
        raise Hole("spec.constructor-pattern-on-non-algebraic-value")
    ti = tr.u.types[ty[1]]
    ci = ti.ctor_index(nm)
    if ci < 0 and len(ti.ctors) == 1 and ti.ctors[0][0] == "Mk" and ty[1] == tname(nm):
        ci = 0
    if ci < 0:
        raise Hole(f"spec.unknown-constructor:{nm}")
    fts = ti.fields_of(ci, ty[2])
    if len(fts) != len(subs):
        raise Hole(f"spec.constructor-arity:{nm}")
    return ("c", ci, [norm_pat(tr, s, ft) for s, (_, ft) in zip(subs, fts)])


def clean_rows(tr: Tr, rows, tys):
    """Expand wildcard rows so that every column with a constructor pattern has one clause per constructor."""
    for j in range(len(tys)):
        if any(r[0][j][0] == "c" for r in rows):
            break
    else:
        return rows[:1]
    ti = tr.u.types[tys[j][1]]
    out = []
    for ci in range(len(ti.ctors)):
        fts = [t for _, t in ti.fields_of(ci, tys[j][2])]
        grp = []
        for pats, body in rows:
            p = pats[j]
            if p[0] == "c" and p[1] == ci:
                grp.append((pats[:j] + p[2] + pats[j + 1:], body))
            elif p[0] == "v":
                if p[1] != "_" and p[1] in free_vars(body):
                    raise Hole("tr.pattern-variable-binds-whole-value")
                grp.append((pats[:j] + [("v", "_")] * len(fts) + pats[j + 1:], body))
        if not grp:
            raise Hole("spec.non-exhaustive-clauses")
        sub = clean_rows(tr, grp, tys[:j] + fts + tys[j + 1:])
        m = len(fts)
        for pats, body in sub:
            out.append((pats[:j] + [("c", ci, pats[j:j + m])] + pats[j + m:], body))
    return out


def pat_text(tr: Tr, p, ty, env):
    if p[0] == "v":
        if p[1] != "_":
            if p[1] in env:
                raise Hole("spec.duplicate-pattern-variable")
            env[p[1]] = ty
        return p[1]
    ti = tr.u.types[ty[1]]
    fts = [t for _, t in ti.fields_of(p[1], ty[2])]
    subs = ", ".join(pat_text(tr, sp, ft, env) for sp, ft in zip(p[2], fts))
    return f"{ti.ctors[p[1]][0]}({subs})"


def compile_clauses(tr: Tr, ident_text: str, ty, clauses):
    """The equations of a definition as Tier 1 text lines."""
    ps, ret = arrows(ty)
    n = len(ps)
    rows = []
    for head, body in clauses:
        pats = head[2] if head[0] == "call" else []
        if len(pats) != n:
            raise Hole("spec.clause-arity")
        rows.append(([norm_pat(tr, p, t) for p, t in zip(pats, ps)], body))
    if not rows:
        raise Hole("spec.no-equation")
    if any(p[0] == "c" for r in rows for p in r[0]):
        rows = clean_rows(tr, rows, ps)
    else:
        rows = rows[:1]
    out = []
    for pats, body in rows:
        env: dict = {}
        heads = [pat_text(tr, p, t, env) for p, t in zip(pats, ps)]
        x, tx = tr.tr(body, env, ret)
        x = tr.coerce(x, tx, ret)
        h = ident_text + (f"({', '.join(heads)})" if heads else "")
        out.append(f"{h} :=\n    {x}.")
    return out


def hole_clause(ident_text, ty, reason):
    ps, ret = arrows(ty)
    head = ident_text + (f"({', '.join('_' for _ in ps)})" if ps else "")
    return f'{head} := hole({tyt(ret)}, "{slug_reason(reason)}").'


def make_def(tr: Tr, ident_text, ty, clauses):
    """One definition (signature plus equations); a failed translation is one hole with the signature kept."""
    try:
        lines = compile_clauses(tr, ident_text, ty, clauses)
        return DefText(ident_text, ty, f"def {ident_text} :: {tyt(ty)}.\n" + "\n".join(lines))
    except Hole as h:
        return DefText(ident_text, ty, f"def {ident_text} :: {tyt(ty)}.\n" + hole_clause(ident_text, ty, h.reason), h.reason)


def untyped_def(ident_text, reason):
    return DefText(ident_text, None, f"def {ident_text} :: unit.\n{ident_text} := hole(unit, \"{slug_reason(reason)}\").", reason)


# ------------------------------------------------------------------------------------------------
# the specification
# ------------------------------------------------------------------------------------------------

REQ_RE = re.compile(r"\bREQ-[A-Z]+-\d{3,}\b")
AC_RE = re.compile(r"\bAC-[A-Z]+-\d{3,}\.\d+\b")
INV_RE = re.compile(r"\bINV-[A-Z]+-\d{3,}\b")
TEST_RE = re.compile(r"\bTEST-[A-Z]+-\d{3,}\b")
UI_RE = re.compile(r"\bui:[a-z][a-z0-9_.]*[a-z0-9_]")
ERR_RE = re.compile(r"^err:")


# --- the ok outcome of a command decision table (WG-6739; mechanical-forms section 3, 3.1) ----------------------------------

def cmd_out_ty(tr: "Tr"):
    """The value of a command: the next state and the effects, `(app_state, array(effect))` (the `ok(State2, Result, Effects)` row without
    its `Result`, which is a definition of its own when its type is stated)."""
    return std_ty(tup_id(2), [tr.ty_name("app_state", []), ("array", tr.ty_name("effect", []))])


OPTION_BUILTINS = ("option.is_some", "option.is_none", "option.value")


def cmd_ok_shape(out) -> bool:
    return out[0] == "call" and out[1] == "ok" and len(out[2]) == 3 and out[2][2][0] == "list"


def cmd_ok_pair(tr: "Tr", out, env):
    """Text of `(State2, Effects)` for the row outcome `ok(State2, Result, Effects)`; raises `Hole` where an effect is not stated as a constructor."""
    state_t, _res_t, eff_t = out[2]
    ast = tr.ty_name("app_state", [])
    eft = tr.ty_name("effect", [])
    sx = tr.expect(tr.tr(state_t, env, ast), ast)
    items = eff_t[1] if eff_t[0] == "list" else None
    if items is None:
        raise Hole("tr.effects-not-a-list")
    acc = f"prim(arrEmpty({tyt(eft)}), [])"
    for it in items:
        if it[0] == "call" and it[1] == "each":
            # `each(Xs, X, Effect)` (mechanical-forms section 3.1): one effect per element `X` of `Xs`, in order; `Effect(E)` stands for the effect `E` as it is
            if len(it[2]) != 3 or it[2][1][0] != "var":
                raise Hole("tr.each-effect")
            xs, xty = tr.tr(it[2][0], env, None)
            if not (isinstance(xty, tuple) and xty[0] == "array"):
                raise Hole("tr.each-effect-not-an-array")
            body_t = it[2][2]
            if body_t[0] == "call" and body_t[1] == "Effect" and len(body_t[2]) == 1:
                body_t = body_t[2][0]
            ev = it[2][1][1]
            env2 = dict(env)
            env2[ev] = xty[1]
            body = tr.expect(tr.tr(body_t, env2, eft), eft)
            mapped = f"prim(arrMap({tyt(xty[1])}, {tyt(eft)}), [{xs}, fn(_, {ev}, {tyt(xty[1])}, [], {tyt(eft)}, {body})])"
            acc = tr.std_call("std.array.concat", [eft], [acc, mapped])
            continue
        ex = tr.expect(tr.tr(it, env, eft), eft)
        acc = f"prim(arrPush({tyt(eft)}), [{acc}, {ex}])"
    ty = std_ty(tup_id(2), [ast, ("array", eft)])
    return f"con({tup_id(2)}, [{tyt(ast)}, {tyt(('array', eft))}], 'Mk', [{sx}, {acc}])", ty



class Spec:
    def __init__(self, spec_dir: Path):
        sv = _load("eidovra_specval_tr", ROOT / "tools" / "specval.py")
        sv.SPEC = spec_dir.resolve()
        errors: list = []
        self.defs, _refs, _terms = sv.parse(errors)
        self.sv = sv
        self.files: dict[str, list[str]] = {}
        for p in sorted(sv.SPEC.rglob("*.md")):
            rel = sv.rel(p)
            if rel in sv.GENERATED:
                continue
            self.files[rel] = p.read_text(encoding="utf-8").splitlines()
        self.by_file: dict[str, list] = defaultdict(list)
        for ident in sorted(self.defs):
            for d in self.defs[ident]:
                if d.how == "heading":
                    self.by_file[d.path].append(d)
        for rel in self.by_file:
            self.by_file[rel].sort(key=lambda d: (d.line, d.ident))
        # REQ -> ACs, AC/INV -> tests
        self.req_acs: dict[str, list] = defaultdict(list)
        self.claims: dict[str, str] = {}   # AC / INV id -> verification kind
        self.test_verifies: dict[str, list] = {}
        for ident, ds in self.defs.items():
            d = ds[0]
            if ident.startswith("AC-") and d.how == "heading":
                self.req_acs["REQ-" + ident[3:].rsplit(".", 1)[0]].append(ident)
                self.claims[ident] = (d.fields.get("Verification", "").split() or ["unstated"])[0].lower().strip("`.,;")
            elif ident.startswith("INV-") and d.how == "heading":
                self.claims[ident] = "invariant"
            elif ident.startswith("TEST-") and d.how == "heading":
                vs = [i for i in AC_RE.findall(d.fields.get("Verifies", "")) + INV_RE.findall(d.fields.get("Verifies", ""))
                      if i in self.claims or i in self.defs]
                self.test_verifies[ident] = sorted(set(vs))
        self.ac_tests: dict[str, list] = defaultdict(list)
        for t, vs in sorted(self.test_verifies.items()):
            for v in vs:
                self.ac_tests[v].append(t)

    def kind(self, ident):
        return self.sv.kind_of(ident)


def fence_flags(lines):
    out, inside = [], False
    for raw in lines:
        if raw.strip().startswith("```"):
            inside = not inside
            out.append(True)
        else:
            out.append(inside)
    return out


# The context variables of every decision table: bound by the transition (architecture/transition.md section 2.2), not by the payload.
CONTEXT = nf.CONTEXT_VARS
field_var = nf.field_var


def tname_of(n):
    return tname(n)


def split_payload(field: str, defs=None, seen=()):
    """The fields of a Payload: [(snake name, rust type text or None)], ("type", Name) for a named struct, or None when the
    field is in no form of mechanical-forms.md section 3.2."""
    got = nf.payload_of(field)
    if got is None:
        return None
    if got[0] in ("record", "none"):
        return got[1]
    if got[0] == "type":
        return got
    if defs is not None and got[1] in defs and got[1] not in seen:
        d = defs[got[1]][0]
        return split_payload(d.fields.get("Payload") or d.fields.get("Parameters") or "", defs, seen + (got[1],))
    return None


class Builder:
    def __init__(self, spec: Spec):
        self.spec = spec
        SPEC_IDS.clear()
        SPEC_IDS.update(spec.defs)
        self.u = Universe()
        build_builtins(self.u)
        self.tr = Tr(self.u)
        self.type_holes: dict[str, str] = {}   # type name -> reason
        self.type_decl: dict[str, tuple] = {}  # type name -> (params, ctors)
        self.dups: list = []
        self.table_sigs: dict = {}   # `cmd:x.y` / `qry:x.y` -> the type of the table's function, recorded by the first pass over the files
        self.value_calls: dict = {}  # (table base, row) -> the call of the row's `.value.N` definition, for `cmd:<id>.result` (WG-6982)
        self.census: set = set()
        self.limit_vals: dict[str, tuple] = {}
        self.canon_derived: set = set()   # type names whose `canon.encode.<T>` is derived (no spec block of that name)
        self.canon_generic: set = set()   # generic type names: encoders derived per instantiation (register_canon)
        self.canon_pre: dict[str, str] = {}   # type name -> reason the derivation is a hole without reading its fields

    # --- canonical encoders (serialization.md section 2.5) -------------------------------------
    def canon_pre_reason(self, name, text):
        m = re.search(r"\b(struct|enum)\s+" + re.escape(name) + r"\b[^{;(]*([{(])", text)
        if not m:
            return None
        close = "}" if m.group(2) == "{" else ")"
        rest = text[m.end():]
        raw = rest[:rest.find(close)] if close in rest else rest          # the body with its comments
        body = re.sub(r"/\*.*?\*/|//[^\n]*", "", raw, flags=re.S)       # the body without them (a comment may hold a brace)
        if "sealed" in raw:
            return "spec.canon-sealed-body"       # a body with hidden fields: the derivation would drop them
        if "/*" in raw and not body.strip():
            return "spec.canon-sealed-body"       # a body that is only a comment: its fields are not written in the text
        if m.group(1) == "enum" and re.search(r"=\s*-?\d", body):
            return "spec.canon-discriminant-not-position"   # section 3 numbers variants by position, not by discriminant
        return None

    def decl_file(self, name):
        d = self.spec.defs.get(f"type:{name}")
        return d[0].path if d else self.inline[name][0]

    def register_canon(self):
        """The derivation of serialization.md section 2.5 for every declared type that the specification does not define by a
        block: the signature of `canon.encode.<T>`, then the text of each derived encoder, then one encoder per instantiation
        of a generic type that a field uses (`canon.encode.<T>.<arguments>`), each placed in the file of its type."""
        u = self.u
        self.canon_text: dict = {}
        self.canon_inst_file: dict = defaultdict(list)
        self.canon_queue: list = []
        if not all(r in u.defs for r in CANON_ROWS):
            return
        for name in sorted(self.type_decl):
            if name == "Id":
                continue
            key = "canon.encode." + name
            if key in u.defs:
                continue   # a block of that name in the specification overrides the derivation (section 2.5)
            params, _ = self.type_decl[name]
            text = ("\n".join(self.spec.defs[f"type:{name}"][0].rust) if f"type:{name}" in self.spec.defs
                    else self.inline.get(name, (None, None, ""))[2])
            why = self.canon_pre_reason(name, text)
            if why:
                self.canon_pre[name] = why
            if params:
                self.canon_generic.add(name)   # no encoder of the declaration itself: one per instantiation, where it is used
                continue
            self.canon_derived.add(name)
            u.defs[key] = {"ty": ("arrow", ("adt", tname(name), ()), ("array", "u8")), "hole": None, "file": None}
        # the definitions each derived encoder calls (the `canon.*` rows, other encoders): the file that holds the encoder
        # depends on their files, so a commit orders them first
        self.canon_needs: dict = {}

        def derive(k, *a):
            saved, u.needs = u.needs, set()
            try:
                self.canon_text[k] = self.canon_def(*a)
                bound = CANON_DEPTH.get(a[1]) or next((CANON_DEPTH[b] for b in (base_of(x[1]) for x in (a[2] if len(a) > 2 else ()) if isinstance(x, tuple) and x[0] == "adt") if b in CANON_DEPTH), None)
                if bound is not None and self.canon_text[k].hole is None:
                    # the encoder follows the nesting of its value: a recursive type declares the depth its values reach (WG-6877)
                    self.canon_text[k].text += f"\nnote {self.canon_text[k].ident} :: bounded(depth({bound[0]}))."
                self.canon_needs[k] = set(u.needs)
            finally:
                u.needs = saved

        for name in sorted(self.canon_derived):
            derive(name, "canon.encode." + name, name)
        while self.canon_queue:
            key, bn, args, kids, home = self.canon_queue.pop(0)
            derive(key, key, bn, args, kids)
            self.canon_inst_file[home or self.decl_file(bn)].append(key)

    def canon_instance(self, bn, args, kids, home=None) -> str:
        """The name of the encoder of the instance `bn<args>` (section 2.5): one encoder per instantiation that is used. The
        name is `canon.encode.<T>.<argument names>`, where an argument is named by its type and shape (canon_key)."""
        key = "canon.encode." + bn + "." + "_".join(canon_key(a, k) for a, k in zip(args, kids))
        ty = ("arrow", ("adt", bn if bn.startswith("std.") else tname(bn), tuple(args)), ("array", "u8"))
        if key in self.u.defs:
            if self.u.defs[key]["ty"] != ty:
                raise Hole("tr.canon-instance-name-clash")
            return key
        self.u.defs[key] = {"ty": ty, "hole": None, "file": None}
        self.canon_queue.append((key, bn, tuple(args), tuple(kids), home))
        return key

    def canon_enc(self, t, sh, x):
        """The text of the canonical encoding of the value `x` of translated type `t` and shape `sh` (one array(u8) expression)."""
        if isinstance(t, str):
            if t in CANON_PRIM:
                return CANON_PRIM[t].format(x)
            raise Hole(f"spec.canon-row-unstated:{t}")
        if t[0] == "array":
            k = self.tr.fresh("K")
            elem = self.canon_enc(t[1], canon_kids(sh, 1)[0], k)
            # the kernel's map with the encoder given by name (a local function cannot be bounded, so a recursive type's encoder
            # is then a plain cycle of definitions, WG-6877)
            named = re.fullmatch(r"(canon\.encode\.[A-Za-z0-9_.]+)\(" + re.escape(k) + r"\)", elem)
            et = t[1]
            if named is None and isinstance(et, tuple) and et[0] == "adt" and et[1].startswith("std.Tuple"):
                # a tuple element (a map entry) is encoded by a named instance when it holds a declared type, so that a recursive
                # type's encoder is a cycle of definitions, which can carry a depth bound (WG-6877)
                home = self.tuple_home(et)
                if home is not None:
                    inst = self.canon_instance(et[1], et[2], canon_kids(canon_kids(sh, 1)[0], len(et[2])), home)
                    named = re.fullmatch(r"(.+)", inst)
                    elem = f"{inst}({k})"
            parts = f"array.map({named.group(1)}, {x})" if named else f"array.map({x}, {k} => {elem})"
            if sh is not None and sh[0] == "f":
                return f"canon.join({parts})"   # a fixed array `[T; N]`: its elements, with no count
            return f"canon.list({parts})"
        if t[0] == "tvar":
            raise Hole("tr.canon-generic-type")
        if t[0] != "adt":
            raise Hole("tr.canon-type-shape")
        tn, args = t[1], t[2]
        if tn == ID_NAME:
            return f"canon.id({x})"
        bn = base_of(tn)
        if bn is not None:
            if bn in CANON_ROW_ADT:
                return f"{CANON_ROW_ADT[bn]}({x})"
            if self.u.types.get(tn) is None:
                raise Hole(f"tr.canon-type-not-translated:{bn}")
            if args:
                return f"{self.canon_instance(bn, args, canon_kids(sh, len(args)))}({x})"
            if ("canon.encode." + bn) not in self.u.defs:
                raise Hole(f"tr.canon-type-not-translated:{bn}")
            return f"canon.encode.{bn}({x})"
        if tn in CANON_BUILTIN or tn.startswith("std.Tuple"):
            ti = self.u.types.get(tn)
            if ti is None:
                raise Hole(f"tr.canon-builtin-type:{tn}")
            is_struct = len(ti.ctors) == 1 and ti.ctors[0][0] == "Mk"
            return f"case({x}, [{self.canon_arms(ti, tn, args, canon_kids(sh, len(args)), is_struct)}])"
        raise Hole(f"tr.canon-builtin-type:{tn}")

    def canon_field_sh(self, ti, tn, ci, args, kids):
        """The shapes of the fields of constructor `ci` of `ti` at the arguments `kids` of an instance. A declared type has its
        shapes (canon_sh); a built-in type has none, so its own rule gives them (Option, Result, Map, Set, tuples)."""
        if ti.field_sh is not None:
            mp = dict(zip(ti.params, kids))
            return [subst_sh(s, mp) for s in ti.field_sh[ci]]
        nfields = len(ti.ctors[ci][1])
        if tn == "eid.Option":
            return [kids[0]] if nfields else []
        if tn == "eid.Result":
            return [kids[ci]]
        if tn == "std.Map":
            return [_canon_children([_canon_children([kids[0], kids[1]])])]
        if tn == "std.Set":
            return [_canon_children([kids[0]])]
        return (list(kids) + [None] * nfields)[:nfields]

    def tuple_home(self, et):
        """The file for the encoder instance of a tuple type: that of the first declared type among its arguments."""
        for a in et[2]:
            if isinstance(a, tuple) and a[0] == "adt":
                b = base_of(a[1])
                if b is not None and b in CANON_DEPTH:
                    return self.decl_file(b)
        return None

    def canon_arms(self, ti, tn, args, kids, is_struct):
        """The alternatives of `case`: one per constructor, in declaration order. An enum writes its index first (section 3)."""
        arms = []
        for ci, (cn, _) in enumerate(ti.ctors):
            fts = ti.fields_of(ci, args)
            fsh = self.canon_field_sh(ti, tn, ci, args, kids)
            names = [self.tr.fresh("C") for _ in fts]
            parts = [] if is_struct else [f"canon.varint({ci})"]
            parts += [self.canon_enc(ft, s, nm) for nm, (_, ft), s in zip(names, fts, fsh)]
            arms.append(f"{cn}({', '.join(names)}) => canon.join([{', '.join(parts)}])")
        return ", ".join(arms)

    def canon_def(self, key, name, args=(), kids=()):
        """The definition `key` of the encoder of the declared type `name` (at the arguments `args` of an instance): the derived
        encoder, or one hole with its reason."""
        ident = rel_atom(key)
        ty = self.u.defs[key]["ty"]
        why = self.canon_pre.get(name)
        if why is None:
            try:
                tn0 = name if name.startswith("std.") else tname(name)
                ti = self.u.types[tn0]
                if not ti.ctors:
                    # an enum with no variant has no value (an uninhabited payload enum, e.g. a query-only namespace), so its
                    # encoder is never applied and encodes nothing (total, WG-6877)
                    body = 'canon.join([])'
                    return make_def(self.tr, ident, ty, [(("call", key, [("var", "X")]), nf.parse_term(body))])
                is_struct = len(ti.ctors) == 1 and ti.ctors[0][0] == "Mk"
                body = f"case(X, [{self.canon_arms(ti, tn0, args, kids, is_struct)}])"
                return make_def(self.tr, ident, ty, [(("call", key, [("var", "X")]), nf.parse_term(body))])
            except Hole as h:
                why = h.reason
        if ty is None:
            return untyped_def(ident, why)
        return DefText(ident, ty, f"def {ident} :: {tyt(ty)}.\n" + hole_clause(ident, ty, why), why)

    # --- pass 1: types, limits, signatures -----------------------------------------------------
    def pass1(self):
        sp, u = self.spec, self.u
        census = {i.split(":", 1)[1] for i in sp.defs if i.startswith("type:")}
        # types declared in the Rust text of another type section, with no section of their own
        self.inline: dict[str, tuple] = {}   # name -> (rel, line, rust text)
        for rel in sorted(sp.files):
            lines = sp.files[rel]
            k = 0
            while k < len(lines):
                if lines[k].strip().startswith("```rust"):
                    e = k + 1
                    while e < len(lines) and not lines[e].strip().startswith("```"):
                        e += 1
                    text = chr(10).join(lines[k + 1:e])
                    for mt in re.finditer(r"(?m)^\s*(?:pub(?:\([^)]*\))?\s+)?(?:struct|enum)\s+([A-Z][A-Za-z0-9_]*)", text):
                        nm = mt.group(1)
                        if nm not in census and nm not in self.inline:
                            self.inline[nm] = (rel, k + 1 + text[:mt.start()].count(chr(10)) + 1, text)
                    k = e
                k += 1
        census |= set(self.inline)
        INLINE_NAMES.update(self.inline)
        for rel in sorted(sp.files):
            lines = sp.files[rel]
            fl = fence_flags(lines)
            for k, raw_l in enumerate(lines):
                mt = re.match(r"^pub type ([A-Z][A-Za-z0-9_]*)\s*=\s*([^;]+);", raw_l)
                if mt and fl[k] and mt.group(1) not in ALIASES:
                    ALIASES[mt.group(1)] = mt.group(2).strip()
        self.census = census
        raw: dict[str, tuple] = {}
        for nm in sorted(self.inline):
            try:
                raw[nm] = rust_decl(self.inline[nm][2], nm, census)
            except Hole as h:
                self.type_holes[nm] = h.reason
        for ident in sorted(i for i in sp.defs if i.startswith("type:")):
            d = sp.defs[ident][0]
            name = ident.split(":", 1)[1]
            if name == "Id":
                raw[name] = ([], [("Mk", [("hi", "u64"), ("lo", "u64")])])
                continue
            if "Withdrawn" in d.fields:
                continue   # a withdrawn type is not a type of the specification (its section says which type supersedes it)
            if name in ALIASES:
                continue   # `pub type Name = T;` is the name of T, resolved where it is used
            try:
                if not re.fullmatch(r"[A-Z][A-Za-z0-9_]*", name):
                    raise Hole("tr.type-name-shape")
                raw[name] = rust_decl("\n".join(d.rust), name, census)
            except Hole as h:
                self.type_holes[name] = h.reason
        kept = dict(raw)
        self.type_deps = {}   # type name -> the type names its fields use (diagnostics of roots-check)
        for name in kept:
            rs: set = set()
            for _, fs in kept[name][1]:
                for _, t in fs:
                    ty_refs(t, rs)
            self.type_deps[name] = sorted({base_of(r) for r in rs if base_of(r) is not None})
        changed = True
        while changed:
            changed = False
            for name in sorted(kept):
                refs: set = set()
                for _, fs in kept[name][1]:
                    for _, t in fs:
                        ty_refs(t, refs)
                bad = arity_mismatch(kept[name][1], kept)
                if bad:
                    self.type_holes[name] = f"spec.type-arity:{bad}"
                    del kept[name]
                    changed = True
                    continue
                for r in sorted(refs):
                    if base_of(r) is not None and base_of(r) not in kept:
                        self.type_holes[name] = f"tr.type-dependency-not-translated:{base_of(r)}"
                        del kept[name]
                        changed = True
                        break
        for name in sorted(self.type_holes):
            r, seen = self.type_holes[name], {name}
            while r.startswith("tr.type-dependency-not-translated:"):
                nxt = r.split(":", 1)[1]
                if nxt in seen or nxt not in self.type_holes:
                    break
                seen.add(nxt)
                r = self.type_holes[nxt]
            u.type_root[name] = r
        for name in sorted(kept):
            params, ctors = kept[name]
            self.type_decl[name] = (params, ctors)
            ti = TypeInfo(tname(name), params, ctors)
            ti.field_sh = DECL_SHAPES.get(name)
            u.add_type(ti, name)
        # limits
        for rel in sorted(sp.files):
            lines = sp.files[rel]
            fl = fence_flags(lines)
            for k, raw_l in enumerate(lines):
                if fl[k] or raw_l.strip() != "**Limits table.**":
                    continue
                t = nf.table_after(lines, k)
                if not t:
                    continue
                _, header, rows = t
                for rk, c in rows:
                    if len(c) != 4:
                        continue
                    name = nf.unquote(c[0])
                    if name in self.limit_vals:
                        self.dups.append(("limit", name, rel))
                        continue
                    try:
                        term = nf.parse_term(nf.unquote(c[1]))
                        if term[0] == "num":
                            n = int(term[1], 16) if term[1].startswith("0x") else term[1]
                            if re.fullmatch(r"[0-9]+\.[0-9]+(?:[eE][-+]?[0-9]+)?|[0-9]+[eE][-+]?[0-9]+", str(n)):
                                self.limit_vals[name] = ("f64", f"lit(f64({f64_bits(str(n))}))", None)
                                u.limits[name] = "f64"
                            else:
                                self.limit_vals[name] = ("int", f"lit(int({int(n)}))", None)
                                u.limits[name] = "int"
                        elif term[0] == "-" and len(term) == 2 and term[1][0] == "num" and re.fullmatch(r"[0-9]+", term[1][1]):
                            self.limit_vals[name] = ("int", f"lit(int(-{term[1][1]}))", None)
                            u.limits[name] = "int"
                        else:
                            self.limit_vals[name] = (None, None, "tr.limit-value-not-a-number")
                    except nf.FormError:
                        self.limit_vals[name] = (None, None, "spec.limit-value-not-a-term")
        # signatures of block definitions
        for rel in sorted(sp.files):
            lines = sp.files[rel]
            for name, text, fk in nf.blocks(lines, 0, len(lines)):
                try:
                    clauses = nf.parse_clauses(text)
                except nf.FormError:
                    continue
                for t in clauses:
                    if t[0] == "def" and t[1][0] == "::" and t[1][1][0] in ("atom", "call"):
                        dn = t[1][1][1]
                        if dn in u.defs:
                            self.dups.append(("def", dn, rel))
                            continue
                        try:
                            ty = self.tr.ty_of_term(t[1][2])
                            u.defs[dn] = {"ty": ty, "hole": None, "file": rel}
                        except Hole as h:
                            u.defs[dn] = {"ty": None, "hole": h.reason, "file": rel}
        self.register_entities()
        self.register_canon()

    def register_entities(self):
        """The `entity` clauses of the noema blocks (WG-6827): resolve them and register every derived member's name and
        signature in `u.defs`, so that the blocks and criteria that call them type-check.  A hand-written definition of a
        derived name is a duplicate (the front end refuses it unless the clause lists the member in `except`)."""
        sp, u = self.spec, self.u
        decls, self.ent_bad = [], {}
        for rel in sorted(sp.files):
            lines = sp.files[rel]
            for name, text, fk in nf.blocks(lines, 0, len(lines)):
                try:
                    cl = nf.parse_clauses(text)
                except nf.FormError:
                    continue
                for t in cl:
                    if t[0] == "entity":
                        try:
                            decls.append((nf.parse_entity(t), rel, fk))
                        except nf.FormError as x:
                            self.ent_bad[(rel, fk, name)] = "spec.entity-clause:" + str(x)
        self.ents, self.ent_errs = ent_build(decls, u, self.tr)
        for w, e in self.ents.items():
            for n, ty in e.members:
                old = u.defs.get(n)
                if old is not None and old.get("file", "").startswith("entity:") is False and old.get("file") is not None:
                    self.dups.append(("def", n, old["file"]))
                u.defs[n] = {"ty": ty, "hole": None, "file": "entity:" + w}

    # --- pass 2: one file -------------------------------------------------------------------
    def type_text(self, name):
        params, ctors = self.type_decl[name]
        head = tname(name) + (f"({', '.join(params)})" if params else "")
        cs = []
        for cn, fs in ctors:
            fields = ", ".join((f"{fn_}: {tyt(t)}" if fn_ else tyt(t)) for fn_, t in fs)
            cs.append(f"{cn}({fields})")
        # every declared type has structural equality and order (std.eq.*, std.cmp.*): `==` and map keys use them
        return f"type {head} :: {' | '.join(cs)}." if cs else f"type {head} :: ."

    def derive_text(self, name):
        return f"derive {tname(name)} :: [eq, cmp]."

    def file(self, rel):
        sp, u, tr = self.spec, self.u, self.tr
        lines = sp.files[rel]
        u.needs = set()
        decls = []          # (order key, text)
        holes: list = []    # (kind, ident, reason)
        counts = Counter()
        provides: set = set()
        notes: list = []
        claims: list = []
        ndefs = 0

        def add_def(dt: DefText, kind: str, key):
            nonlocal ndefs
            decls.append((key, dt.text))
            ndefs += 1
            counts[f"defs.{kind}"] += 1
            if dt.hole:
                holes.append(("def", dt.ident, dt.hole))

        ds = sp.by_file.get(rel, [])
        # types declared inline in another section's Rust text
        for nm in sorted(self.inline):
            irel, iline, _ = self.inline[nm]
            if irel != rel:
                continue
            counts["sections.type_inline"] += 1
            if nm in self.type_decl:
                decls.append(((0, iline, 1), self.type_text(nm)))
                decls.append(((0, 10**9, iline), self.derive_text(nm)))
                provides.add("type:" + nm)
                counts["types.emitted"] += 1
                if nm in self.canon_derived:
                    add_def(self.canon_text[nm], "canon", (0, 10**9 + 1, iline))
                    u.needs |= self.canon_needs.get(nm, set())
                    provides.add("def:canon.encode." + nm)
            else:
                holes.append(("type", "type:" + nm, self.type_holes.get(nm, "tr.type-unknown")))
        # types
        for d in ds:
            if d.ident.startswith("type:"):
                counts["sections.type"] += 1
                name = d.ident.split(":", 1)[1]
                if name in self.type_decl:
                    decls.append(((0, d.line), self.type_text(name)))
                    decls.append(((0, 10**9, d.line), self.derive_text(name)))
                    provides.add("type:" + name)
                    counts["types.emitted"] += 1
                    if name in self.canon_derived:
                        add_def(self.canon_text[name], "canon", (0, 10**9 + 1, d.line))
                        u.needs |= self.canon_needs.get(name, set())
                        provides.add("def:canon.encode." + name)
                else:
                    holes.append(("type", d.ident, self.type_holes.get(name, "tr.type-unknown")))
        # instances of generic types whose encoder this file holds (section 2.5)
        for i, key in enumerate(self.canon_inst_file.get(rel, [])):
            add_def(self.canon_text[key], "canon", (0, 10**9 + 2, i))
            u.needs |= self.canon_needs.get(key, set())
            provides.add("def:" + key)
        # limits
        fl = fence_flags(lines)
        for k, raw_l in enumerate(lines):
            if fl[k] or raw_l.strip() != "**Limits table.**":
                continue
            t = nf.table_after(lines, k)
            if not t:
                continue
            for rk, c in t[2]:
                if len(c) != 4:
                    continue
                name = nf.unquote(c[0])
                ty, val, why = self.limit_vals.get(name, (None, None, "tr.limit-unknown"))
                if (name, rel) in [(x[1], x[2]) for x in self.dups if x[0] == "limit"]:
                    continue
                counts["sections.limit"] += 1
                ident = rel_atom(name)
                if ty:
                    add_def(DefText(ident, ty, f"def {ident} :: {ty}.\n{ident} :=\n    {val}."), "limit", (1, rk))
                else:
                    add_def(untyped_def(ident, why), "limit", (1, rk))
                provides.add("limit:" + name)
        # noema blocks
        for name, text, fk in nf.blocks(lines, 0, len(lines)):
            if not name:
                continue
            counts["sections.block"] += 1
            try:
                clauses = nf.parse_clauses(text)
            except nf.FormError as e:
                holes.append(("block", name, "spec.block-not-a-term"))
                continue
            if nf.negation_problems(text):   # `\+ A and B` reads as `\+ (A and B)`: refuse it rather than guess the intent
                holes.append(("block", name, "spec.bare-negation"))
                continue
            sigs, eqs = {}, defaultdict(list)
            order = []
            ent_here = []
            for (brel, bfk, bname), why in self.ent_bad.items():
                if brel == rel and bfk == fk:
                    holes.append(("entity", bname, why))
            for t in clauses:
                if t[0] == "def" and t[1][0] == "::":
                    dn = t[1][1][1]
                    sigs[dn] = t
                    order.append(dn)
                elif t[0] == ":=":
                    h = t[1]
                    if h[0] in ("call", "atom"):
                        eqs[h[1]].append((h, t[2]))
                elif t[0] == "entity":
                    ent_here.append(t[1][1][1])
                elif t[0] == "note":
                    self.entity_note(t, rel, fk, notes, holes, provides)
                else:
                    holes.append(("block", name, "tr.block-declarator-or-claim"))
            for dn in order:
                if (("def", dn, rel) in self.dups) or u.defs.get(dn, {}).get("file") != rel:
                    holes.append(("def", rel_atom(dn), "spec.duplicate-definition-name"))
                    continue
                info = u.defs[dn]
                ident = rel_atom(dn)
                provides.add("def:" + dn)
                if info["ty"] is None:
                    add_def(untyped_def(ident, info["hole"]), "block", (2, fk))
                elif dn not in eqs:
                    ps, ret = arrows(info["ty"])
                    add_def(DefText(ident, info["ty"], f"def {ident} :: {tyt(info['ty'])}.\n" + hole_clause(ident, info["ty"], "spec.signature-without-equation"), "spec.signature-without-equation"), "block", (2, fk))
                else:
                    add_def(make_def(tr, ident, info["ty"], eqs[dn]), "block", (2, fk))
            for dn in eqs:
                if dn not in sigs:
                    holes.append(("def", rel_atom(dn), "spec.equation-without-signature"))
            for w in ent_here:
                self.entity_clause(w, rel, fk, add_def, holes, counts, provides)
        # decision tables
        for d in ds:
            if d.ident.split(":", 1)[0] in ("cmd", "qry"):
                self.decision(rel, lines, d, add_def, holes, counts, provides, notes)
        # text tables
        for k, raw_l in enumerate(lines):
            if fl[k]:
                continue
            m = nf.TEXT_MARK.match(raw_l.strip())
            if m:
                counts["sections.text_table"] += 1
                self.text_table(lines, k, m.group(1), add_def)
                provides.add("def:" + m.group(1))
        # claims
        for d in ds:
            if d.ident in sp.claims and d.ident.split("-")[0] in ("AC", "INV"):
                counts["sections." + d.ident.split("-")[0]] += 1
                ctext, extra, why, form = self.criterion(d, lines, sp.claims[d.ident])
                counts["sections.claim_" + form] += 1
                claims.append((d.line, ctext))
                for k, x in enumerate(extra):
                    decls.append(((3, d.line, k), x))
                    ndefs += 1
                if why:
                    holes.append(("claim", d.ident, why))
                provides.add("claim:" + d.ident)
            elif d.ident.startswith("TEST-"):
                counts["sections.TEST"] += 1
                vs = sp.test_verifies.get(d.ident, [])
                vs = [v for v in vs if v in sp.claims]
                if vs:
                    notes.append((d.line, f"note {d.ident} :: verifies([{', '.join(vs)}])."))
                    provides.add("verifies:" + d.ident)
                    counts["notes.verifies"] += 1
                else:
                    holes.append(("test", d.ident, "spec.test-verifies-no-claim"))
            elif d.ident.startswith("REQ-"):
                counts["sections.REQ"] += 1
        decls.sort(key=lambda x: x[0])
        claims.sort()
        notes.sort(key=lambda x: (x[0], x[1]))
        body = [t for _, t in decls] + [t for _, t in claims] + [t for _, t in notes]
        text = None
        if body:
            text = "module eid.impl.\n\n" + "\n\n".join(body) + "\n"
        needs = set(u.needs)
        for mt in re.finditer(r"type:([A-Za-z0-9_]+)|[$]'([A-Z][A-Za-z0-9_]*)'", chr(10).join(body)):
            needs.add("type:" + (mt.group(1) or mt.group(2)))
        needs -= provides
        return {"text": text, "holes": holes, "counts": dict(counts), "provides": sorted(provides),
                "needs": sorted(needs), "defs": ndefs}

    def entity_clause(self, w, rel, fk, add_def, holes, counts, provides):
        """One `entity` clause as a Tier 1 declaration; its derived members are provided by this file."""
        u = self.u
        if w in self.ent_errs or w not in self.ents:
            holes.append(("entity", rel_atom(w), self.ent_errs.get(w, "spec.entity-unresolved")))
            return
        e = self.ents[w]
        if e.rel != rel or e.fk != fk:
            return
        try:
            text = ent_clause_text(e, self.tr)
        except (EntErr, Hole) as x:
            holes.append(("entity", rel_atom(w), x.reason))
            return
        counts["sections.entity"] += 1
        dt = DefText(rel_atom(w), None, text)
        add_def(dt, "entity", (2, fk))
        provides.add("entity:" + w)
        for n, _ in e.members:
            provides.add("def:" + n)
        hd = e.decl["home"]
        for h in [hd] + e.decl["homes"]:
            if h["kind"] == "via":
                u.needs.add("def:" + h["resolver"])
                if h["keys"]:
                    u.needs.add("def:" + h["keys"])
            elif h["parent"][0] == "atom" and h["parent"][1] in self.ents:
                u.needs.add("def:" + h["parent"][1] + ".lookup")
        if e.decl["unique"] not in (None, "root"):
            u.needs.add("def:" + e.decl["unique"] + ".lookup")

    def entity_note(self, t, rel, fk, notes, holes, provides):
        """`note unique(W) :: satisfies(["INV-X-001"])` / `note unique(W) :: doc("text")`: a link note on the claim an entity states."""
        sp, u = self.spec, self.u
        try:
            tgt, schema = t[1][1], t[1][2]
            if tgt[0] == "atom":
                # `note f :: bounded(depth(N)).`: the recursion of the definition `f` stays within `N` nested calls (WG-6877,
                # Noema `docs/design/app-runtime.md` 7.1); N is 1 to 512 and the paragraph above the block says what bounds it
                ok = (schema[0] == "call" and schema[1] == "bounded" and len(schema[2]) == 1 and schema[2][0][0] == "call"
                      and schema[2][0][1] == "depth" and len(schema[2][0][2]) == 1 and schema[2][0][2][0][0] == "num")
                if not ok or tgt[1] not in u.defs:
                    raise Hole("spec.note-target-not-a-definition" if ok else "spec.note-schema")
                n = int(schema[2][0][2][0][1])
                if not 1 <= n <= 512:
                    raise Hole("spec.bounded-depth-out-of-range")
                notes.append((fk + 1, f"note {rel_atom(tgt[1])} :: bounded(depth({n}))."))
                return
            if t[1][0] != "::" or tgt[0] != "call" or tgt[1] not in ("unique", "distinct") or len(tgt[2]) != 1 or tgt[2][0][0] != "atom":
                raise Hole("spec.entity-note-target")
            w = tgt[2][0][1]
            e = self.ents.get(w)
            if e is None or (tgt[1] == "unique" and e.decl["unique"] is None) or (tgt[1] == "distinct" and not e.decl["distinct"]):
                raise Hole(f"spec.entity-note-without-claim:{w}")
            claim = rel_atom(f"{w}#{tgt[1]}")
            if schema[0] == "call" and schema[1] == "satisfies" and len(schema[2]) == 1 and schema[2][0][0] == "list":
                ids = []
                for x in schema[2][0][1]:
                    if x[0] != "str" or x[1][1:-1] not in sp.defs:
                        raise Hole("spec.entity-note-unknown-id")
                    ids.append(x[1][1:-1])
                    u.needs.add("claim:" + x[1][1:-1])
                text = f"note {claim} :: satisfies([{', '.join(ids)}])."
            elif schema[0] == "call" and schema[1] == "doc" and len(schema[2]) == 1 and schema[2][0][0] == "str":
                text = f"note {claim} :: doc({str_lit_text(schema[2][0][1])})."
            else:
                raise Hole("spec.entity-note-schema")
            notes.append((fk + 1, text))
        except Hole as h:
            holes.append(("entity", "note", h.reason))

    # --- the formal and test forms of a criterion (ADR-1171, mechanical-forms section 10) ------------
    def criterion(self, d, lines, kind):
        """`(claim text, extra definition texts, hole reason or None, form)` of one AC or INV; `form` is formal, test, question or prose."""
        first, end = nf.section_of(lines, d.line - 1)
        found = nf.criterion_blocks(lines, first, end)
        method = nf.method_of(d)
        if not found:
            q = any(d.fields.get(k, "").lstrip().startswith("?") for k in ("Formal", "Test"))
            why = "spec.criterion-formal-question" if q else f"spec.criterion-is-prose:{kind}"
            return f"property {d.ident} :: holds(hole(bool, \"{slug_reason(why)}\")).", [], why, "question" if q else "prose"
        info, text, _ = found[0]
        try:
            if len(found) != 1:
                raise Hole("spec.formal-block-invalid:more-than-one-block")
            if nf.form_of_method(method) != info:
                raise Hole(f"spec.formal-block-invalid:{info}-block-for-{method or 'no-verification'}")
            if info == "formal":
                return self.formal_claim(d, text) + (info,)
            return self.test_claim(d, text, method) + (info,)
        except nf.FormError as e:
            why = "spec.formal-block-invalid:" + slug_reason(str(e))
        except Hole as h:
            why = h.reason
        return f"property {d.ident} :: holds(hole(bool, \"{slug_reason(why)}\")).", [], why, info

    def stmt(self, t, env):
        """A statement of a `formal` block as Tier 1 text: all, imp, and, holds, obsEq."""
        tr = self.tr
        if t[0] == "call" and t[1] == "all" and nf.is_refinement(t[2][1]):
            # a bounded domain (WG-6982): all(X, R, S) is all(X, base(R), holds(guard(R, X)) => S); the runner samples inside R
            n = [0]
            def fresh():
                n[0] += 1
                return f"{t[2][0][1]}_{n[0]}"
            g = nf.refinement_guard(t[2][1], t[2][0], fresh)
            body = ("=>", ("call", "holds", [g]), t[2][2]) if g is not None else t[2][2]
            return self.stmt(("call", "all", [t[2][0], nf.refinement_base(t[2][1]), body]), env)
        if t[0] == "call" and t[1] == "all":
            v = t[2][0][1]
            ty = tr.ty_of_term(t[2][1])
            e2 = dict(env)
            e2[v] = ty
            return f"all({v}, {tyt(ty)}, {self.stmt(t[2][2], e2)})"
        if t[0] == "=>":
            return f"imp({self.stmt(t[1], env)}, {self.stmt(t[2], env)})"
        if t[0] == "&":
            return f"and({self.stmt(t[1], env)}, {self.stmt(t[2], env)})"
        if t[0] == "call" and t[1] == "holds":
            return f"holds({tr.expect(tr.tr(t[2][0], env, 'bool'), 'bool')})"
        if t[0] == "~~":
            a, ta = tr.tr(t[1], env, None)
            b, tb = tr.tr(t[2], env, ta)
            return f"obsEq({a}, {tr.coerce(b, tb, ta)})"
        raise Hole("spec.statement-form")

    def evidence_row(self, d, cj, ev):
        """The canonical row text of one conjunct's evidence; a generator must exist and have the quantified type."""
        u, tr = self.u, self.tr
        key = d.ident
        if ev[0] == "call" and ev[1] == "sampled" and ev[2] and ev[2][0][0] == "num":
            # sampled(N) (WG-6982): the runner draws N cases from the domains of the quantifiers, named in the row
            if len(ev[2]) == 2:
                key = str_lit_text(ev[2][1][1])[1:-1]
            doms = []
            st = cj
            while st[0] == "call" and st[1] == "all":
                doms.append(f"{st[2][0][1]}: {nf.domain_text(st[2][1])}")
                st = st[2][2]
            return f'sampled({ev[2][0][1]}, "{key}", domain([{", ".join(doms)}]))'
        if ev[0] == "atom" and ev[1] in ("exhaustive", "universal"):
            doms, st = [], cj
            while st[0] == "call" and st[1] == "all":
                doms.append((st[2][0][1], st[2][1]))
                st = st[2][2]
            if any(nf.is_refinement(r) for _, r in doms):
                return f'{ev[1]}(domain([{", ".join(f"{v}: {nf.domain_text(r)}" for v, r in doms)}]))'
        if ev[0] == "call" and ev[1] in ("sampled", "timed", "sampled_share", "sampled_each"):
            g = ev[2][0]
            gen = g[1]
            gd = u.defs.get(gen)
            if gd is None:
                raise Hole(f"spec.unknown-function:{gen}")
            if gd["ty"] is None:
                raise Hole(f"tr.uses-untyped-definition:{gen}")
            ps, ret = arrows(gd["ty"])
            fixed = g[2] if g[0] == "call" else []
            if ev[1] == "sampled_each":
                # ADR-1176: the generator of a stratum K has the type u64 -> u64 -> ..Args -> Stratum -> T, T the type of the inner quantifier
                oa = nf.outer_all(cj)
                inner = nf.outer_all(oa[2])
                want_ps, want_ret = ["u64", "u64"], tr.ty_of_term(inner[1])
                if len(ps) != 3 + len(fixed) or ps[:2] != want_ps or ps[2 + len(fixed)] != tr.ty_of_term(oa[1]):
                    raise Hole(f"spec.generator-type-mismatch:{gen}")
                ps = ps[:2 + len(fixed)]
                ret_ok = ret == want_ret
            else:
                ret_ok = ret == tr.ty_of_term(nf.outer_all(cj)[1])
            if ps[:2] != ["u64", "u64"] or len(ps) != 2 + len(fixed) or not ret_ok:
                raise Hole(f"spec.generator-type-mismatch:{gen}")
            for a_, p_ in zip(fixed, ps[2:]):
                x_, t_ = tr.tr(a_, {}, p_)
                tr.coerce(x_, t_, p_)
            u.needs.add("def:" + gen)
            if ev[1] in ("sampled", "sampled_share", "sampled_each"):
                kpos = 3 if ev[1] == "sampled_share" else 2
                if len(ev[2]) == kpos + 1:
                    key = str_lit_text(ev[2][kpos][1])[1:-1]
                share = f", {ev[2][2][1]}" if ev[1] == "sampled_share" else ""
                return f'{ev[1]}({show_term(g)}, {ev[2][1][1]}{share}, "{key}")'
        return show_term(ev)

    def formal_claim(self, d, text):
        c = nf.parse_formal(text)
        probs = nf.negation_problems(text) + nf.statement_problems(c["statement"])
        pairs = nf.evidence_pairs(c["statement"], c["evidence"])
        for cj, ev in pairs:
            probs += nf.evidence_problems(ev, cj)
        if probs:
            raise Hole("spec.formal-block-invalid:" + slug_reason(probs[0]))
        stmt = self.stmt(c["statement"], {})
        rows = [self.evidence_row(d, cj, ev) for cj, ev in pairs]
        row = rows[0] if len(rows) == 1 else "[" + ", ".join(rows) + "]"
        atom = crit_atom(d.ident)
        extra = [f"def $evidence.{atom} :: str.\n$evidence.{atom} :=\n    lit(str({row_lit(row)}))."]
        if PROMOTE_CONCRETE and len(pairs) == 1 and pairs[0][1][0] == "atom" and pairs[0][1][1] == "concrete":
            return (f"contract {d.ident} :: {stmt}.\nevidence({d.ident}, decide(1000000)).", extra, None)
        return f"property {d.ident} :: {stmt}.", extra, None

    def test_claim(self, d, text, method):
        kind, c = nf.parse_test(text)
        if nf.negation_problems(text):
            raise Hole("spec.formal-block-invalid:bare-negation")
        if kind != method.replace("-", "_") and kind not in nf.EXTRA_KINDS.get(method, ()):
            raise Hole(f"spec.formal-block-invalid:kind-{kind}-for-{method}")
        req, opt = nf.TEST_FORMS[kind]
        row = f"{kind}(" + ", ".join(f"{k}: {show_term(c[k])}" for k in req + opt if k in c) + ")"
        atom = crit_atom(d.ident)
        extra = [f"def $test.{atom} :: bool.\n$test.{atom} :=\n    hole(bool, \"test.run:{kind.replace('_', '-')}\").",
                 f"def $test.{atom}.row :: str.\n$test.{atom}.row :=\n    lit(str({row_lit(row)}))."]
        return f"property {d.ident} :: holds(ref($test.{atom})).", extra, None

    # --- decision tables ---------------------------------------------------------------------
    def decision(self, rel, lines, d, add_def, holes, counts, provides, notes):
        sp, u, tr = self.spec, self.u, self.tr
        first, end = nf.section_of(lines, d.line - 1)
        fl = fence_flags(lines)
        dt = None
        er = None
        for k in range(first, end):
            if fl[k]:
                continue
            s = lines[k].strip()
            if s == "**Decision table.**" and dt is None:
                dt = nf.table_after(lines, k)
            elif s == "**Effect-result table.**" and er is None:
                er = nf.table_after(lines, k)
        if dt is None:
            return
        kind = d.ident.split(":", 1)[0]
        counts[f"sections.{kind}"] += 1
        main = d.ident
        base = d.ident.replace(":", ".", 1)
        rows = []
        for rk, c in dt[2]:
            if len(c) != 4:
                continue
            try:
                rows.append((c[0], nf.parse_term(nf.unquote(c[1])), nf.parse_term(nf.unquote(c[2])), c[3], rk))
            except nf.FormError:
                continue
        counts["rows"] += len(rows)
        # a command's field is `Payload`, a query's `Parameters` (mechanical-forms section 3.2)
        payload = split_payload(d.fields.get("Payload") or d.fields.get("Parameters") or "", sp.defs)
        vtys: dict = {}   # variable -> (Ty or None, reason)
        order: list = []

        def field_ty(tx):
            try:
                ty = rust_ty(tx, {}, self.census)
                refs = ty_refs(ty, set())
                for r in sorted(refs):
                    if base_of(r) is not None and r not in u.types:
                        raise Hole(u.type_root.get(base_of(r), f"tr.type-not-translated:{base_of(r)}"))
                return (ty, None)
            except Hole as h:
                return (None, h.reason)

        payload_reason = None
        default_reason = None
        if isinstance(payload, tuple):
            # a single named struct type: its fields are the payload fields
            tname = payload[1]
            payload = []
            vtys[nf.PAYLOAD_VAR] = field_ty(tname)
            info = u.types.get(tname_of(tname))
            if info is None:
                payload_reason = "spec.payload-record-not-stated"
                default_reason = u.type_root.get(tname, f"tr.type-not-translated:{tname}")
            elif len(info.ctors) != 1 or info.params:
                payload_reason = "spec.payload-record-not-stated"
            else:
                for fname, fty in info.ctors[0][1]:
                    if fname is None:
                        continue
                    v = field_var(fname)
                    order.append(v)
                    vtys[v] = (fty, None)
        elif payload is None:
            payload_reason = "spec.payload-record-not-stated"
            payload = []
        for fname, tx in payload:
            v = field_var(fname)
            order.append(v)
            if tx is None:
                vtys[v] = (None, "spec.payload-field-type-unstated")
                continue
            vtys[v] = field_ty(tx)
        # the declared context of every decision table (mechanical-forms section 3.2)
        for cv, ctx_tx in CONTEXT.items():
            if cv not in vtys:
                vtys[cv] = field_ty(ctx_tx)
        result_ty, result_why = None, None
        value_ty = None
        if kind == "cmd":
            try:
                result_ty = cmd_out_ty(tr)   # the next state and the effects of an `ok` row (WG-6739)
            except Hole as h:
                result_why = h.reason
            value_ty = self.cmd_value_type(d)
        else:
            rt = re.search(r"`([^`]+)`", d.fields.get("Result", ""))
            if rt is None:
                result_why = "spec.result-type-unstated"
            else:
                try:
                    result_ty = rust_ty(rt.group(1), {}, self.census)
                    for r in sorted(ty_refs(result_ty, set())):
                        if base_of(r) is not None and r not in u.types:
                            raise Hole(u.type_root.get(base_of(r), f"tr.type-not-translated:{base_of(r)}"))
                except Hole as h:
                    result_ty, result_why = None, h.reason

        def var_list(vs):
            return sorted(vs, key=lambda v: (order.index(v) if v in order else 1000, v))

        def vty(v):
            if v in vtys:
                return vtys[v]
            return (None, default_reason or f"spec.free-variable-undeclared:{v}")

        def typed_def(ident, vs, ret, term, clause_ret=None, build=None):
            bad = [v for v in vs if vty(v)[0] is None]
            if bad:
                add_def(untyped_def(ident, vty(bad[0])[1]), kind + "_row", (3, d.line))
                return None
            ty = mk_arrow([vty(v)[0] for v in vs], ret)
            head = ident + (f"({', '.join(vs)})" if vs else "")
            env = {v: vty(v)[0] for v in vs}
            try:
                x, tx = build(env) if build else tr.tr(term, env, ret)
                x = tr.coerce(x, tx, ret)
                txt = f"def {ident} :: {tyt(ty)}.\n{head} :=\n    {x}."
                add_def(DefText(ident, ty, txt), kind + "_row", (3, d.line, int(0)))
            except Hole as h:
                txt = f"def {ident} :: {tyt(ty)}.\n" + hole_clause(ident, ty, h.reason)
                add_def(DefText(ident, ty, txt, h.reason), kind + "_row", (3, d.line))
            return ty

        # per-row definitions
        out_texts = []
        allvars: list = []
        for n, when, out, ref, rk in rows:
            for v in free_vars(when):
                if v not in allvars:
                    allvars.append(v)
            if out[0] == "call" and out[1] == "ok" and kind == "qry":
                for v in free_vars(out):
                    if v not in allvars:
                        allvars.append(v)
            if out[0] == "call" and out[1] == "pass":
                for v in free_vars(out):
                    if v not in allvars:
                        allvars.append(v)
            if kind == "cmd" and cmd_ok_shape(out):
                for v in free_vars(("call", "ok", [out[2][0], out[2][2]])):
                    if v not in allvars:
                        allvars.append(v)
        allvars = var_list(allvars)
        main_bad = [v for v in allvars if vty(v)[0] is None]
        main_ret = None
        if result_ty is not None:
            main_ret = ("adt", "eid.Result", (result_ty, "str"))
        reason_main = None
        if main_bad:
            reason_main = vty(main_bad[0])[1]
        elif result_ty is None:
            reason_main = result_why
        if payload_reason and not reason_main and not payload:
            pass
        chain = []
        row_refs = []
        res_chain = []   # the receipt function `cmd:<id>.result` (WG-6982): the same rows, with the row's Result value in `Ok`
        for idx, (n, when, out, ref, rk) in enumerate(rows):
            wv = var_list(free_vars(when))
            cond = None
            if when == ("atom", "true"):
                cond = "lit(bool(true))"
            else:
                wid = rel_atom(f"{base}.when.{n}")
                wt = typed_def(wid, wv, "bool", when)
                provides.add("def:" + f"{base}.when.{n}")
                cond = (f"app(ref({wid}), {', '.join(wv)})" if wv else f"ref({wid})") if wt is not None else None
            # outcome
            otxt = None
            if reason_main is None:
                R = ("adt", "eid.Result", (result_ty, "str"))
                if out[0] == ":" and out[1] == ("atom", "err"):
                    code = out[2][1]
                    otxt = f"con(eid.Result, [{tyt(result_ty)}, str], 'Err', [lit(str(\"{code}\"))])"
                elif out[0] == "call" and out[1] == "pass" and len(out[2]) == 1:
                    try:
                        x, tx = tr.tr(out[2][0], {v: vty(v)[0] for v in allvars}, "str")
                        otxt = f"con(eid.Result, [{tyt(result_ty)}, str], 'Err', [{tr.coerce(x, tx, 'str')}])"
                    except Hole as h:
                        otxt = f"hole({tyt(R)}, \"{slug_reason(h.reason)}\")"
                        holes.append(("outcome", f"{main}#{n}", h.reason))
                elif out[0] == "call" and out[1] == "ok" and kind == "qry" and len(out[2]) == 1:
                    ov = var_list(free_vars(out[2][0]))
                    oid = rel_atom(f"{base}.out.{n}")
                    ot = typed_def(oid, ov, result_ty, out[2][0])
                    provides.add("def:" + f"{base}.out.{n}")
                    if ot is None:
                        otxt = f"hole({tyt(R)}, \"{slug_reason(vty([v for v in ov if vty(v)[0] is None][0])[1])}\")"
                    else:
                        call = f"app(ref({oid}), {', '.join(ov)})" if ov else f"ref({oid})"
                        otxt = f"con(eid.Result, [{tyt(result_ty)}, str], 'Ok', [{call}])"
                elif kind == "cmd" and cmd_ok_shape(out):
                    otxt = self.cmd_ok_row(base, n, out, result_ty, value_ty, typed_def, var_list, vty, provides, add_def, d, counts)
                else:
                    why = "tr.cmd-ok-outcome-not-modelled"
                    otxt = f"hole({tyt(R)}, \"{why}\")"
                    holes.append(("outcome", f"{main}#{n}", why))
            if cond is None:
                reason_main = reason_main or "tr.row-guard-untyped"
            chain.append((cond, otxt))
            if kind == "cmd" and value_ty is not None:
                VT = tyt(value_ty)
                if out[0] == ":" and out[1] == ("atom", "err"):
                    res_chain.append((cond, f"con(eid.Result, [{VT}, str], 'Err', [lit(str(\"{out[2][1]}\"))])"))
                elif otxt is not None and out[0] == "call" and out[1] == "pass":
                    res_chain.append((cond, otxt.replace(f"con(eid.Result, [{tyt(result_ty)}, str], 'Err'", f"con(eid.Result, [{VT}, str], 'Err'", 1)))
                elif (base, n) in self.value_calls:
                    res_chain.append((cond, f"con(eid.Result, [{VT}, str], 'Ok', [{self.value_calls[(base, n)]}])"))
                else:
                    res_chain.append((cond, None))
        # the main definition
        mid = main
        provides.add("def:" + main)
        if reason_main is not None or any(c is None for c, _ in chain):
            add_def(untyped_def(mid, reason_main or "tr.row-guard-untyped"), kind, (4, d.line))
            if payload_reason:
                pass
        else:
            ty = mk_arrow([vty(v)[0] for v in allvars], main_ret)
            head = mid + (f"({', '.join(allvars)})" if allvars else "")
            parts = []
            for i, (c, o) in enumerate(chain):
                if i == len(chain) - 1:
                    parts.append(o)
                else:
                    parts.append(f"{c} -> {o}")
            body = "( " + " ;\n      ".join(parts) + " )" if len(parts) > 1 else parts[0]
            txt = f"def {mid} :: {tyt(ty)}.\n{head} :=\n    {body}."
            hole_out = [r for (k_, i_, r) in holes if k_ == "outcome" and i_.startswith(main + "#")]
            add_def(DefText(mid, ty, txt, hole_out[0] if hole_out else None), kind, (4, d.line))
            self.table_sigs[mid] = ty
            # an outcome hole is counted once, under its outcome
            if hole_out:
                holes[:] = [h for h in holes if not (h[0] == "def" and h[1] == mid and h[2] == hole_out[0])]
        if kind == "cmd":
            rid = main + ".result"
            # emitted only when every row's outcome translates; otherwise a criterion naming it gets the hole of an unknown name
            if value_ty is not None and reason_main is None and all(c is not None and o is not None for c, o in res_chain):
                provides.add("def:" + rid)
                rty = mk_arrow([vty(v)[0] for v in allvars], ("adt", "eid.Result", (value_ty, "str")))
                rn = rel_atom(rid)   # the name the references write (`rel_atom`): a derived name, not a spec id
                head = rn + (f"({', '.join(allvars)})" if allvars else "")
                parts = [o if i == len(res_chain) - 1 else f"{c} -> {o}" for i, (c, o) in enumerate(res_chain)]
                body = "( " + " ;\n      ".join(parts) + " )" if len(parts) > 1 else parts[0]
                add_def(DefText(rid, rty, f"def {rn} :: {tyt(rty)}.\n{head} :=\n    {body}."), kind, (4, d.line))
                self.table_sigs[rid] = rty
        if er is not None:
            counts["sections.effect_result_table"] += 1
            eid = rel_atom(f"{base}.effect_result")
            add_def(untyped_def(eid, "tr.effect-result-table"), "effect_result", (4, d.line))
        # notes: satisfies, gate, surface
        sat = sorted(set(REQ_RE.findall(d.fields.get("Satisfies", ""))) & set(sp.defs))
        gating = sorted(set(REQ_RE.findall(d.fields.get("Gating", ""))) & set(sp.defs))
        if sat:
            notes.append((d.line, f"note {main} :: satisfies([{', '.join(sat)}])."))
            counts["notes.satisfies"] += 1
        tests = set()
        for r in gating:
            for ac in sp.req_acs.get(r, []):
                for t in sp.ac_tests.get(ac, []):
                    if [v for v in sp.test_verifies.get(t, []) if v in sp.claims]:
                        tests.add(t)
            ok_acs = sp.req_acs.get(r, [])
            if not ok_acs:
                holes.append(("gate", f"{main}", f"spec.gating-requirement-without-ac:{r}"))
            elif not any(sp.ac_tests.get(ac) for ac in ok_acs):
                holes.append(("gate", f"{main}", f"spec.gating-requirement-without-test:{r}"))
        if tests:
            notes.append((d.line, f"note {main} :: gate([{', '.join(sorted(tests))}])."))
            counts["notes.gate"] += 1
            for t in sorted(tests):
                u.needs.add("verifies:" + t)
                for v in sp.test_verifies.get(t, []):
                    if v in sp.claims:
                        u.needs.add("claim:" + v)
        surf = sorted({s for s in UI_RE.findall(d.fields.get("Surfaces", "")) if s in sp.defs})
        if surf:
            notes.append((d.line, f"note {main} :: surface([{', '.join(surf)}])."))
            counts["notes.surface"] += 1

    # --- the ok outcome of a command row (WG-6739) -------------------------------------------
    def cmd_value_type(self, d):
        """The type of the `Result` of a command when its field states one in its first backtick span, else None."""
        m = re.search(r"`([^`]+)`", d.fields.get("Result", ""))
        if m is None:
            return None
        span = m.group(1)
        named = re.match(r"^\s*([A-Z]\w*)\s*\{", span)   # `SpriteReceipt { sprite: .., .. }`: the named type, its fields described
        if named:
            span = named.group(1)
        try:
            ty = rust_ty(span, {}, self.census)
            for r in sorted(ty_refs(ty, set())):
                if base_of(r) is not None and r not in self.u.types:
                    return None
            return ty
        except Hole:
            return None

    def cmd_ok_row(self, base, n, out, pair_ty, value_ty, typed_def, var_list, vty, provides, add_def, d, counts):
        """`ok(State2, Result, Effects)`: the definition `<cmd>.out.N` of the pair (next state, effects) and, when the section states the type
        of its `Result` and the term translates, `<cmd>.value.N` of the value; the row's outcome is `Ok` of the pair."""
        tr = self.tr
        oid = rel_atom(f"{base}.out.{n}")
        ov = var_list(free_vars(("call", "ok", [out[2][0], out[2][2]])))
        ot = typed_def(oid, ov, pair_ty, None, build=lambda env: cmd_ok_pair(tr, out, env))
        provides.add("def:" + f"{base}.out.{n}")
        if value_ty is not None:
            vt = out[2][1]
            if vt == ("call", "none", []) and value_ty == "unit":
                vt = ("atom", "unit")
            vv = var_list(free_vars(vt))
            vid = rel_atom(f"{base}.value.{n}")
            try:
                if any(vty(v)[0] is None for v in vv):
                    raise Hole("tr.value-variable")
                env = {v: vty(v)[0] for v in vv}
                x, tx = tr.tr(vt, env, value_ty)
                x = tr.coerce(x, tx, value_ty)
                ty = mk_arrow([env[v] for v in vv], value_ty)
                head = vid + (f"({', '.join(vv)})" if vv else "")
                add_def(DefText(vid, ty, f"def {vid} :: {tyt(ty)}.\n{head} :=\n    {x}."), "cmd_value", (3, d.line, 1))
                provides.add("def:" + f"{base}.value.{n}")
                self.value_calls[(base, n)] = f"app(ref({vid}), {', '.join(vv)})" if vv else f"ref({vid})"
                counts["cmd.result_value_defs"] += 1
            except Hole:
                counts["cmd.result_value_not_translated"] += 1
        else:
            counts["cmd.result_type_unstated"] += 1
        if ot is None:
            return None
        call = f"app(ref({oid}), {', '.join(ov)})" if ov else f"ref({oid})"
        return f"con(eid.Result, [{tyt(pair_ty)}, str], 'Ok', [{call}])"

    # --- text tables -------------------------------------------------------------------------
    def text_table(self, lines, k, uid, add_def):
        t = nf.table_after(lines, k)
        ident = uid
        if not t:
            add_def(untyped_def(ident, "tr.text-table-missing"), "text", (3, k))
            return
        rows = []
        for rk, c in t[2]:
            if len(c) != 5:
                continue
            try:
                rows.append((nf.parse_term(nf.unquote(c[1])), nf.unquote(c[2])))
            except nf.FormError:
                continue
        vs = []
        for w, _ in rows:
            for v in free_vars(w):
                if v not in vs:
                    vs.append(v)
        # The variables of a text table are the context variable `State` and the fields of the view model (mechanical-forms.md
        # section 4): the table is a function of them, in first-occurrence order. `State` is the application state; a view-model
        # variable takes the type of the parameter it is first passed to, in a call of a typed definition (it has no other
        # statement of its type).
        vtys = {}
        for v in vs:
            try:
                t_ = self.tr.ty_name("app_state", []) if v == "State" else self.text_var_type(v, [w for w, _ in rows])
            except Hole as h:
                # a view-model variable whose type the specification does not declare is a named hole of this table, as
                # everywhere else in the translator (WG-6856): one undeclared type must not abort the whole translation
                add_def(untyped_def(ident, h.reason), "text", (3, k))
                return
            if t_ is None:
                add_def(untyped_def(ident, f"spec.view-model-variable-untyped:{v}"), "text", (3, k))
                return
            vtys[v] = t_
        ty = mk_arrow([vtys[v] for v in vs], "str")
        head = ident + (f"({', '.join(vs)})" if vs else "")
        if any("{" in tpl for _, tpl in rows):
            add_def(DefText(ident, ty, f"def {ident} :: {tyt(ty)}.\n" + hole_clause(ident, ty, "tr.template-placeholder"),
                            "tr.template-placeholder"), "text", (3, k))
            return
        try:
            parts = []
            for i, (w, tpl) in enumerate(rows):
                lit = f"lit(str({str_lit_text(tpl)}))"
                if i == len(rows) - 1:
                    parts.append(lit)
                else:
                    c, tc = self.tr.tr(w, dict(vtys), "bool")
                    parts.append(f"{self.tr.coerce(c, tc, 'bool')} -> {lit}")
            body = "( " + " ;\n      ".join(parts) + " )" if len(parts) > 1 else parts[0]
            add_def(DefText(ident, ty, f"def {ident} :: {tyt(ty)}.\n{head} :=\n    {body}."), "text", (3, k))
        except Hole as h:
            add_def(DefText(ident, ty, f"def {ident} :: {tyt(ty)}.\n" + hole_clause(ident, ty, h.reason), h.reason), "text", (3, k))

    def text_var_type(self, v, terms):
        """The type of the view-model variable `v` of a text table: the parameter type of the first typed definition it is
        passed to directly (`f(..., V, ...)`), or None when no such call states it."""
        found = []

        def walk(t):
            if found or not (isinstance(t, tuple) and t):
                return
            if t[0] == "call":
                d = self.u.defs.get(t[1])
                if d is not None and d["ty"] is not None:
                    ps, _ = arrows(d["ty"])
                    for a_, p_ in zip(t[2], ps):
                        if a_ == ("var", v) and not has_tvar(p_):
                            found.append(p_)
                            return
                for a_ in t[2]:
                    walk(a_)
            else:
                for a_ in t[1:]:
                    if isinstance(a_, (tuple, list)):
                        for b_ in (a_ if isinstance(a_, list) else [a_]):
                            walk(b_)

        for t in terms:
            walk(t)
        return found[0] if found else None


# ------------------------------------------------------------------------------------------------
# driver
# ------------------------------------------------------------------------------------------------

def area_of(rel: str, depth: int) -> str:
    parts = rel.split("/")[:-1]
    return "/".join(parts[:depth]) or "."


def reason_class(r: str) -> str:
    return r.split(".", 1)[0] if r[:5] in ("lang.", "spec.") or r[:3] == "tr." else "tr"


def formal_test_lines(lines):
    """The lines inside the ```formal and ```test fences of a file (a criterion block may apply a table too)."""
    inside = False
    for ln in lines:
        s = ln.strip()
        if s.startswith("```"):
            inside = s in ("```formal", "```test")
            continue
        if inside:
            yield ln


def do_translate(a) -> int:
    global PROMOTE_CONCRETE
    PROMOTE_CONCRETE = bool(getattr(a, "promote_concrete", False))
    spec_dir = Path(a.spec)
    sp = Spec(spec_dir)
    b = Builder(sp)
    b.pass1()
    out = Path(a.out)
    nl = out / "nl"
    only = [o.strip("/") for o in (a.only or [])]
    files = [r for r in sorted(sp.files) if not only or any(r == o or r.startswith(o + "/") or r.startswith(o) for o in only)]
    manifest = {}
    holes_by_reason: Counter = Counter()
    per_area: dict[str, dict] = defaultdict(lambda: {"files": 0, "sections": Counter(), "defs": 0, "holes": Counter(), "claims": 0})
    all_holes = []
    provider: dict[str, str] = {}
    results = {}
    for rel in files:
        r = b.file(rel)
        results[rel] = r
        for k in r["provides"]:
            provider.setdefault(k, rel)
    # a block may apply a table (`cmd:x.y(Args)`); its function's type is known once every file has been translated, so the
    # files whose blocks name a table are translated again with those types (WG-6739)
    for nm, ty in b.table_sigs.items():
        b.u.defs.setdefault(nm, {"ty": ty, "hole": None, "file": ""})
    again = [rel for rel in files if any(re.search(r"\b(cmd|qry):[a-z_]+\.[a-z_0-9.]+", t) for _, t, _ in nf.blocks(sp.files[rel], 0, len(sp.files[rel])))
             or any(re.search(r"\b(cmd|qry):[a-z_]+\.[a-z_0-9.]+\(", ln) for ln in formal_test_lines(sp.files[rel]))]
    for rel in again:
        results[rel] = b.file(rel)
    for rel in files:
        r = results[rel]
        if r["text"] is None and not r["holes"] and not r["counts"]:
            continue
        deps = sorted({provider[n] for n in r["needs"] if n in provider and provider[n] != rel})
        ext = sorted(n for n in r["needs"] if n not in provider)
        if r["text"] is not None:
            p = nl / (rel[:-3] + ".nl")
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_bytes(r["text"].encode("utf-8"))
        manifest[rel] = {"nl": (rel[:-3] + ".nl") if r["text"] is not None else None, "deps": deps, "unresolved_needs": ext,
                         "defs": r["defs"], "counts": r["counts"], "holes": len(r["holes"])}
        for area_depth in (a.area_depth,):
            ar = per_area[area_of(rel, area_depth)]
            ar["files"] += 1 if r["text"] is not None else 0
            for k, v in r["counts"].items():
                if k.startswith("sections."):
                    ar["sections"][k[9:]] += v
            ar["defs"] += r["defs"]
            for kind, ident, reason in r["holes"]:
                ar["holes"][reason] += 1
                if kind == "claim":
                    ar["claims"] += 1
        for kind, ident, reason in r["holes"]:
            holes_by_reason[reason] += 1
            all_holes.append({"file": rel, "kind": kind, "id": ident, "reason": reason})
    # the prelude: the structural equality and order of the base store's own types (eid.Option, eid.Result), which the
    # derived equality and order of every translated type that has such a field calls; committed before every other unit
    pre = "".join(f"derive {nm} :: [eq, cmp].\n" for nm, _, _ in (OPT, RES))
    nl.mkdir(parents=True, exist_ok=True)
    (nl / PRELUDE[:-3]).with_suffix(".nl").write_bytes(pre.encode("utf-8"))
    for m in manifest.values():
        if m["nl"]:
            m["deps"] = sorted(set(m["deps"]) | {PRELUDE})
    manifest[PRELUDE] = {"nl": PRELUDE[:-3] + ".nl", "deps": [], "unresolved_needs": [], "defs": 0, "counts": {}, "holes": 0}
    (out).mkdir(parents=True, exist_ok=True)
    (out / "manifest.json").write_text(json.dumps(manifest, indent=1, sort_keys=True), encoding="utf-8")
    # the spec revision this translation refers to; `commit` refuses a base built from another one
    import fingerprint
    fingerprint.write(out / "spec-fingerprint.json", fingerprint.spec_fingerprint(spec_dir))
    report = {
        "files_translated": sum(1 for m in manifest.values() if m["nl"]),
        "types": {"emitted": len(b.type_decl), "holes": dict(sorted(Counter(b.type_holes.values()).items()))},
        "entities": {"declared": len(b.ents) + len(b.ent_errs), "members": sum(len(e.members) for e in b.ents.values()),
                     "refused": dict(sorted(b.ent_errs.items()))},
        "duplicates": [list(x) for x in b.dups],
        "holes_by_reason": dict(sorted(holes_by_reason.items())),
        "areas": {k: {"files": v["files"], "sections": dict(sorted(v["sections"].items())), "defs": v["defs"], "claims": v["claims"],
                      "holes": dict(sorted(v["holes"].items()))} for k, v in sorted(per_area.items())},
    }
    (out / "report.json").write_text(json.dumps(report, indent=1, sort_keys=True), encoding="utf-8")
    (out / "holes.json").write_text(json.dumps(all_holes, indent=0, sort_keys=True), encoding="utf-8")
    (out / "type-holes.json").write_text(json.dumps({"holes": b.type_holes, "deps": b.type_deps}, indent=0, sort_keys=True), encoding="utf-8")
    (out / "entities.txt").write_text(ent_listing(b.ents), encoding="utf-8")   # the members derived from the entity clauses
    tot_defs = sum(m["defs"] for m in manifest.values())
    print(f"files {report['files_translated']}, definitions {tot_defs}, holes {sum(holes_by_reason.values())}, types {len(b.type_decl)}")
    for reason, n in holes_by_reason.most_common(int(a.top)):
        print(f"  {n:6d}  {reason}")
    return 0


def do_entities(a) -> int:
    """List the entities of the specification and every member derived from them (`id :: type`, sorted) into OUT/entities.txt;
    the text `noema-lang entities --in FILE` is to print for the same declarations."""
    sp = Spec(Path(a.spec))
    b = Builder(sp)
    b.pass1()
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    (out / "entities.txt").write_text(ent_listing(b.ents), encoding="utf-8")
    for w, why in sorted(b.ent_errs.items()):
        print(f"REFUSED entity {w}: {why}")
    print(f"entities {len(b.ents)}, members {sum(len(e.members) for e in b.ents.values())}, refused {len(b.ent_errs)}")
    return 1 if b.ent_errs else 0


def unit_of(ident: str) -> str:
    return re.sub(r"\.(when|out)\.[0-9]+$", "", ident.lstrip("$"))


def cls(reason: str) -> str:
    return reason.split(".", 1)[0] if reason.split(".", 1)[0] in ("lang", "spec", "tr") else "tr"


def do_report(a) -> int:
    out = Path(a.out)
    manifest = json.loads((out / "manifest.json").read_text(encoding="utf-8"))
    holes = json.loads((out / "holes.json").read_text(encoding="utf-8"))
    rep = json.loads((out / "report.json").read_text(encoding="utf-8"))
    L = []
    P = L.append
    P(f"# Translation report ({rep['files_translated']} files)")
    tot = Counter(h["reason"] for h in holes)
    P("")
    P(f"Definitions emitted: {sum(m['defs'] for m in manifest.values())}; types emitted: {rep['types']['emitted']}; "
      f"holes: {len(holes)} ({sum(1 for h in holes if h['kind'] == 'claim')} of them are AC and INV claims: "
      f"{sum(1 for h in holes if h['kind'] == 'claim' and h['reason'].startswith('spec.criterion-is-prose'))} prose, "
      f"{sum(1 for h in holes if h['kind'] == 'claim' and h['reason'].startswith('spec.criterion-formal-question'))} with a question, "
      f"{sum(1 for h in holes if h['kind'] == 'claim' and not h['reason'].startswith('spec.criterion-'))} naming an undefined function or type or an invalid block; "
      f"formal and test claims per area are the `claim_formal` and `claim_test` section counts below).")
    P("")
    P("## Per area")
    P("")
    P("| area | files | sections | definitions | holes (all) | holes (claims) | lang | spec | tr |")
    P("|---|---|---|---|---|---|---|---|---|")
    by_area = defaultdict(list)
    for h in holes:
        by_area[area_of(h["file"], a.area_depth)].append(h)
    for ar, v in rep["areas"].items():
        hs = by_area.get(ar, [])
        c = Counter(cls(h["reason"]) for h in hs if h["kind"] != "claim")
        secs = ", ".join(f"{k} {n}" for k, n in v["sections"].items())
        P(f"| {ar} | {v['files']} | {secs} | {v['defs']} | {len(hs)} | {sum(1 for h in hs if h['kind'] == 'claim')} | {c['lang']} | {c['spec']} | {c['tr']} |")
    for klass, title in (("lang", "Noema-language gaps"), ("spec", "Specification gaps"), ("tr", "Translator gaps")):
        P("")
        P(f"## Holes by reason: {title}")
        P("")
        P("| reason | holes | distinct units | first example |")
        P("|---|---|---|---|")
        group = defaultdict(list)
        for h in holes:
            if cls(h["reason"]) == klass and h["kind"] != "claim":
                group[h["reason"]].append(h)
        for r, hs in sorted(group.items(), key=lambda kv: (-len(kv[1]), kv[0])):
            ex = hs[0]
            P(f"| {r} | {len(hs)} | {len({unit_of(h['id']) for h in hs})} | {ex['id']} ({ex['file']}) |")
    P("")
    P("## Claims that are holes (prose, question, undefined function or type, invalid block)")
    P("")
    cl = Counter(h["reason"] for h in holes if h["kind"] == "claim")
    P("| reason | claims |")
    P("|---|---|")
    for r, n in sorted(cl.items(), key=lambda kv: (-kv[1], kv[0])):
        P(f"| {r} | {n} |")
    (out / "report.md").write_text(chr(10).join(L) + chr(10), encoding="utf-8")
    print(f"wrote {out / 'report.md'}")
    return 0


# --- running the Noema tool under a memory cap -------------------------------------------------

def run_capped(cmd, timeout=1800, mem=8 * 10**9, info_out=None):
    """Run `cmd` in a Windows job object with a memory cap; on timeout the whole job (children included) is killed.
    `info_out`, a dict, receives `peak_job_bytes` and `killed` (`timeout` or `memory`)."""
    if os.name != "nt":
        cp = subprocess.run(cmd, capture_output=True, timeout=timeout)
        return cp.returncode, cp.stdout.decode("utf-8", "replace"), cp.stderr.decode("utf-8", "replace")
    import ctypes
    from ctypes import wintypes
    k32 = ctypes.windll.kernel32
    k32.CreateJobObjectW.restype = wintypes.HANDLE
    job = k32.CreateJobObjectW(None, None)

    class BASIC(ctypes.Structure):
        _fields_ = [("PerProcessUserTimeLimit", ctypes.c_longlong), ("PerJobUserTimeLimit", ctypes.c_longlong),
                    ("LimitFlags", wintypes.DWORD), ("MinimumWorkingSetSize", ctypes.c_size_t),
                    ("MaximumWorkingSetSize", ctypes.c_size_t), ("ActiveProcessLimit", wintypes.DWORD),
                    ("Affinity", ctypes.c_size_t), ("PriorityClass", wintypes.DWORD), ("SchedulingClass", wintypes.DWORD)]

    class IO(ctypes.Structure):
        _fields_ = [(n, ctypes.c_ulonglong) for n in ("a", "b", "c", "d", "e", "f")]

    class EXT(ctypes.Structure):
        _fields_ = [("Basic", BASIC), ("Io", IO), ("ProcessMemoryLimit", ctypes.c_size_t), ("JobMemoryLimit", ctypes.c_size_t),
                    ("PeakProcessMemoryUsed", ctypes.c_size_t), ("PeakJobMemoryUsed", ctypes.c_size_t)]

    info = EXT()
    info.Basic.LimitFlags = 0x200 | 0x2000   # job memory limit | kill on job close
    info.JobMemoryLimit = mem
    k32.SetInformationJobObject(job, 9, ctypes.byref(info), ctypes.sizeof(info))
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    k32.AssignProcessToJobObject(job, wintypes.HANDLE(int(p._handle)))

    def peak():
        q = EXT()
        k32.QueryInformationJobObject(job, 9, ctypes.byref(q), ctypes.sizeof(q), None)
        return int(q.PeakJobMemoryUsed)

    try:
        so, se = p.communicate(timeout=timeout)
        if info_out is not None:
            info_out["peak_job_bytes"] = peak()
            if p.returncode != 0 and info_out["peak_job_bytes"] >= mem * 0.98:
                info_out["killed"] = "memory"
    except subprocess.TimeoutExpired:
        if info_out is not None:
            info_out["peak_job_bytes"] = peak()
            info_out["killed"] = "timeout"
        k32.TerminateJobObject(job, 124)
        so, se = p.communicate()
        return 124, so.decode("utf-8", "replace"), se.decode("utf-8", "replace") + "\nTIMEOUT"
    finally:
        k32.CloseHandle(job)
    return p.returncode, so.decode("utf-8", "replace"), se.decode("utf-8", "replace")


def run_stream(cmd, on_line, timeout=1800, mem=8 * 10**9, info_out=None):
    """`run_capped` for a long session: `on_line` gets each stdout line as it is printed. On timeout the job (the
    process and its children) is terminated. Returns (rc, stderr)."""
    import threading
    if os.name != "nt":
        p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        t = threading.Timer(timeout, p.kill)
        t.start()
        err = []
        th = threading.Thread(target=lambda: err.append(p.stderr.read()))
        th.start()
        for ln in p.stdout:
            on_line(ln.decode("utf-8", "replace").rstrip("\r\n"))
        p.wait()
        t.cancel()
        th.join()
        return p.returncode, b"".join(err).decode("utf-8", "replace")
    import ctypes
    from ctypes import wintypes
    k32 = ctypes.windll.kernel32
    k32.CreateJobObjectW.restype = wintypes.HANDLE
    job = k32.CreateJobObjectW(None, None)

    class BASIC(ctypes.Structure):
        _fields_ = [("PerProcessUserTimeLimit", ctypes.c_longlong), ("PerJobUserTimeLimit", ctypes.c_longlong),
                    ("LimitFlags", wintypes.DWORD), ("MinimumWorkingSetSize", ctypes.c_size_t),
                    ("MaximumWorkingSetSize", ctypes.c_size_t), ("ActiveProcessLimit", wintypes.DWORD),
                    ("Affinity", ctypes.c_size_t), ("PriorityClass", wintypes.DWORD), ("SchedulingClass", wintypes.DWORD)]

    class IO(ctypes.Structure):
        _fields_ = [(n, ctypes.c_ulonglong) for n in ("a", "b", "c", "d", "e", "f")]

    class EXT(ctypes.Structure):
        _fields_ = [("Basic", BASIC), ("Io", IO), ("ProcessMemoryLimit", ctypes.c_size_t), ("JobMemoryLimit", ctypes.c_size_t),
                    ("PeakProcessMemoryUsed", ctypes.c_size_t), ("PeakJobMemoryUsed", ctypes.c_size_t)]

    info = EXT()
    info.Basic.LimitFlags = 0x200 | 0x2000
    info.JobMemoryLimit = mem
    k32.SetInformationJobObject(job, 9, ctypes.byref(info), ctypes.sizeof(info))
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    k32.AssignProcessToJobObject(job, wintypes.HANDLE(int(p._handle)))
    fired = []

    def kill():
        fired.append(1)
        k32.TerminateJobObject(job, 124)

    t = threading.Timer(timeout, kill)
    t.start()
    err = []
    th = threading.Thread(target=lambda: err.append(p.stderr.read()))
    th.start()
    try:
        for ln in p.stdout:
            on_line(ln.decode("utf-8", "replace").rstrip("\r\n"))
        p.wait()
    finally:
        t.cancel()
        th.join()
        q = EXT()
        k32.QueryInformationJobObject(job, 9, ctypes.byref(q), ctypes.sizeof(q), None)
        if info_out is not None:
            info_out["peak_job_bytes"] = int(q.PeakJobMemoryUsed)
            if fired:
                info_out["killed"] = "timeout"
            elif p.returncode not in (0, 1) and q.PeakJobMemoryUsed >= mem * 0.98:
                info_out["killed"] = "memory"
        k32.CloseHandle(job)
    return (124 if fired else p.returncode), b"".join(err).decode("utf-8", "replace")


def unit_spans(trace: Path) -> dict:
    """Per `lang.unit` span of a batch trace: its path and the milliseconds of each stage directly or indirectly in it."""
    spans, attrs, parent, units, last = {}, {}, {}, {}, 0
    try:
        lines = trace.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return {}
    for ln in lines:
        try:
            r = json.loads(ln)
        except ValueError:
            continue
        if "t" in r:
            last = max(last, r["t"])
        k = r.get("k")
        if k == "b":
            spans[r["id"]] = [r["n"], r["t"], None]
            parent[r["id"]] = r.get("p", 0)
        elif k == "e" and r.get("id") in spans:
            spans[r["id"]][2] = r["t"]
        elif k == "a" and r.get("n") == "path":
            attrs[r["id"]] = r.get("s")
    def unit_of(i):
        while i:
            if spans.get(i, [None])[0] == "lang.unit":
                return i
            i = parent.get(i, 0)
        return None
    for i, (n, t0, t1) in spans.items():
        u = unit_of(i)
        if u is None:
            continue
        d = units.setdefault(attrs.get(u, str(u)), {})
        d[n] = d.get(n, 0) + ((t1 if t1 is not None else last) - t0) / 1e6
    return units


# --- telemetry of a long driver run (docs/telemetry.md of Noema, schema version 1) -----------------

class Trace:
    """The driver's own trace in Noema's telemetry schema: one span per unit with its attributes, and gauges.
    Every record is written and flushed at once, so a stopped or killed driver keeps its trace."""

    def __init__(self, path: Path, run: str):
        import time
        self.t0 = time.perf_counter_ns()
        self.f = open(path, "w", encoding="utf-8", buffering=1)
        self.n = 0
        self.stack = []
        self.put({"schema": "noema-telemetry", "version": 1, "unit": "ns", "clock": "perf_counter", "pid": os.getpid(),
                  "epoch_ns": time.time_ns(), "run": run, "process": "translate.py"})

    def now(self):
        import time
        return time.perf_counter_ns() - self.t0

    def put(self, rec):
        self.f.write(json.dumps(rec) + "\n")
        self.f.flush()

    def begin(self, name):
        self.n += 1
        self.put({"k": "b", "id": self.n, "p": self.stack[-1] if self.stack else 0, "n": name, "t": self.now(), "tid": 1})
        self.stack.append(self.n)
        return self.n

    def end(self, i):
        if i in self.stack:
            self.stack.remove(i)
        self.put({"k": "e", "id": i, "t": self.now(), "tid": 1})

    def attr(self, i, key, v):
        rec = {"k": "a", "id": i, "n": key, "tid": 1}
        if isinstance(v, (int, float)):
            rec["v"] = v
        else:
            rec["s"] = str(v)
        self.put(rec)

    def gauge(self, name, v):
        self.put({"k": "g", "n": name, "v": v, "t": self.now()})

    def close(self):
        while self.stack:
            self.end(self.stack[-1])
        self.f.close()


STAGES = ("lang.unit", "store.open", "store.lazy", "store.load", "lang.store", "lang.read", "lang.elab", "lang.std", "lang.gates",
          "lang.holes", "lang.preview", "lang.txn", "lang.persist")


def stage_ms(trace: Path) -> dict:
    """Milliseconds per stage name in one process trace (the spans of STAGES; a span left open is counted to the last record)."""
    out, open_, last = {}, {}, 0
    try:
        lines = trace.read_text(encoding="utf-8", errors="replace").splitlines()
    except OSError:
        return out
    for ln in lines:
        try:
            r = json.loads(ln)
        except ValueError:
            continue
        if "t" in r:
            last = max(last, r["t"])
        if r.get("k") == "b" and r.get("n") in STAGES:
            open_[r["id"]] = (r["n"], r["t"])
        elif r.get("k") == "e" and r.get("id") in open_:
            n, t = open_.pop(r["id"])
            out[n] = out.get(n, 0) + (r["t"] - t) / 1e6
    for n, t in open_.values():
        out[n + " (open)"] = out.get(n + " (open)", 0) + (last - t) / 1e6
    return out


def write_progress(path: Path, rec: dict):
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(rec, indent=1, sort_keys=True), encoding="utf-8")
    os.replace(tmp, path)


def closure_of(manifest, roots):
    if not roots:
        return set(manifest)
    seen, todo = set(), [r for r in manifest if any(r == x or r.startswith(x) for x in roots)]
    while todo:
        f = todo.pop()
        if f in seen or f not in manifest:
            continue
        seen.add(f)
        todo.extend(manifest[f]["deps"])
    return seen


def commit_order(manifest, roots=None):
    """Strongly connected components of the file dependency graph in dependency order (Tarjan)."""
    keep = closure_of(manifest, roots)
    nodes = sorted(k for k, v in manifest.items() if v["nl"] and k in keep)
    deps = {k: [d for d in manifest[k]["deps"] if d in manifest and manifest[d]["nl"]] for k in nodes}
    sys.setrecursionlimit(100000)
    idx, low, on, st, comps, n = {}, {}, set(), [], [], [0]

    def sc(v):
        idx[v] = low[v] = n[0]
        n[0] += 1
        st.append(v)
        on.add(v)
        for w in deps[v]:
            if w not in idx:
                sc(w)
                low[v] = min(low[v], low[w])
            elif w in on:
                low[v] = min(low[v], idx[w])
        if low[v] == idx[v]:
            comp = []
            while True:
                w = st.pop()
                on.discard(w)
                comp.append(w)
                if w == v:
                    break
            comps.append(sorted(comp))

    for v in nodes:
        if v not in idx:
            sc(v)
    return comps  # Tarjan emits a component after everything it depends on


def unit_file(out: Path, comp, tmp: Path):
    """The file to give the tool for one component: the file itself, or the files joined for a cycle."""
    nl = out / "nl"
    if len(comp) == 1:
        return nl / (comp[0][:-3] + ".nl")
    tmp.mkdir(parents=True, exist_ok=True)
    name = tmp / (comp[0][:-3].replace("/", "__") + f"+{len(comp) - 1}.nl")
    name.write_bytes(("\n".join((nl / (c[:-3] + ".nl")).read_text(encoding="utf-8") for c in comp)).encode("utf-8"))
    return name


def tool_args(a):
    return [a.noema]


def do_check(a) -> int:
    out = Path(a.out)
    manifest = json.loads((out / "manifest.json").read_text(encoding="utf-8"))
    comps = commit_order(manifest, a.root)
    res = {}
    bad = 0
    for comp in comps:
        f = unit_file(out, comp, out / "joined")
        rc, so, se = run_capped([a.noema, "check", "--in", str(f), "--db", a.db], timeout=int(a.timeout))
        key = comp[0] + (f" (+{len(comp) - 1} files)" if len(comp) > 1 else "")
        res[key] = {"rc": rc, "stdout": so.strip().splitlines()[:4], "stderr": se.strip().splitlines()[:6]}
        if rc != 0:
            bad += 1
            print(f"FAIL {key}: {' | '.join(se.strip().splitlines()[:2])}")
        elif a.verbose:
            print(f"ok   {key}: {so.strip().splitlines()[0] if so.strip() else ''}")
    (out / "check.json").write_text(json.dumps(res, indent=1, sort_keys=True), encoding="utf-8")
    print(f"checked {len(comps)} units, {bad} refused")
    return 1 if bad else 0


def do_commit(a) -> int:
    import shutil
    import time
    out = Path(a.out)
    manifest = json.loads((out / "manifest.json").read_text(encoding="utf-8"))
    comps = json.loads(Path(a.order).read_text(encoding="utf-8")) if a.order else commit_order(manifest, a.root)
    # refuse up front, by name, to commit a translation onto a store built from another spec revision: every spec id
    # the two do not share would otherwise fail its unit (and sink its joined group) as a dangling reference
    import fingerprint
    tr_fp = fingerprint.read(out / "spec-fingerprint.json")
    store = a.base if a.base else a.db
    st_fp = fingerprint.read(str(store) + fingerprint.SUFFIX)
    if tr_fp is None or st_fp is None or tr_fp["spec_ids_sha256"] != st_fp["spec_ids_sha256"]:
        def say(fp, what):
            return f"{what} has no spec fingerprint" if fp is None else f"{what} was made from spec ids {fp['spec_ids_sha256'][:12]} ({fp['ids']} ids)"
        print(f"REFUSED spec.base-revision-mismatch: {say(tr_fp, 'the translation ' + str(out))}; "
              f"{say(st_fp, 'the store ' + str(store))}. Rebuild the store from the same spec "
              f"(tools/eidovra-spec/build.py --eidovra <repo> --db <db>) or translate the spec it was built from.", flush=True)
        return 2
    # refuse up front, by name, when the frame and application types the translation was made against
    # (std-ui-types.txt) are not those of the noema-lang that commits it: a `_` arm expanded over a stale constructor
    # list is refused by the kernel as a wrong arm count, and sinks the whole batch it is in
    import tempfile
    with tempfile.TemporaryDirectory() as td:
        std_out = Path(td) / "std.txt"
        rc, _so, se = run_capped([a.noema, "std", "--out", str(std_out)], timeout=120)
        if rc != 0 or not std_out.exists():
            print(f"REFUSED translate.std-unreadable: `{a.noema} std` failed (rc {rc}): {se.strip()[:300]}", flush=True)
            return 2
        lib = std_ui_decls(std_out.read_text(encoding="utf-8"))
    mine = [l for l in Path(STD_UI_FILE).read_text(encoding="utf-8").splitlines() if l.strip()]
    if lib != mine:
        names = sorted({(lambda m: m.group(1) or m.group(2))(STD_UI_LINE.match(l)) for l in set(lib) ^ set(mine)})
        print(f"REFUSED translate.std-ui-types-stale: {STD_UI_FILE} differs from `noema-lang std` of {a.noema} in "
              f"{', '.join(names)}; regenerate it from that printout (its std.ui/std.app type lines) and translate again.",
              flush=True)
        return 2
    if a.base and not Path(a.db).exists():
        shutil.copyfile(a.base, a.db)
        shutil.copyfile(str(a.base) + fingerprint.SUFFIX, str(a.db) + fingerprint.SUFFIX)
    run = a.run_id or time.strftime("commit-%Y%m%d-%H%M%S")
    rdir = Path(a.run_dir) if a.run_dir else out / "runs" / run
    rdir.mkdir(parents=True, exist_ok=True)
    tr = Trace(rdir / "driver.jsonl", run)
    root = tr.begin("translate.commit")
    tr.attr(root, "units", len(comps))
    start = time.monotonic()
    wall = float(a.wall) if a.wall else None
    prog = {"run": run, "run_dir": str(rdir), "db": a.db, "units_total": len(comps), "units_done": 0, "ok": 0, "failed": 0,
            "current": None, "elapsed_s": 0.0, "store_bytes": 0, "peak_job_bytes": 0, "stage_ms": {}, "state": "running",
            "failures": []}
    res = {}
    bad = 0
    stopped = None
    print(f"run {run}: {len(comps)} units, trace and progress in {rdir}", flush=True)
    units = []
    for comp in comps:
        key = comp[0] + (f" (+{len(comp) - 1} files)" if len(comp) > 1 else "")
        units.append((key, comp, unit_file(out, comp, out / "joined")))
    size = max(1, int(a.batch_size))
    for bi in range(0, len(units), size):
        left = None if wall is None else wall - (time.monotonic() - start)
        if left is not None and left <= 0:
            stopped = "wall"
            break
        chunk = units[bi:bi + size]
        lst = rdir / f"batch-{bi // size:03d}.txt"
        lst.write_text("".join(f"{f}\t{'translate ' + comp[0]}\n" for key, comp, f in chunk), encoding="utf-8")
        by_path = {str(f): key for key, comp, f in chunk}
        bt = rdir / f"batch-{bi // size:03d}.jsonl"
        sp = tr.begin("batch")
        tr.attr(sp, "units", len(chunk))
        prog["current"] = chunk[0][0]
        prog["elapsed_s"] = round(time.monotonic() - start, 1)
        write_progress(rdir / "progress.json", prog)
        info = {}
        timeout = int(a.timeout) * len(chunk) if left is None else max(1, min(int(a.timeout) * len(chunk), int(left)))
        t1 = [time.monotonic()]
        seen = set()

        def on_line(ln):
            m = re.match(r"^(ok|FAIL) (.*?): (.*)$", ln)
            if not m or m.group(2) not in by_path:
                return
            key = by_path[m.group(2)]
            seen.add(key)
            dt = time.monotonic() - t1[0]
            t1[0] = time.monotonic()
            prog["units_done"] += 1
            res[key] = {"ok": m.group(1) == "ok", "s": round(dt, 2), "msg": m.group(3)[:2000]}
            if m.group(1) == "ok":
                prog["ok"] += 1
                print(f"[{prog['units_done']}/{len(comps)}] ok   {key} {dt:.1f}s", flush=True)
            else:
                prog["failed"] += 1
                prog["failures"].append({"unit": key, "why": m.group(3)[:300]})
                print(f"[{prog['units_done']}/{len(comps)}] FAIL {key} {dt:.1f}s: {m.group(3)[:300]}", flush=True)
            nxt = [k2 for k2, _, _ in chunk if k2 not in seen]
            prog["current"] = nxt[0] if nxt else None
            prog["elapsed_s"] = round(time.monotonic() - start, 1)
            try:
                prog["store_bytes"] = Path(a.db).stat().st_size
            except OSError:
                pass
            write_progress(rdir / "progress.json", prog)

        rc, se = run_stream([a.noema, f"--telemetry={bt}", f"--telemetry-run={run}", "commit", "--batch", str(lst),
                             "--db", a.db, "--author", "eidovra-translate"],
                            on_line, timeout=timeout, mem=int(float(a.mem)), info_out=info)
        pk = info.get("peak_job_bytes", 0)
        prog["peak_job_bytes"] = max(prog["peak_job_bytes"], pk)
        for n, v in stage_ms(bt).items():
            prog["stage_ms"][n] = round(prog["stage_ms"].get(n, 0) + v, 1)
        for path, st in unit_spans(bt).items():
            key = by_path.get(path)
            if key in res:
                res[key]["stage_ms"] = {n: round(v, 1) for n, v in st.items()}
        tr.attr(sp, "rc", rc)
        tr.attr(sp, "peak_job_bytes", pk)
        tr.end(sp)
        tr.gauge("job.peak_bytes", pk)
        write_progress(rdir / "progress.json", prog)
        if info.get("killed") == "timeout":
            stopped = "wall"
            cur = prog["current"]
            prog["failures"].append({"unit": cur, "why": "stopped at the wall limit"})
            print(f"STOP {cur}: wall limit reached inside the batch", flush=True)
            break
        if info.get("killed") == "memory" or (rc not in (0, 1)):
            stopped = "error"
            prog["failures"].append({"unit": prog["current"], "why": f"session ended rc {rc}, peak {pk}: {se.strip()[-300:]}"})
            print(f"STOP batch {bi // size}: rc {rc}, peak {pk / 2**30:.2f} GiB: {se.strip()[-300:]}", flush=True)
            break
    prog["current"] = None
    prog["elapsed_s"] = round(time.monotonic() - start, 1)
    prog["state"] = {"wall": "stopped at the wall limit", "error": "stopped: the session failed"}.get(stopped, "finished")
    write_progress(rdir / "progress.json", prog)
    tr.attr(root, "units_done", prog["units_done"])
    tr.attr(root, "state", prog["state"])
    tr.end(root)
    tr.close()
    (rdir / "commit.json").write_text(json.dumps(res, indent=1, sort_keys=True), encoding="utf-8")
    if not stopped:
        (out / "commit.json").write_text(json.dumps(res, indent=1, sort_keys=True), encoding="utf-8")
    print(f"committed {prog['ok']} of {prog['units_done']} units done ({len(comps)} in all); {prog['state']}", flush=True)
    show_progress(rdir)
    return 1 if (prog["failed"] or stopped) else 0


def show_progress(rdir: Path) -> int:
    """The progress view of a commit run (live or finished): counts, time split by stage, peak memory, projection."""
    pp = Path(rdir) / "progress.json"
    if not pp.exists():
        print(f"no progress record in {rdir}")
        return 2
    p = json.loads(pp.read_text(encoding="utf-8"))
    done, total = p["units_done"], p["units_total"]
    print(f"run {p['run']}: {p['state']}; units {done}/{total} done, ok {p['ok']}, failed {p['failed']}; "
          f"elapsed {p['elapsed_s']:.1f} s; store {p['store_bytes'] / 2**20:.1f} MiB; peak job memory {p['peak_job_bytes'] / 2**30:.2f} GiB")
    if p.get("current"):
        print(f"current unit: {p['current']}")
    tot = sum(v for n, v in p["stage_ms"].items() if n.startswith("lang.") and n.count(".") == 1 and n != "lang.commit")
    for n, v in sorted(p["stage_ms"].items(), key=lambda kv: -kv[1]):
        share = f" ({100 * v / tot:.0f}% of the stage time)" if tot and n.startswith("lang.") and n != "lang.commit" else ""
        print(f"  {n:22s} {v / 1000:9.1f} s{share}")
    if done:
        per = p["elapsed_s"] / done
        print(f"projected whole run (estimate, linear in units from {done} done): {per * total / 60:.1f} min "
              f"({per:.1f} s per unit; later units commit into a larger store, so this is a lower bound if the store load dominates)")
    for f in p.get("failures", [])[:20]:
        print(f"  FAIL {f['unit']}: {f['why']}")
    return 0


# ------------------------------------------------------------------------------------------------
# selftest of the list literal, the higher-order array functions and the text conversions (WG-6737)
# ------------------------------------------------------------------------------------------------

# (term, environment, expected type, substrings the translation must contain, or the hole reason it must raise)
FIXTURES_ARRAYS = [
    ("[1, 2]", {}, None, ["prim(arrPush(int), [prim(arrPush(int), [prim(arrEmpty(int), []), lit(int(1))]), lit(int(2))])"], ("array", "int")),
    ("[N - 1]", {"N": "int"}, ("array", "u64"), ["prim(arrPush(u64), [prim(arrEmpty(u64), []), prim(iOfInt(u64)"], ("array", "u64")),
    ("[]", {}, ("array", "u8"), ["prim(arrEmpty(u8), [])"], ("array", "u8")),
    ("[]", {}, None, "tr.cannot-infer-type-arguments:list.empty", None),
    ("array.concat(Xs, Ys)", {"Xs": ("array", "int"), "Ys": ("array", "int")}, None, ["ref(std.array.concat, [int]), Xs, Ys"], ("array", "int")),
    ("array.concat([0], Xs)", {"Xs": ("array", "u64")}, ("array", "u64"), ["ref(std.array.concat, [u64]), prim(arrPush(u64), [prim(arrEmpty(u64), []), lit(u64(0))]), Xs"], ("array", "u64")),
    ("array.filter(p.big, Xs)", {"Xs": ("array", "int")}, None, ["ref(std.array.filter, [int]), ref($p.big), Xs"], ("array", "int")),
    ("array.filter(p.above(3), Xs)", {"Xs": ("array", "int")}, None, ["ref(std.array.filter, [int]), app(ref($p.above), lit(int(3))), Xs"], ("array", "int")),
    ("array.any(Xs, p.big)", {"Xs": ("array", "int")}, None, ["ref(std.array.any, [int]), ref($p.big), Xs"], "bool"),
    ("array.any(p.big, Xs)", {"Xs": ("array", "int")}, None, ["ref(std.array.any, [int]), ref($p.big), Xs"], "bool"),
    ("array.all(Xs, p.big)", {"Xs": ("array", "int")}, None, ["ref(std.array.all, [int]), ref($p.big), Xs"], "bool"),
    ("array.any(Xs, p.small)", {"Xs": ("array", "int")}, None, "tr.type-mismatch:array.any", None),
    ("array.fold(p.add, 0, Xs)", {"Xs": ("array", "int")}, None, ["prim(arrFold(int, int), [Xs, lit(int(0)), ref($p.add)])"], "int"),
    ("array.fold(Xs, 0, p.add)", {"Xs": ("array", "int")}, None, ["prim(arrFold(int, int), [Xs, lit(int(0)), ref($p.add)])"], "int"),
    ("array.sort(Xs)", {"Xs": ("array", "int")}, None, ["prim(arrFold(int, array(int)), [Xs, prim(arrEmpty(int), [])", "app(cmp(int), SortX", "ref(std.array.insert_at, [int])"], ("array", "int")),
    ("array.sort(Xs, p.less)", {"Xs": ("array", "int")}, None, ["app(ref($p.less), SortX", "ref(std.array.insert_at, [int])"], ("array", "int")),
    ("array.tabulate(16, p.entry)", {}, None, ["ref(std.array.tabulate, [bool]), lit(int(16)), fn(_, TabI", "app(ref($p.entry), prim(iOfInt(u8), [TabI"], ("array", "bool")),
    ("array.tabulate(4, N, N * 2)", {}, None, ["ref(std.array.tabulate, [int])"], ("array", "int")),
    ("str.slice(S, 1, str.byte_len(S) - 1)", {"S": "str"}, None, ["prim(strSlice, [S, lit(int(1)), prim(intSub, [prim(strByteLen, [S]), lit(int(1))])])"], "str"),
    ("f64.bits(X)", {"X": "f64"}, None, ["prim(fToBits(f64), [X])"], "u64"),
    ("f32.bits(X)", {"X": "f32"}, None, ["prim(fToBits(f32), [X])"], "u32"),
    ("char.scalar(C)", {"C": "char"}, None, "tr.no-kernel-mapping:char.scalar", None),
    ("set.elements(S)", {"S": ("adt", "std.Set", ("int",))}, None, ["ref(std.set.elements, [int]), S"], ("array", "int")),
    ("map.find(M, 1)", {"M": ("adt", "std.Map", ("int", "str"))}, None,
     ["ref(std.map.get, [int, str]), cmp(int), M, lit(int(1))", "con(eid.Option, [str], 'None', [])", "con(eid.Option, [str], 'Some', [MapFindV])"], ("adt", "eid.Option", ("str",))),
    ("set.union(S, S)", {"S": ("adt", "std.Set", ("int",))}, None, ["ref(std.set.union, [int]), cmp(int), S, S"], ("adt", "std.Set", ("int",))),
    ("array.all(Xs, X => X > 1)", {"Xs": ("array", "int")}, None, ["ref(std.array.all, [int]), fn(_, X, int, [], bool, prim(intLt", "Xs"], "bool"),
    ("array.any(Xs, X => X > K)", {"Xs": ("array", "int"), "K": "int"}, None, ["ref(std.array.any, [int]), fn(_, X, int, [], bool, prim(intLt, [K, X"], "bool"),
    ("array.count(Xs, X => array.any(Ys, Y => Y == X))", {"Xs": ("array", "int"), "Ys": ("array", "int")}, None,
     ["prim(arrLen(int), [app(ref(std.array.filter, [int]), fn(_, X, int, [], bool, app(ref(std.array.any, [int]), fn(_, Y, int, [], bool,"], "int"),
    ("array.map(Xs, X => X + 1)", {"Xs": ("array", "int")}, None, ["prim(arrMap(int, int), [Xs, fn(_, X, int, [], int, "], ("array", "int")),
    ("array.all(Xs, X => X > Z)", {"Xs": ("array", "int")}, None, "spec.free-variable-undeclared:Z", None),
    ("case(O, [ Some(V) => V, None() => 0 ])", {"O": ("adt", "eid.Option", ("int",))}, None, ["case(O, [[] => lit(int(0)), [V] => V])"], "int"),
    ("case(O, [ None => 0, Some(V) => V ])", {"O": ("adt", "eid.Option", ("int",))}, None, "spec.bare-constructor-pattern:None", None),
    # pattern binding in an `and` chain (mechanical-forms.md section 3.2)
    ("O == Some(V) and V > 1", {"O": ("adt", "eid.Option", ("int",))}, None,
     ["case(O, [[] => lit(bool(false)), [V] => prim(intLt, [lit(int(1)), V])])"], "bool"),
    ("K > 0 and O == Some(V) and V > K", {"O": ("adt", "eid.Option", ("int",)), "K": "int"}, None,
     ["case(O, [[] => lit(bool(false)), [V] => prim(intLt, [K, V])])"], "bool"),
    ("O == Some(K) and K > 1", {"O": ("adt", "eid.Option", ("int",)), "K": "int"}, None, ["prim(intLt, [lit(int(1)), K])"], "bool"),
    ("O == Some(_) and K > 1", {"O": ("adt", "eid.Option", ("int",)), "K": "int"}, None, ["case(O, [[] => lit(bool(false)), [_] =>"], "bool"),
    ("V > 1 and O == Some(V)", {"O": ("adt", "eid.Option", ("int",))}, None, "spec.free-variable-undeclared:V", None),
    ("O == Some(Some(V)) and V > 1", {"O": ("adt", "eid.Option", (("adt", "eid.Option", ("int",)),))}, None,
     ["case(O, [[] => lit(bool(false)), [Pat", "] => case(Pat", "[V] => prim(intLt, [lit(int(1)), V])"], "bool"),
    ("case(O, [ Some(V) => V, X => 0 ])", {"O": ("adt", "eid.Option", ("int",))}, None, ["case(O, [[] => lit(int(0)), [V] => V])"], "int"),
    ("array.all(Xs, X => X)", {"Xs": ("array", "int")}, None, "spec.ill-typed:int-vs-bool", None),
    ("int.to_text(N)", {"N": "int"}, None, ["prim(strOfInt, [N])"], "str"),
    ("u64.to_text(K)", {"K": "u64"}, None, ["prim(strOfInt, [prim(iToInt(u64), [K])])"], "str"),
    ("std.hash.blake3_derive_key(\"ctx\", Xs)", {"Xs": ("array", "u8")}, None, ["app(ref(std.hash.blake3_derive_key), lit(str(", "Xs)"], ("array", "u8")),
    ("std.hash.blake3(Xs)", {"Xs": ("array", "u8")}, None, ["app(ref(std.hash.blake3), Xs)"], ("array", "u8")),
    ("170141183460469231731687303715884105727", {}, "i128", ["prim(iOfInt(i128), [lit(int(170141183460469231731687303715884105727))])"], "i128"),
    ("170141183460469231731687303715884105728", {}, "i128", "spec.literal-out-of-range", None),
    ("T < 5", {"T": "i128"}, None, ["prim(intLt, [prim(iToInt(i128), [T]), "], "bool"),
    ("f64.pow(X, N)", {"X": "f64", "N": "int"}, None, ["app(ref(std.f64.powi), X, N)"], "f64"),
    ("f64.pow(X, 2.5)", {"X": "f64"}, None, "spec.ill-typed:f64-vs-int", None),
    ('unreachable("x.y")', {}, "int", ['fail(int, "x.y")'], "int"),
    ('unreachable("x.y")', {}, None, "tr.unreachable-without-type", None),
    ('unreachable', {}, "int", "spec.unknown-name:unreachable", None),
]


def do_selftest(a) -> int:
    u = Universe()
    build_builtins(u)
    for nm, ty in (("p.big", ("arrow", "int", "bool")), ("p.small", ("arrow", "u8", "bool")), ("p.above", ("arrow", "int", ("arrow", "int", "bool"))),
                   ("p.add", ("arrow", "int", ("arrow", "int", "int"))), ("p.less", ("arrow", "int", ("arrow", "int", "bool"))),
                   ("p.entry", ("arrow", "u8", "bool"))):
        u.defs[nm] = {"ty": ty, "hole": None, "file": "selftest"}
    tr = Tr(u)
    failed = 0
    for term, env, exp, want, wty in FIXTURES_ARRAYS:
        try:
            x, ty = tr.tr(nf.parse_term(term), env, exp)
            ok = not isinstance(want, str) and all(w in x for w in want) and ty == wty
            why = "" if ok else f"got {ty!r}: {x}"
        except Hole as h:
            ok = isinstance(want, str) and h.reason == want if hasattr(h, "reason") else isinstance(want, str) and want in str(h)
            why = "" if ok else f"hole {h}"
        if not ok:
            failed += 1
            print(f"FAIL {term}: {why}")
    print(f"selftest: {len(FIXTURES_ARRAYS) - failed}/{len(FIXTURES_ARRAYS)} fixtures pass")
    return 1 if failed else 0


# ------------------------------------------------------------------------------------------------
# self test (WG-6739): the ok outcome of a command decision table, on a one-file specification
# ------------------------------------------------------------------------------------------------

SELFTEST_CMD_OK = '# Fixture\n\n### type:AppState\n\n- **Owner:** ARCH\n\n```rust\npub struct AppState { pub n: u32 }\n```\n\n### type:Effect\n\n- **Owner:** ARCH\n\n```rust\npub enum Effect { Log(String), OpenExternal(String) }\n```\n\n### cmd:x.bump — Bump\n\n- **Satisfies:** REQ-X-001\n- **Gating:** REQ-X-001\n- **Effects:** eff:Log\n- **Limits:** none\n- **Payload:** `{ by: u32 }`\n- **Result:** `()`.\n- **Errors:** `err:x.zero`\n- **Undo:** none\n- **Surfaces:** none\n\n**Decision table.**\n\n| # | When | Outcome | Ref |\n|---|---|---|---|\n| 1 | `By == 0` | `err:x.zero` | `REQ-X-001` |\n| 2 | `true` | `ok(AppState(By), none(), [Log("bumped"), Log("twice")])` | `REQ-X-001` |\n'

SELFTEST_EMPTY_ENUM = ('# Fixture\n\n### type:Void\n\n- **Owner:** ARCH\n\n```rust\npub enum Void {}\n```\n\n'
                       '### type:Holder\n\n- **Owner:** ARCH\n\n```rust\npub enum Holder { Has(Void), Nothing }\n```\n')

SELFTEST_CMD_OK_HOLE = SELFTEST_CMD_OK.replace("ok(AppState(By), none()", "ok(missing.state(By), none()")

SELFTEST_CMD_OK_EACH = SELFTEST_CMD_OK.replace('[Log("bumped"), Log("twice")]', '[each(Items, I, Log(I))]').replace(
    "`{ by: u32 }`", "`{ by: u32, items: Vec<String> }`")


def _crit_fixture(acs: str) -> str:
    """A fixture file: one block of definitions, one requirement and the criteria `acs` (each `(id, verification, form block)`)."""
    out = ["# Fixture\n\n### REQ-RAS-001 — R\n\n- **Statement:** s\n- **Priority:** must\n\n",
           "```noema x.defs\ndef x.inc :: u32 -> u32.\nx.inc(N) := N + 1.\n\ndef gen.U :: u64 -> u64 -> u32.\ngen.U(S, I) := 7.\n\n"
           "def gen.W :: u64 -> u64 -> u8.\ngen.W(S, I) := 7.\n\n"
           "def gen.E :: u64 -> u64 -> u8 -> u32.\ngen.E(S, I, K) := 7.\n```\n\n"]
    for k, (ver, block) in enumerate(acs, 1):
        out.append(f"#### AC-RAS-001.{k} — c{k}\n\n- **Criterion:** c.\n- **Verification:** {ver}\n- **Class:** exact\n\n{block}\n")
    return "".join(out)


SELFTEST_CRIT_OK = _crit_fixture([
    ("property", "```formal\nstatement := all(N, u32, holds(x.inc(N) == N + 1)).\nevidence := sampled(gen.U, 100).\n```"),
    ("ui-interaction", "```test\nkind := ui_interaction.\ngiven := [rows(20)].\ndo := [click(\"ui:panel.layers\")].\nexpect := [envelopes == 0].\n```"),
    ("unit", "```formal\nstatement := holds(x.inc(1) == 2).\nevidence := concrete.\n```"),
    ("exhaustive", "```formal\nstatement := all(A, u8, holds(A =< 255)).\nevidence := exhaustive.\n```"),
    ("perf-regression", "```test\nkind := perf_regression.\nworkload := \"WL-FOR-M\".\nhardware := \"HW-A\".\npercentile := 95.\nthreshold := ms(16).\n```"),
    ("unit", "- **Formal:** ? which of the two rounding modes is meant"),
    ("property", "```formal\nstatement := all(N, u32, holds(x.inc(N) == N + 1)).\nevidence := sampled_share(gen.U, 200, 95).\n```"),
    ("property", "```formal\nstatement := all(K, u8, all(N, u32, holds(x.inc(N) == N + 1))).\nevidence := sampled_each(gen.E, 20).\n```"),
    ("perf-regression", "```test\nkind := counted.\nworkload := \"WL-FOR-M\".\nunit := \"cell_visit\".\nthreshold := at_most(4096).\n```"),
    ("perf-regression", "```test\nkind := perf_regression.\nworkload := \"WL-FOR-M\".\nhardware := \"HW-A\".\npercentile := [95, 99].\nthreshold := [ms(16), ms(20)].\n```"),
])
SELFTEST_CRIT_HOLES = _crit_fixture([
    ("property", "```formal\nstatement := all(N, u32, holds(x.missing(N) == N)).\nevidence := sampled(gen.U, 100).\n```"),
    ("property", "```formal\nstatement := all(N, u32, holds(x.inc(N) == N + 1)).\nevidence := sampled(gen.Nope, 100).\n```"),
    ("property", "```formal\nstatement := all(N, nosuch, holds(true)).\nevidence := exhaustive.\n```"),
    ("property", "```formal\nstatement := all(N, u32, holds(x.inc(N) == N + 1)).\nevidence := sampled(gen.W, 100).\n```"),
    ("property", "```test\nkind := property.\n```"),
])


def selftest() -> int:
    import tempfile
    fail = 0
    for name, text, want_in, want_holes in (
            ("ok row", SELFTEST_CMD_OK, ["'Ok', [app(ref($cmd.x.bump.out.2), By)]", "def $cmd.x.bump.value.2 :: unit.",
                                        "arrPush(adt(type:Effect, []))", "'Err', [lit(str(\"x.zero\"))]"], []),
            ("empty enum", SELFTEST_EMPTY_ENUM, ["type type:Void :: .", "derive type:Void :: [eq, cmp].", "Has(adt(type:Void, []))"], []),
            ("unstated pieces", SELFTEST_CMD_OK_HOLE, ["'Ok', [app(ref($cmd.x.bump.out.2), By)]"],
             ["spec.unknown-function:missing.state"]),
            ("criterion forms", SELFTEST_CRIT_OK,
             ['property AC-RAS-001.1 :: all(N, u32, holds(', '$evidence.ac_ras_001_1 :=', 'sampled(gen.U, 100, \\"AC-RAS-001.1\\")',
              'property AC-RAS-001.2 :: holds(ref($test.ac_ras_001_2)).', 'test.run:ui-interaction', '$test.ac_ras_001_2.row :=',
              'ui_interaction(given: [rows(20)], do: [click(\\"ui:panel.layers\\")], expect: [(envelopes == 0)])',
              'property AC-RAS-001.3 :: holds(', '$evidence.ac_ras_001_3 :=', 'property AC-RAS-001.4 :: all(A, u8, holds(',
              'perf_regression(workload: \\"WL-FOR-M\\", hardware: \\"HW-A\\", percentile: 95, threshold: ms(16))',
              'property AC-RAS-001.6 :: holds(hole(bool, "spec.criterion-formal-question")).',
              'sampled_share(gen.U, 200, 95, \\"AC-RAS-001.7\\")', 'sampled_each(gen.E, 20, \\"AC-RAS-001.8\\")',
              'counted(workload: \\"WL-FOR-M\\", unit: \\"cell_visit\\", threshold: at_most(4096))', 'test.run:counted',
              'perf_regression(workload: \\"WL-FOR-M\\", hardware: \\"HW-A\\", percentile: [95, 99], threshold: [ms(16), ms(20)])'],
             ["spec.criterion-formal-question"]),
            ("criterion holes", SELFTEST_CRIT_HOLES,
             ['property AC-RAS-001.1 :: holds(hole(bool, "spec.unknown-function:x.missing")).',
              'property AC-RAS-001.2 :: holds(hole(bool, "spec.unknown-function:gen.Nope")).',
              'property AC-RAS-001.3 :: holds(hole(bool, "spec.unknown-type:nosuch")).'],
             ["spec.unknown-function:x.missing", "spec.unknown-function:gen.Nope", "spec.unknown-type:nosuch",
              "spec.generator-type-mismatch:gen.W", "spec.formal-block-invalid:test-block-for-property"]),
            ("each effect", SELFTEST_CMD_OK_EACH, ["'Ok', [app(ref($cmd.x.bump.out.2), By, Items)]", "arrMap(str, adt(type:Effect, []))", "std.array.concat"], [])):
        with tempfile.TemporaryDirectory() as tmp:
            d = Path(tmp)
            (d / "spec" / "a").mkdir(parents=True)
            (d / "spec" / "a" / "x.md").write_text(text, encoding="utf-8")
            sys.argv = ["translate.py", "translate", "--spec", str(d / "spec"), "--out", str(d / "out")]
            import io
            import contextlib
            with contextlib.redirect_stdout(io.StringIO()):
                main()
            nl = (d / "out" / "nl" / "a" / "x.nl").read_text(encoding="utf-8")
            holes = [h["reason"] for h in json.loads((d / "out" / "holes.json").read_text(encoding="utf-8"))]
            for w in want_in:
                if w not in nl:
                    print(f"FAIL {name}: missing {w!r}")
                    fail += 1
            if "tr.cmd-ok-outcome-not-modelled" in holes or sorted(h for h in holes if not h.startswith("spec.criterion-is-prose")) != sorted(want_holes):
                print(f"FAIL {name}: holes {holes} want {want_holes}")
                fail += 1
    print("translate selftest:", "ok" if not fail else f"{fail} failures")
    return 1 if fail else 0


# ------------------------------------------------------------------------------------------------
# entity clauses (WG-6827)
# ------------------------------------------------------------------------------------------------

ENTITY_FIXTURE = """# Fixture

### type:App

- **Owner:** ARCH

```rust
pub struct App { pub projects: OrdMap<u64, Project>, pub open: OrdSet<u64>, pub cart: Cart }
```

### type:Project

- **Owner:** ARCH

```rust
pub struct Project { pub name: String, pub docs: OrdMap<u64, Doc>, pub order: Vec<u64> }
```

### type:Doc

- **Owner:** ARCH

```rust
pub struct Doc { pub title: String, pub parts: OrdMap<String, Part> }
```

### type:Part

- **Owner:** ARCH

```rust
pub enum Part { Wheel(u32), Frame(u32) }
```

### type:Cart

- **Owner:** ARCH

```rust
pub struct Cart { pub n: u32 }
```

```noema shop.lookups
def view.doc :: app -> u64 -> std.option(doc).
view.doc(A, D) := doc.lookup(A, 1, D).

def shop.has_project :: app -> u64 -> bool.
shop.has_project(A, P) := project.exists(A, P) and project.open.exists(A, P).

def shop.doc_total :: app -> u64 -> int.
shop.doc_total(A, P) := doc.count(A, P).

def shop.first_is_open :: app -> u64 -> bool.
shop.first_is_open(A, D) := case(doc.find(A, D), [ None() => false, Some(_) => true ]).
```

```noema shop.entities
entity project :: [of(project), in(app, [projects]), home(open, in(app, [open]), code("project.not_open")), code("project.not_found")].
entity doc :: [of(doc), in(project, [docs]), order([order]), unique(root)].
entity wheel :: [of(u32), in(doc, [parts, at("front"), as('Wheel')]), code("part.not_found")].
entity cart :: [of(cart), in(app, [cart])].
entity vdoc :: [of(doc), via(view.doc, key(u64)), home(stored, in(project, [docs]))].
entity vpart :: [of(part), in(vdoc, [parts]), unique(root)].

note unique(doc) :: satisfies(["REQ-ARCH-901"]).
note unique(vpart) :: doc("keys of parts are unique in a state").
```

### REQ-ARCH-901 — A requirement

- **Owner:** ARCH
"""

ENTITY_ARROW = {   # a hand-written copy of the expected signatures (Noema's LangTest.lean `entities` signatures, in this translator's types)
    "doc.lookup": "app, u64, u64 -> std.option(doc)", "doc.ids": "app, u64 -> array(u64)", "doc.find": "app, u64 -> std.option(doc)",
    "doc.index": "app, u64, u64 -> std.option(int)", "doc.known": "app, u64 -> bool", "doc.owner": "app, u64 -> std.option(u64)",
    "doc.path": "app, u64 -> std.option(u64)", "doc.ordered": "app, u64 -> array(u64)", "doc.count": "app, u64 -> int",
    "doc.get": "app, u64, u64 -> doc", "doc.check": "app, u64, u64 -> std.option(str)", "doc.all": "app, u64 -> array(doc)",
    "doc.has": "project, u64 -> bool", "doc.lookup_in": "project, u64 -> std.option(doc)", "doc.ids_in": "project -> array(u64)",
    "project.open.check": "app, u64 -> std.option(str)", "project.open.exists": "app, u64 -> bool", "project.open.ids": "app -> array(u64)",
    "project.open.count": "app -> int", "project.has": "app, u64 -> bool", "project.lookup": "app, u64 -> std.option(project)",
    "wheel.lookup": "app, u64, u64 -> std.option(u32)", "wheel.get": "app, u64, u64 -> u32", "wheel.lookup_in": "doc -> std.option(u32)",
    "cart.get": "app -> cart", "cart.lookup": "app -> std.option(cart)", "cart.exists": "app -> bool",
    "vdoc.lookup": "app, u64 -> std.option(doc)", "vdoc.get": "app, u64 -> doc", "vdoc.stored.exists": "app, u64, u64 -> bool",
    "vdoc.stored.ids": "app, u64 -> array(u64)",
    "vpart.lookup": "app, u64, str -> std.option(part)", "vpart.find": "app, str -> std.option(part)", "vpart.known": "app, str -> bool",
    "vpart.owner": "app, str -> std.option(u64)", "vpart.path": "app, str -> std.option(tuple(u64, u64))",
}
ENTITY_ABSENT = ("cart.ids", "cart.all", "cart.count", "wheel.count", "wheel.ids", "project.open.lookup", "project.open.get", "project.open.all",
                 "vdoc.ids", "vdoc.count", "vdoc.has", "vdoc.lookup_in", "project.ordered", "wheel.find")


def entity_selftest() -> int:
    import contextlib
    import io
    import tempfile
    fail = 0

    def run(text, extra=None):
        with tempfile.TemporaryDirectory() as tmp:
            d = Path(tmp)
            (d / "spec" / "a").mkdir(parents=True)
            (d / "spec" / "a" / "x.md").write_text(text, encoding="utf-8")
            sp = Spec(d / "spec")
            b = Builder(sp)
            b.pass1()
            sys.argv = ["translate.py", "translate", "--spec", str(d / "spec"), "--out", str(d / "out")]
            with contextlib.redirect_stdout(io.StringIO()):
                main()
            nlp = d / "out" / "nl" / "a" / "x.nl"
            nl = nlp.read_text(encoding="utf-8") if nlp.exists() else ""
            holes = [(h["id"], h["reason"]) for h in json.loads((d / "out" / "holes.json").read_text(encoding="utf-8"))]
            return b, nl, holes

    b, nl, holes = run(ENTITY_FIXTURE)
    if b.ent_errs:
        print("FAIL entity fixture refused:", b.ent_errs)
        return 1
    got = {n: (t, e) for e in b.ents.values() for n, t in e.members}
    for n, want in ENTITY_ARROW.items():
        if n not in got:
            print(f"FAIL entity: member {n} is not derived")
            fail += 1
            continue
        txt = ent_sig_text(b.u, b.ents, got[n][1], n, got[n][0]).replace(" -> ", "|", 0)
        ps, r = txt.rsplit(" -> ", 1)
        have = ", ".join(ps.split(" -> ")) + " -> " + r
        if have != want:
            print(f"FAIL entity: {n} :: {have}, want {want}")
            fail += 1
    for n in ENTITY_ABSENT:
        if n in got:
            print(f"FAIL entity: member {n} must not exist")
            fail += 1
    want_clauses = [
        'entity $project :: [of(adt(type:Project, [])), in(adt(type:App, []), [projects]), code("project.not_found"), home(open, in(adt(type:App, []), [open]), code("project.not_open"))].',
        'entity $doc :: [of(adt(type:Doc, [])), in($project, [docs]), code("doc.not_found"), unique(root), order([order])].',
        'entity $wheel :: [of(u32), in($doc, [parts, at(lit(str("front"))), as(\'Wheel\')]), code("part.not_found")].',
        'entity $cart :: [of(adt(type:Cart, [])), in(adt(type:App, []), [cart]), code("cart.not_found")].',
        'entity $vdoc :: [of(adt(type:Doc, [])), via($view.doc, key(u64)), code("vdoc.not_found"), home(stored, in($project, [docs]), code("vdoc.stored_not_found"))].',
        'entity $vpart :: [of(adt(type:Part, [])), in($vdoc, [parts]), code("vpart.not_found"), unique(root)].',
        "note $'doc#unique' :: satisfies([REQ-ARCH-901]).",
        "note $'vpart#unique' :: doc(\"keys of parts are unique in a state\")."]
    for w in want_clauses:
        if w not in nl:
            print(f"FAIL entity: the clause {w!r} is not emitted")
            fail += 1
    bad = [h for h in holes if h[1].startswith(("spec.unknown-function", "spec.unknown-type", "spec.call-arity", "spec.ill-typed", "tr.", "spec.entity", "lang."))
           or "duplicate" in h[1]]
    if bad:
        print("FAIL entity: the calls of the fixture's blocks do not type-check:", bad)
        fail += 1
    if "app(ref($doc.count), A, P)" not in nl or "app(ref($project.open.exists), A, P)" not in nl:
        print("FAIL entity: a call of a derived member is not emitted as a call of its id")
        fail += 1
    # a hand-written definition of a derived name is a duplicate, unless the clause lists the member in `except`
    dup = ENTITY_FIXTURE.replace("```noema shop.lookups\n", "```noema shop.lookups\ndef doc.count :: app -> u64 -> int.\ndoc.count(A, P) := 0.\n\n")
    b2, nl2, holes2 = run(dup)
    if "spec.duplicate-definition-name" not in [h[1] for h in holes2]:
        print("FAIL entity: a hand-written definition of a derived name is not a duplicate", holes2)
        fail += 1
    exc = dup.replace('order([order]), unique(root)]', 'order([order]), unique(root), except([count])]')
    b3, nl3, holes3 = run(exc)
    if any("duplicate" in h[1] for h in holes3) or "doc.count" in [n for e in b3.ents.values() for n, _ in e.members]:
        print("FAIL entity: except([count]) does not let the hand-written definition stand", holes3)
        fail += 1
    # refusals of the clause: a path that does not resolve, a cycle, a unique search that cannot enumerate its ancestors, a resolver of another type
    for name, clause, want in (
            ("a field the record lacks", "entity zz :: [of(doc), in(project, [nosuch])].", "lang.entity_home"),
            ("a sum type crossed without as", "entity zz :: [of(u32), in(doc, [parts, at(\"a\"), nosuch])].", "lang.entity_home"),
            ("a path that ends on another type", "entity zz :: [of(str), in(app, [cart])].", "lang.entity_home"),
            ("a set home given an element type other than its key", "entity zz :: [of(str), in(app, [open])].", "lang.entity_key"),
            ("a cycle", "entity zz :: [of(doc), in(yy, [docs])].\nentity yy :: [of(doc), in(zz, [docs])].", "lang.entity_cycle"),
            ("a unique search under a resolver with nothing to enumerate", "entity rb :: [of(doc), via(view.doc, key(u64))].\nentity rc :: [of(u32), in(rb, [parts, at(\"a\"), as('Wheel')])].\nentity zz :: [of(part), in(rb, [parts]), unique(root)].", "lang.entity_unique"),
            ("a resolver that is not declared", "entity zz :: [of(doc), via(view.nosuch, key(u64))].", "lang.entity_home")):
        text = ENTITY_FIXTURE.replace("note unique(doc)", clause + "\nnote unique(doc)", 1)
        b4, nl4, holes4 = run(text)
        why = [v for k, v in b4.ent_errs.items() if k in ("zz", "rc", "yy")]
        if not any(w.startswith(want) for w in why) or "zz" in {n.split(".")[0] for e in b4.ents.values() for n, _ in e.members}:
            print(f"FAIL entity: {name}: refusals {why}, want {want}")
            fail += 1
    print("entity selftest:", "ok" if not fail else f"{fail} failures")
    return 1 if fail else 0


# ------------------------------------------------------------------------------------------------
# the worked examples of the architecture encoders (WG-6764): the hexadecimal strings of the specification against an
# independent Python encoder (tools/eidovra-spec/worked_bytes.py), which does not use the noema blocks
# ------------------------------------------------------------------------------------------------

def worked_selftest() -> int:
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    sys.dont_write_bytecode = True
    import worked_bytes as wb
    fail = 0

    def check(name, got, want):
        nonlocal fail
        if got != want:
            print(f"FAIL worked example {name}: spec {want!r}, encoder {got!r}")
            fail += 1

    def row(path, start):
        text = (ROOT / "spec" / path).read_text(encoding="utf-8")
        for line in text.splitlines():
            if line.startswith("| " + start):
                cells = [c.strip() for c in line.strip().strip("|").split(" | ")]
                return [re.findall(r"`([^`]*)`", c) for c in cells]
        print(f"FAIL worked example: no row {start!r} in {path}")
        return None

    def hexs(spans):
        return "".join(x.replace(" ", "") for x in spans if re.fullmatch(r"[0-9a-f ]+", x) and len(x.replace(" ", "")) % 2 == 0)

    # BLAKE3 against the published vectors (empty input, "abc", a 1025-byte input, and derive-key of the empty input)
    check("blake3 empty", wb.blake3(b"").hex(), "af1349b9f5f9a1a6a0404dea36dcc9499bcb25c9adc112b7cc9a93cae41f3262")
    check("blake3 abc", wb.blake3(b"abc").hex(), "6437b3ac38465133ffb63b75273a8db548c558465d79db03fd359c6cd5bd9d85")
    check("blake3 1025", wb.blake3(bytes(i % 251 for i in range(1025))).hex(), "d00278ae47eb27b34faecf67b4fe263f82d5412916c1ffd97c8cb7fb814b8444")
    check("blake3 derive-key", wb.blake3_derive_key("BLAKE3 2019-12-27 16:29:52 test vectors context", b"").hex(),
          "2cc39783c223154fea8dfb7c1b1660f2ac2dcbd1c1de8277b0b0dd39b7e50d7d")

    inc = "architecture/incremental-computation.md"
    r = row(inc, "`GeneratorEval`, `Inline`")
    if r:
        pre = bytes.fromhex(hexs(r[1]))
        want = wb.canon_derived_job_output("GeneratorEval") + wb.identity_inline(bytes(range(32)))
        check("V-CACHE-KEY GeneratorEval preimage", pre, want)
        check("V-CACHE-KEY GeneratorEval key", wb.blake3(pre).hex(), r[2][0])
    r = row(inc, "`Compile`, `ByHash`")
    if r:
        pre = bytes.fromhex(hexs(r[1]))
        check("V-CACHE-KEY Compile preimage", pre, wb.canon_derived_job_output("Compile") + wb.identity_by_hash(b"\xab" * 32))
        check("V-CACHE-KEY Compile key", wb.blake3(pre).hex(), r[2][0])
    r = row(inc, "`canonical(JobOutput(SimRun))`")
    if r:
        check("canonical(JobOutput(SimRun))", wb.canon_derived_job_output("SimRun").hex(), r[1][0])
    r = row(inc, "`canon.varint` of")
    if r:
        check("varint", [wb.varint(n).hex() for n in (0, 127, 128, 300, 16384)], r[1])

    ej = "architecture/effects-jobs.md"
    for label, (actor, command, index) in (('{ "user", 1, 0 }', ("user", 1, 0)), ('{ "a.b-1", 300, 2 }', ("a.b-1", 300, 2))):
        r = row(ej, "`EffectId { actor, command, index }`" if False else "`" + label + "`")
        if not r:
            continue
        raw, h = wb.derive_job_id(actor, command, index)
        check(f"canonical(effect) {label}", wb.canon_effect_id(actor, command, index).hex(), r[1][0])
        check(f"derive-key hash {label}", h.hex(), r[2][0])
        check(f"Id {label}", f"Id({raw >> 64}, {raw & (2**64 - 1)})", r[3][0])

    cm = "physics/commands.md"
    frame = wb.step_job_input(b"\x11" * 32, 3, [b"\x07"], None)
    r = row(cm, "`enc.step_job_input` (57 bytes)")
    if r:
        check("step job input frame", frame.hex(), r[1][0])
        check("step job input length", len(frame), 57)
    r = row(cm, "`memo_key(JobOutput(SimRun), Inline(frame))`")
    if r:
        check("step cache key", wb.memo_key(wb.canon_derived_job_output("SimRun"), wb.identity_inline(frame)).hex(), r[1][0])
    print("worked examples:", "ok" if not fail else f"{fail} failures")
    return 1 if fail else 0


# ------------------------------------------------------------------------------------------------
# self test (WG-6781): the derived canonical encoders (serialization.md section 2.5). The fixture types give a struct, an enum with
# payloads, an Option, a Vec and a map; their emitted text is checked, and their bytes against worked_bytes.py, which does not use
# the translator's output. The holes are the named reasons of section 2.5 and the override block is taken instead of a derivation.
# ------------------------------------------------------------------------------------------------

CANON_FIXTURE = "\n".join([
    "# Fixture", "",
    "### type:Pt", "", "- **Owner:** ARCH", "", "```rust", "pub struct Pt { pub x: u32, pub name: String }", "```", "",
    "### type:Shape", "", "- **Owner:** ARCH", "", "```rust",
    "pub enum Shape { Dot, Line(Pt, u8), Named { label: Option<String> } }", "```", "",
    "### type:Bag", "", "- **Owner:** ARCH", "", "```rust",
    "pub struct Bag { pub items: Vec<u16>, pub index: OrdMap<String, u32> }", "```", "",
    "### type:Digest", "", "- **Owner:** ARCH", "", "```rust", "pub struct Digest(pub [u8; 2]);", "```", "",
    "### type:Tag", "", "- **Owner:** ARCH", "", "```rust", "pub struct Tag(pub [u8; 2]);", "```", "",
    "### type:Mode", "", "- **Owner:** ARCH", "", "```rust", "pub enum Mode { A = 1, B = 2 }", "```", "",
    "### type:Ints", "", "- **Owner:** ARCH", "", "```rust",
    "pub struct Ints { pub a: i8, pub b: i16, pub c: i32, pub d: i128, pub e: u128, pub f: [u8; 3] }", "```", "",
    "### type:Gen", "", "- **Owner:** ARCH", "", "```rust", "pub struct Gen<T> { pub v: T, pub xs: [T; 2] }", "```", "",
    "### type:Wrap", "", "- **Owner:** ARCH", "", "```rust",
    "pub struct Wrap { pub g: Gen<[u8; 2]>, pub h: Gen<Vec<u8>>, pub i: Ints }", "```", "",
    "```noema canon.encode.Tag", "def canon.encode.Tag :: tag -> array(u8).",
    "canon.encode.Tag(T) := case(T, [ Tag(B) => B ]).", "```", "",
])


def canon_selftest() -> int:
    import tempfile
    import io
    import contextlib
    rows = "\n".join(f"```noema {nm}\n{body}```\n" for nm, body in re.findall(
        r"```noema (canon\.[a-z0-9_.]+)\n(.*?)```", (ROOT / "spec" / "data-model" / "serialization.md").read_text(encoding="utf-8"),
        re.S) if not nm.startswith("canon.encode"))
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    sys.dont_write_bytecode = True
    import worked_bytes as wb
    fail = 0

    def check(name, got, want):
        nonlocal fail
        if got != want:
            print(f"FAIL canon {name}: want {want!r}, got {got!r}")
            fail += 1

    with tempfile.TemporaryDirectory() as tmp:
        d = Path(tmp)
        (d / "spec" / "a").mkdir(parents=True)
        (d / "spec" / "a" / "x.md").write_text(CANON_FIXTURE + "\n" + rows, encoding="utf-8")
        sys.argv = ["translate.py", "translate", "--spec", str(d / "spec"), "--out", str(d / "out")]
        with contextlib.redirect_stdout(io.StringIO()):
            main()
        nl = (d / "out" / "nl" / "a" / "x.nl").read_text(encoding="utf-8")
        holes = {h["id"]: h["reason"] for h in json.loads((d / "out" / "holes.json").read_text(encoding="utf-8"))}
    for want in ("def $canon.encode.Pt :: arrow(adt(type:Pt, []), [], array(u8)).",
                 "def $canon.encode.Shape :: arrow(adt(type:Shape, []), [], array(u8)).",
                 "def $canon.encode.Bag :: arrow(adt(type:Bag, []), [], array(u8)).",
                 "def $canon.encode.Tag :: arrow(adt(type:Tag, []), [], array(u8))."):
        check("declared " + want.split()[1], want in nl, True)
    # struct: the field encoders in declaration order; enum: the index, then the payload; Option: index 0 or 1 then the value
    # the variable numbers of the text are not fixed, so the shapes are matched with a back-reference
    check("struct Pt", re.search(r"\[(C\d+), (C\d+)\] => app\(ref\(\$canon\.join\), prim\(arrPush\(array\(u8\)\), "
          r"\[prim\(arrPush\(array\(u8\)\), \[prim\(arrEmpty\(array\(u8\)\), \[\]\), app\(ref\(\$canon\.varint\), "
          r"prim\(iToInt\(u32\), \[\1\]\)\)\]\), app\(ref\(\$canon\.str\), \2\)\]\)\)", nl) is not None, True)
    check("enum index 1", "app(ref($canon.varint), lit(int(1)))" in nl and re.search(r"ref\(\$canon\.encode\.Pt\), C\d+", nl) is not None, True)
    check("option index 1", re.search(r"lit\(int\(1\)\)\)\]\), app\(ref\(\$canon\.str\), C\d+\)", nl) is not None, True)
    check("vec and map", "app(ref($canon.list), prim(arrMap(" in nl and "case(C" in nl, True)
    check("override kept", "canon.encode.Tag(T) :=" in nl and "canon.encode.Tag(_)" not in nl, True)
    check("holes", {k: v for k, v in holes.items() if k.startswith("$canon.encode.")} == {
        "$canon.encode.Mode": "spec.canon-discriminant-not-position"}, True)
    # the instances of generic types (section 2.5): one encoder per instantiation, named by its arguments, with the fixed array
    # `[u8; 2]` named `Arr_u8` and the vector `Vec<u8>` named `Vec_u8`
    for want in ("def $canon.encode.Gen.Arr_u8 :: arrow(adt(type:Gen, [array(u8)]), [], array(u8)).",
                 "def $canon.encode.Gen.Vec_u8 :: arrow(adt(type:Gen, [array(u8)]), [], array(u8))."):
        check("instance declared " + want.split()[1], want in nl, True)
    check("fixed array has no count", "app(ref($canon.join), prim(arrMap(" in nl
          and "app(ref($canon.list), prim(arrMap(" in nl, True)
    check("Wrap calls the instances", "app(ref($canon.encode.Gen.Arr_u8), C" in nl and "app(ref($canon.encode.Gen.Vec_u8), C" in nl, True)
    # the bytes: the independent encoders against hexadecimal strings computed by hand from the rules of section 2
    check("Pt", wb.der_pt(300, "ab").hex(), "ac02026162")
    check("Shape Dot", wb.der_shape(("Dot",)).hex(), "00")
    check("Shape Line", wb.der_shape(("Line", (0, ""), 7)).hex(), "01000007")
    check("Shape Named none", wb.der_shape(("Named", None)).hex(), "0200")
    check("Shape Named some", wb.der_shape(("Named", "x")).hex(), "02010178")
    check("Bag", wb.der_bag([1, 300], {"b": 2, "a": 1}).hex(), "0201ac0202016101016202")
    check("Digest", wb.varint(0) and bytes([1, 2]).hex(), "0102")
    check("Ints", wb.der_ints(-1, -64, 1, -1, 300, [1, 2, 3]).hex(), "017f0201ac02010203")
    check("Gen<[u8; 2]>", wb.der_gen_arr([1, 2], [[3, 4], [5, 6]]).hex(), "010203040506")
    check("Gen<Vec<u8>>", wb.der_gen_vec([7], [[8], [9]]).hex(), "010701080109")
    # the worked rows of serialization.md section 2.6, read from its table and recomputed from the rules
    spec_text = (ROOT / "spec" / "data-model" / "serialization.md").read_text(encoding="utf-8")
    sec = spec_text[spec_text.index("### 2.6 Worked examples"):spec_text.index("### REQ-DATA-023")]
    rows = re.findall(r"^\| `([^`]+)` \| `([^`]+)` \| `([^`]+)` \|$", sec, re.M)
    check("worked rows present", len(rows) >= 10, True)
    for ty, val, bts in rows:
        got = " ".join(f"{b:02X}" for b in wb.row_bytes(ty, val))
        check(f"worked {ty} {val}", got, bts)
    print("canon selftest:", "ok" if not fail else f"{fail} failures")
    return 1 if fail else 0


APP_ROOTS = ("$app.init", "$app.step", "$app.view")   # the three definitions the application is emitted from (eid.impl.app.*)
# the layout rule (view-models.md section 1, REQ-UI-112) and its per-panel form (palettes.md): not reached from the application, but a
# rule that cannot be translated checks nothing, so roots-check holds them to the same standard (WG-6861)
LAYOUT_ROOTS = ("$view.tree_clear_in", "$view.palette_clear_in")
_NL_NAME = r"\$'[^']+'|\$[A-Za-z0-9_.]+|(?:type|cmd|qry|ui):[A-Za-z0-9_.]+"
_NL_REF = re.compile(_NL_NAME)
_NL_HEAD = re.compile(rf"^(?:def|type) ({_NL_NAME})")
_NL_HOLE = re.compile(r'hole\([^"]*"([^"]*)"\)')


def roots_closure(nl_dir: Path, roots=APP_ROOTS, members=frozenset()):
    """Walk the translated units from the app roots over `$name` and `type:Name` references. Returns (visited, holes, undeclared):
    the definitions reached, `{definition: [reason, ...]}` for each reached definition that holds a hole, and
    `{name: [referrer, ...]}` for each referenced name no unit defines (WG-6860). `members` are the names the entity clauses derive
    (`entities.txt`: `layer.count`, `sprite.owner`), which the store defines when the units are committed."""
    blocks: dict[str, str] = {}
    for f in sorted(nl_dir.rglob("*.nl")):
        cur, buf = [], []
        def flush():
            for nm in cur:
                blocks[nm] = "\n".join(buf)
        for ln in f.read_text(encoding="utf-8").split("\n") + [""]:
            if not ln.strip():
                flush(); cur, buf = [], []
                continue
            m = _NL_HEAD.match(ln)
            if m:
                cur.append(m.group(1))
            buf.append(ln)
    seen, stack = set(), list(roots)
    holes: dict[str, list] = {}
    undeclared: dict[str, list] = defaultdict(list)
    referrer: dict[str, str] = {}
    while stack:
        n = stack.pop()
        if n in seen:
            continue
        seen.add(n)
        if n not in blocks:
            if n.lstrip("$").strip("'") in members:
                continue
            undeclared[n].append(referrer.get(n, "(root)"))
            continue
        text = blocks[n]
        hs = _NL_HOLE.findall(text)
        text = re.sub(r'"[^"]*"', '""', text)
        if hs:
            holes[n] = sorted(set(hs))
        for r in _NL_REF.findall(text):
            if r != n and r not in seen:
                referrer.setdefault(r, n)
                stack.append(r)
    return seen, holes, undeclared


def do_roots_check(a) -> int:
    """Translate the whole specification and fail when the three application roots (`app.init`, `app.step`, `app.view`) reach a
    hole or a name no unit defines: such a specification cannot be emitted (WG-6860). No store, no base: translation and a walk
    of the translated units."""
    import tempfile
    out = Path(a.out) if a.out else Path(tempfile.mkdtemp(prefix="eid-roots-"))
    class A: pass
    t = A(); t.spec = a.spec; t.out = str(out); t.only = None; t.area_depth = 2; t.top = "0"; t.promote_concrete = False
    import contextlib, io
    with contextlib.redirect_stdout(io.StringIO()):
        do_translate(t)
    members = {ln.split(" :: ", 1)[0] for ln in (out / "entities.txt").read_text(encoding="utf-8").splitlines() if " :: " in ln}
    seen, holes, undeclared = roots_closure(out / "nl", roots=APP_ROOTS + LAYOUT_ROOTS, members=members)
    for n, rs in sorted(holes.items()):
        for r in rs:
            print(f"ROOTS HOLE {n}: {r}")
    for n, rs in sorted(undeclared.items()):
        print(f"ROOTS UNDECLARED {n}: referenced by {', '.join(sorted(set(rs))[:3])}")
    reasons = sorted({r for rs in holes.values() for r in rs})
    print(f"roots-check: {len(seen)} definitions reached from {', '.join(APP_ROOTS + LAYOUT_ROOTS)}; {len(holes)} with holes ({len(reasons)} distinct reasons), {len(undeclared)} undeclared names")
    for r in reasons:
        print(f"  reason {r}")
    return 1 if holes or undeclared else 0


def main() -> int:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    t = sub.add_parser("translate")
    t.add_argument("--spec", default=str(ROOT / "spec"))
    t.add_argument("--out", required=True)
    t.add_argument("--only", action="append")
    t.add_argument("--area-depth", type=int, default=2)
    t.add_argument("--top", default="25")
    t.add_argument("--promote-concrete", action="store_true", help="emit a `concrete` formal statement as a `contract` with `decide` evidence")
    en = sub.add_parser("entities")
    en.add_argument("--spec", default=str(ROOT / "spec"))
    en.add_argument("--out", required=True)
    r = sub.add_parser("report")
    r.add_argument("--out", required=True)
    r.add_argument("--area-depth", type=int, default=2)
    for nm in ("check", "commit"):
        c = sub.add_parser(nm)
        c.add_argument("--out", required=True)
        c.add_argument("--db", required=True)
        c.add_argument("--noema", default=None, help="the noema-lang to run (default: the one built from the commit of noema-pin.txt)")
        c.add_argument("--timeout", default="1800")
        c.add_argument("--verbose", action="store_true")
        c.add_argument("--root", action="append", help="only this spec file (prefix) and what it depends on")
        if nm == "commit":
            c.add_argument("--base", default=None, help="copy this store to --db first (a fresh store holding the spec notes)")
            c.add_argument("--run-dir", default=None, help="where the traces and progress.json go (default OUT/runs/RUN)")
            c.add_argument("--run-id", default=None, help="the telemetry run id shared by every process of the run")
            c.add_argument("--batch-size", default="40", help="units committed by one noema-lang session (one store load)")
            c.add_argument("--mem", default=str(8 * 10**9), help="the memory cap of each unit's job, in bytes")
            c.add_argument("--wall", default=None, help="stop the run (killing the unit in progress) after this many seconds")
            c.add_argument("--order", default=None, help="a JSON file: the units to commit, in this order, each a list of spec files "
                                                         "(default: the dependency order of `commit_order`); the landing step's incremental commit uses it")
    rc_ = sub.add_parser("roots-check", help="translate the spec and fail when the app roots reach a hole or an undeclared name")
    rc_.add_argument("--spec", default=str(ROOT / "spec"))
    rc_.add_argument("--out", default=None, help="keep the translation here (default: a temporary directory)")
    sub.add_parser("selftest")
    su = sub.add_parser("std-ui", help="regenerate std-ui-types.txt from `<noema-lang> std`")
    su.add_argument("--noema", required=True)
    pr = sub.add_parser("progress")
    pr.add_argument("run_dir")
    a = ap.parse_args()
    if a.cmd in ("check", "commit") and a.noema is None:
        import noema_pin
        try:
            a.noema = str(noema_pin.pinned_noema_lang())
        except noema_pin.Refused as f:
            print(f"REFUSED {f}", flush=True)
            return 2
    return {"translate": do_translate, "entities": do_entities, "check": do_check, "commit": do_commit, "report": do_report, "roots-check": do_roots_check,
            "progress": lambda a: show_progress(Path(a.run_dir)), "std-ui": do_std_ui,
            "selftest": lambda a: max(do_selftest(a), selftest(), entity_selftest(), worked_selftest(), canon_selftest())}[a.cmd](a)


if __name__ == "__main__":
    sys.exit(main())
