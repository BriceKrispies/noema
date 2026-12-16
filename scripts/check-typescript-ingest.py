"""Compiler project selection, exact writers, diagnostics and dependency replay."""
import json
import os
from pathlib import Path
import subprocess
import tempfile

BIN = Path(".lake/build/bin", "noema.exe" if os.name == "nt" else "noema").resolve()


def run(*args, rc=0):
    p = subprocess.run(args, capture_output=True)
    if p.returncode != rc:
        raise RuntimeError((args, p.returncode, p.stdout[:700], p.stderr[-500:]))
    return p.stdout


def check(tmp):
    tree = tmp / "input"
    tree.mkdir()
    git = ["git", "-C", tree, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
           "-c", "commit.gpgsign=false", "-c", "core.autocrlf=false"]
    run(*git, "init", "-q")
    cmd = [BIN, "--db", tmp / "checked.db"]
    consumer = "src/use.ts"
    provider = "src/number.ts"
    marker = tmp / "should-not-exist"
    script = f'require("node:fs").writeFileSync({json.dumps(str(marker))}, "unsafe");\n'
    files = {
        "tsconfig.json": b'{"compilerOptions":{"target":"es2022","module":"es2022","moduleResolution":"bundler",'
                         b'"strict":true,"skipLibCheck":true},"include":["src/*.ts"]}\n',
        provider: b'export const counter: number = 8;\r\n',
        consumer: b'import { counter } from "./number";\r\nexport const value: number = counter;\n',
        "standalone.cjs": script.encode(),
        "excluded.ts": b'let unrelated = 5;\n',
    }

    def ingest(changes):
        for name, data in changes.items():
            p = tree / name
            p.parent.mkdir(exist_ok=True, parents=True)
            p.write_bytes(data)
        run(*git, "add", ".")
        run(*git, "commit", "-qm", "Compiler inputs")
        return json.loads(run(*cmd, "ingest", tree))

    def query(snapshot, path=consumer):
        return json.loads(run(*cmd, "call", "typescript.source",
                              json.dumps(dict(root=snapshot["root"], path=path, name="counter"))))

    first = ingest(files)
    result = query(first)["result"]
    assert result["compiler"] == "TypeScript 5.0.2" and not result["diagnostics"], result
    assert result["emitted"][0]["path"].endswith("/use.js"), result
    assert any(b["type"] == "number" and b["declarationFile"].endswith("/number.ts")
               for b in result["bindings"]), result
    assert "error" in query(first, "excluded.ts")
    assert query(first, "standalone.cjs")["result"]["parser"] == "V8 CommonJS"
    assert not marker.exists()
    output = tmp / "out"
    run(*cmd, "checkout", first["tree"], output, "--writers-only")
    assert {p.relative_to(output).as_posix(): p.read_bytes() for p in output.rglob("*") if p.is_file()} == files
    changed = ingest({provider: b'export const counter: string = "wrong";\n'})
    new = query(changed)["result"]
    assert any(d["code"] == 2322 for d in new["diagnostics"]), new
    assert new["sha256"] == result["sha256"] and new["inputs"] != result["inputs"]
    assert query(first)["result"] == result
    hidden = ingest({".noemaignore": b"src/number.ts\n"})
    assert any(d["code"] == 2307 for d in query(hidden)["result"]["diagnostics"])
    unsupported = ingest({"package.json": b'{"devDependencies":{"typescript":"9.9.9"}}'})
    assert "error" in query(unsupported)
    assert not marker.exists()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        check(Path(folder))
    print("PASS: project bindings, exact source, declarations, diagnostics and no JavaScript execution")
