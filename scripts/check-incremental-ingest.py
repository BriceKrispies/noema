"""Incremental ingest equals full ingest, on Noema's own history (WG-7042, docs/design/incremental-ingest.md).

A coordinator check, not a test: run from the project root after `lake build noemacli`.

    python scripts/check-incremental-ingest.py [--pairs N] [--path SUBTREE]   (--path overrides every pair's subtree)

For each pair (C0, C1) of commits of this repository it makes

  A  a fresh store after `noema ingest . --rev C1`               (full)
  B  a fresh store after `--rev C0`, then `--rev C1`                  (full, then incremental)

and checks, with no exception list:

  * every object A holds beyond the trusted foundation (`ingest --ids all`) is reachable from A's head (`--ids closure`);
  * B's head closure equals A's objects, id for id and content id for content id;
  * every object B holds is reachable from B's roots (`--ids roots`): history is kept and there is no garbage.

Variants, on the first pair: ingesting C1 again on B writes nothing; the head moved back to C0 and forward again gives the
same closure; the incremental run killed part way and re-run (the killed run leaves the store as it was
or complete, and the re-run converges); and a toolchain change (a copy of the executable with one byte appended, so
its digest differs while its behaviour does not): every step runs again and the result equals a full run with it.

Each ingest runs in a Windows Job Object capped at NOEMA_CHECK_MEM bytes (default 6 GiB) with a wall limit; the wall
time and the job's peak memory of full(C1) and incremental(C0 -> C1) are printed per pair.
"""

import ctypes
import ctypes.wintypes as wt
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parent.parent
EXE = ROOT / ".lake" / "build" / "bin" / "noema.exe"
MEM = int(os.environ.get("NOEMA_CHECK_MEM", str(6 * 1024 ** 3)))
WALL = 240.0

# (C0, C1, subtree, what the pair covers). Commits of the rewritten history of origin/master. Each pair is ingested on
# the subtree that holds its change ("" = the whole tree), so the check fits its time budget: one pair runs on the whole
# tree. Steps read by full repository path, so a subtree's steps still see changes outside it (pair 3).
PAIRS = [
    ("112a1b00^", "112a1b00", "plugins/typescript", "consecutive; TypeScript plugin change"),
    ("a7c02678^", "a7c02678", "", "consecutive; whole tree: renames across directories, a deleted file, new files, "
                                  "lakefile.lean and a capability manifest edited"),
    ("a07af4ba^", "a07af4ba", "Noema/Lib", "consecutive; edit to Noema/Core/Syntax.lean and Num.lean (imported by "
                                           "every kernel module), outside the subtree, read by its checked-contract steps"),
    ("f81e9372^", "f81e9372", "Noema", "consecutive; edit to Noema/Graph/Object.lean (imported everywhere)"),
    ("28c6d84b~3", "28c6d84b", "NoemaTests", "spans 3 commits; deleted and new files"),
    ("cd096ef5", "61c60181", "manifest", "spans 12 first-parent commits (merges); manifest changes, new files"),
]

k32 = ctypes.WinDLL("kernel32", use_last_error=True)


class IOC(ctypes.Structure):
    _fields_ = [(n, ctypes.c_ulonglong) for n in "abcdef"]


class BASIC(ctypes.Structure):
    _fields_ = [("a", ctypes.c_longlong), ("b", ctypes.c_longlong), ("LimitFlags", wt.DWORD),
                ("c", ctypes.c_size_t), ("d", ctypes.c_size_t), ("e", wt.DWORD), ("f", ctypes.c_size_t),
                ("g", wt.DWORD), ("h", wt.DWORD)]


class EXT(ctypes.Structure):
    _fields_ = [("Basic", BASIC), ("Io", IOC), ("ProcessMemoryLimit", ctypes.c_size_t),
                ("JobMemoryLimit", ctypes.c_size_t), ("PeakProcessMemoryUsed", ctypes.c_size_t),
                ("PeakJobMemoryUsed", ctypes.c_size_t)]


