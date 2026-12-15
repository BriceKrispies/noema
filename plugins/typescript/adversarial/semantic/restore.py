"""Rebuild an ingested project from canonical Noema clauses in a new store."""
from pathlib import Path
import os
import subprocess


def restore_project(binary_dir, original, clean, work):
    """Transfer no database pages or input files. Require identical semantic snapshots."""
    lang = Path(binary_dir) / ("noema-lang.exe" if os.name == "nt" else "noema-lang")

    def language(*args):
        proc = subprocess.run([lang, *args], capture_output=True, timeout=180)
        if proc.returncode:
            raise ValueError((args[0], proc.stderr[-1500:], proc.stdout[-500:]))
        return proc.stdout.decode("utf8")

    if clean.exists():
        raise ValueError("Destination must be a fresh store")
    work.mkdir()
    full, base, delta, after = (work / name for name in
                                ("snapshot.noema", "genesis.noema", "project.noema", "after.noema"))
    # roundtrip compares parsed objects, content ids, snapshot id and reprinted text.
    report = language("roundtrip", "--db", original, "--out", full)
    language("print", "--db", clean, "--out", base)
    # Genesis already owns and protects the host declarations. Subtract only
    # identical clauses from the canonical one-clause-per-line representation.
    defaults = set(base.read_bytes().split(b"\n")) - {b""}
    with full.open("rb") as src, delta.open("wb") as dest:
        for line in src:
            clause = line.removesuffix(b"\n")
            if clause in defaults:
                defaults.remove(clause)
            else:
                dest.write(line)
    if defaults:
        raise ValueError("Fresh store has different built-in definitions")
    language("commit", "--db", clean, "--in", delta, "--author", "roundtrip")
    language("print", "--db", clean, "--out", after)
    if full.read_bytes() != after.read_bytes():
        raise ValueError("Reimport changed the canonical snapshot")
    return report
