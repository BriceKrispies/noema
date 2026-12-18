"""Coordinator checks for compiler-backed repository ingestion (WG-6996).

After lake build noemacli noemaleanindex Noema, run with
lake env python scripts/check-compiler-ingest.py. Uses only temporary stores.
"""
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile


BIN = Path(".lake/build/bin").resolve()
EXE = BIN / "noema.exe"


def run(*args, rc=0):
    p = subprocess.run(args, capture_output=True)
    if p.returncode != rc:
        raise RuntimeError((args, p.returncode, p.stderr[-500:], p.stdout[:500]))
    return p.stdout


def check_kind_tables(tmp):
    exporter = BIN / "nsyn-export.exe"
    plugins = [json.loads(line)["plugin"] for line in run(exporter, "describe").splitlines()]
    assert plugins and len(plugins) == len(set(plugins))
    out = tmp / "kinds"
    out.mkdir()
    run(exporter, "kinds", "--out-dir", out, "--all")
    assert {p.stem for p in out.glob("*.tsv")} == set(plugins)
    for name in plugins:
        table = (out / (name + ".tsv")).read_bytes()
        assert table and table == run(exporter, "kinds", "--grammar", name), name


def check_tree(tmp):
    root = tmp / "input"
    root.mkdir()
    git = ["git", "-C", root, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
           "-c", "commit.gpgsign=false", "-c", "core.autocrlf=false"]
    run(*git, "init", "-q")
    good = {
        "ordinary.lean": "/- π -/\r\ndef Ω : Nat := 17 -- value\r\n".encode(),
        "lib/Vocabulary.lean": b'macro "finishHere" : tactic => `(tactic| trivial)\n',
        "use.lean": b'import Vocabulary\nexample : True := by finishHere\n',
        "local.lean": b'syntax "useNames " "[" ident,* "]" : tactic\nexample : True := by useNames [x, y]\n',
        "build.lean": b"-- blank line before import\n\nimport Lake\nopen   Lake.DSL\npackage examplePkg\n",
        "example.py": b"# comment\r\nx = 42\r\n",
        "readme.md": b"Text\n\n```python\nx = 1\n```\n",
        "guide.md": b"# Title &amp; *text*\r\n\r\n[A](page.md \"detail\")\r\n\r\n| Name | Value |\n| :--- | ---: |\n| a | 1 |\n",
        "multi.nl": b"module test.\ndef $id ::\r\n  arrow(int, [], int).\n$id(X) := X.\n",
        "hole.nl": b'module test.\ndef $id :: arrow(int, [], int).\n$id(X) := hole(int, "later").\n',
        "rows.jsonl": b'{"x": 1}\r\n[true, false]',
        "text.txt": "αβ\r\n🌍".encode(),
        "tables/list.tsv": b"column\nentry\n",
        "values.json": b'{"a": 1, "a": 2}\n',
    }
    templates = {"example.py.in": "python", "templates/twin.PY.IN": "python",
                 "templates/module.ts.in": "typescript"}
    good["example.py.in"] = good["templates/twin.PY.IN"] = good["example.py"]
    good["templates/module.ts.in"] = 'export const label: string = "π";\r\n'.encode()
    for name, content in good.items():
        (root / name).parent.mkdir(parents=True, exist_ok=True)
        (root / name).write_bytes(content)
    run(*git, "add", ".")
    run(*git, "commit", "-qm", "Sources")
    base = [EXE, "--db", tmp / "syntax.db"]
    run(*base, "ingest", root)
    strict = json.loads(run(*base, "ingest", root, "--verify", "--inventory", "--depth", "meaning",
                            "--json", rc=1))["result"]
    assert strict["exactWrites"] == len(good) and not strict["problems"], strict
    digest = hashlib.sha256(good["multi.nl"]).hexdigest()
    objects = json.loads(run(*base, "call", "nl.program", json.dumps({"sha256": digest})))["result"]
    assert any(k == "test.id" and "defn" in v for k, v in objects)
    blocked = hashlib.sha256(good["hole.nl"]).hexdigest()
    observation = json.loads(run(*base, "call", "nl.analysis", json.dumps({"sha256": blocked})))["result"]
    assert observation["complete"] and any(
        row == {"kind": "ReachableHole", "root": "test.id", "definition": "test.id", "reason": "hole:later"}
        for row in observation["facts"]), observation
    assert "error" in json.loads(run(*base, "call", "nl.program", json.dumps({"sha256": blocked})))
    guide = hashlib.sha256(good["guide.md"]).hexdigest()
    events = json.loads(run(*base, "call", "markdown.document", json.dumps({"sha256": guide})))["result"]["events"]
    assert any(e["kind"] == "start:heading" and e["content"] == "1" for e in events)
    assert any(e["kind"] == "start:link" and e["content"] == "page.md" and e["extra"] == "detail" for e in events)
    assert any(e["kind"] == "start:table" and e["content"] == "left,right" for e in events)
    assert any(e["kind"] == "text" and e["content"] == "&" for e in events)
    assert {x["path"] for x in strict["belowDepth"]} == set(good) - {
        "multi.nl", "hole.nl", "rows.jsonl", "text.txt", "guide.md", "tables/list.tsv"
    }, strict
    for x in strict["belowDepth"]:
        if x["path"] == "example.py":
            assert x["level"] == "semantics" or (x["level"] == "syntax" and "Python" in x["reason"]), x
        else:
            assert x["level"] == ("semantics" if x["path"] == "readme.md" else "syntax"), x
    dest = tmp / "output"
    run(*base, "checkout", strict["tree"], dest, "--writers-only")
    assert {p.relative_to(dest).as_posix(): p.read_bytes() for p in dest.rglob("*") if p.is_file()} == good
    assert json.loads(run(*base, "ingest", root))["written"] == 0

    # Identical bytes share the grammar tree, never the source binding.
    # Re-ingest just the printed templates into an independent repository.
    def template_outputs(report):
        rows = {row["path"]: row for row in report["entries"]}
        outputs = {}
        for path, tag in templates.items():
            row = rows[path]
            assert row["level"] == "syntax" and row["exactWrite"] and row["writer"] == "elaborator:syntax", row
            step, = row["steps"]
            assert step["plugin"] == row["writer"] and not step["reads"], step
            sha = hashlib.sha256(good[path]).hexdigest()
            assert [o["id"] for o in step["outputs"]] == [
                "syn.EncodedTree", f"syn.tree:{tag}:{sha}", "syn.TemplateInput", f"syn.template:{sha}:{path}"]
            outputs[path] = step["outputs"]
        return outputs

    expected = template_outputs(strict)
    direct = next(row for row in strict["entries"] if row["path"] == "example.py")
    assert all(not o["id"].startswith("syn.template:") for s in direct["steps"] for o in s["outputs"])
    printed = [*git[:2], dest, *git[3:]]
    run(*printed, "init", "-q")
    run(*printed, "add", "--", *templates)
    run(*printed, "commit", "-qm", "Printed inputs")
    fresh = [EXE, "--db", tmp / "printed.db"]
    run(*fresh, "ingest", dest)
    again = json.loads(run(*fresh, "ingest", dest, "--verify", "--inventory", "--depth", "syntax"))
    assert again["files"] == len(templates) and template_outputs(again) == expected
    run(*fresh, "ingest", dest, "--path", "templates")
    sub = json.loads(run(*fresh, "ingest", dest, "--path", "templates", "--verify", "--depth", "syntax"))
    assert sub["exactWrites"] == 2 and not sub["problems"], sub

    # Exchange the bindings on two byte-identical inputs while retaining
    # their common tree. The diagnostic writer must refuse the wrong path.
    key = expected["example.py.in"][-1]["id"]
    other = expected["templates/twin.PY.IN"][-1]["id"]
    twin = json.loads(run(*fresh, "call", "object.get", json.dumps({"id": other})))["result"]["object"]
    change = {"authorizedChanges": [key], "ops": [{"put": [key, twin]}]}
    assert json.loads(run(*fresh, "call", "txn.commit", json.dumps(change)))["result"]["committed"]
    stale = json.loads(run(*fresh, "ingest", dest, "--verify", "--json", rc=1))["result"]
    assert any("example.py.in" in e and "stale template binding" in e for e in stale["problems"]), stale

    bad = {"foreign.md": b"```unknownlang\nhello\n```\n", "bad.jsonl": b'1\nwrong\n', "bad.nl": b"def x ::", "broken.lean": b"def bad : Nat := )", "bad.py": b"def f(:\n",
           "invalid.txt": b"\xff", "child.md": b"```python\ndef f(:\n```\n",
           "missing.ts.in": b"export const value = ;", "unexpanded.json.in": b'{"n": @VALUE@}',
           "empty.ts.in": b" \t\r\n", "invalid.py.in": b"# \xff\n", "embedded.md.in": good["readme.md"],
           "foreign.unknown.in": good["example.py"], "nested.py.in.in": good["example.py"],
           "bare.in": good["example.py"], ".py.in": good["example.py"]}
    for name, content in bad.items():
        (root / name).write_bytes(content)
    run(*git, "add", ".")
    run(*git, "commit", "-qm", "Invalid sources")
    run(*base, "ingest", root)
    result = json.loads(run(*base, "ingest", root, "--verify", "--depth", "syntax", "--json", rc=1))["result"]
    assert {f["path"] for f in result["belowDepth"]} == set(bad), result
    assert all(not f["exactWrite"] and f["level"] == "bytes" for f in result["belowDepth"]), result
    foreign = next(x for x in result["belowDepth"] if x["path"] == "foreign.md")
    assert 'UNKNOWN markdown' in foreign["reason"] and 'unknownlang' in foreign["reason"]
    assert result["exactWrites"] == len(good) and not result["problems"], result

    # A change in an imported grammar invalidates an unchanged consumer.
    (root / "lib/Vocabulary.lean").write_bytes(good["lib/Vocabulary.lean"].replace(b"finishHere", b"other"))
    run(*git, "add", ".")
    run(*git, "commit", "-qm", "Rename an imported syntax keyword")
    run(*base, "ingest", root)
    changed = json.loads(run(*base, "ingest", root, "--verify", "--depth", "syntax", "--json", rc=1))["result"]
    assert {f["path"] for f in changed["belowDepth"]} == set(bad) | {"use.lean"}, changed

    # Adding an absent helper changes the producer identity, even when the
    # executable and the Git tree remain identical.
    helper = tmp / "bin"
    helper.mkdir()
    local = shutil.copy(EXE, helper)
    cli = [local, "--db", tmp / "worker.db", "ingest", root]
    missing = json.loads(run(*cli))
    table_root = json.loads(run(*cli, "--path", "tables"))["root"]
    shutil.copy(BIN / "nsyn-export.exe", helper)
    unaffected = json.loads(run(*cli, "--path", "tables"))
    assert unaffected["root"] == table_root and unaffected["written"] == 0, unaffected
    assert json.loads(run(*cli, "--path", "tables", "--plan"))["root"] == table_root
    assert json.loads(run(*cli, "--path", "tables", "--verify", "--depth", "meaning"))["ok"]
    installed = json.loads(run(*cli))
    assert missing["root"] != installed["root"] and installed["stepsRun"] > 0
    checked = json.loads(run(*cli, "--verify", "--depth", "syntax", "--json", rc=1))["result"]
    assert "example.py" not in {f["path"] for f in checked["belowDepth"]}, checked


