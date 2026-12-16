"""WG-6996. Exercise the Windows Clang raw-token reader on a private Git tree."""
import json
import os
from pathlib import Path
import subprocess
import tempfile


def run(*cmd, rc=0, env=None):
    result = subprocess.run(cmd, capture_output=True, env=env)
    if result.returncode != rc:
        raise RuntimeError((cmd, result.returncode, result.stderr[-500:], result.stdout[:500]))
    return result.stdout


def check(tmp):
    exe = Path(".lake/build/bin/noema.exe").resolve()
    repo = tmp / "repo"
    repo.mkdir()
    git = ["git", "-C", repo, "-c", "core.autocrlf=false", "-c", "commit.gpgsign=false",
           "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid"]
    run(*git, "init", "-q")
    # A declaration qualifier supplied by the absent header needs preprocessing
    # before a translation-unit parser can resolve it. The raw lexer needs none.
    source = (b'#include "absent-include.h"\r\n#define VALUE a\\\r\nb\r\n'
              b'/* two\r\n lines \xcf\x80 */\r\n'
              b'API_DECORATION int entry(void) {\r\n'
              b'  const char *s = "Loc=<input.c:4:7> \\"quote\\"";\r\n'
              b'  return 0x10; // retained\r\n}\r\n')
    (repo / "decorated.c").write_bytes(source)
    run(*git, "add", ".")
    run(*git, "commit", "-qm", "Macro-qualified declaration")
    base = [exe, "--db", tmp / "c.db"]
    ingest = base + ["ingest", repo, "--json"]
    verify = ingest + ["--verify", "--depth", "syntax"]
    run(*ingest)
    data = json.loads(run(*verify))["result"]
    assert data["exactWrites"] == 1 and not data["problems"], data
    status = json.loads(run(*base, "call", "ingest.status",
                            json.dumps({"commit": data["tree"]})))["result"]
    row = next(r for r in status["entries"] if r["path"] == "decorated.c")
    assert row["level"] == "syntax", row
    assert "clang version 23.1.1 raw preprocessing tokens" in row["reason"], row
    assert "C parse refused" in row["reason"], row
    run(*base, "checkout", data["tree"], tmp / "out", "--writers-only")
    assert (tmp / "out" / "decorated.c").read_bytes() == source

    bad = {"unsupported.h": b"int x = \x60bad;\n", "broken.c": b'#include "missing.h"\nint broken( {\n'}
    for name, raw in bad.items():
        (repo / name).write_bytes(raw)
    run(*git, "add", ".")
    run(*git, "commit", "-qm", "Invalid token and unbalanced grouping")
    run(*ingest)
    data = json.loads(run(*verify, rc=1))["result"]
    assert data["exactWrites"] == 1 and not data["problems"], data
    assert {r["path"] for r in data["belowDepth"]} == set(bad), data

    # A changed compiler identity must not silently reuse cached success.
    missing = dict(os.environ, LEAN_SYSROOT=str(tmp / "no-toolchain"))
    run(*ingest, env=missing)
    data = json.loads(run(*verify, env=missing, rc=1))["result"]
    refusal = next(r for r in data["belowDepth"] if r["path"] == "decorated.c")
    assert refusal["level"] == "bytes" and "Clang compiler pin differs" in refusal["reason"], refusal
    print("C raw-token replay, exact checkout, unsupported tokens and compiler pins checked.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as name:
        check(Path(name))
