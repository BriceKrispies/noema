"""Publish a fresh Nyn source tree and store only after a compiler round trip."""
import argparse
import contextlib
import filecmp
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import sqlite3
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[4]
BIN = ROOT / ".lake/build/bin"
MEM = "8000000000"


def snapshot(db, target):
    with contextlib.closing(sqlite3.connect(db.as_uri() + "?mode=ro", uri=True)) as src:
        with contextlib.closing(sqlite3.connect(target)) as dest:
            src.backup(dest)


def stage_edits(stage, repo, edits):
    toolchain = Path(subprocess.check_output(
        ["lean", "--print-prefix"], cwd=ROOT, text=True).strip()) / "bin"
    cmd = [BIN / "noema-sandbox-demo.exe", BIN / "noema-nyn-syntax.exe"]
    for lib in ("libInit_shared", "libleanshared", "libleanshared_1", "libleanshared_2"):
        cmd.extend(["--stage", toolchain / (lib + ".dll")])
    cmd.extend(["--grant-w", stage, "--mem", MEM, "--cpu", "1800000", "--wall", "1800000",
                "--", "edit-stage", stage, repo])
    for edit in edits:
        cmd.extend(edit)
    run = subprocess.run(cmd, cwd=ROOT, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    sys.stdout.buffer.write(run.stdout)
    sys.stdout.flush()
    if run.returncode or not re.search(rb"(?m)^EXIT 0 timedOut=false mem=false cpu=false\b", run.stdout):
        raise ValueError("Noema rejected the candidate or its sandbox failed")
    return json.loads((stage / "plan.json").read_bytes())


def host_files(distribution, source):
    # The compiler discovers host intrinsics from the distribution. Never overlay
    # its Nyn code onto the files printed from the store.
    support = [distribution / "apps/nyn/Cargo.toml"]
    for name in ("runtime", "executors"):
        folder = distribution / name
        if not folder.is_dir():
            raise ValueError(f"missing compiler support directory {folder}")
        support.extend(p for p in folder.rglob("*") if p.is_file())
    for path in support:
        if not path.resolve().is_relative_to(distribution):
            raise ValueError(f"host dependency outside distribution: {path}")
        dest = source / path.relative_to(distribution)
        if dest.exists():
            raise ValueError(f"host dependency collides with stored source: {dest}")
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(path, dest)


def compile_all(stage, plan, launcher, compiler):
    builds = []
    for root in plan["programs"]:
        if any(not re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_.-]*", part) or part.endswith(".")
               for part in root.split("/")):
            raise ValueError(f"invalid program directory {root!r}")
        name = root.split("/")[-1]
        out = stage / "build" / name
        out.mkdir(parents=True)
        actual = out / (name + ".nmir")
        expected = stage / "expected" / actual.name
        subprocess.run([launcher, MEM, "900000", compiler, "build", root, "-o", out / (name + ".exe"),
                        "--emit-nmir", actual], cwd=stage / "source", check=True)
        if not (out / (name + ".exe")).is_file() or not filecmp.cmp(expected, actual, shallow=False):
            raise ValueError(f"{root}: missing executable or compiler NMIR differs from the layer 3 prediction")
        builds.append({"root": root, "sha256": hashlib.sha256(actual.read_bytes()).hexdigest()})
        print(f"{root} compiled and matched all {actual.stat().st_size} NMIR bytes", flush=True)
    if not builds:
        raise ValueError("no programs verified")
    return builds


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db", required=True, type=Path, help="input store (read only)")
    parser.add_argument("--out", required=True, type=Path, help="new output directory")
    parser.add_argument("--distribution", required=True, type=Path, help="trusted Nyn host support tree")
    parser.add_argument("--compiler", required=True, type=Path, help="trusted nyn.exe with --emit-nmir")
    parser.add_argument("--joblaunch", type=Path, help="prebuilt joblaunch.exe (default: build with gcc)")
    parser.add_argument("--repo", default="nyn", help="source namespace in the store")
    parser.add_argument("--set", nargs=4, action="append", default=[],
                        metavar=("PROGRAM", "MODULE#FUNCTION", "RESULT.PATH", "VALUE"))
    parser.add_argument("--replace", nargs=5, action="append", default=[],
                        metavar=("PROGRAM", "MODULE#FUNCTION", "TYPE", "OLD", "NEW"))
    args = parser.parse_args()
    edits = [("field", program, item, path, "-", value)
             for program, item, path, value in args.set]
    edits.extend(("literal", *row) for row in args.replace)
    if not edits:
        parser.error("supply at least one --set or --replace")
    dest = args.out.absolute()
    if os.path.lexists(dest):
        parser.error("--out must not exist")
    distribution = args.distribution.resolve(strict=True)
    compiler = args.compiler.resolve(strict=True)
    if dest.resolve().is_relative_to(distribution):
        parser.error("--out must be outside the distribution")
    with tempfile.TemporaryDirectory(dir=dest.parent, prefix=".nyn-edit-") as tmp:
        stage = Path(tmp) / "candidate"
        stage.mkdir()
        snapshot(args.db.resolve(strict=True), stage / "candidate.db")
        plan = stage_edits(stage, args.repo, edits)
        # Flush any outstanding WAL frames before renaming the private copy.
        with contextlib.closing(sqlite3.connect(stage / "candidate.db")) as db:
            if db.execute("PRAGMA wal_checkpoint(TRUNCATE)").fetchone()[0] != 0:
                raise ValueError("candidate database still in use")
        (stage / "candidate.db").rename(stage / "store.db")
        host_files(distribution, stage / "source")
        if args.joblaunch:
            launcher = args.joblaunch.resolve(strict=True)
        else:
            launcher = Path(tmp) / "joblaunch.exe"
            subprocess.run(["gcc", ROOT / "plugins/nyn/tools/joblaunch.c", "-o", launcher], check=True)
        plan["verified"] = compile_all(stage, plan, launcher, compiler)
        (stage / "plan.json").write_text(json.dumps(plan, indent=2) + "\n", encoding="utf-8")
        stage.rename(dest)
    print(f"Verified {plan['candidate']} in {dest}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError, sqlite3.Error) as exc:
        sys.exit(f"edit failed: {exc}")
