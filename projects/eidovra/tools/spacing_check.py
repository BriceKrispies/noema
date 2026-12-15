#!/usr/bin/env python3
"""The spacing check of a built Eidovra frame (WG-6997, REQ-DS-029, ADR-1647): the spacing system of
`spec/frontend/design-system/tokens.md` section 4.1 held to the view dump of the running application.

    python tools/spacing_check.py --dump FILE.view-dump [--dump ...]

The dump is the host's `record --view-dump` (one node per line, `KIND ID X Y W H FLAGS TEXT\\tICON\\tGROUP`, depth by two spaces).
The check knows the rule, not the application: it finds the regions of the frame from the nodes themselves and refuses

* **touch**: two regions that touch or overlap without a declared gap. A *band* (a node at depth 0 that spans the window's
  width, the menu bar, the tool-options bar and the status bar, or a strip that runs from one band to another at the window's
  edge, the tool strip) meets a band only along an edge; a *frame* (a dock group, a bordered `panel` at depth 0 outside every
  band) is `GUTTER` from every band and from the window's edge, and `SPLITTER` from the frame it faces.
* **off-scale**: an inset that is not on the spacing scale. For every container (a band, a panel body `clip`, a row `region`,
  a toolbar fill) and every content node inside it, an inset smaller than `NEAR` from an edge of the container must be one of
  `SCALE`; an inset of 0 is allowed only on both sides of one axis (a node that spans its container: a row slot, a centred
  message, the canvas). A text node is a row slot vertically (it centres its line in its rectangle), so its vertical insets
  are not measured. The gap between two neighbouring content nodes of one container is on the scale too, except between the
  tabs of one strip, which meet at their divider, and between the rows of one list or cell grid, which meet at their line.
* **misaligned**: sibling edges that do not line up. Frames stacked in one column share their left and right edges; the left
  insets of the left-aligned content of one container (nodes near the left edge that do not span it) are one value, the
  container's content line, and every band's content line is the same one, `CONTENT`.

Exit status 0 when no dump has a finding.
"""
from __future__ import annotations

import argparse
import re
import sys
from dataclasses import dataclass, field
from pathlib import Path

# ds.space.* (tokens.md section 4) and the structural tokens of section 4.1
SCALE = {2, 4, 6, 8, 12, 16}
GUTTER = 4          # ds.gutter = ds.space.xs
SPLITTER = 5        # shell.splitter_w, the declared gap between two frames (ADR-0992)
CONTENT = 8         # ds.content_inset = ds.space.m
NEAR = 24           # an inset below this is an edge inset
LINE_KINDS = {"fill", "border", "line"}
DECOR = {"hint", "group", "panel", "fill", "border", "line", "clip"}


@dataclass
class Node:
    kind: str
    id: str
    x: int
    y: int
    w: int
    h: int
    text: str
    depth: int
    line_no: int
    children: list = field(default_factory=list)

    @property
    def r(self):
        return self.x + self.w

    @property
    def b(self):
        return self.y + self.h

    def name(self):
        t = self.text.split("\\t")[0][:28]
        return f"{self.kind} {self.id if self.id != '-' else ''}{(' ' + repr(t)) if t else ''} ({self.x},{self.y} {self.w}x{self.h})".replace("  ", " ")

    def contains(self, o):
        return self.x <= o.x and self.y <= o.y and o.r <= self.r and o.b <= self.b

    def is_line(self):
        return self.kind in LINE_KINDS and (self.w <= 1 or self.h <= 1)


LINE = re.compile(r"^( *)(\S+) (\S+) (-?\d+) (-?\d+) (-?\d+) (-?\d+) (\S+) ?(.*)$")


