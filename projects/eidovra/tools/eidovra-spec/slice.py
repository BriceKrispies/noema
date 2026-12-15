#!/usr/bin/env python3
"""Eidovra vertical slice authored as Noema definitions (WG-6671, WG-6579).

Slice-local definitions (spec/implementation/dependency-graph.md §10.1)
for the RAS palette model core and cmd:sprite.create, committed through
the API and checked against the reference machine:

  eid.Rgba8 / PaletteIndex / ColorMode / PaletteName / PaletteEntry /
  Palette / PaletteResult, eid.palette.canonicalise[_entry], .new
  (1..=256, canonicalising), .default (16-entry grey ramp, Indexed
  transparent rule, palette.md §8.8), .len, and eid.sprite.create
  (allocates spr/frm/lay[/cel] counters, installs default_palette,
  one 100 ms frame, Layer 1 or background layer+cel; sprite.md:22-26).

Rust/WGSL emission is NOT done here: it is blocked on WG-6291/WG-6580
(no Rust/WGSL emitter exists). Agreement evidence today is the
reference machine; native-backend agreement is --native (exec.native).

    python tools/eidovra-spec/slice.py --db eidovra.db [--native]
"""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
from pathlib import Path


class Rpc:
    def __init__(self, exe: str, db: str):
        self.p = subprocess.Popen([exe, "--db", db, "rpc"], stdin=subprocess.PIPE,
                                  stdout=subprocess.PIPE, text=True, encoding="utf-8", bufsize=1)
        self.n = 0

    def call(self, method: str, params: dict) -> dict:
        self.n += 1
        self.p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": self.n,
                                       "method": method, "params": params}, ensure_ascii=False) + "\n")
        self.p.stdin.flush()
        line = self.p.stdout.readline()
        if not line:
            raise SystemExit(f"noema rpc died on {method}")
        resp = json.loads(line)
        if "error" in resp:
            raise SystemExit(f"{method} failed: {json.dumps(resp['error'])[:600]}")
        return resp.get("result", {})

    def close(self):
        try:
            self.p.stdin.close(); self.p.wait(timeout=30)
        except Exception:
            self.p.kill()


# ------------------------------------------------------------- JSON builders
def ADT(name, args=[]):
    return {"adt": [name, args]}


def ARR(t):
    return {"array": t}


def ARROW(a, b):
    return {"arrow": [a, [], b]}


def V(x):
    return {"v": x}


def LITI(n):
    return {"lit": {"int": n}}


def LITU8(n):
    return {"lit": {"u8": n}}


def LITU32(n):
    return {"lit": {"u32": n}}


def LITS(s):
    return {"lit": {"str": s}}


def LITB(b):
    return {"lit": {"bool": b}}


def CON(t, k, args, targs=[]):
    return {"con": {"type": t, "targs": targs, "ctor": k, "args": args}}


def REF(i):
    return {"ref": [i, []]}


def APP(f, a):
    return {"app": [f, a]}


def PRIM(name, args):
    return {"prim": [name, args]}


def IF(c, t, e):
    return {"if": [c, t, e]}


def LET(x, v, b):
    return {"let": [x, v, b]}


def CASE(s, alts):
    return {"case": [s, alts]}


def LAM(selfname, x, dom, cod, body):
    return {"lam": {"self": selfname, "x": x, "dom": dom, "eff": [], "cod": cod, "body": body}}


def DEFN(ty, body_named):
    return {"defn": {"params": 0, "ty": ty, "body": {"named": body_named}}}


# ------------------------------------------------------------------- objects
RGBA = ADT("eid.Rgba8")
PIN = ADT("eid.PaletteIndex")
CMODE = ADT("eid.ColorMode")
PNAME = ADT("eid.PaletteName")
ENTRY = ADT("eid.PaletteEntry")
PAL = ADT("eid.Palette")
PRES = ADT("eid.PaletteResult")
OP_PNAME = ADT("eid.Option", [PNAME])
OP_RGBA = ADT("eid.Option", [RGBA])


def rgba(r, g, b, a):
    return CON("eid.Rgba8", 0, [LITU8(r), LITU8(g), LITU8(b), LITU8(a)])


def none_of(t):
    return CON("eid.Option", 0, [], [t])


def some_of(t, v):
    return CON("eid.Option", 1, [v], [t])


def entry_named(rgba_expr):
    return CON("eid.PaletteEntry", 0, [rgba_expr, none_of(PNAME)])


