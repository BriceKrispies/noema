"""WG-6996. Run after building noemacli. Uses a temporary Git tree and store."""
import json
from pathlib import Path
import subprocess
import tempfile

BIN = Path(".lake/build/bin").resolve()
CLI = BIN / "noema.exe"
EXPORTER = BIN / "nsyn-export.exe"


def run(*cmd, expected=0):
    result = subprocess.run(cmd, capture_output=True)
    if result.returncode != expected:
        raise RuntimeError((cmd, result.returncode, result.stderr[-500:], result.stdout[:500]))
    return result.stdout


def fence(language, content):
    return b"```" + language.encode() + b"\r\n" + content + b"\r\n```\r\n"


def check(root):
    repo = root / "repo"
    repo.mkdir()
    git = ["git", "-C", repo, "-c", "core.autocrlf=false", "-c", "user.name=Fixture",
           "-c", "user.email=fixture@example.invalid", "-c", "commit.gpgsign=false"]
    run(*git, "init", "-q")
    good = {
        "spec.md": b"# Equations\r\n" + fence("noema arithmetic",
            b"def sum :: int -> int.\r\nsum(X) := 0x2a + 3 * X.") +
            fence("formal", b"statement := all(X, int, holds(sum(X) >= X)).\r\nevidence := sampled(gen.Int, 20).") +
            fence("test", b'kind := integration.\r\nexpect := [Some(3.5e-2), "a.b", \'a b\', []].'),
        "lines.md": fence("text", "αβ\n\r\n🌍".encode()),
        "main.c": b'#include "api.h"\r\nint f(int x) { return x + 1; }\r\n',
        "api.h": b"#pragma once\nint f(int x);\n",
        "example.md": fence("c", b"static int x = 42;"),
        "icon.svg": b'<svg xmlns="http://www.w3.org/2000/svg"><circle r="1"/></svg>',
        "feed.xml": b"<doc><title>x &amp; y</title></doc>\r\n",
        "markup.md": fence("xml", b"<doc><body/></doc>"),
    }
    bad = {
        "unclosed.md": fence("formal", b"statement := holds(foo(Y)."),
        "missing.md": fence("test", b"given := [thing()]"),
        "bad-op.md": fence("noema", b"x := a == b == c."),
        "quote.md": fence("noema", b"f(X) := 'unclosed."),
        "unknown.md": fence("unknownlang", b"some text"),
        "invalid.md": fence("text", b"\xff"),
        "invalid.c": b"int broken( {",
        "broken-child.md": fence("c", b"int broken( {"),
        "mismatch.xml": b"<doc></body>",
        "active.svg": b'<svg><g onload="init()"/></svg>',
        "script.md": fence("svg", b"<svg><script>init()</script></svg>"),
        "style.svg": b'<svg><style>g { color:red }</style></svg>',
        "entity.svg": b'<svg><a href="j&#97;vascript:init()"/></svg>',
        "mixed.md": good["spec.md"] + fence("unknownlang", b"f(X)."),
        "deep.md": fence("noema", b"f := " + b"(" * 150 + b"1" + b")" * 150 + b"."),
    }
    for name, data in {**good, **bad}.items():
        (repo / name).write_bytes(data)
    run(*git, "add", ".")
    run(*git, "commit", "-qm", "Source fixtures")
    cli = [CLI, "--db", root / "repo.db"]
    run(*cli, "ingest", repo)
    report = json.loads(run(*cli, "ingest", repo, "--verify", "--depth", "syntax", "--json",
                            expected=1))["result"]
    refused = {entry["path"]: entry["reason"] for entry in report["belowDepth"]}
    assert set(refused) == set(bad), report
    assert report["exactWrites"] == len(good) and not report["problems"], report
    assert "operator-terms" in refused["bad-op.md"] and "unknownlang" in refused["mixed.md"]
    # Verify the parse groups multiplication under the addition.
    terms = root / "expression"
    terms.write_bytes(b"a + b * c.")
    nodes = run(EXPORTER, "tree", "--grammar", "operator-terms", "--file", terms).decode().splitlines()
    assert [line.strip() for line in nodes if "infix" in line] == ["infix 0..9", "infix 4..9"], nodes
    print("Checked embedded clauses, text, C, XML and nested refusals.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        check(Path(directory))
