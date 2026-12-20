"""Cross-check compiler exports, the files on disk and a real layer-1 store.

Coordinator regression. Uses the built syntax and TypeScript tools and a local
TypeScript compiler. It changes only files in a private temporary directory.
"""
import hashlib
import json
import os
from pathlib import Path
import shutil
import sqlite3
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
BIN = Path(os.environ.get("NOEMA_BIN_DIR", ROOT / ".lake/build/bin")).resolve()
TS = BIN / "noema-ts.exe"
SYNTAX = Path(os.environ.get("NOEMA_SYNTAX", BIN / "noema-syntax.exe")).resolve()
NSYN = Path(os.environ.get("NSYN", ROOT / "plugins/syntax/exporter/target/release/nsyn-export.exe")).resolve()
TSLIB = Path(os.environ.get("TSLIB", Path(os.environ.get("APPDATA", "")) / "npm/node_modules/typescript/lib")).resolve()


def run(*args, refusal=None):
    p = subprocess.run(args, cwd=ROOT, capture_output=True, encoding="utf-8", timeout=30)
    if refusal is None:
        if p.returncode:
            raise RuntimeError(f"{args} exited {p.returncode}\n{p.stderr}\n{p.stdout}")
    elif p.returncode == 0 or refusal not in p.stderr:
        raise AssertionError(f"expected refusal {refusal} from {args}\n{p.stderr}\n{p.stdout}")
    return p.stdout


def snapshot(db):
    con = sqlite3.connect(db.as_uri() + "?mode=ro", uri=True)
    try:
        return list(con.iterdump())
    finally:
        con.close()


def check(root):
    source = root / "unit.ts"
    cfg = root / "tsconfig.json"
    cfg.write_text(json.dumps({"compilerOptions": {"types": [], "lib": ["es5"], "target": "es2020",
                                                   "module": "esnext"}, "files": [source.name]}), encoding="utf-8")
    kinds = root / "kinds"
    kinds.mkdir()
    run(NSYN, "kinds", "--out-dir", kinds, "--all")
    paths = root / "paths"
    paths.write_bytes(b"unit.ts\n")
    manifest = root / "batch.tsv"

    def version(name):
        data = ("export const n = 1;\nexport function foo(){ return 42; }\n"
                "export function bar(){ return 43; }\n"
                f"export function go(){{ return {name}(); }}\n").encode()
        source.write_bytes(data)
        export = root / f"{name}.tsx1"
        run("node", ROOT / "plugins/typescript/export/tsexport.cjs", "--tslib", TSLIB,
            "--project", cfg, "--out", export)
        if hashlib.sha256(data).hexdigest() not in export.read_text(encoding="utf-8"):
            raise AssertionError("no checked file digest in export")
        listing = root / "ls"
        blob = hashlib.sha1(f"blob {len(data)}\0".encode() + data).hexdigest()
        listing.write_bytes(f"100644 {blob} 0\tunit.ts\0".encode())
        db, bundle, refusals = (root / f"{name}.{ext}" for ext in ("db", "nsyb", "refusals"))
        run(NSYN, "bundle", "--base", root, "--out", bundle, "--refusals", refusals, "--list", paths)
        run(SYNTAX, "commit", "--db", db, "--repo", "fixture", "--commit", "1" * 40, "--base", root,
            "--files", listing, "--bundle", bundle, "--refusals", refusals, "--kinds", kinds)
        run(SYNTAX, "print", "--db", db, "--repo", "fixture", "--base", root)
        return export, db

    def compare(name, export, base, *, refusal=None, report=True, validate=False):
        db, out = root / f"{name}.db", root / name
        shutil.copyfile(base, db)
        before = snapshot(db)
        out.mkdir()
        manifest.write_bytes(f"l2-1\t{export}\t\n".encode())
        command = ["checked-batch", root, out] if report else ["query-batch"]
        run(TS, *command, "--db", db, "--repo", "fixture", "--list", manifest, "--out", out,
            *(["--validate-reuse"] if validate else []), refusal=refusal)
        if refusal:
            for output in ("l2-1.done", "l2-1.tsv", "up-1.tsv", "04-both-1.status"):
                if (out / output).exists():
                    raise AssertionError(f"published {output} after {refusal}")
            if before != snapshot(db):
                raise AssertionError(f"store changed after {refusal}")
        else:
            edges = (out / "l2-1.tsv").read_text(encoding="utf-8")
            if f"edge\tcalls\tts-syntax:unit.ts:go\tts-syntax:unit.ts:{export.stem}\tchecker-symbol" not in edges:
                raise AssertionError(f"wrong control call target: {edges}")

    a, db_a = version("foo")
    compare("control-a", a, db_a)
    b, db_b = version("bar")
    compare("control-b", b, db_b)
    for validate in (False, True):
        compare(f"stale-live-{validate}", a, db_a, refusal="compiler source mismatch", validate=validate)
        compare(f"stale-store-{validate}", b, db_a, refusal="stored source mismatch", validate=validate)
    compare("query-stale-store", b, db_a, refusal="compiler source mismatch", report=False)
    compare("query-current-store", b, db_b, report=False)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="noema-source-") as project:
        check(Path(project).resolve())
    print("Compiler, live source and stored syntax agree. Stale inputs refused without publication.")