def entry_none(r, g, b, a):
    return entry_named(rgba(r, g, b, a))


def type_obj(arity, ctors):
    return {"type": {"arity": arity,
                     "ctors": [{"name": n, "fields": f} for n, f in ctors]}}


def slice_objects():
    objs = [
        ("eid.Rgba8", type_obj(0, [("Mk", ["u8", "u8", "u8", "u8"])])),
        ("eid.PaletteIndex", type_obj(0, [("Mk", ["u8"])])),
        ("eid.ColorMode", type_obj(0, [("Rgba", []), ("Grayscale", []), ("Indexed", [PIN])])),
        ("eid.PaletteName", type_obj(0, [("Mk", ["str"])])),
        ("eid.PaletteEntry", type_obj(0, [("Mk", [RGBA, OP_PNAME])])),
        ("eid.Palette", type_obj(0, [("Mk", [ARR(ENTRY)])])),
        ("eid.PaletteResult", type_obj(0, [("Ok", [PAL]), ("Err", ["str"])])),
        ("eid.SpriteSize", type_obj(0, [("Mk", ["u32", "u32"])])),
        ("eid.SliceState", type_obj(0, [("Mk", ["int"])])),
        ("eid.FrameRec", type_obj(0, [("Mk", ["int", "int"])])),
        ("eid.LayerRec", type_obj(0, [("Mk", ["int", "str", "bool"])])),
        ("eid.CelRec", type_obj(0, [("Mk", ["int", "u32", "u32", RGBA])])),
        ("eid.SpriteRec", type_obj(0, [("Mk", ["int", PAL, ADT("eid.FrameRec"),
                                        ADT("eid.LayerRec"), ADT("eid.Option", [ADT("eid.CelRec")])])])),
        ("eid.SpriteReq", type_obj(0, [("Mk", [ADT("eid.SpriteSize"), CMODE, OP_RGBA])])),
        ("eid.CreateArgs", type_obj(0, [("Mk", [ADT("eid.SliceState"), ADT("eid.SpriteReq")])])),
        ("eid.CreateResult", type_obj(0, [("Ok", [ADT("eid.SliceState"), ADT("eid.SpriteRec")]),
                                          ("Err", ["str"])])),
    ]

    canon = LAM("self", "c", RGBA, RGBA,
                CASE(V("c"), [[["r", "g", "b", "a"],
                               IF(PRIM("u8.eq", [V("a"), LITU8(0)]),
                                  rgba(0, 0, 0, 0),
                                  CON("eid.Rgba8", 0, [V("r"), V("g"), V("b"), V("a")]))]]))
    objs.append(("eid.colour.canonicalise", DEFN(ARROW(RGBA, RGBA), canon)))

    canon_e = LAM("self", "e", ENTRY, ENTRY,
                  CASE(V("e"), [[["rgba", "name"],
                                 CON("eid.PaletteEntry", 0,
                                     [APP(REF("eid.colour.canonicalise"), V("rgba")), V("name")])]]))
    objs.append(("eid.palette.canonicalise_entry", DEFN(ARROW(ENTRY, ENTRY), canon_e)))

    pal_new = LAM("self", "es", ARR(ENTRY), PRES,
                  LET("n", PRIM({"arrLen": ENTRY}, [V("es")]),
                      IF(PRIM("int.eq", [V("n"), LITI(0)]),
                         CON("eid.PaletteResult", 1, [LITS("palette.min_size")]),
                         IF(PRIM("int.lt", [LITI(256), V("n")]),
                            CON("eid.PaletteResult", 1, [LITS("palette.size_limit")]),
                            CON("eid.PaletteResult", 0,
                                [CON("eid.Palette", 0,
                                     [PRIM({"arrMap": [ENTRY, ENTRY]},
                                           [V("es"), REF("eid.palette.canonicalise_entry")])])])))))
    objs.append(("eid.palette.new", DEFN(ARROW(ARR(ENTRY), PRES), pal_new)))

    base = PRIM({"arrEmpty": ENTRY}, [])
    for i in range(16):
        v = 17 * i
        base = PRIM({"arrPush": ENTRY}, [base, entry_none(v, v, v, 255)])
    transparent = entry_none(0, 0, 0, 0)
    indexed_body = LET("t", CASE(V("p"), [[["x"], V("x")]]),
                       IF(PRIM("u8.lt", [V("t"), LITU8(16)]),
                          CON("eid.Palette", 0,
                              [PRIM({"arrSet": ENTRY},
                                    [base, PRIM("u8.toIntValue", [V("t")]), transparent])]),
                          CON("eid.Palette", 0, [base])))
    default_pal = LAM("self", "m", CMODE, PAL,
                      CASE(V("m"), [[[], CON("eid.Palette", 0, [base])],
                                    [[], CON("eid.Palette", 0, [base])],
                                    [["p"], indexed_body]]))
    objs.append(("eid.palette.default", DEFN(ARROW(CMODE, PAL), default_pal)))

    pal_len = LAM("self", "p", PAL, "int",
                  CASE(V("p"), [[["es"], PRIM({"arrLen": ENTRY}, [V("es")])]]))
    objs.append(("eid.palette.len", DEFN(ARROW(PAL, "int"), pal_len)))

    def add_int(a, n):
        return PRIM("int.add", [a, LITI(n)])

    ok_plain = CON("eid.CreateResult", 0,
                   [CON("eid.SliceState", 0, [add_int(V("next"), 3)]),
                    CON("eid.SpriteRec", 0,
                        [V("next"), V("pal"), V("fr"),
                         CON("eid.LayerRec", 0, [add_int(V("next"), 2), LITS("Layer 1"), LITB(False)]),
                         none_of(ADT("eid.CelRec"))])])
    bg_layer = CON("eid.LayerRec", 0, [add_int(V("next"), 2), LITS("Background"), LITB(True)])
    cel = CON("eid.CelRec", 0, [add_int(V("next"), 3), V("w"), V("h"), V("c")])
    ok_bg = CON("eid.CreateResult", 0,
                [CON("eid.SliceState", 0, [add_int(V("next"), 4)]),
                 CON("eid.SpriteRec", 0,
                     [V("next"), V("pal"), V("fr"), bg_layer, some_of(ADT("eid.CelRec"), cel)])])
    bad = PRIM("bool.or", [
        PRIM("bool.or", [PRIM("u32.eq", [V("w"), LITU32(0)]), PRIM("u32.eq", [V("h"), LITU32(0)])]),
        PRIM("bool.or", [
            PRIM("bool.or", [PRIM("u32.lt", [LITU32(16777216), PRIM("u32.mul", [V("w"), V("h")])]),
                             PRIM("u32.lt", [LITU32(65535), V("w")])]),
            PRIM("u32.lt", [LITU32(65535), V("h")])])])
    create_body = IF(V("bad"),
                     CON("eid.CreateResult", 1, [LITS("err:sprite.invalid_size")]),
                     LET("pal", APP(REF("eid.palette.default"), V("mode")),
                         LET("fr", CON("eid.FrameRec", 0, [add_int(V("next"), 1), LITI(100)]),
                             CASE(V("bg"), [[[], ok_plain], [["c"], ok_bg]]))))
    sz_case = CASE(V("sz"), [[["w", "h"], LET("bad", bad, create_body)]])
    rq_case = CASE(V("rq"), [[["sz", "mode", "bg"], sz_case]])
    st_case = CASE(V("st"), [[["next"], rq_case]])
    create = LAM("self", "a", ADT("eid.CreateArgs"), ADT("eid.CreateResult"),
                 CASE(V("a"), [[["st", "rq"], st_case]]))
    objs.append(("eid.sprite.create", DEFN(ARROW(ADT("eid.CreateArgs"), ADT("eid.CreateResult")), create)))

    # Demo entry for compile.native/exec.native: unit -> CreateResult,
    # Indexed{0} + opaque red background, counter starting at 10.
    demo_arg = CON("eid.CreateArgs", 0,
                   [CON("eid.SliceState", 0, [LITI(10)]),
                    CON("eid.SpriteReq", 0,
                        [CON("eid.SpriteSize", 0, [LITU32(32), LITU32(32)]),
                         CON("eid.ColorMode", 2, [CON("eid.PaletteIndex", 0, [LITU8(0)])]),
                         some_of(RGBA, rgba(255, 0, 0, 255))])])
    demo = LAM("self", "u", "unit", ADT("eid.CreateResult"),
               APP(REF("eid.sprite.create"), demo_arg))
    objs.append(("eid.slice.demo", DEFN(ARROW("unit", ADT("eid.CreateResult")), demo)))
    return objs


