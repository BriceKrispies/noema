#!/usr/bin/env python3
"""Runner of the end-to-end scenarios (spec/verification/e2e.md): run each scenario of tools/eidovra-e2e/scenarios on a
built application, store the evidence, decide the verdict by the scenario's own checks, report per capability.

    python -I tools/eidovra-e2e/e2e.py run   --app EXE --out DIR [--only ID,...] [--area pxl|prd|ui] [--windowed]
                                             [--mem-gb 6] [--wall 300] [--no-wait-check]
    python -I tools/eidovra-e2e/e2e.py report --out DIR/RUNID
    python -I tools/eidovra-e2e/e2e.py list
    python -I tools/eidovra-e2e/e2e.py selftest

The runner builds nothing.  Every application run is one process under a Windows job object with a memory cap (at most
6 GB) and a wall limit; before a run it waits (at most 20 minutes, re-checking each minute) while a lake, lean, cargo,
rustc or noema-app process that is not its own is running.  It never uses the real-OS input driver.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time
import zlib
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
sys.path.insert(0, str(REPO / "tools"))
import e2e_inventory as inv  # noqa: E402

BUSY = ("lake.exe", "lean.exe", "cargo.exe", "rustc.exe", "noema-app.exe")
PASS, FAIL, NOT_BUILT, UNAUTHORED, BLOCKED = "pass", "fail", "not-built", "unauthored", "blocked"


# ------------------------------------------------------------------------------------------------ PNG

def decode_png(data: bytes) -> tuple[int, int, bytes]:
    """(width, height, RGBA bytes) of an 8-bit RGBA or RGB non-interlaced PNG (all five filters)."""
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("not a PNG")
    pos, idat, w = 8, b"", None
    while pos < len(data):
        n = int.from_bytes(data[pos:pos + 4], "big")
        kind, body = data[pos + 4:pos + 8], data[pos + 8:pos + 8 + n]
        pos += 12 + n
        if kind == b"IHDR":
            w, h, depth, ctype, _c, _f, il = int.from_bytes(body[:4], "big"), int.from_bytes(body[4:8], "big"), body[8], body[9], body[10], body[11], body[12]
            if depth != 8 or ctype not in (2, 6) or il != 0:
                raise ValueError(f"unsupported PNG (depth {depth}, colour type {ctype}, interlace {il})")
            bpp = 4 if ctype == 6 else 3
        elif kind == b"IDAT":
            idat += body
        elif kind == b"IEND":
            break
    raw = zlib.decompress(idat)
    stride = w * bpp
    out = bytearray()
    prev = bytearray(stride)
    i = 0
    for _ in range(h):
        f = raw[i]
        line = bytearray(raw[i + 1:i + 1 + stride])
        i += 1 + stride
        for x in range(stride):
            a = line[x - bpp] if x >= bpp else 0
            b = prev[x]
            c = prev[x - bpp] if x >= bpp else 0
            if f == 1:
                line[x] = (line[x] + a) & 255
            elif f == 2:
                line[x] = (line[x] + b) & 255
            elif f == 3:
                line[x] = (line[x] + ((a + b) >> 1)) & 255
            elif f == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                line[x] = (line[x] + (a if pa <= pb and pa <= pc else (b if pb <= pc else c))) & 255
        prev = line
        if bpp == 3:
            for x in range(w):
                out += line[3 * x:3 * x + 3] + b"\xff"
        else:
            out += line
    return w, h, bytes(out)


def encode_png(w: int, h: int, rgba: bytes) -> bytes:
    def chunk(k, b):
        c = k + b
        return len(b).to_bytes(4, "big") + c + zlib.crc32(c).to_bytes(4, "big")
    raw = b"".join(b"\x00" + rgba[y * w * 4:(y + 1) * w * 4] for y in range(h))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", w.to_bytes(4, "big") + h.to_bytes(4, "big") + bytes([8, 6, 0, 0, 0]))
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


class Canvas:
    """Pixels of one canvas as the application drew them."""

    def __init__(self, w: int, h: int, rgba: bytes):
        self.w, self.h, self.rgba = w, h, rgba

    def px(self, x: int, y: int) -> str:
        i = (y * self.w + x) * 4
        return self.rgba[i:i + 4].hex()

    def inside(self, x, y):
        return 0 <= x < self.w and 0 <= y < self.h

    def set_pixels(self) -> set[tuple[int, int]]:
        return {(x, y) for y in range(self.h) for x in range(self.w) if self.rgba[(y * self.w + x) * 4 + 3] != 0}


# ------------------------------------------------------------------------------------------------ oracles
# independent of the application: written from the definitions, not from its output

def line_oracle(a, b) -> set[tuple[int, int]]:
    """Bresenham from a to b (the spec's ALG-BRESENHAM pixel set; a line's set does not depend on direction here
    because the checks use endpoints and the set of a symmetric octant rule is compared as a set only for the
    two-point tools whose spec states it)."""
    (x0, y0), (x1, y1) = a, b
    dx, dy = abs(x1 - x0), -abs(y1 - y0)
    sx, sy = (1 if x0 < x1 else -1), (1 if y0 < y1 else -1)
    err, out = dx + dy, set()
    while True:
        out.add((x0, y0))
        if (x0, y0) == (x1, y1):
            return out
        e2 = 2 * err
        if e2 >= dy:
            err += dy
            x0 += sx
        if e2 <= dx:
            err += dx
            y0 += sy


def rect_oracle(a, b, filled=False) -> set[tuple[int, int]]:
    x0, x1 = sorted((a[0], b[0]))
    y0, y1 = sorted((a[1], b[1]))
    if filled:
        return {(x, y) for x in range(x0, x1 + 1) for y in range(y0, y1 + 1)}
    return {(x, y) for x in range(x0, x1 + 1) for y in range(y0, y1 + 1) if x in (x0, x1) or y in (y0, y1)}


def components(pixels: set) -> list[set]:
    left, out = set(pixels), []
    while left:
        stack = [left.pop()]
        comp = set(stack)
        while stack:
            x, y = stack.pop()
            for dx in (-1, 0, 1):
                for dy in (-1, 0, 1):
                    q = (x + dx, y + dy)
                    if q in left:
                        left.discard(q)
                        comp.add(q)
                        stack.append(q)
        out.append(comp)
    return out


def dist_to_polyline(p, path) -> float:
    best = float("inf")
    if len(path) == 1:
        path = [path[0], path[0]]
    for (ax, ay), (bx, by) in zip(path, path[1:]):
        vx, vy = bx - ax, by - ay
        L = vx * vx + vy * vy
        t = 0 if L == 0 else max(0, min(1, ((p[0] - ax) * vx + (p[1] - ay) * vy) / L))
        best = min(best, ((p[0] - ax - t * vx) ** 2 + (p[1] - ay - t * vy) ** 2) ** 0.5)
    return best


# ------------------------------------------------------------------------------------------------ checks

def _xy(v):
    return (int(v[0]), int(v[1]))


def run_assert(a: dict, cv: Canvas) -> tuple[bool, str]:
    """One canvas assertion; returns (holds, what was measured)."""
    (key, arg), = a.items()
    sp = cv.set_pixels()
    if key == "pixel":
        got = cv.px(*_xy(arg["at"]))
        return got == arg["rgba"].lower(), f"pixel {arg['at']} is {got}, expected {arg['rgba']}"
    if key == "set":
        bad = [(p["at"], cv.px(*_xy(p["at"])), p["rgba"]) for p in arg if cv.px(*_xy(p["at"])) != p["rgba"].lower()]
        return not bad, f"{len(arg) - len(bad)} of {len(arg)} pixels match" + (f"; first difference {bad[0]}" if bad else "")
    if key == "blank":
        x0, y0, x1, y1 = arg["outside"]
        stray = sorted(p for p in sp if not (x0 <= p[0] <= x1 and y0 <= p[1] <= y1))
        return not stray, f"{len(stray)} pixels outside {arg['outside']}" + (f", first {stray[0]}" if stray else "")
    if key == "exactly":
        a_, b_ = _xy(arg["from"]), _xy(arg["to"])
        want = {"line": lambda: line_oracle(a_, b_), "rect": lambda: rect_oracle(a_, b_), "rect_filled": lambda: rect_oracle(a_, b_, True)}[arg["oracle"]]()
        bad_colour = [p for p in sp if cv.px(*p) != arg["rgba"].lower()]
        ok = sp == want and not bad_colour
        return ok, f"{len(sp)} pixels set, oracle has {len(want)}; missing {sorted(want - sp)[:3]}, extra {sorted(sp - want)[:3]}, wrong colour {len(bad_colour)}"
    if key == "connected":
        comps = components(sp)
        f, t = _xy(arg["from"]), _xy(arg["to"])
        ok = len(comps) == 1 and f in comps[0] and t in comps[0]
        return ok, f"{len(comps)} component(s); endpoints in the first: {f in comps[0] and t in comps[0] if comps else False}"
    if key == "within":
        path = [_xy(p) for p in arg["path"]]
        far = [p for p in sp if dist_to_polyline(p, path) > arg["distance"]]
        return not far, f"{len(far)} pixels farther than {arg['distance']} from the path" + (f", first {far[0]}" if far else "")
    if key == "count":
        n = sum(1 for p in sp if cv.px(*p) == arg["rgba"].lower())
        return arg.get("min", 0) <= n <= arg.get("max", 10 ** 9), f"{n} pixels of {arg['rgba']}, range {arg.get('min', 0)}..{arg.get('max', 'any')}"
    if key == "colours":
        got = sorted({cv.px(*p) for p in sp})
        want = sorted(c.lower() for c in arg)
        return got == want, f"colours {got}, expected {want}"
    if key == "bbox":
        if not sp:
            return False, "no pixel is set"
        got = [min(p[0] for p in sp), min(p[1] for p in sp), max(p[0] for p in sp), max(p[1] for p in sp)]
        return got == list(arg), f"bounding box {got}, expected {list(arg)}"
    if key == "symmetric":
        if not sp:
            return False, "no pixel is set"
        x0, y0, x1, y1 = min(p[0] for p in sp), min(p[1] for p in sp), max(p[0] for p in sp), max(p[1] for p in sp)
        h = {(x0 + x1 - x, y) for x, y in sp} == sp
        v = {(x, y0 + y1 - y) for x, y in sp} == sp
        want = set(arg)
        ok = ("horizontal" not in want or h) and ("vertical" not in want or v)
        return ok, f"mirror in x: {h}, mirror in y: {v}"
    if key == "transparent":
        bad = [tuple(p) for p in arg if cv.rgba[(int(p[1]) * cv.w + int(p[0])) * 4 + 3] != 0]
        return not bad, f"{len(bad)} of {len(arg)} pixels are not transparent" + (f", first {bad[0]}" if bad else "")
    if key == "empty":
        return not sp and bool(arg), f"{len(sp)} pixels set"
    return False, f"unknown assertion {key}"


def parse_view(text: str) -> dict:
    """The dump of `noema-app record --view-dump` (version 2, Noema `docs/design/ui-addressing.md` section 7): header lines
    (`view 2`, `screen`, `ppp`, `theme`, `title`, `pointer X Y`, `focus`, `busy`, `choice`), then one tab-separated line per addressed
    node `ADDRESS ROLE X Y W H STATE LABEL VALUE EXTRA`; an unnamed text is `SCOPE/~text` with role `text`."""
    entries, pointer = [], None
    for ln in text.splitlines():
        if not ln.strip():
            continue
        if "\t" not in ln:
            if ln.startswith("pointer "):
                _, x, y = ln.split()
                pointer = (float(x), float(y))
            continue
        c = ln.split("\t")
        if len(c) < 5:
            continue
        rect = tuple(int(float(v)) for v in c[2].split())
        entries.append({"address": c[0], "role": c[1], "rect": rect, "flags": set(c[3].split(",")), "label": _unescape(c[4]),
                        "value": _unescape(c[5]) if len(c) > 5 else "-", "extra": c[6] if len(c) > 6 else "-"})
    return {"entries": entries, "pointer": pointer}


def _unescape(v: str) -> str:
    """`char::escape_default` text of a dump column: `-` is none, `\\u{..}`, `\\n`, `\\t`, `\\'` and `\\\\` are the escapes."""
    if v == "-":
        return ""
    v = re.sub(r"\\u\{([0-9a-fA-F]+)\}", lambda m: chr(int(m.group(1), 16)), v)
    return v.replace("\\n", "\n").replace("\\t", "\t").replace("\\'", "'").replace('\\"', '"').replace("\\\\", "\\")


def make_resolver(app: str, dump: Path):
    """`resolve(selector)`: the entry of the node the selector names in the dump, or None with the host's message, through
    `noema-app resolve DUMP SELECTOR` (the host's own selector code; a selector is never parsed here)."""
    def resolve(sel: str):
        p = subprocess.run([app, "resolve", str(dump), sel.lstrip("@")], capture_output=True, text=True, encoding="utf-8", errors="replace")
        lines = [l for l in p.stdout.splitlines() if l and not l.startswith("reach ")]
        if p.returncode != 0 or not lines:
            return None, (lines[0] if lines else p.stderr.strip())
        return parse_view(lines[0] + "\n")["entries"][0], ""
    return resolve


def run_view_assert(a: dict, view: dict) -> tuple[bool, str]:
    """One assertion on the final frame: `text` (a text with exactly that text), `no_text` (no such text), `selected` and
    `unselected` (the node a selector names is, or is not, drawn selected: the active tab of a dock group, a selected layer row),
    `exists` and `absent` (the selector resolves to a node, or to none) or `pixel_under_pointer` (the sprite pixel of the
    canvas that a selector names, under the pointer at the end, within `within` pixels).  Selectors are the host's (`@` first)."""
    (key, arg), = a.items()
    es = view["entries"]
    resolve = view["resolve"]
    if key == "text":
        got = [e["value"] or e["label"] for e in es if e["role"] == "text"]
        return arg in got, f"text nodes {[g for g in got if '%' in g] or got[:6]}, expected {arg!r}"
    if key == "no_text":
        got = [e["value"] or e["label"] for e in es if e["role"] == "text"]
        return arg not in got, f"text node {arg!r} {'present' if arg in got else 'absent'}"
    if key in ("selected", "unselected"):
        e, why = resolve(arg)
        if e is None:
            return False, f"{arg}: {why}"
        sel = "selected" in e["flags"]
        return sel == (key == "selected"), f"{arg} ({e['address']}, {e['label']!r}) is {'selected' if sel else 'not selected'}, expected {key}"
    if key in ("exists", "absent"):
        e, why = resolve(arg)
        if key == "exists":
            return e is not None, f"{arg}: {e['address'] if e else why}"
        return e is None and why.startswith("absent"), f"{arg}: {'resolves to ' + e['address'] if e else why}, expected absent"
    if key == "pixel_under_pointer":
        c, why = resolve(arg["canvas"])
        if c is None or view["pointer"] is None:
            return False, f"no canvas or no pointer in the dump ({why})"
        m = re.search(r"surface=(\d+)x(\d+) origin=(-?[\d.]+),(-?[\d.]+) scale=([\d.]+)", c["extra"])
        if not m:
            return False, f"the canvas {c['address']} dump has no surface geometry: {c['extra']}"
        w, h, ox, oy, sc = int(m.group(1)), int(m.group(2)), float(m.group(3)), float(m.group(4)), float(m.group(5))
        px, py = (view["pointer"][0] - ox) / sc, (view["pointer"][1] - oy) / sc
        want, tol = arg["pixel"], arg.get("within", 0)
        ok = int(px // 1) - want[0] in range(-tol, tol + 1) and int(py // 1) - want[1] in range(-tol, tol + 1)
        return ok, f"pointer {view['pointer']} is over canvas pixel ({int(px // 1)}, {int(py // 1)}) of {w} x {h} (origin {ox},{oy}, scale {sc}), expected {want} within {tol}"
    return False, f"unknown view assertion {key}"


def run_check(ch: dict, ctx: dict) -> dict:
    out = {"id": ch["id"], "kind": ch["kind"], "proves": ch.get("proves", []), "because": ch.get("because", "")}
    kind = ch["kind"]
    try:
        if kind in ("canvas", "canvas-size"):
            cv = ctx["canvases"].get(int(ch["canvas"]))
            if cv is None:
                out.update(verdict=FAIL, items=[{"ok": False, "what": f"canvas {ch['canvas']} was not read at the end of the run"}])
                return out
            if kind == "canvas-size":
                ok = [cv.w, cv.h] == list(ch["size"])
                out.update(verdict=PASS if ok else FAIL, items=[{"ok": ok, "what": f"canvas is {cv.w} x {cv.h}, expected {ch['size'][0]} x {ch['size'][1]}"}])
                return out
            items = [dict(zip(("ok", "what"), run_assert(a, cv))) | {"assert": a} for a in ch["assert"]]
            out.update(verdict=PASS if all(i["ok"] for i in items) else FAIL, items=items)
        elif kind == "replay":
            ok = ctx["replay_identical"]
            out.update(verdict=PASS if ok else FAIL, items=[{"ok": ok, "what": "replay transcript identical"}])
        elif kind == "file":
            f = ctx["fs"] / ch["path"]
            if ch.get("decoder") != "png":
                out.update(verdict=NOT_BUILT, items=[{"ok": None, "what": f"decoder {ch.get('decoder')} is not written yet"}])
            elif not f.exists():
                out.update(verdict=FAIL, items=[{"ok": False, "what": f"{ch['path']} was not written"}])
            else:
                cv = Canvas(*decode_png(f.read_bytes()))
                items = [dict(zip(("ok", "what"), run_assert(a, cv))) | {"assert": a} for a in ch["assert"]]
                out.update(verdict=PASS if all(i["ok"] for i in items) else FAIL, items=items)
        elif kind == "view":
            if ctx.get("view") is None:
                out.update(verdict=FAIL, items=[{"ok": False, "what": "the view dump was not written"}])
            else:
                items = [dict(zip(("ok", "what"), run_view_assert(a, ctx["view"]))) | {"assert": a} for a in ch["assert"]]
                out.update(verdict=PASS if all(i["ok"] for i in items) else FAIL, items=items)
        elif kind == "routes":
            # every interactive id of the dumped frame has a row in the route table (tools/routes.py, WG-6872)
            if ctx.get("view_path") is None:
                out.update(verdict=FAIL, items=[{"ok": False, "what": "the view dump was not written"}])
            else:
                import importlib.util
                spec = importlib.util.spec_from_file_location("routes", HERE.parent / "routes.py")
                mod = importlib.util.module_from_spec(spec)
                spec.loader.exec_module(mod)
                errs = mod.check_dump(Path(ctx["view_path"]), mod.table(mod.TABLE_FILE.read_text(encoding="utf-8")))
                out.update(verdict=PASS if not errs else FAIL, items=[{"ok": not errs, "what": e} for e in errs] or [{"ok": True, "what": "every dumped id is in a row of the route table"}])
        elif kind in ("query", "screenshot"):
            out.update(verdict=NOT_BUILT, items=[{"ok": None, "what": f"check kind {kind} is not run by this runner yet"}])
        elif kind == "human":
            out.update(verdict=NOT_BUILT, items=[{"ok": None, "what": "a human check records a review and never proves a capability"}])
        else:
            out.update(verdict=FAIL, items=[{"ok": False, "what": f"unknown check kind {kind}"}])
    except Exception as e:  # noqa: BLE001
        out.update(verdict=FAIL, items=[{"ok": False, "what": f"check raised {type(e).__name__}: {e}"}])
    return out


# ------------------------------------------------------------------------------------------------ process

def busy_processes() -> list[str]:
    cp = subprocess.run(["tasklist", "/NH", "/FO", "CSV"], capture_output=True, text=True)
    names = []
    for ln in cp.stdout.splitlines():
        parts = ln.split('","')
        if parts and parts[0].strip('"').lower() in BUSY:
            names.append(parts[0].strip('"') + " " + (parts[1] if len(parts) > 1 else ""))
    return names


WAIT_SPENT = [0]   # minutes of waiting spent in this run: the budget of 20 is per run, not per scenario


def wait_free(limit_min: int = 20) -> str | None:
    """None when no foreign heavy process runs; else the names still running after the run's wait budget is spent."""
    for i in range(limit_min + 1):
        if WAIT_SPENT[0] >= limit_min:
            b = busy_processes()
            return ", ".join(b) if b else None
        b = busy_processes()
        if not b:
            return None
        if i == limit_min:
            return ", ".join(b)
        print(f"  heavy slot busy ({', '.join(b)}); waiting", flush=True)
        time.sleep(60)
        WAIT_SPENT[0] += 1
    return None


def run_capped(cmd, wall: int, mem: int, cwd=None) -> tuple[int, str, str, dict]:
    """Run cmd under a job object with a memory cap; returns (rc, stdout, stderr, info{peak_bytes, killed})."""
    info = {"peak_bytes": 0, "killed": None}
    if os.name != "nt":
        cp = subprocess.run(cmd, capture_output=True, timeout=wall, cwd=cwd)
        return cp.returncode, cp.stdout.decode("utf-8", "replace"), cp.stderr.decode("utf-8", "replace"), info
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
        _fields_ = [(n, ctypes.c_ulonglong) for n in "abcdef"]

    class EXT(ctypes.Structure):
        _fields_ = [("Basic", BASIC), ("Io", IO), ("ProcessMemoryLimit", ctypes.c_size_t), ("JobMemoryLimit", ctypes.c_size_t),
                    ("PeakProcessMemoryUsed", ctypes.c_size_t), ("PeakJobMemoryUsed", ctypes.c_size_t)]

    e = EXT()
    e.Basic.LimitFlags = 0x200 | 0x2000
    e.JobMemoryLimit = mem
    k32.SetInformationJobObject(job, 9, ctypes.byref(e), ctypes.sizeof(e))
    p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, cwd=cwd)
    k32.AssignProcessToJobObject(job, wintypes.HANDLE(int(p._handle)))

    def peak():
        q = EXT()
        k32.QueryInformationJobObject(job, 9, ctypes.byref(q), ctypes.sizeof(q), None)
        return int(q.PeakJobMemoryUsed)

    try:
        so, se = p.communicate(timeout=wall)
        info["peak_bytes"] = peak()
    except subprocess.TimeoutExpired:
        info["peak_bytes"] = peak()
        k32.TerminateJobObject(job, 137)
        so, se = p.communicate()
        info["killed"] = "wall"
    if info["peak_bytes"] >= mem * 0.98 and p.returncode not in (0, None):
        info["killed"] = info["killed"] or "memory"
    k32.CloseHandle(job)
    return p.returncode, so.decode("utf-8", "replace"), se.decode("utf-8", "replace"), info


MISSING = re.compile(r"absent: no node matches")


def needs_selectors(sc: dict) -> list[str]:
    """The selectors a scenario needs on screen (`needs: [\"@tool-strip/tool[label='Pencil']\", ..]`)."""
    return [str(n) for n in sc.get("needs") or [] if str(n).startswith("@")]


def sha(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


# host features the application's host has (docs: e2e.md section 9); a scenario that requires another is `not-built`
HOST_HAS: set[str] = {"view-dump", "submenu-intent"}   # the host writes the v2 view dump and the `menu @path` intent opens submenus (Noema ui-addressing.md 7 and 6.3)


def apply_mutant(intent: str, m: dict) -> str:
    """The intent with the mutant's edit applied; line numbers count the intent block's lines from 1."""
    lines = intent.splitlines()
    for n in m.get("delete") or []:
        lines[int(n) - 1] = ""
    for n, new in (m.get("replace") or {}).items():
        lines[int(n) - 1] = str(new)
    return "\n".join(lines) + "\n"


def run_mutants(sc: dict, app: str, d: Path, mem_gb: float, wall: int) -> list[dict]:
    """Record each stored mutant of a passing scenario (no replay) and check that it fails each check it lists."""
    out = []
    cans = sorted({int(c["canvas"]) for c in sc["checks"] if c["kind"] in ("canvas", "canvas-size")})
    for m in sc.get("mutants") or []:
        md = d / "mutants" / m["id"]
        md.mkdir(parents=True, exist_ok=True)
        (md / "intent.txt").write_text(f"seed {sc.get('seed', 1)}\n" + apply_mutant(sc["intent"], m), encoding="utf-8", newline="\n")
        cmd = [app, "record", str(md / "trace"), str(md / "transcript"), "--intent", str(md / "intent.txt"), "--screen", str(sc.get("screen", "1920x1080"))]
        for c in cans:
            cmd += ["--canvas", f"{c}:{md / ('canvas-%d.png' % c)}"]
        if any(c["kind"] == "view" for c in sc["checks"]):
            cmd += ["--view-dump", str(md / "view.txt"), "--view-dump-v1", str(md / "view-v1.txt")]
        rc, so, se, _ = run_capped(cmd, wall, int(min(mem_gb, 6) * 2 ** 30))
        ctx = {"canvases": {}, "replay_identical": True}
        if (md / "view.txt").exists():
            ctx["view"] = parse_view((md / "view.txt").read_text(encoding="utf-8"))
            ctx["view"]["resolve"] = make_resolver(app, md / "view.txt")
        for c in cans:
            f = md / f"canvas-{c}.png"
            if f.exists():
                ctx["canvases"][c] = Canvas(*decode_png(f.read_bytes()))
        verdicts = {c["id"]: run_check(c, ctx)["verdict"] for c in sc["checks"]} if rc == 0 else {}
        escaped = [c for c in m["fails"] if verdicts.get(c) != FAIL]
        out.append({"mutant": m["id"], "exit": rc, "verdicts": verdicts, "escaped": escaped,
                    "note": "" if rc == 0 else se.strip()[-200:]})
    (d / "mutants.json").write_text(json.dumps(out, indent=1), encoding="utf-8")
    return out


def run_journey(sc: dict, app: str, outdir: Path, mem_gb: float, wall: int) -> dict:
    """A journey (e2e.md section 3.5): phases are separate processes over one per-run directory.  The host features it
    needs are not built yet, so today this reports `not-built` naming them; the phase loop below is what runs once
    `HOST_HAS` lists them."""
    res = {"id": sc["id"], "title": sc.get("title", ""), "primary": sc.get("primary", []), "kind": "journey"}
    missing = sorted(set(sc.get("requires_host") or []) - HOST_HAS)
    if missing:
        res.update(verdict=NOT_BUILT, reason=f"the host lacks {', '.join(missing)} (e2e.md section 9)")
        return res
    d = outdir / sc["id"]
    fs = d / "fs"
    fs.mkdir(parents=True)
    verdicts = []
    for n, ph in enumerate(sc["phases"], 1):
        pd = d / f"phase-{n}"
        pd.mkdir()
        (pd / "intent.txt").write_text(f"seed {sc.get('seed', 1)}\n" + ph["intent"], encoding="utf-8", newline="\n")
        cmd = [app, "record", str(pd / "trace"), str(pd / "transcript"), "--intent", str(pd / "intent.txt"),
               "--screen", str(sc.get("screen", "1920x1080")), "--grant-write", str(fs), "--grant-read", str(fs)]
        for pk in ph.get("picks") or []:
            cmd += ["--pick", str((fs / pk[3:]).resolve())]
        cans = sorted({int(c["canvas"]) for c in ph["checks"] if c["kind"] in ("canvas", "canvas-size")})
        for c in cans:
            cmd += ["--canvas", f"{c}:{pd / ('canvas-%d.png' % c)}"]
        rc, so, se, info = run_capped(cmd, wall, int(min(mem_gb, 6) * 2 ** 30))
        shutil.copytree(fs, d / f"fs-after-{ph['id']}")
        if rc != 0:
            res.update(verdict=FAIL, reason=f"phase {ph['id']}: {se.strip()[-300:]}")
            return res
        ctx = {"canvases": {c: Canvas(*decode_png((pd / f"canvas-{c}.png").read_bytes())) for c in cans if (pd / f"canvas-{c}.png").exists()},
               "replay_identical": True, "fs": fs}
        verdicts += [run_check(c, ctx) for c in ph["checks"]]
    bad = [c["id"] for c in verdicts if c["verdict"] == FAIL]
    res.update(verdict=FAIL if bad else (NOT_BUILT if any(c["verdict"] == NOT_BUILT for c in verdicts) else PASS),
               reason=f"checks failed: {bad}" if bad else "")
    return res


def run_scenario(sc: dict, app: str, outdir: Path, mem_gb: float, wall: int, windowed: bool) -> dict:
    if sc.get("kind") == "journey":
        return run_journey(sc, app, outdir, mem_gb, wall)
    d = outdir / sc["id"]
    if d.exists():
        shutil.rmtree(d)
    d.mkdir(parents=True)
    res = {"id": sc["id"], "title": sc.get("title", ""), "primary": sc.get("primary", []), "verdict": FAIL, "reason": ""}
    t0 = time.time()
    if sc.get("driver", "intent") != "intent":
        res.update(verdict=NOT_BUILT, reason=f"driver {sc['driver']} is not built in the application")
        return res
    if set(sc.get("requires_host") or []) - HOST_HAS:
        res.update(verdict=NOT_BUILT, reason=f"the host lacks {sorted(set(sc['requires_host']) - HOST_HAS)}")
        return res
    shutil.copyfile(sc["_path_abs"], d / "scenario.yaml")
    (d / "intent.txt").write_text(f"seed {sc.get('seed', 1)}\n" + sc["intent"], encoding="utf-8", newline="\n")
    cans = sorted({int(c["canvas"]) for c in sc["checks"] if c["kind"] in ("canvas", "canvas-size")})
    cmd = [app, "record", str(d / "trace"), str(d / "transcript"), "--intent", str(d / "intent.txt"),
           "--screen", str(sc.get("screen", "1920x1080")), "--egui-log", str(d / "egui.log")]
    for c in cans:
        cmd += ["--canvas", f"{c}:{d / ('canvas-%d.png' % c)}"]
    if any(c["kind"] == "view" for c in sc["checks"]):
        cmd += ["--view-dump", str(d / "view.txt"), "--view-dump-v1", str(d / "view-v1.txt")]   # v1 carries the routing ids the route check reads
    for g in sc.get("grants") or []:
        cmd += ["--grant-write", str(d / "out")]
    mem = int(min(mem_gb, 6) * 2 ** 30)
    t_rec = time.time()
    rc, so, se, info = run_capped(cmd, wall, mem)
    res["record_s"] = round(time.time() - t_rec, 2)
    (d / "record.out").write_text(so + "\n--- stderr\n" + se, encoding="utf-8")
    res["record"] = {"exit": rc, "peak_gib": round(info["peak_bytes"] / 2 ** 30, 2), "killed": info["killed"]}
    if info["killed"]:
        res.update(verdict=BLOCKED, reason=f"the application was killed ({info['killed']} limit)")
        return finish(res, d, t0)
    if rc != 0:
        m = MISSING.search(se)
        if m and needs_selectors(sc):
            res.update(verdict=NOT_BUILT, reason=se.strip().splitlines()[-1] if se.strip() else "a needed widget is not on screen")
        else:
            why = se.strip()[-400:] or (so.strip().splitlines() or [""])[0][-300:]
            if "overflowed its stack" in se:
                why = "the application overflowed its stack: " + se.strip()[-200:]
            res.update(verdict=FAIL, reason=f"the application stopped (exit {rc}): {why}")
        return finish(res, d, t0)
    t_rep = time.time()
    rc2, so2, se2, _ = run_capped([app, "replay", str(d / "trace"), str(d / "transcript")], wall, mem)
    res["replay_s"] = round(time.time() - t_rep, 2)
    (d / "replay.out").write_text(so2 + "\n--- stderr\n" + se2, encoding="utf-8")
    identical = rc2 == 0 and "replay identical" in so2
    ctx = {"canvases": {}, "replay_identical": identical}
    for c in cans:
        f = d / f"canvas-{c}.png"
        if f.exists():
            ctx["canvases"][c] = Canvas(*decode_png(f.read_bytes()))
    if (d / "view.txt").exists():
        ctx["view"] = parse_view((d / "view.txt").read_text(encoding="utf-8"))
        ctx["view"]["resolve"] = make_resolver(app, d / "view.txt")
        ctx["view_path"] = str(d / "view-v1.txt")
    checks = [run_check(c, ctx) for c in sc["checks"]]
    if "view_path" in ctx:
        checks.append(run_check({"id": "routes", "kind": "routes", "because": "every interactive id the view emits has a route"}, ctx))
    checks.append(run_check({"id": "replay", "kind": "replay", "because": "the run is a function of its input"}, ctx))
    (d / "checks.json").write_text(json.dumps(checks, indent=1), encoding="utf-8")
    bad = [c["id"] for c in checks if c["verdict"] == FAIL]
    nb = [c["id"] for c in checks if c["verdict"] == NOT_BUILT]
    if bad:
        res.update(verdict=FAIL, reason=f"checks failed: {', '.join(bad)}")
    elif nb:
        res.update(verdict=NOT_BUILT, reason=f"checks not runnable: {', '.join(nb)}")
    else:
        res["verdict"] = PASS
    res["checks"] = {c["id"]: c["verdict"] for c in checks}
    return finish(res, d, t0)


def known_gaps() -> dict[str, str]:
    """{scenario id: reason} of tools/eidovra-e2e/known-gaps.yaml: scenarios whose capability the application does not
    build yet although every widget they name exists (a menu entry with no route, for one)."""
    import yaml
    f = HERE / "known-gaps.yaml"
    if not f.exists():
        return {}
    return {g["scenario"]: g["reason"] for g in (yaml.safe_load(f.read_text(encoding="utf-8")) or [])}


def finish(res: dict, d: Path, t0: float) -> dict:
    gap = known_gaps().get(res["id"])
    if gap and res["verdict"] == FAIL:
        res.update(verdict=NOT_BUILT, reason=f"known gap: {gap} (was: {res['reason']})")
    elif gap and res["verdict"] == PASS:
        res.update(verdict=FAIL, reason=f"known-gaps.yaml lists this scenario but it passes: the gap is closed, remove the entry")
    res["wall_s"] = round(time.time() - t0, 2)
    files = {p.name: sha(p) for p in sorted(d.iterdir()) if p.is_file() and p.name != "result.json"}
    res["sha256"] = files
    (d / "result.json").write_text(json.dumps(res, indent=1), encoding="utf-8")
    return res


# ------------------------------------------------------------------------------------------------ commands

def load_all():
    import specval
    errs: list = []
    defs, _r, _t = specval.parse(errs)
    cat = inv.inventory(defs, specval.SPEC)
    scs, problems = inv.load_scenarios()
    for sc in scs:
        sc["_path_abs"] = str(REPO / sc["_path"])
    return cat, scs, problems


def cmd_run(a) -> int:
    cat, scs, problems = load_all()
    caps = {r["id"] for r in cat}
    bad = []
    for sc in scs:
        bad += inv.scenario_problems(sc, caps)
    if problems or bad:
        print("\n".join(problems + bad))
        print("scenario files are invalid; nothing was run")
        return 2
    sel = [s for s in scs if (not a.only or s["id"] in a.only.split(",")) and (not a.area or s["_path"].split("/")[3] == a.area)]
    run_id = time.strftime("%Y%m%d", time.gmtime()) + "-" + str(1 + len([p for p in Path(a.out).glob(time.strftime("%Y%m%d", time.gmtime()) + "-*")]))
    outdir = Path(a.out) / run_id
    outdir.mkdir(parents=True)
    print(f"run {run_id}: {len(sel)} scenarios -> {outdir}", flush=True)
    results = []
    for sc in sel:
        if not a.no_wait_check:
            b = wait_free()
            if b:
                results.append({"id": sc["id"], "primary": sc.get("primary", []), "verdict": BLOCKED, "reason": f"heavy slot busy after the wait: {b}"})
                continue
        r = run_scenario(sc, a.app, outdir, a.mem_gb, a.wall, a.windowed)
        if a.mutants and r["verdict"] == PASS and sc.get("mutants"):
            ms = run_mutants(sc, a.app, outdir / sc["id"], a.mem_gb, a.wall)
            esc = [m for m in ms if m["escaped"] or m["exit"] != 0]
            r["mutants"] = {m["mutant"]: ("escaped " + ",".join(m["escaped"]) if m["escaped"] else ("stopped" if m["exit"] != 0 else "failed as listed")) for m in ms}
            if esc:
                r.update(verdict=FAIL, reason="mutants not failing their checks: " + ", ".join(m["mutant"] for m in esc))
        results.append(r)
        print(f"  {r['verdict']:<10} {sc['id']:<40} {r.get('wall_s', 0):>6}s {r.get('reason', '')[:100]}", flush=True)
    write_report(outdir, cat, results)
    return 0 if all(r["verdict"] in (PASS, NOT_BUILT) for r in results) else 1


def write_report(outdir: Path, cat: list, results: list) -> None:
    by_cap: dict[str, dict] = {}
    for r in results:
        for c in r.get("primary", []):
            by_cap[c] = r
    rows = []
    for c in cat:
        r = by_cap.get(c["id"])
        rows.append({"capability": c["id"], "title": c["title"], "scenario": r["id"] if r else None,
                     "verdict": r["verdict"] if r else UNAUTHORED, "reason": r.get("reason", "") if r else ""})
    tally: dict[str, int] = {}
    for r in rows:
        tally[r["verdict"]] = tally.get(r["verdict"], 0) + 1
    (outdir / "report.json").write_text(json.dumps({"tally": tally, "capabilities": rows, "scenarios": results}, indent=1), encoding="utf-8")
    md = ["# End-to-end report", "", "| verdict | capabilities |", "|---|---|"] + [f"| {k} | {v} |" for k, v in sorted(tally.items())]
    md += ["", "| capability | scenario | verdict | reason |", "|---|---|---|---|"]
    md += [f"| {r['capability']} | {r['scenario'] or ''} | {r['verdict']} | {r['reason'][:90].replace('|', '/')} |" for r in rows if r["verdict"] != UNAUTHORED]
    (outdir / "report.md").write_text("\n".join(md) + "\n", encoding="utf-8")
    print("tally: " + ", ".join(f"{k} {v}" for k, v in sorted(tally.items())))


def cmd_report(a) -> int:
    j = json.loads((Path(a.out) / "report.json").read_text(encoding="utf-8"))
    print((Path(a.out) / "report.md").read_text(encoding="utf-8"))
    return 0 if j["tally"].get(FAIL, 0) == 0 else 1


def cmd_list(a) -> int:
    cat, scs, _ = load_all()
    prim = {c: s["id"] for s in scs for c in s.get("primary", [])}
    for r in cat:
        print(f"{r['id']}\t{prim.get(r['id'], '-')}\t{r['title']}")
    print(f"{len(cat)} capabilities, {len(prim)} with a primary scenario, {len(scs)} scenarios")
    return 0


def selftest() -> int:
    ok = True

    def t(name, cond):
        nonlocal ok
        print(("PASS " if cond else "FAIL ") + name)
        ok &= bool(cond)
    # PNG round trip, including a filtered row decoded by the generic path
    rgba = bytes([1, 2, 3, 255, 0, 0, 0, 0, 9, 8, 7, 255, 0, 0, 0, 0])
    t("png round trip", decode_png(encode_png(2, 2, rgba)) == (2, 2, rgba))
    # oracles
    t("line oracle endpoints", {(0, 0), (4, 2)} <= line_oracle((0, 0), (4, 2)) and len(line_oracle((0, 0), (4, 2))) == 5)
    t("line oracle is symmetric in direction as a set", line_oracle((0, 0), (7, 3)) == line_oracle((7, 3), (0, 0)))
    t("rect oracle", len(rect_oracle((1, 1), (4, 3))) == 10 and len(rect_oracle((1, 1), (4, 3), True)) == 12)
    cv = Canvas(8, 8, encode_png(8, 8, b"\0" * 256) and b"\0" * 256)
    px = bytearray(256)
    for (x, y) in line_oracle((1, 1), (6, 4)):
        px[(y * 8 + x) * 4:(y * 8 + x) * 4 + 4] = bytes([0x33, 0x33, 0x33, 255])
    cv = Canvas(8, 8, bytes(px))
    t("exactly line passes", run_assert({"exactly": {"oracle": "line", "from": [1, 1], "to": [6, 4], "rgba": "333333ff"}}, cv)[0])
    t("exactly line fails when a pixel moved", not run_assert({"exactly": {"oracle": "line", "from": [1, 1], "to": [6, 5], "rgba": "333333ff"}}, cv)[0])
    t("connected", run_assert({"connected": {"from": [1, 1], "to": [6, 4]}}, cv)[0])
    t("within", run_assert({"within": {"path": [[1, 1], [6, 4]], "distance": 1}}, cv)[0] and not run_assert({"within": {"path": [[1, 1], [6, 1]], "distance": 1}}, cv)[0])
    t("blank outside", run_assert({"blank": {"outside": [1, 1, 6, 4]}}, cv)[0] and not run_assert({"blank": {"outside": [1, 1, 5, 4]}}, cv)[0])
    dump = ("view 2\npointer 10.5 20.5\n"
            "dock-group#1/tab#'Brushes'\ttab\t10 20 96 24\tenabled,selected\tBrushes\t-\t-\n"
            "dock-group#1/tab#'Palettes'\ttab\t10 20 96 24\tenabled\tPalettes\t-\t-\n"
            "dock-group#1/~text\ttext\t0 0 1 1\t-\tBrushes\t-\t-\n")
    vw = parse_view(dump)
    def fake(sel):
        hit = [e for e in vw["entries"] if e["role"] == "tab" and f"label='{e['label']}'" in sel]
        return (hit[0], "") if hit else (None, "absent: no node matches")
    vw["resolve"] = fake
    t("view selected", run_view_assert({"selected": "@**/tab[label='Brushes']"}, vw)[0] and run_view_assert({"unselected": "@**/tab[label='Palettes']"}, vw)[0]
      and not run_view_assert({"selected": "@**/tab[label='Palettes']"}, vw)[0] and not run_view_assert({"unselected": "@**/tab[label='Brushes']"}, vw)[0])
    t("view exists and absent", run_view_assert({"exists": "@**/tab[label='Brushes']"}, vw)[0] and run_view_assert({"absent": "@**/tab[label='Tilesets']"}, vw)[0]
      and not run_view_assert({"absent": "@**/tab[label='Brushes']"}, vw)[0])
    t("view no_text", run_view_assert({"no_text": "Tilesets"}, vw)[0] and not run_view_assert({"no_text": "Brushes"}, vw)[0])
    t("missing node message", MISSING.search("script line 3: absent: no node matches; nearest: -") is not None)
    t("needs selectors", needs_selectors({"needs": ["@tool-strip/tool[label='Pencil']", "@viewport/canvas"]}) == ["@tool-strip/tool[label='Pencil']", "@viewport/canvas"])
    return 0 if ok else 1


def main() -> int:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    r = sub.add_parser("run")
    r.add_argument("--app", required=True)
    r.add_argument("--out", required=True)
    r.add_argument("--only")
    r.add_argument("--area")
    r.add_argument("--windowed", action="store_true")
    r.add_argument("--mutants", action="store_true", help="after the run, record each stored mutant of every passing scenario")
    r.add_argument("--mem-gb", type=float, default=6)
    r.add_argument("--wall", type=int, default=300)
    r.add_argument("--no-wait-check", action="store_true")
    p = sub.add_parser("report")
    p.add_argument("--out", required=True)
    sub.add_parser("list")
    sub.add_parser("selftest")
    a = ap.parse_args()
    return {"run": cmd_run, "report": cmd_report, "list": cmd_list, "selftest": lambda _a: selftest()}[a.cmd](a)


if __name__ == "__main__":
    sys.exit(main())
