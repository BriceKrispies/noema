#!/usr/bin/env python3
"""Draw a 16 x 16 icon through Eidovra's own commands and read it back (WG-6784 groundwork, WG-6781).

An icon script names drawing actions in sprite pixels.  This tool turns it into a host input script that uses only
Eidovra's own interface: File > New sprite (menu entry 1002) with its form, the tool strip (ids 100 + slot), the
palette swatches (ids 21000 + index) and the viewport canvas (id 60000).  `noema-app record` runs it in the headless host, and the run is then replayed,
which must give the identical transcript.  The canvas pixels the app shows at the end are the result.

Icon script, one action per line, `#` followed by a space starts a comment, coordinates are sprite pixels with (0, 0) at the top left:

    size 16 16                 # the sprite size (first line; 16 x 16 unless stated)
    pencil 3 4 3 5 4 5         # Pencil stroke through these pixels (press, move through each, release)
    line 2 2 13 2              # Line tool from the first pixel to the second
    rect 2 2 13 13             # Rectangle shape tool, corner to corner (outline)
    fill 7 7                   # Paint bucket at this pixel
    swatch 15                  # click palette swatch 15: it becomes the foreground colour of the next actions
    palette 3 #3C8DDE          # set palette entry 3 to this colour (select swatch 3, type it in the Hex field, Enter)

A new sprite's palette is the default of `spec/raster/palette.md` section 8.8: 16 greys, swatch n is (17n, 17n, 17n, 255).
The foreground starts as the session default (black) until a swatch is clicked. `palette N #RRGGBB` selects swatch N
(which also makes its old colour the foreground) and edits the entry; click `swatch N` after it to draw in the new colour.

Outputs, in the directory given by --out (created if missing; files in it with these names are overwritten):

    icon.png        the sprite at 1x (straight-alpha RGBA, as the app composes it)
    icon@8x.png     the same, each pixel an 8 x 8 block (nearest neighbour)
    icon.mask       w * h bytes, row-major from the top left: 1 where alpha > 0, else 0
    icon.mask.txt   the mask as text, `#` for 1 and `.` for 0, one row per line
    icon.colours.txt  each distinct colour of the set pixels as `#RRGGBBAA count`, most frequent first
    host.script     the generated host input script
    run.trace       the recorded input trace (replay it: `noema-app replay run.trace run.transcript`)
    run.transcript  the event, command and outcome transcript of the run
    report.json     the run's exit codes, wall time, peak memory and the replay verdict

Usage:

    python tools/eidovra-icon/draw_icon.py ICON_SCRIPT --app NOEMA_APP_EXE --out DIR [--mem-gb 6] [--wall 600]

Every run of the app is under a Windows job object with a memory cap (`--mem-gb`, at most 6) and a wall limit.
"""
import argparse
import importlib.util
import json
import os
import re
import struct
import sys
import time
import zlib

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))

# Eidovra's interface ids (the specification is the source; each line names where the id is stated)
MENU_NEW_PROJECT = 1001     # same file: New sprite is enabled only with an open project (menu.pred.project_open)
PROJECT_NAME = 50000        # architecture/runtime.md, the NewProject form: name field and Create button
PROJECT_CREATE = 50001
MENU_NEW_SPRITE = 1002      # frontend/application-shell/menus-file-edit-view-image-layer-select.md, menu.file.item
FORM_NAME = 50010           # architecture/runtime.md section 2.2, the sprite.create form
FORM_WIDTH = 50011
FORM_HEIGHT = 50012
FORM_OK = 50018
CANVAS = 60000              # frontend/viewport/state.md section 10, view.canvas_draw
TOOL_BASE = 100             # frontend/workspaces/pixel-edit.md section 3: slot K is id 100 + K
TOOL_SLOT = {"pencil": 7, "fill": 11, "line": 13, "rect": 14}   # Eraser (slot 8) waits on the draw slice (ledger WG-6781-c)
HEX_FIELD = 20101           # frontend/panels/palettes.md section 7: the hex field of the selected entry (cmd:palette.edit)
SWATCH_BASE = 21000         # frontend/panels/palettes.md section 7: the swatch of index n is id 21000 + n (cmd:color.set_foreground)
SCREEN = (1920, 1080)


