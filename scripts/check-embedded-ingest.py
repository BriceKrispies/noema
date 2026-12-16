"""WG-6996. Run after building noemacli. Uses a temporary Git tree and store."""
import hashlib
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
    source = b"select 1;\n"
    with subprocess.Popen([EXPORTER, "serve"], stdin=subprocess.PIPE, stdout=subprocess.PIPE) as worker:
        frame, archive = worker.communicate(f"sql {len(source)}\n".encode() + source)[0].split(b"\n", 1)
        assert frame.split() == [b"ok", str(len(archive)).encode()]
    good = {
        "query.nsyn": archive,
        "settings.scene": b"intensity = 0.9\n",
        "expressions.noema": b"cost(X) := X + 3.\n",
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
        "actions.script": (
            b"# Comment\r\n \t\r\npaint\t12 #0F1115  # amber\n"
            b"move -1,+2.5e-4\r\nset value=\"escaped \\\"#\\\"\" 'raw # data'\n"
            b"tint #abcDEF77\nidle"
        ),
        "input.script": b"text 20101 #135677\ntext 1 offset # retain this tail\n",
        "include.inc": b"static int increment(int x) { return x + 1; }\n",
        "Demo.csproj": b'<Project Sdk="Microsoft.NET.Sdk"/>\n',
        "test.targets": b'<Project><Target Name="Read"/></Project>\n',
        "feed.config": b'<configuration><clear/></configuration>\n',
        "Show.java": b"class Show { static int value() { return 4; } }\n",
        "type.ps1": b"Add-Type -TypeDefinition @'\npublic class Value { public int X; }\n'@\n",
        "shell.md": fence("powershell", b"Write-Output 'hello'"),
        "pipes.md": b"| Name | Op | Value |\n|---|---|---|\n| x | `||` | y |\n",
        "passive.md": b"Text `x` <br> next.\n\n<!-- marker -->\n",
        "data.md": fence("json", b'{"key": "checked"}') + fence("text", b"literal") +
            fence("toml", b'key = "checked"'),
        "partial.md": fence("json", b'{"key": "checked"}') + fence("python", b"x = 3"),
        "active.md": b'Before <span onclick="run()">here</span> after.\n',
    }
    bad = {
        "wrong-pin.nsyn": archive.replace(b"tree-sitter", b"fake-sitter"),
        "truncated.nsyn": archive[:-2],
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
        "operator.script": b"run one | output\n",
        "literal.script": b"paint #GG1234\n",
        "string.script": b'run "open\n',
        "escape.script": b'run "bad\\q"\n',
        "digit.script": b"move 3e+\n",
        "comma.script": b"run 1, # incomplete\n",
        "control.script": b"run 1\x00\n",
        "bad-verb.script": b"# header\n12 30\n",
        "Open.java": b"class Open {",
        "bad-csharp.ps1": b"Add-Type -TypeDefinition @'\nclass Broken {\n'@\n",
        "computed.ps1": b'Add-Type -TypeDefinition @"\nclass $name {}\n"@\n',
        "indirect.ps1": b"Add-Type -TypeDefinition $code\n",
        "pipes-unknown.md": good["pipes.md"] + b"\n" + fence("unknownlang", b"abc"),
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
    def document(path):
        params = {"sha256": hashlib.sha256(good[path]).hexdigest()}
        return json.loads(run(*cli, "call", "markdown.document", json.dumps(params)))["result"]

    assert document("passive.md")["complete"]
    assert document("pipes.md")["complete"]
    assert document("lines.md")["complete"]
    assert not document("active.md")["complete"]
    assert not document("shell.md")["complete"]
    assert not document("spec.md")["complete"]
    parts = document("partial.md")
    assert not parts["complete"] and [r["checked"] for r in parts["regions"]] == [True, False], parts
    data = document("data.md")
    assert data["complete"] and [r["format"] for r in data["regions"]] == ["json", "text", "toml"], data
    query = {"format": "json", "sha256": data["regions"][0]["sha256"], "path": ["key"]}
    item = json.loads(run(*cli, "call", "data.read", json.dumps(query)))["result"]
    assert item["value"] == "checked", item
    # Verify the parse groups multiplication under the addition.
    terms = root / "expression"
    terms.write_bytes(b"a + b * c.")
    nodes = run(EXPORTER, "tree", "--grammar", "operator-terms", "--file", terms).decode().splitlines()
    assert [line.strip() for line in nodes if "infix" in line] == ["infix 0..9", "infix 4..9"], nodes
    assert "line 2" in refused["bad-verb.script"], refused
    # A hash-prefixed color is an argument, not a comment. Keep a free
    # text tail intact even when its interpretation depends on the command.
    actions = repo / "actions.script"
    dump = run(EXPORTER, "tree", "--grammar", "command-lines", "--file", actions).decode().splitlines()
    nodes = [line.strip().split() for line in dump]
    kinds = [kind for kind, _ in nodes]
    assert kinds.count("command") == 5 and kinds.count("hex_color") == 2, nodes
    assert kinds.count("escape") == 2 and kinds.count("hash_tail") == 1, nodes
    assert {"comment", "equals", "comma", "integer", "decimal", "lf", "crlf"} <= set(kinds), nodes
    for kind, span in nodes:
        if kind == "hex_color":
            start, end = map(int, span.split(".."))
            assert good["actions.script"][start:end] in (b"#0F1115", b"#abcDEF77")
    print("Checked embedded clauses, text, C, XML, command lines and nested refusals.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as directory:
        check(Path(directory))
