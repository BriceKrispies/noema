#!/usr/bin/env python3
"""One-command, agent-controllable Eidovra-in-Noema build (WG-6671).

Stages, all through Noema's own tooling/API (no direct store edits):
  1. ingest the Eidovra repository tree into the store (Layer-1 sources+census)
     (the project directory may lie inside a larger repository: noema ingests it as a subtree named for the
     project, so ids and paths are project-relative; only committed content is read, WG-7063)
  2. semantic-export the specification with its own specval parser
  3. load the export as typed objects (notes, type ADTs, cmdschema) by txn.commit
  4. author the palette/sprite.create slice and run its agreement checks
  5. store integrity validation

    python tools/eidovra-spec/build.py [--db PATH] [--eidovra DIR] [--noema EXE]
                                       [--skip-repo-ingest] [--workdir DIR]
"""
from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]


CAP = {"mem": 4500 * 2**20, "wall": 1800}   # set by main from --mem and --wall


def stage(name: str, cmd: list[str]) -> str:
    """Run one stage in a Windows job object with a memory cap and a wall limit (the whole job, children included,
    is killed at either), and report its peak memory."""
    print(f"== {name}", flush=True)
    sys.path.insert(0, str(HERE))
    from translate import run_capped
    info: dict = {}
    rc, out, err = run_capped(cmd, CAP["wall"], CAP["mem"], info)
    tail = "\n".join((out + err).splitlines()[-6:])
    print(tail)
    print(f"   peak job memory {info.get('peak_job_bytes', 0) / 2**30:.2f} GiB", flush=True)
    if info.get("killed"):
        raise SystemExit(f"stage {name} stopped: {info['killed']} (cap {CAP['mem'] / 2**30:.2f} GiB, wall {CAP['wall']} s)")
    if rc != 0:
        raise SystemExit(f"stage {name} failed ({rc})")
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--eidovra", default=os.environ.get("EIDOVRA_REPO", str(Path(__file__).resolve().parents[2])))
    ap.add_argument("--noema", default=os.environ.get("NOEMA_EXE", str(Path(__file__).resolve().parents[4] / ".lake" / "build" / "bin" / "noema-core.exe")))
    ap.add_argument("--db", default=None)
    ap.add_argument("--workdir", default=None)
    ap.add_argument("--skip-repo-ingest", action="store_true")
    ap.add_argument("--mem", type=int, default=4500 * 2**20, help="memory cap of each stage's job, bytes (at most 8 GB)")
    ap.add_argument("--wall", type=int, default=1800, help="wall limit of each stage, seconds")
    a = ap.parse_args()
    if a.mem > 8 * 10**9:
        raise SystemExit("--mem is at most 8 GB")
    CAP.update(mem=a.mem, wall=a.wall)

    work = Path(a.workdir) if a.workdir else ROOT / "out" / "eidovra-spec"
    work.mkdir(parents=True, exist_ok=True)
    db = str(Path(a.db) if a.db else work / "eidovra.db")
    py = sys.executable
    eidovra = str(Path(a.eidovra).resolve())

    if not a.skip_repo_ingest:
        stage("1 repo ingest (eidovra sources+census)",
              [a.noema, "--db", db, "ingest", eidovra, "--json"])
    export = str(work / "spec-export.json")
    stage("2 spec semantic export", [py, str(HERE / "export_spec.py"),
                                     "--eidovra", eidovra, "--out", export])
    stage("3 load spec objects (txn.commit)",
          [py, str(HERE / "load_store.py"), "--export", export, "--db", db,
           "--noema", a.noema, "--report", str(work / "load-report.json")])
    stage("4 slice authoring + agreement checks",
          [py, str(HERE / "slice.py"), "--db", db, "--noema", a.noema,
           "--report", str(work / "slice-report.json")])
    stage("5 integrity", [a.noema, "--db", db, "integrity"])
    # the spec revision the store was built from (`translate.py commit` refuses a translation of another one)
    import fingerprint
    fingerprint.write(Path(db + fingerprint.SUFFIX), fingerprint.spec_fingerprint(Path(eidovra) / "spec"))

    head = json.loads(stage("head revision", [a.noema, "--db", db, "call", "rev.log", "{}"])
                      .splitlines()[-1])
    summary = {"db": db, "eidovra": eidovra, "head": head.get("result", head)}
    (work / "build-summary.json").write_text(json.dumps(summary, indent=1), encoding="utf-8")
    print(f"done. db={db} workdir={work}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