def parse_icon(text):
    """The icon script as (width, height, actions); an action is (verb, [ints])."""
    w = h = 16
    actions = []
    for n, raw in enumerate(text.splitlines(), 1):
        line = re.split(r"(?:^|\s)#(?=\s|$)", raw, maxsplit=1)[0].strip()   # `#` then a space starts a comment; `#3C8DDE` is a colour
        if not line:
            continue
        verb, *args = line.split()
        try:
            nums = [int(a) for a in args] if verb != "palette" else []
        except ValueError:
            raise SystemExit(f"line {n}: coordinates must be integers: {raw}")
        if verb == "size":
            if actions or len(nums) != 2 or min(nums) < 1:
                raise SystemExit(f"line {n}: `size W H` comes first, once")
            w, h = nums
            continue
        if verb == "palette":
            if len(args) != 2 or not args[0].isdigit() or not 0 <= int(args[0]) < 256 \
                    or not re.fullmatch(r"#?[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?", args[1]):
                raise SystemExit(f"line {n}: `palette N #RRGGBB` takes an index 0..255 and a hex colour")
            actions.append((verb, [int(args[0]), args[1] if args[1].startswith("#") else "#" + args[1]]))
            continue
        if verb == "swatch":
            if len(nums) != 1 or not 0 <= nums[0] < 256:
                raise SystemExit(f"line {n}: `swatch N` takes one palette index 0..255")
            actions.append((verb, nums))
            continue
        if verb not in TOOL_SLOT:
            raise SystemExit(f"line {n}: unknown action {verb} (one of size, swatch, {', '.join(TOOL_SLOT)})")
        need = {"pencil": None, "line": 4, "rect": 4, "fill": 2}[verb]
        if (need is None and (len(nums) < 2 or len(nums) % 2)) or (need is not None and len(nums) != need):
            raise SystemExit(f"line {n}: {verb} takes {'pixel pairs' if need is None else need} numbers")
        for i in range(0, len(nums), 2):
            if not (0 <= nums[i] < w and 0 <= nums[i + 1] < h):
                raise SystemExit(f"line {n}: pixel ({nums[i]}, {nums[i + 1]}) is outside the {w} x {h} sprite")
        actions.append((verb, nums))
    return w, h, actions


def host_script(name, w, h, actions):
    out = [
        "# generated by tools/eidovra-icon/draw_icon.py",
        f"screen {SCREEN[0]} {SCREEN[1]}",
        "frames 2",
        f"menu {MENU_NEW_PROJECT}            # File > New project",
        f"text {PROJECT_NAME} {name}",
        f"click {PROJECT_CREATE}                 # Create: cmd:project.new",
        "frames 2",
        f"menu {MENU_NEW_SPRITE}            # File > New sprite",
        f"text {FORM_NAME} {name}",
        f"number {FORM_WIDTH} {w}",
        f"number {FORM_HEIGHT} {h}",
        f"click {FORM_OK}                 # OK: creates the document and the sprite and shows it",
        "frames 2",
    ]
    tool = None
    for verb, nums in actions:
        if verb == "swatch":
            out.append(f"click {SWATCH_BASE + nums[0]}               # swatch {nums[0]}: cmd:color.set_foreground")
            continue
        if verb == "palette":
            out += [f"click {SWATCH_BASE + nums[0]}               # select swatch {nums[0]}",
                    "frames 2",
                    f"text {HEX_FIELD} {nums[1]}",
                    "key Enter                 # commit: cmd:palette.edit",
                    "frames 2"]
            continue
        if verb != tool:
            out.append(f"click {TOOL_BASE + TOOL_SLOT[verb]}                   # tool: {verb}")
            tool = verb
        if verb == "fill":
            out.append(f"canvas {CANVAS} {nums[0]} {nums[1]}")
        else:
            out.append(f"stroke {CANVAS} " + " ".join(map(str, nums)))
    out.append("frames 2")
    return "\n".join(out) + "\n"