def parse(path: Path):
    roots, stack = [], []
    for i, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        m = LINE.match(raw)
        if not m:
            continue
        ind, kind, nid, x, y, w, h, _flags, text = m.groups()
        n = Node(kind, nid, int(x), int(y), int(w), int(h), text.split("\t")[0], len(ind) // 2, i)
        while stack and stack[-1].depth >= n.depth:
            stack.pop()
        (stack[-1].children if stack else roots).append(n)
        stack.append(n)
    return roots


def flatten(ns):
    for n in ns:
        yield n
        yield from flatten(n.children)


MIN_FILL = 4   # ds.space.xs: the least a fill may be
BAR_PAD = 4    # ds.bar_pad_y
CONTROL_H = 24 # ds.control_slot_h


def facing_gap(a, b):
    """(axis, gap) when a and b face each other across one axis (their projections on the other axis overlap), else None."""
    ox = min(a.r, b.r) - max(a.x, b.x)
    oy = min(a.b, b.b) - max(a.y, b.y)
    if ox > 0 and oy > 0:
        return ("overlap", -min(ox, oy))
    if oy > 0:
        return ("x", max(a.x, b.x) - min(a.r, b.r))
    if ox > 0:
        return ("y", max(a.y, b.y) - min(a.b, b.b))
    return None


def check(path: Path):
    roots = parse(path)
    W = max(n.r for n in roots)
    H = max(n.b for n in roots)
    out = []
    top = [n for n in roots if not (n.x == 0 and n.y == 0 and n.w == W and n.h == H)]
    # bands: full-width surfaces, and the strip between two bands at the window's left or right edge
    wide = [n for n in top if n.kind in ("fill", "panel") and n.x == 0 and n.w == W and n.h >= 16]
    strips = [n for n in top if n.kind in ("fill", "panel") and n.h >= 16 and n.w >= 16 and n.x == 0 and n.w <= 48
              and any(b.b == n.y for b in wide) and any(b.y == n.b for b in wide)]
    bands = wide + strips
    frames = [n for n in top if n.kind == "panel" and n not in bands and n.w >= 48 and n.h >= 48
              and not any(b.contains(n) for b in bands)]
    regions = [("band", n) for n in bands] + [("frame", n) for n in frames]

    # 1. touch: regions meet only by a declared gap
    for i, (ka, a) in enumerate(regions):
        for kb, b in regions[i + 1:]:
            g = facing_gap(a, b)
            if g is None:
                continue
            axis, gap = g
            if gap > 16:
                continue
            want = 0 if ka == kb == "band" else (SPLITTER if ka == kb == "frame" else GUTTER)
            if axis == "overlap":
                out.append(f"touch: {ka} {a.name()} and {kb} {b.name()} overlap")
            elif gap != want:
                what = "touch" if gap == 0 else "touch"
                out.append(f"{what}: {ka} {a.name()} and {kb} {b.name()} are {gap} apart across {axis}; the declared gap is {want}")
        if ka == "frame":
            for edge, d in (("left", a.x), ("top", a.y), ("right", W - a.r), ("bottom", H - a.b)):
                if d < GUTTER or (d < 16 and d != GUTTER):
                    out.append(f"touch: frame {a.name()} is {d} from the window's {edge} edge; the declared gap is {GUTTER}")

    # 1b. alignment of frames stacked in one column / side by side in one row
    for i, a in enumerate(frames):
        for b in frames[i + 1:]:
            g = facing_gap(a, b)
            if g and g[0] == "y" and g[1] <= 16 and (a.x != b.x or a.r != b.r):
                out.append(f"misaligned: frames {a.name()} and {b.name()} are stacked but their left/right edges differ")
            if g and g[0] == "x" and g[1] <= 16 and (a.y != b.y) and (a.y - GUTTER in [w.b for w in wide]) and (b.y - GUTTER in [w.b for w in wide]):
                out.append(f"misaligned: frames {a.name()} and {b.name()} both start below a band but their tops differ")

    # 2. containers and their content
    containers = []   # (label, rect node, content nodes)
    every = list(flatten(roots))
    clips = [n for n in every if n.kind == "clip"]
    rows = [n for n in every if n.kind == "region"]
    toolbars = [n for n in top if n.kind == "fill" and n not in bands and n.h >= 24 and n.w >= 48
                and not any(n.contains(t) for t in top if t.kind == "tab") and any(f.contains(n) for f in frames)
                and any(n.contains(c) for c in top if c.kind == "group")]
    tabstrips = [n for n in top if n.kind == "tab_strip"]
    boxes = bands + clips + rows + toolbars + tabstrips

    def content_nodes():
        for n in every:
            if n.kind in DECOR or n.kind == "region" and False:
                continue
            if n.is_line():
                continue
            yield n
        # groups are transparent; a small panel inside a band (a framed chip) is content of the band
        for n in every:
            if n.kind == "panel" and n.depth > 0 and n.w < 200:
                yield n

    owner = {}
    for n in content_nodes():
        best = None
        for c in boxes:
            if c is n or not c.contains(n) or (c.kind == "region" and n.kind == "region"):
                continue
            if best is None or c.w * c.h < best.w * best.h:
                best = c
        if best is not None:
            owner.setdefault(id(best), (best, []))[1].append(n)

    band_lines = []
    for c, kids in owner.values():
        label = ("band" if c in bands else "tab strip" if c in tabstrips else "row" if c.kind == "region" else "body" if c.kind == "clip" else "toolbar")
        lefts, rights = [], []
        for n in kids:
            li, ri, ti, bi = n.x - c.x, c.r - n.r, n.y - c.y, c.b - n.b
            axes = [("left", li, ri), ("right", ri, li)]
            if n.kind != "text" and n.kind != "menubar":
                axes += [("top", ti, bi), ("bottom", bi, ti)]
            for side, d, other in axes:
                if d >= NEAR:
                    continue
                if d == 0 and other == 0:
                    continue     # spans the container on this axis
                if n.kind == "menubar" and side == "left" and d == 0:
                    continue     # the titles carry their own padding (Controls.pad_x), declared in chrome.md section 4.1
                if label == "tab strip" and side in ("top", "bottom") and d == 0:
                    continue     # a tab is the strip's full height
                if n.kind == "glyph_button" and side in ("right", "bottom") and d >= MIN_FILL:
                    continue     # a fill: a fixed-pitch grid ends where its last column or row ends (tokens.md section 4.1)
                if side == "right" and d >= MIN_FILL and "More controls" in n.name():
                    continue     # a fill: a toolbar's overflow button stands right after its last drawn control (tokens.md section 4.1)
                if d not in SCALE:
                    out.append(f"off-scale: {n.name()} is {d} from the {side} edge of its {label} {c.name()} (scale {sorted(SCALE)})")
            # a toolbar is the control height plus ds.bar_pad_y above and below (WG-7002): a 24-point control in a toolbar
            # or a band across the window stands BAR_PAD from its top and its bottom
            if (label == "toolbar" or (label == "band" and c in wide)) and n.kind != "text" and n.h == CONTROL_H \
                    and (ti, bi) != (BAR_PAD, BAR_PAD):
                out.append(f"toolbar: {n.name()} is {ti} from the top and {bi} from the bottom of its {label} {c.name()}; "
                           f"a toolbar is {CONTROL_H} + 2 x {BAR_PAD} high with its controls {BAR_PAD} from each edge")
            # the content lines: a node near an edge that is not a row of the container (a row spans it with the row inset,
            # ds.row_inset, the same on both sides) stands on the container's left or right content line
            row = n.kind == "region" or (li == ri and li <= 2)
            if n.kind != "menubar" and not row and 0 < li < NEAR:
                lefts.append((li, n))
            if n.kind not in ("menubar", "glyph_button") and not row and 0 < ri < NEAR and li != ri:   # a grid ends where its columns end
                rights.append((ri, n))
        for side, found in (("left", lefts), ("right", rights)):
            if not found:
                continue
            vals = sorted({v for v, _ in found})
            if len(vals) > 1:
                ex = "; ".join(f"{v}: {next(n for d, n in found if d == v).name()}" for v in vals)
                out.append(f"misaligned: the {side} content line of {label} {c.name()} is {len(vals)} different insets ({ex})")
            if label == "band":
                band_lines.append((side, vals[0], c))
        # neighbours inside one container: the gap between two facing nodes is on the scale
        ks = [n for n in kids if n.kind != "menubar"]
        for i, a in enumerate(ks):
            for b in ks[i + 1:]:
                if a.contains(b) or b.contains(a):
                    continue
                g = facing_gap(a, b)
                if g is None or g[0] == "overlap":
                    continue
                axis, gap = g
                if gap >= NEAR:
                    continue
                if any(n is not a and n is not b and facing_gap(a, n) and facing_gap(n, b) and
                       facing_gap(a, n)[0] == axis and 0 <= facing_gap(a, n)[1] < gap for n in ks):
                    continue     # not neighbours: another node lies between them
                if label == "tab strip" and gap == 0:
                    continue
                if axis == "y" and gap == 0 and "region" in (a.kind, b.kind):
                    continue     # rows of one list or cell grid meet at their shared line (tokens.md section 4.1, ADR-1648)
                if gap == 0 and "text" in (a.kind, b.kind):
                    continue     # a text node is a row slot: its line is centred in it, so slots may meet
                if axis == "y" and gap >= MIN_FILL and c.b - max((a, b), key=lambda n: n.y).b in SCALE:
                    continue     # a fill: the space between content that flows from the top and a footer anchored to the bottom
                if gap not in SCALE:
                    out.append(f"off-scale: {a.name()} and {b.name()} in {label} {c.name()} are {gap} apart across {axis} (scale {sorted(SCALE)})")
    for side, v, c in band_lines:
        if v != CONTENT:
            out.append(f"misaligned: the {side} content line of band {c.name()} is {v}, the window's content line is {CONTENT}")
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dump", action="append", required=True)
    a = ap.parse_args()
    bad = 0
    for d in a.dump:
        fs = check(Path(d))
        print(f"{d}: {len(fs)} spacing findings")
        for f in fs:
            print("    " + f)
        bad += len(fs)
    print("spacing_check: " + ("ok" if bad == 0 else f"FAILED, {bad} findings"))
    return 0 if bad == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