k32.CreateJobObjectW.restype = wt.HANDLE
k32.OpenProcess.restype = wt.HANDLE


def run(args, kill_after=None):
    """Run args in a job capped at MEM; returns (rc, stdout, wall s, peak bytes, killed)."""
    job = k32.CreateJobObjectW(None, None)
    info = EXT()
    info.Basic.LimitFlags = 0x200 | 0x2000  # JOB_MEMORY | KILL_ON_JOB_CLOSE
    info.JobMemoryLimit = MEM
    if not k32.SetInformationJobObject(job, 9, ctypes.byref(info), ctypes.sizeof(info)):
        raise OSError(ctypes.get_last_error(), "SetInformationJobObject")
    start = time.perf_counter()
    p = subprocess.Popen([str(a) for a in args], cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    h = k32.OpenProcess(0x1F0FFF, False, p.pid)
    k32.AssignProcessToJobObject(job, h)
    killed = False
    try:
        out, err = p.communicate(timeout=kill_after if kill_after is not None else WALL)
    except subprocess.TimeoutExpired:
        k32.TerminateJobObject(job, 137)
        out, err = p.communicate()
        killed = True
        if kill_after is None:
            raise RuntimeError(f"wall limit {WALL} s: {args}")
    wall = time.perf_counter() - start
    got = EXT()
    k32.QueryInformationJobObject(job, 9, ctypes.byref(got), ctypes.sizeof(got), None)
    k32.CloseHandle(h)
    k32.CloseHandle(job)
    if p.returncode != 0 and not killed:
        raise RuntimeError(f"{args} failed ({p.returncode}): {err.decode(errors='replace')[-2000:]}")
    return p.returncode, out.decode(errors="replace"), wall, got.PeakJobMemoryUsed, killed


def ingest(exe, db, rev, path, kill_after=None):
    args = [exe, "--db", db, "ingest", ROOT, "--rev", rev] + (["--path", path] if path else [])
    rc, out, wall, peak, killed = run(args, kill_after)
    result = {}
    if not killed:
        line = [ln for ln in out.splitlines() if ln.startswith("{")][-1]
        result = json.loads(line)
    return result, wall, peak, killed


def ids(exe, db, *what):
    """The listings `what` of one store, from one load: a list of lines per listing."""
    _, out, _, _, _ = run([exe, "--db", db, "ingest", "--ids", ",".join(what) + ("," if len(what) == 1 else "")])
    got = {w: [] for w in what}
    for ln in out.splitlines():
        w, rest = ln.split("\t", 1)
        got[w].append(rest)
    return [got[w] for w in what]


def sha(rev):
    return subprocess.check_output(["git", "rev-parse", rev], cwd=ROOT, text=True).strip()


def equal(name, a, b):
    if a == b:
        return True
    sa, sb = set(a), set(b)
    print(f"  {name}: differ: {len(sa - sb)} only left, {len(sb - sa)} only right")
    for x in sorted(sa - sb)[:5]:
        print(f"    left  {x}")
    for x in sorted(sb - sa)[:5]:
        print(f"    right {x}")
    return False


def mb(n):
    return f"{n / 2 ** 20:.0f} MB"


def main():
    npairs = len(PAIRS)
    over = None
    argv = sys.argv[1:]
    while argv:
        if argv[0] == "--pairs":
            npairs = int(argv[1]); argv = argv[2:]
        elif argv[0] == "--path":
            over = argv[1]; argv = argv[2:]
        else:
            print(__doc__); return 2
    t0 = time.perf_counter()
    build = subprocess.run(["lake", "build", "noemacli"], cwd=ROOT, capture_output=True, text=True)
    if build.returncode != 0:
        print(build.stdout[-3000:]); return 1
    print(f"build: {time.perf_counter() - t0:.1f} s")
    # the executable loads the toolchain's runtime libraries (PATH) and, in its Lean workers, the build's modules
    # (LEAN_PATH), as `lake env` sets them
    for var in ("PATH", "LEAN_PATH"):
        os.environ[var] = subprocess.check_output(
            ["lake", "env", sys.executable, "-c", f"import os; print(os.environ.get('{var}', ''))"], cwd=ROOT, text=True).strip()
    ok = True
    rows = []
    with tempfile.TemporaryDirectory(prefix="noema-incr-") as tmp:
        tmp = Path(tmp)
        for n, (r0, r1, scope, what) in enumerate(PAIRS[:npairs]):
            c0, c1 = sha(r0), sha(r1)
            path = scope if over is None else over
            a, b = tmp / f"a{n}.db", tmp / f"b{n}.db"
            fa, wa, pa, _ = ingest(EXE, a, c1, path)
            f0, w0, p0, _ = ingest(EXE, b, c0, path)
            b0 = tmp / f"b{n}-c0.db"
            shutil.copy(b, b0)
            fi, wi, pi, _ = ingest(EXE, b, c1, path)
            all_a, clo_a = ids(EXE, a, "all", "closure")
            clo_b, all_b, roots_b = ids(EXE, b, "closure", "all", "roots")
            same = (equal("A all vs A closure", all_a, clo_a) & equal("B closure vs A", clo_b, all_a)
                    & equal("B all vs B roots", all_b, roots_b))
            ok &= same
            rows.append((f"{r0}..{r1}", path or "(whole tree)", same, len(all_a), wa, pa, wi, pi, fi.get("stepsRun"), fi.get("stepsReused"),
                         fa.get("stepsRun")))
            print(f"{r0}..{r1} [{path or 'whole tree'}] ({what}): equal={'yes' if same else 'NO'}  objects {len(all_a)}  "
                  f"full {wa:.1f} s {mb(pa)}  incremental {wi:.1f} s {mb(pi)}  "
                  f"steps run/reused {fi.get('stepsRun')}/{fi.get('stepsReused')} (full ran {fa.get('stepsRun')})", flush=True)
            if n == 0:
                # the same commit again writes nothing; the head back to C0 and forward gives the same closure
                again, _, _, _ = ingest(EXE, b, c1, path)
                ok &= again.get("written") == 0
                print(f"  same commit again: written={again.get('written')}", flush=True)
                ingest(EXE, b, c0, path)
                ingest(EXE, b, c1, path)
                back = equal("head back to C0 and forward closure vs A", ids(EXE, b, "closure")[0], all_a)
                ok &= back
                # killed part way, then re-run
                k = tmp / "k.db"
                shutil.copy(b0, k)
                before, = ids(EXE, k, "all")
                _, _, _, killed = ingest(EXE, k, c1, path, kill_after=max(0.2, wi * 0.6))
                after, = ids(EXE, k, "all")
                intact = after == before or after == all_b
                ingest(EXE, k, c1, path)
                conv = equal("killed+rerun closure vs A", ids(EXE, k, "closure")[0], all_a) and intact
                ok &= conv
                print(f"  killed variant: killed={killed} store {'unchanged' if after == before else 'complete' if after == all_b else 'PARTIAL'}"
                      f", re-run equal={'yes' if conv else 'NO'}", flush=True)
                # a toolchain change: the same program with a different digest
                tv = EXE.with_name("noema-toolcheck.exe")
                shutil.copy(EXE, tv)
                with open(tv, "ab") as f:
                    f.write(b"\0")
                try:
                    ta, tb = tmp / "ta.db", tmp / "tb.db"
                    ingest(tv, ta, c1, path)
                    shutil.copy(b0, tb)
                    ft, _, _, _ = ingest(tv, tb, c1, path)
                    tsame = equal("toolchain closure vs full", ids(tv, tb, "closure")[0], ids(tv, ta, "all")[0])
                    rerun = ft.get("stepsReused") == 0
                    ok &= tsame and rerun
                    print(f"  toolchain variant: steps run/reused {ft.get('stepsRun')}/{ft.get('stepsReused')}, "
                          f"equal={'yes' if tsame else 'NO'}", flush=True)
                finally:
                    tv.unlink()
    print(f"total {time.perf_counter() - t0:.1f} s")
    print("RESULT: " + ("PASS" if ok else "FAIL"))
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