def png_rgba(path):
    """Decode an 8-bit RGBA non-interlaced PNG (what the host writes); returns (w, h, bytes)."""
    data = open(path, "rb").read()
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise SystemExit(f"{path}: not a PNG")
    pos, idat = 8, b""
    w = h = None
    while pos < len(data):
        (n,) = struct.unpack(">I", data[pos:pos + 4])
        kind = data[pos + 4:pos + 8]
        body = data[pos + 8:pos + 8 + n]
        if kind == b"IHDR":
            w, h, depth, ctype, _, _, inter = struct.unpack(">IIBBBBB", body)
            if (depth, ctype, inter) != (8, 6, 0):
                raise SystemExit(f"{path}: expected 8-bit RGBA, not interlaced")
        elif kind == b"IDAT":
            idat += body
        pos += 12 + n
    raw = zlib.decompress(idat)
    stride = w * 4
    out = bytearray()
    prev = bytearray(stride)
    for y in range(h):
        f = raw[y * (stride + 1)]
        row = bytearray(raw[y * (stride + 1) + 1:(y + 1) * (stride + 1)])
        for i in range(stride):
            a = row[i - 4] if i >= 4 else 0
            b = prev[i]
            c = prev[i - 4] if i >= 4 else 0
            if f == 1: row[i] = (row[i] + a) & 255
            elif f == 2: row[i] = (row[i] + b) & 255
            elif f == 3: row[i] = (row[i] + (a + b) // 2) & 255
            elif f == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                row[i] = (row[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
            elif f != 0:
                raise SystemExit(f"{path}: unknown filter {f}")
        out += row
        prev = row
    return w, h, bytes(out)


def png_write(path, w, h, rgba):
    raw = b"".join(b"\x00" + rgba[y * w * 4:(y + 1) * w * 4] for y in range(h))
    def chunk(k, b):
        return struct.pack(">I", len(b)) + k + b + struct.pack(">I", zlib.crc32(k + b) & 0xFFFFFFFF)
    png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)) \
        + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
    open(path, "wb").write(png)


def scale(w, h, rgba, k):
    rows = []
    for y in range(h):
        row = b"".join(rgba[(y * w + x) * 4:(y * w + x) * 4 + 4] * k for x in range(w))
        rows.extend([row] * k)
    return b"".join(rows)


def capped():
    spec = importlib.util.spec_from_file_location("eid_translate", os.path.join(REPO, "tools", "eidovra-spec", "translate.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod.run_capped


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("icon")
    ap.add_argument("--app", required=True, help="the noema-app executable built with Eidovra's emitted app")
    ap.add_argument("--out", required=True)
    ap.add_argument("--name", default="icon", help="the sprite's name in the New sprite form")
    ap.add_argument("--mem-gb", type=float, default=6.0)
    ap.add_argument("--wall", type=int, default=600)
    a = ap.parse_args()
    if a.mem_gb > 6:
        raise SystemExit("--mem-gb is at most 6")
    w, h, actions = parse_icon(open(a.icon, encoding="utf-8").read())
    os.makedirs(a.out, exist_ok=True)
    p = lambda n: os.path.join(a.out, n)
    open(p("host.script"), "w", encoding="utf-8", newline="\n").write(host_script(a.name, w, h, actions))
    run = capped()
    mem = int(a.mem_gb * 1024 ** 3)
    report = {"icon": os.path.abspath(a.icon), "size": [w, h]}

    t = time.time(); info = {}
    rc, so, se = run([a.app, "record", p("run.trace"), p("run.transcript"), "--script", p("host.script"),
                      "--canvas", f"{CANVAS}:{p('icon.png')}"], a.wall, mem, info)
    report["record"] = {"rc": rc, "wall_s": round(time.time() - t, 1), "peak_gb": round(info.get("peak_job_bytes", 0) / 1e9, 2),
                        "killed": info.get("killed"), "stdout": so[-2000:], "stderr": se[-2000:]}
    if rc != 0:
        json.dump(report, open(p("report.json"), "w"), indent=2)
        raise SystemExit(f"record failed (rc {rc}): {se.strip()[-800:] or so.strip()[-800:]}")

    t = time.time(); info = {}
    rc, so, se = run([a.app, "replay", p("run.trace"), p("run.transcript")], a.wall, mem, info)
    report["replay"] = {"rc": rc, "wall_s": round(time.time() - t, 1), "peak_gb": round(info.get("peak_job_bytes", 0) / 1e9, 2),
                        "identical": rc == 0 and "replay identical" in so, "stdout": so[-500:]}

    cw, ch, rgba = png_rgba(p("icon.png"))
    if (cw, ch) != (w, h):
        raise SystemExit(f"the canvas is {cw} x {ch}, the icon script asked for {w} x {h}")
    png_write(p("icon@8x.png"), w * 8, h * 8, scale(w, h, rgba, 8))
    mask = bytes(1 if rgba[i * 4 + 3] > 0 else 0 for i in range(w * h))
    open(p("icon.mask"), "wb").write(mask)
    open(p("icon.mask.txt"), "w", encoding="utf-8", newline="\n").write(
        "".join("".join("#" if mask[y * w + x] else "." for x in range(w)) + "\n" for y in range(h)))
    report["set_pixels"] = sum(mask)
    counts = {}
    for i in range(w * h):
        if mask[i]:
            c = "#" + bytes(rgba[i * 4:i * 4 + 4]).hex().upper()
            counts[c] = counts.get(c, 0) + 1
    colours = sorted(counts.items(), key=lambda kv: (-kv[1], kv[0]))
    report["colours"] = dict(colours)
    open(p("icon.colours.txt"), "w", encoding="utf-8", newline="\n").write("".join(f"{c} {k}\n" for c, k in colours))
    json.dump(report, open(p("report.json"), "w"), indent=2)
    print(f"icon {w} x {h}: {sum(mask)} pixels set; replay {'identical' if report['replay']['identical'] else 'DIFFERS'}")
    print(open(p("icon.mask.txt"), encoding="utf-8").read(), end="")
    print("colours: " + ", ".join(f"{c} x{k}" for c, k in colours))
    return 0 if report["replay"]["identical"] else 1


if __name__ == "__main__":
    sys.exit(main())
