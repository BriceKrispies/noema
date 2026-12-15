#!/usr/bin/env python3
"""The names the formal criteria use, and which of them the specification defines (WG-6982).

    python -I docs/criterion-harness/names.py SPEC_ROOT TRANSLATION_DIR OUT.jsonl

TRANSLATION_DIR is the output of `tools/eidovra-spec/translate.py translate`.  For every AC- or INV- section with a
`formal` block, one JSON line: id, file, area, verification word, statement and evidence text, the quantified types,
the generators, and every name the block uses split into `defined` (a definition, table function, type, constructor,
field or limit of the translation, or a primitive of mechanical-forms section 2) and `undefined`.
"""
from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
import noema_forms as nf  # noqa: E402

HEAD = re.compile(r"^(#{2,6})\s+((?:AC|INV)-[A-Z0-9]+-[0-9A-Za-z.]+)")
PRIM_PREFIX = ("array.", "str.", "f64.", "int.", "u64.", "i64.", "u32.", "i32.", "u8.", "v3.", "map.", "rand.", "seed.")
# names the translator resolves itself (special cases of tools/eidovra-spec/translate.py)
TR_BUILTINS = {"fst", "snd", "pair", "triple", "tuple", "max", "min", "math.pi", "math.abs", "math.max", "math.min", "math.sqrt",
               "option.is_none", "option.is_some", "pow", "pow2", "atan2", "log", "round_half_even", "round_half_even_div",
               "draw_u64", "draw_unit_f64", "is_finite", "char.is_whitespace", "float.abs", "float.of"}
STMT_WORDS = TR_BUILTINS | {"all", "holds", "case", "not_err", "Ok", "Err", "Some", "None", "true", "false", "unreachable", "is",
              "sampled", "sampled_share", "sampled_each", "timed", "universal", "exhaustive", "concrete", "static",
              "and", "or", "xor", "rem", "min", "max", "abs", "not"}


def snake(name: str) -> str:
    s = re.sub(r"([a-z0-9])([A-Z])", r"\1_\2", name)
    return re.sub(r"([A-Z]+)([A-Z][a-z])", r"\1_\2", s).lower()


state_takers: set = set()


def known_names(tr: Path):
    defs, types, fields, ctors = set(), set(), set(), set()
    for f in (tr / "nl").rglob("*.nl"):
        for line in f.read_text(encoding="utf-8").splitlines():
            m = re.match(r"^def (\$'?[^ ']+'?|cmd:[\w.]+|qry:[\w.]+) ::", line)
            if m:
                nm = m.group(1).lstrip("$").strip("'")
                defs.add(nm)
                if "adt(type:AppState, [])" in line.split("::", 1)[1] and not nm.startswith(("cmd:", "qry:")):
                    state_takers.add(nm)
                continue
            m = re.match(r"^type (type:\w+|\$'?\w+'?) :: (.*)$", line)
            if m:
                tn = m.group(1).replace("type:", "").lstrip("$").strip("'")
                types.add(snake(tn))
                types.add(tn)
                for c in re.findall(r"(?:^|\| )'?(\w+)'?\(", m.group(2)):
                    ctors.add(c)
                for fl in re.findall(r"(\w+): ", m.group(2)):
                    fields.add(fl)
    return defs, types, fields, ctors


