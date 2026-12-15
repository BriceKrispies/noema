#!/usr/bin/env python3
"""Load an Eidovra spec export into a Noema store through the API (WG-6671).

Everything enters the store as txn.commit requests over the JSON-RPC
interface (no direct SQLite writes), so the whole ingestion is
agent-controllable and every object is kernel-checked at commit:

  * every definition/deficiency -> a `note` object eid.spec.<slug> whose
    text is the record JSON (fields, Rust blocks, references, body hash;
    the full prose is the Layer-1 source object at file:line),
  * every type: whose Rust declaration is a plain struct/enum over
    translatable field types -> an ADT object eid.type.<Name>;
    anything else is a named refusal in the report,
  * cmd:/qry: records whose Payload record maps wholly onto command
    schema fields (int/str/path) -> the eid.cmdschema object.

    python tools/eidovra-spec/load_store.py --export spec-export.json --db eidovra.db
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
from collections import Counter
from pathlib import Path


class Rpc:
    def __init__(self, exe: str, db: str):
        self.p = subprocess.Popen([exe, "--db", db, "rpc"], stdin=subprocess.PIPE,
                                  stdout=subprocess.PIPE, text=True, encoding="utf-8",
                                  bufsize=1)
        self.n = 0

    def call(self, method: str, params: dict) -> dict:
        self.n += 1
        req = {"jsonrpc": "2.0", "id": self.n, "method": method, "params": params}
        self.p.stdin.write(json.dumps(req, ensure_ascii=False) + "\n")
        self.p.stdin.flush()
        line = self.p.stdout.readline()
        if not line:
            raise SystemExit(f"noema rpc died on {method}")
        resp = json.loads(line)
        if "error" in resp:
            raise SystemExit(f"{method} failed: {json.dumps(resp['error'])[:500]}")
        return resp.get("result", {})

    def close(self):
        try:
            self.p.stdin.close()
            self.p.wait(timeout=30)
        except Exception:
            self.p.kill()


# ---------------------------------------------------------------- Rust types

PRIMS = {"u8", "u16", "u32", "u64", "u128", "i8", "i16", "i32", "i64", "i128",
         "bool", "char", "f32", "f64"}


def _balanced(s: str, i: int, op: str, cl: str):
    depth = 0
    for j in range(i, len(s)):
        if s[j] == op:
            depth += 1
        elif s[j] == cl:
            depth -= 1
            if depth == 0:
                return s[i + 1:j], j + 1
    return s[i + 1:], len(s)


def _split_top(inner: str) -> list[str]:
    out, depth, cur, i = [], 0, [], 0
    while i < len(inner):
        c = inner[i]
        if c == "-" and inner[i:i + 2] == "->":
            cur.append("->"); i += 2; continue
        if c in "([{<":
            depth += 1
        elif c in ")]}>":
            depth -= 1
        if c == "," and depth == 0:
            out.append("".join(cur)); cur = []
        else:
            cur.append(c)
        i += 1
    if "".join(cur).strip():
        out.append("".join(cur))
    return out


def _strip_attrs(s: str) -> str:
    s = re.sub(r"#\[[^\]]*\]", " ", s)
    s = re.sub(r"//.*", "", s)
    return s.strip()


def adt(name: str, args: list) -> dict:
    return {"adt": [name, args]}


def translate_ty(s: str, params: dict[str, int], census: set[str]):
    """Rust type text -> kernel Ty JSON. Returns (ty, None) or (None, reason)."""
    s = _strip_attrs(s)
    s = re.sub(r"^(pub(\([^)]*\))?\s+)+", "", s).strip()
    if not s:
        return None, "empty-type"
    if re.search(r"'[a-zA-Z_]", s):
        return None, "lifetime"
    if s.startswith("&"):
        return None, "reference"
    if "->" in s or s.startswith("dyn ") or s.startswith("impl ") or "+" in s:
        return None, "trait-object-or-fn"
    if s in PRIMS:
        return s, None
    if s in ("String", "str", "SmolStr", "ArcStr"):
        return "str", None
    if s in ("PathBuf", "Path"):
        return None, "path-type"
    if s.startswith("[") or s.startswith("("):
        return None, "fixed-array-or-tuple"
    if s.startswith("unsafe") or s.startswith("extern"):
        return None, "unsafe-or-extern"
    body = s
    if body.startswith("::"):
        body = body[2:]
    if "::" in body:
        body = body.rsplit("::", 1)[-1].strip()
        if "<" in s:  # keep generic args from the last segment text
            lt = s.rfind("<")
            body = s[s.rfind("::") + 2:lt].strip() + s[lt:] if lt >= 0 else body
    if "<" in body:
        lt = body.index("<")
        if not body.endswith(">"):
            return None, "malformed-generic"
        base = body[:lt].strip()
        inner = body[lt + 1:-1]
        args = []
        for piece in _split_top(inner):
            t, err = translate_ty(piece, params, census)
            if err:
                return None, f"generic-arg:{err}"
            args.append(t)
        if base == "Vec":
            if len(args) != 1:
                return None, "vec-arity"
            return {"array": args[0]}, None
        if base == "Option" and len(args) == 1:
            return adt("eid.Option", args), None
        if base == "Result" and len(args) == 2:
            return adt("eid.Result", args), None
        if base in ("Box", "Arc", "Rc") and len(args) == 1:
            return args[0], None
        if base in params:
            return None, "generic-param-applied"
        if base in ("Cell", "RefCell", "Mutex", "RwLock", "HashMap", "BTreeMap", "HashSet", "BTreeSet", "OrdMap"):
            return None, f"interior-or-map:{base}"
        if base and base[0].isupper():
            return adt(f"eid.type.{base}", args), None
        return None, f"unknown-generic:{base}"
    name = body.strip()
    if name in params:
        return {"tvar": params[name]}, None
    if name in census:
        return adt(f"eid.type.{name}", []), None
    if name and name[0].isupper():
        return adt(f"eid.type.{name}", []), None
    return None, f"unknown-type:{name}"


def translate_decl(rust: str, want: str, census: set[str]):
    """One type: record's Rust text -> (adt object, None) | (None, reason)."""
    code = "\n".join(ln for ln in rust.splitlines() if not ln.strip().startswith("//"))
    code = _strip_attrs(code)
    m = re.search(rf"\b(struct|enum|union)\s+{re.escape(want)}\b", code)
    if not m:
        return None, "no-declaration"
    kw = m.group(1)
    if kw == "union":
        return None, "union"
    k = m.end()
    params: dict[str, int] = {}
    while k < len(code) and code[k].isspace():
        k += 1
    if k < len(code) and code[k] == "<":
        inner, k = _balanced(code, k, "<", ">")
        pieces = _split_top(inner)
        for idx, piece in enumerate(pieces):
            p = piece.strip()
            mm = re.match(r"^([A-Za-z_]\w*)\s*(=.*)?$", p)
            if not mm:
                return None, "generic-bounds"
            params[mm.group(1)] = idx
        if any(":" in p or "+" in p for p in pieces):
            return None, "generic-bounds"
    while k < len(code) and code[k].isspace():
        k += 1
    if code.startswith("where", k):
        return None, "where-clause"
    if k >= len(code):
        return None, "no-body"
    ctors = []
    if code[k] == "{":
        inner, _ = _balanced(code, k, "{", "}")
        if kw == "struct":
            fields = []
            for piece in _split_top(inner):
                piece = _strip_attrs(piece)
                piece = re.sub(r"^(pub(\([^)]*\))?\s+)+", "", piece)
                mm = re.match(r"^([A-Za-z_]\w*)\s*:\s*(.+)$", piece, re.S)
                if not mm:
                    return None, "struct-field-shape"
                t, err = translate_ty(mm.group(2), params, census)
                if err:
                    return None, err
                fields.append(t)
            ctors = [{"name": "Mk", "fields": fields}]
        else:
            for piece in _split_top(inner):
                piece = _strip_attrs(piece)
                piece = re.split(r"\s+as\s+", piece)[0]
                head = re.split(r"\s*=\s*", piece)[0].strip()
                mm = re.match(r"^([A-Za-z_]\w*)\s*(\((.*)\)|\{(.*)\})?$", head, re.S)
                if not mm:
                    return None, "enum-variant-shape"
                fields = []
                payload = mm.group(3) if mm.group(3) is not None else mm.group(4)
                if payload:
                    for sub in _split_top(payload):
                        sub = _strip_attrs(sub)
                        fm = re.match(r"^([A-Za-z_]\w*)\s*:\s*(.+)$", sub, re.S)
                        t, err = translate_ty(fm.group(2) if fm else sub, params, census)
                        if err:
                            return None, err
                        fields.append(t)
                ctors.append({"name": mm.group(1), "fields": fields})
    elif code[k] == "(":
        inner, _ = _balanced(code, k, "(", ")")
        fields = []
        for piece in _split_top(inner):
            t, err = translate_ty(piece, params, census)
            if err:
                return None, err
            fields.append(t)
        ctors = [{"name": "Mk", "fields": fields}]
    elif code[k] == ";":
        ctors = [{"name": "Mk", "fields": []}]
    else:
        return None, "decl-shape"
    if not ctors:
        return None, "no-constructors"
    return {"type": {"arity": len(params), "ctors": ctors}}, None


