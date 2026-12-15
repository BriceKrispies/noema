#!/usr/bin/env python3
"""The Noema commit this repository is checked against (WG-6973).

`tools/eidovra-spec/noema-pin.txt` names one Noema commit (`noema-commit: <40 hex digits>`). The translation of the specification
emits Noema language text and the std frame types of `std-ui-types.txt`; both depend on the Noema that reads them (a note kind,
a std constructor list). Landing builds nothing and guesses nothing: it finds the `noema-lang` built from the pinned commit and
refuses, by a named finding, when the translation or the std types disagree with it.

    python tools/eidovra-spec/noema_pin.py --check [--translation DIR] [--allow-unlanded-pin] [--build-noema]
    python tools/eidovra-spec/noema_pin.py --path       # print the pinned noema-lang, or the finding and exit 2

Findings (each printed as `REFUSED noema-pin.<name>: ...`):

  missing                the pin file is absent or has no `noema-commit:` line
  unknown-commit         the commit is not in the Noema repository (`NOEMA_REPO`, default the Noema repository this project lives in)
  not-on-master          the commit is not an ancestor of the Noema `master` (`--allow-unlanded-pin` downgrades it to a warning, for the
                         one change that pins a commit the owner has not landed yet)
  not-built              no Noema worktree is checked out at the commit with a built `.lake/build/bin/noema-lang.exe`;
                         `--build-noema` adds a worktree `pin-<commit>` and runs `lake build noemalang` in it
  worktree-dirty         that worktree has uncommitted changes to the sources, so the binary is not the commit's
  std-unreadable         `noema-lang std` failed
  std-ui-types-stale     `std-ui-types.txt` differs from the std.ui/std.app types the pinned `noema-lang std` prints
  note-kind-refused      the translation uses a note kind (with the arguments it emits) the pinned `noema-lang check` refuses
"""
from __future__ import annotations

import argparse
import glob
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
PIN_FILE = HERE / "noema-pin.txt"
NOEMA_REPO = Path(os.environ.get("NOEMA_REPO", str(Path(__file__).resolve().parents[4])))
EXE = "noema-lang.exe" if os.name == "nt" else "noema-lang"


class Refused(Exception):
    def __init__(self, name: str, message: str):
        super().__init__(f"noema-pin.{name}: {message}")
        self.name = name
        self.message = message


def git(*args: str, repo: Path = NOEMA_REPO) -> subprocess.CompletedProcess:
    return subprocess.run(["git", "-C", str(repo), *args], capture_output=True, text=True, encoding="utf-8", errors="replace")


def read_pin() -> str:
    try:
        text = PIN_FILE.read_text(encoding="utf-8")
    except OSError:
        raise Refused("missing", f"{PIN_FILE} does not exist; record the Noema commit this repository is checked against")
    for line in text.splitlines():
        m = re.match(r"^noema-commit:\s*([0-9a-f]{40})\s*$", line)
        if m:
            return m.group(1)
    raise Refused("missing", f"{PIN_FILE} has no `noema-commit: <40 hex digits>` line")


def worktrees() -> list[tuple[Path, str]]:
    out, cur = [], None
    for line in git("worktree", "list", "--porcelain").stdout.splitlines():
        if line.startswith("worktree "):
            cur = Path(line[9:])
        elif line.startswith("HEAD ") and cur is not None:
            out.append((cur, line[5:]))
    return out


def build_worktree(pin: str) -> Path:
    wt = NOEMA_REPO / ".claude" / "worktrees" / f"pin-{pin[:12]}"
    if not wt.exists():
        r = git("worktree", "add", "--detach", str(wt), pin)
        if r.returncode != 0:
            raise Refused("not-built", f"git worktree add {wt} {pin[:12]} failed: {r.stderr.strip()[:200]}")
    print(f"building noema-lang in {wt} (lake build noema-lang)", flush=True)
    r = subprocess.run(["lake", "build", "noemalang"], cwd=wt)
    if r.returncode != 0:
        raise Refused("not-built", f"lake build noemalang failed in {wt}")
    return wt


def pinned_noema_lang(pin: str | None = None, build: bool = False) -> Path:
    """The `noema-lang` built from the pinned commit, or a Refused."""
    pin = pin or read_pin()
    if git("cat-file", "-e", pin + "^{commit}").returncode != 0:
        raise Refused("unknown-commit", f"{pin[:12]} is not a commit of {NOEMA_REPO}")
    wt = next((p for p, head in worktrees() if head == pin and (p / ".lake" / "build" / "bin" / EXE).exists()), None)
    if wt is None and build:
        wt = build_worktree(pin)
    if wt is None:
        raise Refused("not-built", f"no Noema worktree at {pin[:12]} has a built {EXE}; check one out and run "
                                   f"`lake build noemalang` in it, or pass --build-noema")
    dirty = git("status", "--porcelain", "--untracked-files=no", "--", "Noema", "codegen", "lakefile.lean", repo=wt).stdout.strip()
    if dirty:
        raise Refused("worktree-dirty", f"{wt} has uncommitted source changes: {dirty.splitlines()[0]}")
    exe = wt / ".lake" / "build" / "bin" / EXE
    # `lake build` is content-addressed: a no-op when the binary is current (seconds), a rebuild when the sources moved on
    lake = shutil.which("lake") or str(Path.home() / ".elan" / "bin" / "lake")
    r = subprocess.run([lake, "build", "noemalang"], cwd=wt, capture_output=True, text=True, encoding="utf-8", errors="replace")
    if r.returncode != 0:
        raise Refused("not-built", f"`lake build noemalang` failed in {wt}: {(r.stdout + r.stderr).strip()[-300:]}")
    return exe