def walk(t, out, quant):
    if not isinstance(t, tuple) or not t:
        return
    if t[0] == ":" and t[1][0] == "atom" and t[1][1] in ("cmd", "qry"):
        r = t[2]
        if r[0] == "call":
            out.append(t[1][1] + ":" + r[1])
            for a in r[2]:
                walk(a, out, quant)
        elif r[0] == "atom":
            out.append(t[1][1] + ":" + r[1])
        return
    if t[0] == ":" and t[1][0] == "atom" and t[1][1] == "err":
        return
    if t[0] == "call":
        if t[1] == "all" and len(t[2]) == 3:
            ty = t[2][1]
            quant.append(ty[1] if ty[0] in ("atom", "call") else str(ty))
            if ty[0] == "call":   # a refinement's bounds may name limits; its type arguments are types, not names
                tmp = []
                for a in ty[2]:
                    walk(a, tmp, [])
                out.extend(x for x in tmp if x.startswith("limit."))
            walk(t[2][2], out, quant)
            return
        out.append(t[1])
        for a in t[2]:
            walk(a, out, quant)
    elif t[0] == "atom":
        out.append(t[1])
    elif t[0] == "list":
        for a in t[1]:
            walk(a, out, quant)
    else:
        for a in t[1:]:
            walk(a, out, quant)


def criteria(spec: Path):
    for f in sorted(spec.rglob("*.md")):
        rel = f.relative_to(spec).as_posix()
        if rel.startswith("traceability/"):
            continue
        lines = f.read_text(encoding="utf-8").splitlines()
        for i, line in enumerate(lines):
            m = HEAD.match(line)
            if not m:
                continue
            first, end = nf.section_of(lines, i)
            blocks = nf.criterion_blocks(lines, first, end)
            sec = "\n".join(lines[i:end])
            ver = re.search(r"\*\*Verification:\*\*\s*`?([\w-]+)", sec)
            crit = re.search(r"\*\*(?:Criterion|Statement):\*\*\s*(.*)", sec)
            yield {"id": m.group(2), "file": rel, "line": i + 1, "area": rel.split("/")[0],
                   "verification": ver.group(1).lower() if ver else "",
                   "criterion": crit.group(1) if crit else "",
                   "blocks": blocks}


def main() -> int:
    spec, tr, out = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3])
    defs, types, fields, ctors = known_names(tr)
    sys.path.insert(0, str(ROOT / "tools" / "eidovra-spec"))
    import translate  # noqa: E402
    seen, _, _ = translate.roots_closure(tr / "nl")
    app = {n.lstrip("$").strip("'") for n in seen}
    rows = []
    for c in criteria(spec):
        b = [x for x in c.pop("blocks") if x[0] == "formal"]
        if not b:
            continue
        text = b[0][1]
        row = dict(c, text=text)
        try:
            cl = nf.parse_formal(text)
        except nf.FormError as e:
            row["parse_error"] = str(e)
            rows.append(row)
            continue
        names, quant = [], []
        walk(cl["statement"], names, quant)
        ev_names = []
        walk(cl["evidence"], ev_names, [])
        gens = sorted({n for n in ev_names if n.startswith("gen.")})
        used = []
        for n in names + gens:
            if n not in used:
                used.append(n)
        definedn, undefined = [], []
        for n in used:
            if n in defs or n in STMT_WORDS or n.startswith(PRIM_PREFIX) or n in fields or n in ctors or n in types:
                definedn.append(n)
            elif n[:1].isupper():
                undefined.append(n)
            else:
                undefined.append(n)
        qt = [q for q in quant]
        row["app_reached"] = [n for n in definedn if n in app]
        row["takes_state"] = [n for n in definedn if n in state_takers]
        row.update(quantified=qt, quantified_undefined=[q for q in qt if q not in types and not q.startswith(("array", "int", "u", "i", "f64", "bool", "str", "id"))],
                   generators=gens, defined=definedn, undefined=undefined,
                   evidence=re.sub(r"\s+", " ", re.search(r"evidence\s*:=\s*(.*)", text, re.S).group(1)).strip()[:200])
        rows.append(row)
    with out.open("w", encoding="utf-8") as fh:
        for r in rows:
            fh.write(json.dumps(r) + "\n")
    und = [n for r in rows for n in r.get("undefined", [])]
    print(f"formal criteria {len(rows)}; with an undefined name {sum(1 for r in rows if r.get('undefined') or r.get('quantified_undefined'))}; "
          f"distinct undefined names {len(set(und))}; uses {len(und)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
