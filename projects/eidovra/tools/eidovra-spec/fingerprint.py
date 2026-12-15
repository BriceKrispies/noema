"""The spec revision a store or a translation was made from (WG-6710).

A base store (`build.py`) holds one note per spec definition, and a translation (`translate.py translate`) refers to
those notes by id. Committing a translation onto a base built from another spec revision fails on every id the two
do not share, so both record the fingerprint of the spec they were made from, and `translate.py commit` refuses up
front, by name, when they differ.

The fingerprint is the SHA-256 of the sorted spec definition ids, as `tools/specval.py` parses them (the ids are
what a commit refers to; the prose of a note changes no reference).
"""
import hashlib
import importlib.util
import json
from pathlib import Path

SUFFIX = ".spec-fingerprint.json"


def spec_fingerprint(spec_dir: Path) -> dict:
    """The fingerprint of the spec tree `spec_dir`, parsed by this repository's own `tools/specval.py` (the parser is
    the tool's, never one found next to the spec being read)."""
    spec_dir = Path(spec_dir).resolve()
    spec = importlib.util.spec_from_file_location("eidovra_specval_fp", Path(__file__).resolve().parents[1] / "specval.py")
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    mod.SPEC = spec_dir
    defs, _refs, _terms = mod.parse([])
    ids = sorted(defs)
    return {"spec_ids_sha256": hashlib.sha256("\n".join(ids).encode("utf-8")).hexdigest(), "ids": len(ids),
            "spec": str(spec_dir)}


def write(path: Path, fp: dict) -> None:
    Path(path).write_text(json.dumps(fp, indent=1), encoding="utf-8")


def read(path: Path) -> dict | None:
    p = Path(path)
    return json.loads(p.read_text(encoding="utf-8")) if p.exists() else None