def check_compiler(tmp):
    def rpc(method, fail=False, **params):
        data = json.loads(run(EXE, "--db", tmp / "compiler.db", "call", method,
                              json.dumps(params)))
        return data["error"] if fail else data["result"]

    roots = ["Noema.Lib.Str", "Noema.Lib.Stdlib.Core"]
    graph = rpc("lean.ingestClosure", roots=roots)["graph"]
    ref = "Noema.Lib.strLt"
    result = rpc("lean.closure", graph=graph, name=ref, impact=ref, inventory=True)
    assert len(result["matches"]) == 1 and result["matches"][0]["module"] == roots[0]
    assert result["matches"][0]["range"] and "Noema.Lib.strCmp_trans" in result["affectedTheorems"]
    assert set(roots) <= {x["module"] for x in result["inventory"]}
    assert not any(x["module"].startswith("Init.") for x in result["inventory"])
    rpc("lean.closure", graph=graph, impact="No.Such.Symbol", fail=True)
    rpc("lean.ingestClosure", roots=[], fail=True)
    cases = [[{"str": "a"}, {"str": "b"}], [{"str": "z"}, {"str": "a"}]]
    for _ in range(2):
        reply = rpc("lean.checkDefinition", module=roots[0], name=ref, cases=cases)
        assert [x["result"] for x in reply["checks"]] == [{"bool": True}, {"bool": False}]
    assert "commit" not in reply
    for invalid in [[], [[]], [[{"int": -1}, {"str": "b"}]]]:
        rpc("lean.checkDefinition", module=roots[0], name=ref, cases=invalid, fail=True)
    rpc("lean.checkDefinition", module=roots[1], name=ref, cases=cases, fail=True)
    reply = rpc("lean.checkDefinition", module=roots[1], name="Noema.Stdlib.maxTuple", cases=[[]])
    assert reply["checks"][0]["result"] == {"int": 8}


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        check_kind_tables(Path(folder))
        check_tree(Path(folder))
        check_compiler(Path(folder))
    print("PASS: syntax writers, refusals, worker identity, proof dependencies and checked definitions")
