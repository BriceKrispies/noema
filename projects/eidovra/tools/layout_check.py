#!/usr/bin/env python3
"""The layout check of a built Eidovra application (WG-6861, REQ-UI-112, AC-UI-112.2): run by the coordinator on every build.

    python tools/layout_check.py --exe PATH/eidovra.exe [--workdir DIR] [--mem BYTES] [--wall SEC]

The rule is `view.tree_clear_in` of `spec/frontend/application-shell/view-models.md` (section 1, the layout rule); the host
(Noema `layoutcheck`, the script verb `expect layout`) applies the same rule to the frame the built application shows, and it
needs no knowledge of the application: it names every undersized `Button`/`Number`/`Field` (below `Style.interact_size`), every
pair of nodes that take space and share area, and every node outside its `Clip` (each panel body is one) or the window. The
frame is checked at 1920x1080, 1366x768 and 1024x640, at start-up and with a palette entry selected (the hex field is then
drawn), so a panel that overflows or overlaps at any of the sizes fails here, by name, before it can land in a build.
Every frame is also dumped (`record --view-dump`) and held to the semantic inventory of the owner's reference look,
`tools/semantic_check.py --dump` (WG-6898), and the host's `expect layout` reports text that overflows or wraps. The start-up dumps at
1920x1080 and 1366x768 are also held to the spacing system, `tools/spacing_check.py --dump` (WG-6997, REQ-DS-029).

Why this and not `landing.py`: landing translates the specification and checks that it can be emitted, but nothing in it
evaluates a view; the frame exists only in a built application. `landing.py` does hold the rule's own definitions to the
translation standard (`roots-check`), so a rule that cannot be translated cannot land; this tool then runs it on the build.

Exit status 0 when every frame has no finding.
"""
from __future__ import annotations

import argparse
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent / "eidovra-spec"))
from translate import run_capped  # noqa: E402

SIZES = [(1920, 1080), (1366, 768), (1024, 640)]
# a state is a list of script lines run after `screen W H` (the ids are those of the application's own frame)
STATES = {
    "start-up": [],
    "palette entry 5 selected": ["click 21005", "frames 2"],
    # a sprite open with the Pencil: the layer rows, the viewport toolbar and the Pencil's options are drawn (WG-6898)
    "sprite open": ["menu 1002", "frames 2", "click 50018", "frames 2", "click 107", "frames 2"],
}
# the states of the semantic inventory (`tools/semantic_check.py`) that a script state is in
SEMANTIC_STATES = {"start-up": set(), "palette entry 5 selected": set(), "sprite open": {"sprite", "pencil"}}


def run_state(exe: str, work: Path, size, name: str, lines: list[str], mem: int, wall: int):
    w, h = size
    tag = f"{w}x{h}-{name.split()[0]}"
    script = work / f"{tag}.script"
    script.write_text("\n".join([f"screen {w} {h}", "frames 2", *lines, "expect layout", ""]), encoding="utf-8")
    info: dict = {}
    t = time.time()
    dump = work / f"{tag}.view-dump"
    rc, out, err = run_capped([exe, "record", str(work / f"{tag}.trace"), str(work / f"{tag}.transcript"), "--script", str(script),
                               "--view-dump-v1", str(dump)], wall, mem, info)   # semantic_check reads the v1 dump (kind, id, rectangle, text)
    text = (out + err).strip()
    # the frame must also be the frame the owner's reference shows: the semantic inventory against this dump (WG-6898)
    if rc == 0 and dump.exists():
        when = set(SEMANTIC_STATES.get(name, set())) | ({"wide"} if w >= 1366 else set())
        p = subprocess.run([sys.executable, str(Path(__file__).resolve().parent / "semantic_check.py"), "--dump", str(dump),
                            "--when", ",".join(sorted(when)) or "-"], capture_output=True, text=True, encoding="utf-8", errors="replace")
        if p.returncode != 0:
            rc, text = p.returncode, (text + "\nsemantic_check on " + dump.name + ":\n" + p.stdout + p.stderr).strip()
        # the spacing system (WG-6997, REQ-DS-029): at start-up at the two sizes the system is held at
        if name == "start-up" and w >= 1366:
            q = subprocess.run([sys.executable, str(Path(__file__).resolve().parent / "spacing_check.py"), "--dump", str(dump)],
                               capture_output=True, text=True, encoding="utf-8", errors="replace")
            if q.returncode != 0:
                rc, text = q.returncode, (text + "\nspacing_check on " + dump.name + ":\n" + q.stdout + q.stderr).strip()
    return rc, text, time.time() - t


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--exe", required=True)
    ap.add_argument("--workdir", default=None)
    ap.add_argument("--mem", type=int, default=6 * 2**30)
    ap.add_argument("--wall", type=int, default=300)
    a = ap.parse_args()
    import tempfile
    work = Path(a.workdir) if a.workdir else Path(tempfile.mkdtemp(prefix="eid-layout-"))
    work.mkdir(parents=True, exist_ok=True)
    bad = 0
    for size in SIZES:
        for name, lines in STATES.items():
            rc, text, dt = run_state(a.exe, work, size, name, lines, a.mem, a.wall)
            status = "ok" if rc == 0 else "FAILED"
            print(f"{size[0]}x{size[1]} {name:26s} {status:6s} {dt:5.1f} s")
            if rc != 0:
                bad += 1
                for ln in text.splitlines()[-400:]:
                    print("    " + ln)
    print(f"layout_check: {'ok' if not bad else f'FAILED in {bad} frames'}")
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