def run(cmd: list[str], timeout: int = 300) -> tuple[int, str]:
    p = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=timeout)
    return p.returncode, (p.stdout + p.stderr)


def check_std_types(exe: Path) -> None:
    sys.path.insert(0, str(HERE))
    import translate as tr  # noqa: PLC0415  (translate imports this module for its default, so import it late)
    with tempfile.TemporaryDirectory() as td:
        out = Path(td) / "std.txt"
        rc, text = run([str(exe), "std", "--out", str(out)], 120)
        if rc != 0 or not out.exists():
            raise Refused("std-unreadable", f"`{exe} std` failed (rc {rc}): {text.strip()[:300]}")
        lib = tr.std_ui_decls(out.read_text(encoding="utf-8"))
    mine = [l for l in Path(tr.STD_UI_FILE).read_text(encoding="utf-8").splitlines() if l.strip()]
    if lib != mine:
        names = sorted({(lambda m: (m.group(1) or m.group(2)) if m else l[:40])(tr.STD_UI_LINE.match(l)) for l in set(lib) ^ set(mine)})
        raise Refused("std-ui-types-stale", f"{tr.STD_UI_FILE} differs from `noema-lang std` of the pinned commit in {', '.join(names)}; "
                                            f"regenerate it with `translate.py std-ui --noema {exe}` or move the pin")


def note_samples(nl_dir: Path) -> dict[str, tuple[str, str]]:
    """One emitted note per kind: kind -> (the note's schema text, the file it came from)."""
    seen: dict[str, tuple[str, str]] = {}
    for f in sorted(glob.glob(str(nl_dir / "**" / "*.nl"), recursive=True)):
        with open(f, encoding="utf-8") as fh:
            for ln in fh:
                m = re.match(r"^note \S+ :: (([a-z]+)\(.*)\.\s*$", ln)
                if m and m.group(2) not in seen:
                    seen[m.group(2)] = (m.group(1), f)
    return seen


def check_note_kinds(exe: Path, nl_dir: Path) -> list[Refused]:
    """Each note kind the translation emits, as emitted, is accepted by the pinned `noema-lang check` (no store needed)."""
    bad = []
    with tempfile.TemporaryDirectory() as td:
        probe = Path(td) / "probe.nl"
        for kind, (schema, src) in sorted(note_samples(nl_dir).items()):
            probe.write_text(f"def probe.f :: arrow(int, [], int).\nprobe.f(X) := X.\nnote probe.f :: {schema}.\n", encoding="utf-8", newline="\n")
            rc, text = run([str(exe), "check", "--in", str(probe)], 120)
            m = re.search(r"lang\.note_schema: [^\n]*", text)
            if m:
                bad.append(Refused("note-kind-refused", f"`note ... :: {kind}(...)` as emitted in {Path(src).name} is refused by the pinned "
                                                       f"noema-lang: {m.group(0)}"))
    return bad


def check(translation: Path | None, allow_unlanded: bool, build: bool) -> int:
    findings: list[Refused] = []
    try:
        pin = read_pin()
        exe = pinned_noema_lang(pin, build)
        if git("merge-base", "--is-ancestor", pin, "master").returncode != 0:
            f = Refused("not-on-master", f"{pin[:12]} is not an ancestor of the Noema master; land it there, then pin it")
            if allow_unlanded:
                print(f"WARNING {f}", flush=True)
            else:
                findings.append(f)
        try:
            check_std_types(exe)
        except Refused as f:
            findings.append(f)
        td = None
        if translation is None:
            td = tempfile.TemporaryDirectory()
            translation = Path(td.name)
            rc, text = run([sys.executable, "-I", str(HERE / "translate.py"), "translate", "--out", str(translation)], 900)
            if rc != 0:
                findings.append(Refused("note-kind-refused", f"the translation itself failed: {text.strip()[-300:]}"))
        if (translation / "nl").is_dir():
            findings += check_note_kinds(exe, translation / "nl")
        if td is not None:
            td.cleanup()
    except Refused as f:
        findings.append(f)
    for f in findings:
        print(f"REFUSED {f}", flush=True)
    if not findings:
        print(f"noema-pin ok: {pin[:12]} ({exe})")
    return 1 if findings else 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--path", action="store_true")
    ap.add_argument("--translation", default=None, help="a translation made by `translate.py translate --out DIR` (default: translate again)")
    ap.add_argument("--allow-unlanded-pin", action="store_true")
    ap.add_argument("--build-noema", action="store_true")
    a = ap.parse_args()
    if a.path:
        try:
            print(pinned_noema_lang(None, a.build_noema))
            return 0
        except Refused as f:
            print(f"REFUSED {f}", file=sys.stderr)
            return 2
    if a.check:
        return check(Path(a.translation) if a.translation else None, a.allow_unlanded_pin, a.build_noema)
    ap.print_help()
    return 2


if __name__ == "__main__":
    sys.exit(main())