def create_body_j(body):
    return body


# ------------------------------------------------------------------- checks
def decode(v):
    if isinstance(v, dict):
        if "con" in v:
            c = v["con"]
            return ("con", c.get("type"), c.get("ctor"), [decode(x) for x in c.get("args", [])])
        if "array" in v:
            return [decode(x) for x in v["array"]]
        if len(v) == 1:
            k = next(iter(v))
            if k in ("int", "u8", "u16", "u32", "u64", "i32", "i64", "str", "bool"):
                return v[k]
            if k == "unit":
                return None
        for key in ("value", "outcome", "result"):
            if key in v:
                return decode(v[key])
    return v


def entries_of(palette_con):
    return palette_con[3][0]


def rgba_of(entry_con):
    return entry_con[3][0]


def run_checks(rpc) -> list[dict]:
    results = []

    def check(name, expr, expect, fuel=1000000):
        res = rpc.call("expr.eval", {"expr": expr, "fuel": fuel})
        got = decode(res)
        ok = bool(expect(got)) if callable(expect) else got == expect
        results.append({"case": name, "ok": ok, "raw": json.dumps(res)[:400]})
        print(("PASS " if ok else "FAIL ") + name + ("" if ok else f" got={json.dumps(got)[:300]}"))
        return got

    def app1(fid, arg):
        return {"named": APP(REF(fid), arg)}

    check("canonicalise zero-alpha", app1("eid.colour.canonicalise", rgba(9, 8, 7, 0)),
          lambda g: g == ("con", "eid.Rgba8", 0, [0, 0, 0, 0]))
    check("canonicalise opaque kept", app1("eid.colour.canonicalise", rgba(9, 8, 7, 5)),
          lambda g: isinstance(g, tuple) and g[3] == [9, 8, 7, 5])
    check("palette.new empty -> min_size",
          app1("eid.palette.new", PRIM({"arrEmpty": ENTRY}, [])),
          lambda g: isinstance(g, tuple) and g[2] == 1 and g[3] == ["palette.min_size"])
    big = PRIM({"arrEmpty": ENTRY}, [])
    for _ in range(257):
        big = PRIM({"arrPush": ENTRY}, [big, entry_none(1, 1, 1, 255)])
    check("palette.new 257 -> size_limit", app1("eid.palette.new", big),
          lambda g: isinstance(g, tuple) and g[2] == 1 and g[3] == ["palette.size_limit"])
    one = PRIM({"arrPush": ENTRY}, [PRIM({"arrEmpty": ENTRY}, []), entry_none(9, 8, 7, 0)])
    check("palette.new canonicalises", app1("eid.palette.new", one),
          lambda g: isinstance(g, tuple) and g[2] == 0 and rgba_of(entries_of(g[3][0])[0]) == ("con", "eid.Rgba8", 0, [0, 0, 0, 0]))
    check("default Rgba ramp", app1("eid.palette.default", CON("eid.ColorMode", 0, [])),
          lambda g: len(entries_of(g)) == 16
          and rgba_of(entries_of(g)[0]) == ("con", "eid.Rgba8", 0, [0, 0, 0, 255])
          and rgba_of(entries_of(g)[15]) == ("con", "eid.Rgba8", 0, [255, 255, 255, 255]))
    check("default Indexed(0) transparent",
          app1("eid.palette.default", CON("eid.ColorMode", 2, [CON("eid.PaletteIndex", 0, [LITU8(0)])])),
          lambda g: rgba_of(entries_of(g)[0]) == ("con", "eid.Rgba8", 0, [0, 0, 0, 0])
          and rgba_of(entries_of(g)[1]) == ("con", "eid.Rgba8", 0, [17, 17, 17, 255]))
    check("default Indexed(16) ramp unchanged",
          app1("eid.palette.default", CON("eid.ColorMode", 2, [CON("eid.PaletteIndex", 0, [LITU8(16)])])),
          lambda g: rgba_of(entries_of(g)[0]) == ("con", "eid.Rgba8", 0, [0, 0, 0, 255]))
    check("palette.len of default",
          app1("eid.palette.len", APP(REF("eid.palette.default"), CON("eid.ColorMode", 1, []))),
          lambda g: g == 16)

    def create_arg(next_id, w, h, mode, bg):
        return CON("eid.CreateArgs", 0,
                   [CON("eid.SliceState", 0, [LITI(next_id)]),
                    CON("eid.SpriteReq", 0,
                        [CON("eid.SpriteSize", 0, [LITU32(w), LITU32(h)]), mode, bg])])

    def sprite_of(g):
        return g[3][1]

    check("sprite.create plain",
          app1("eid.sprite.create", create_arg(10, 32, 32, CON("eid.ColorMode", 0, []), none_of(RGBA))),
          lambda g: isinstance(g, tuple) and g[2] == 0
          and g[3][0][3] == [13]
          and sprite_of(g)[3][0] == 10
          and sprite_of(g)[3][2][3] == [11, 100]
          and sprite_of(g)[3][3][3] == [12, "Layer 1", False]
          and len(entries_of(sprite_of(g)[3][1])) == 16)
    check("sprite.create indexed+background",
          app1("eid.sprite.create",
               create_arg(10, 8, 8, CON("eid.ColorMode", 2, [CON("eid.PaletteIndex", 0, [LITU8(0)])]),
                          some_of(RGBA, rgba(255, 0, 0, 255)))),
          lambda g: isinstance(g, tuple) and g[2] == 0
          and g[3][0][3] == [14]
          and sprite_of(g)[3][3][3][2] is True
          and sprite_of(g)[3][4][2] == 1
          and sprite_of(g)[3][4][3][0][3] == [13, 8, 8, ("con", "eid.Rgba8", 0, [255, 0, 0, 255])]
          and rgba_of(entries_of(sprite_of(g)[3][1])[0]) == ("con", "eid.Rgba8", 0, [0, 0, 0, 0]))
    check("sprite.create invalid size",
          app1("eid.sprite.create", create_arg(10, 0, 10, CON("eid.ColorMode", 0, []), none_of(RGBA))),
          lambda g: isinstance(g, tuple) and g[2] == 1 and g[3] == ["err:sprite.invalid_size"])
    check("slice.demo (unit entry)",
          {"named": APP(REF("eid.slice.demo"), {"lit": {"unit": None}})},
          lambda g: isinstance(g, tuple) and g[2] == 0 and g[3][0][3] == [14])
    return results


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--db", required=True)
    ap.add_argument("--noema", default=os.environ.get("NOEMA_EXE", str(Path(__file__).resolve().parents[4] / ".lake" / "build" / "bin" / "noema-core.exe")))
    ap.add_argument("--report", default=None)
    ap.add_argument("--native", action="store_true",
                    help="also compile eid.slice.demo to a native executable (compile.native) "
                         "and run it sandboxed against the reference machine (exec.native, compare)")
    a = ap.parse_args()

    objs = slice_objects()
    ops = [{"put": [oid, obj]} for oid, obj in objs]
    rpc = Rpc(a.noema, a.db)
    preview = rpc.call("txn.preview", {"author": "eidovra-spec-importer",
                                       "message": "slice preview", "ops": ops})
    print("preview:", json.dumps(preview)[:400])
    res = rpc.call("txn.commit", {"author": "eidovra-spec-importer",
                                  "message": "eidovra slice: palette model + cmd:sprite.create (slice-local)",
                                  "ops": ops})
    print("slice commit rev:", res.get("rev"))
    for oid, _ in objs:
        if oid.startswith("eid.") and ("." in oid[4:]):
            chk = rpc.call("expr.check", {"expr": REF(oid)})
            print("check", oid, json.dumps(chk)[:160])
    results = run_checks(rpc)
    native = None
    if a.native:
        comp = rpc.call("compile.native", {"entry": "eid.slice.demo", "grants": []})
        print("compile.native:", json.dumps(comp)[:600])
        native = rpc.call("exec.native", {"entry": "eid.slice.demo", "grants": [],
                                          "compare": True, "workspace": "eidovra-slice-demo"})
        print("exec.native:", json.dumps(native)[:1200])
    rpc.close()
    passed = sum(1 for r in results if r["ok"])
    print(f"slice checks: {passed}/{len(results)} passed")
    if a.native:
        agrees = (native or {}).get("reference", {})
        agrees = agrees.get("agrees") if isinstance(agrees, dict) else None
        print("native agrees with reference machine:", agrees)
        if agrees is not True:
            return 1
    if a.report:
        Path(a.report).write_text(json.dumps(
            {"objects": [o for o, _ in objs], "checks": results}, indent=1), encoding="utf-8")
    return 0 if passed == len(results) else 1


if __name__ == "__main__":
    sys.exit(main())