CMD_INT = {"int", "i8", "i16", "i32", "i64", "u8", "u16", "u32", "u64"}


def cmdschema_command(rec: dict):
    payload = rec["fields"].get("Payload", "").strip()
    if payload in ("`()`", "()", "-", ""):
        return {"name": rec["id"], "fields": []}, None
    i = payload.find("{")
    if i < 0:
        return None, "no-payload-record"
    inner, _ = _balanced(payload, i, "{", "}")
    fields = []
    for piece in _split_top(inner):
        piece = _strip_attrs(piece)
        mm = re.match(r"^([A-Za-z_]\w*)\s*:\s*(.+)$", piece, re.S)
        if not mm:
            return None, "payload-field-shape"
        ty = mm.group(2).strip()
        if ty in CMD_INT:
            fields.append({"name": mm.group(1), "ty": "int"})
        elif ty in ("String", "str", "SmolStr"):
            fields.append({"name": mm.group(1), "ty": "str"})
        elif ty == "PathBuf":
            fields.append({"name": mm.group(1), "ty": "path"})
        else:
            return None, f"payload-field-type:{ty}"
    return {"name": rec["id"], "fields": fields}, None


def plan(doc: dict):
    """What the export becomes in the store: (root_ops, [(spec id, note op)], [deficiency note op], refusals, refusal_detail, type_objs, commands).

    `root_ops` are the root object, `eid.Option`, `eid.Result`, the translated type ADTs and the command schema; they depend on
    the type and cmd records only.  Every other definition is one note, `[(id, op)]`, independent of the others."""
    records = doc["definitions"]
    census = {r["id"].split(":", 1)[1] for r in records if r["kind"] == "type" and ":" in r["id"]}

    refusals: Counter = Counter()
    refusal_detail: dict[str, list] = {}
    def refuse(reason: str, ident: str):
        refusals[reason] += 1
        refusal_detail.setdefault(reason, []).append(ident)

    type_objs = {}
    for r in records:
        if r["kind"] != "type":
            continue
        name = r["id"].split(":", 1)[1]
        if not re.fullmatch(r"[A-Za-z_]\w*", name):
            refuse("type-name-shape", r["id"])
            continue
        obj, err = translate_decl(r["rust"], name, census)
        if err:
            refuse(err, r["id"])
        else:
            type_objs[f"eid.type.{name}"] = obj

    commands = []
    for r in records:
        if r["kind"] not in ("cmd", "qry"):
            continue
        c, err = cmdschema_command(r)
        if err:
            refuse(err, r["id"])
        else:
            commands.append(c)

    # Close the translated set: an ADT may only reference ADTs that are
    # themselves translated (the commit checker refuses dangling refs).
    def adt_refs(ty, acc):
        if isinstance(ty, dict):
            if "adt" in ty:
                acc.append(ty["adt"][0])
                for x in ty["adt"][1]:
                    adt_refs(x, acc)
            elif "array" in ty:
                adt_refs(ty["array"], acc)
            elif "arrow" in ty:
                for x in ty["arrow"][0::2]:
                    adt_refs(x, acc)
        return acc

    kept = dict(type_objs)
    changed = True
    while changed:
        changed = False
        for oid in list(kept):
            refs = []
            for c in kept[oid]["type"]["ctors"]:
                for f in c["fields"]:
                    adt_refs(f, refs)
            missing = [r for r in refs if r.startswith("eid.type.") and r not in kept]
            if missing:
                refuse(f"dangling-dependency:{missing[0]}", oid)
                del kept[oid]
                changed = True
    type_objs = kept

    root_ops = [
        {"put": ["eid.spec.root", {"defn": {"params": 0, "ty": "unit",
                                            "body": {"lit": {"unit": None}}}}]},
        {"put": ["eid.Option", {"type": {"arity": 1, "ctors": [
            {"name": "None", "fields": []},
            {"name": "Some", "fields": [{"tvar": 0}]}]}}]},
        {"put": ["eid.Result", {"type": {"arity": 2, "ctors": [
            {"name": "Ok", "fields": [{"tvar": 0}]},
            {"name": "Err", "fields": [{"tvar": 1}]}]}}]},
    ]
    root_ops += [{"put": [oid, obj]} for oid, obj in sorted(type_objs.items())]
    if commands:
        root_ops.append({"put": ["eid.cmdschema", {"cmdschema": {"commands": commands}}]})
    def note_text(rec: dict) -> str:
        body = rec.get("body", "")
        out = {k: rec[k] for k in ("id", "kind", "file", "line", "title", "how", "fields",
                                   "hasRust", "referencedFrom") if k in rec}
        out["rust"] = rec.get("rust", "")
        if "userAuthored" in rec:
            out["userAuthored"] = rec["userAuthored"]
        out["bodySha256"] = hashlib.sha256(body.encode("utf-8")).hexdigest()
        out["bodyChars"] = len(body)
        return json.dumps(out, sort_keys=True, ensure_ascii=False)

    note_ops = [(r["id"], {"put": [f"eid.spec.{r['slug']}", {"note": {"target": "eid.spec.root",
                                                                      "text": note_text(r)}}]}) for r in records]
    def_ops = []
    for d in doc.get("deficiencies", []):
        ident = str(d.get("id", "?"))
        sl = re.sub(r"[^a-z0-9.\-]+", "-", ident.lower()).strip("-")
        def_ops.append({"put": [f"eid.spec.def.{sl}", {"note": {"target": "eid.spec.root",
                                                                 "text": json.dumps(d, sort_keys=True, ensure_ascii=False)}}]})
    return root_ops, note_ops, def_ops, refusals, refusal_detail, type_objs, commands


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--export", required=True)
    ap.add_argument("--db", required=True)
    ap.add_argument("--noema", default=os.environ.get("NOEMA_EXE", str(Path(__file__).resolve().parents[4] / ".lake" / "build" / "bin" / "noema-core.exe")))
    ap.add_argument("--report", default=None)
    ap.add_argument("--batch", type=int, default=100)
    a = ap.parse_args()

    doc = json.loads(Path(a.export).read_text(encoding="utf-8"))
    root_ops, id_ops, def_ops, refusals, refusal_detail, type_objs, commands = plan(doc)
    note_ops = [op for _, op in id_ops] + def_ops

    rpc = Rpc(a.noema, a.db)
    res = rpc.call("txn.commit", {"author": "eidovra-spec-importer",
                                  "message": "eidovra spec: root, type ADTs, cmdschema",
                                  "ops": root_ops})
    print("root txn:", json.dumps(res)[:300])
    revs = []
    for i in range(0, len(note_ops), a.batch):
        res = rpc.call("txn.commit", {"author": "eidovra-spec-importer",
                                      "message": f"eidovra spec notes {i}-{i + a.batch}",
                                      "ops": note_ops[i:i + a.batch]})
        revs.append(res.get("rev"))
        if i % 2000 == 0:
            print(f"notes: {i}/{len(note_ops)}")
    lst = rpc.call("object.list", {"prefix": "eid.spec.", "limit": 5})
    rpc.close()

    report = {
        "repoCommit": doc.get("commit"),
        "notesCommitted": len(note_ops),
        "noteRevisions": revs,
        "typesTranslated": len(type_objs),
        "cmdschemaCommands": len(commands),
        "refusals": dict(sorted(refusals.items())),
        "refusalDetail": {k: v[:10] for k, v in sorted(refusal_detail.items())},
        "validationErrorsInExport": doc.get("validationErrors"),
        "sampleList": lst,
    }
    rpath = Path(a.report) if a.report else Path(a.export).with_suffix(".load-report.json")
    rpath.write_text(json.dumps(report, indent=1, sort_keys=True), encoding="utf-8")
    print(f"notes: {len(note_ops)} in {len(revs)} revs; types: {len(type_objs)}; cmdschema: {len(commands)}")
    print("refusals:", dict(sorted(refusals.items())))
    print(f"report: {rpath}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
