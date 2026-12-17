"""Check ordinary Python ingestion with the pinned CPython sandbox installed."""
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile


def check(tmp):
    exe = Path(__file__).resolve().parents[1] / ".lake/build/bin/noema.exe"
    project = tmp / "sources"
    project.mkdir()
    marker = tmp / "must-not-exist"
    git = ["git", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
           "-c", "commit.gpgsign=false", "-c", "core.autocrlf=false"]
    base = [exe, "--db", tmp / "python.db"]

    def run(*args, rc=0):
        result = subprocess.run(args, cwd=project, capture_output=True)
        if result.returncode != rc:
            raise RuntimeError((args, result.returncode, result.stderr[-800:], result.stdout[:800]))
        return result.stdout

    run(*git, "init", "-q")
    hostile = f"open({str(marker)!r}, 'w').close()\nraise RuntimeError('source was executed')\n"
    source = ("# π stays in the comment\r\nimport uninstalled_module\r\n"
              "def outer(a, /, *, b=1):\r\n"
              "    def inner(c):\r\n        return a + b + c\r\n"
              "    return inner\r\n" + hostile).encode()
    files = {
        "sample.py": source,
        "duplicate.PY": source,
        "ast.py": hostile.encode(),
        "noema_export.py": hostile.encode(),
        # Valid grammar, rejected by the compiler outside a function.
        "invalid.py": b"return 1\n",
        # Valid Python constants that do not have a lossless PYX1 string encoding.
        "surrogate.py": b"value = '\\ud83d'\n",
        "duplicate-surrogate.py": b"value = '\\ud83d'\n",
        "different-surrogate.py": b"value = 'x\\ud800'\n",
    }
    for path, data in files.items():
        (project / path).write_bytes(data)
    run(*git, "add", ".")
    run(*git, "commit", "-qm", "Compiler fixture")
    run(*base, "ingest", project)
    result = json.loads(run(*base, "ingest", project, "--verify", "--depth", "meaning",
                            "--json", rc=1))["result"]
    assert not marker.exists(), "the compiler executed repository code"
    assert result["exactWrites"] == len(files) and not result["problems"], result
    rows = {f["path"]: f for f in result["belowDepth"]}
    assert set(rows) == set(files), rows
    for path in files:
        if path == "invalid.py":
            assert rows[path]["level"] == "syntax" and "SyntaxError at line 1" in rows[path]["reason"], rows[path]
        elif path.endswith("surrogate.py"):
            point, offset = ("D800", 1) if path == "different-surrogate.py" else ("D83D", 0)
            expected = ("Python syntax only. CPython compiler refused the input: "
                        f"UnicodeEncodeError: PYX1 cannot encode U+{point} at string index {offset} as UTF-8")
            assert rows[path]["level"] == "syntax" and rows[path]["reason"] == expected, rows[path]
        else:
            assert rows[path]["level"] == "semantics", rows[path]

    def query(path, **kwargs):
        sha = hashlib.sha256(files[path]).hexdigest()
        return json.loads(run(*base, "call", "python.source",
                              json.dumps(dict(path=path, sha256=sha, **kwargs))))

    sample = query("sample.py")["result"]
    assert sample["compiler"] == "CPython 3.10.6"
    assert sample["nodeCount"] > 2
    assert [n["qualified"] for n in sample["nodes"]] == ["outer", "outer.<locals>.inner"]
    mod, outer, inner = sample["code"]
    assert mod["name"] == "<module>" and "uninstalled_module" in mod["names"]
    assert outer["positionalOnly"] == 1 and outer["keywordOnly"] == 1
    assert inner["free"] == outer["cells"] == ["a", "b"]
    assert inner["line"] == 4 and len(inner["bytecodeSha256"]) == 64
    assert query("duplicate.PY", name="inner")["result"]["code"] == [inner]
    assert "error" in query("invalid.py")
    assert "error" in query("surrogate.py")
    dest = tmp / "written"
    run(*base, "checkout", result["tree"], dest, "--writers-only")
    assert {p.name: p.read_bytes() for p in dest.iterdir() if p.is_file()} == files
    assert not marker.exists()


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        check(Path(folder))
    print("PASS: sandboxed CPython, exact syntax, nested code objects, closures and refusal")
