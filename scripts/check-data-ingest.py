"""Exercise the data language through the distribution and temporary Git/store roots."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile


EXE = Path(".lake/build/bin", "noema.exe" if os.name == "nt" else "noema").resolve()


def run(*args, rc=0):
    p = subprocess.run(args, capture_output=True)
    if p.returncode != rc:
        raise RuntimeError((args[:5], p.returncode, p.stdout[:800], p.stderr[-500:]))
    return p.stdout


def check(tmp):
    repo = tmp / "source"
    repo.mkdir()
    git = ["git", "-C", repo, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
           "-c", "core.autocrlf=false", "-c", "commit.gpgsign=false"]
    cli = [EXE, "--db", tmp / "store.db"]
    run(*git, "init", "-q")
    digest = hashlib.sha256(b"abc").hexdigest().encode()
    data = {
        ".gitignore": b"# Generated\n/build/\r\n*.temp\ncache/\nobj/pre*post\n",
        ".gitattributes": b"*.probe text=auto eol=lf\nnamed.probe -text !eol\n/root.probe text",
        "digest.sha256": digest.upper(),
        "files.sha256": digest + b"  one file\n" + b"0" * 64 + b" *dir/item\r\n",
        "example.json": b' {"z": ["before",-1.20e+2,-0,null,true], "\\u0061": "\\ud83d\\ude00"}\r\n',
        "stream.ndjson": b'{"first":"one"}\r\n[1.125,2]',
        "table.tsv": "\ufeff\tπ\t\r\nx\t\n\nlast".encode(),
        "mapping.yaml": b"# comment\r\n- label: 'it''s me'\r\n  item: true\n  qty: 7\n"
                        b"  body: |-\n    first\n    second\n- label: \"yes\"\n  item: null\n",
        "flat.yml": b'Title: "text"\nvalue: false',
        "settings.toml": b'# header\r\nmode.enabled = true\nlimit = -0\n'
                         b'[service.\'local.test\'.options]\r\n'
                         b'config = { label = "\\u0062efore", values = [+7, -2, false] } # inline\n'
                         b'"tricky.key" = "hash # bracket ] and \\U0001F30D"',
        "Cargo.lock": b'version = 4\n\n[[package]]\nname = "first"\n'
                      b'version = "1.0.0"\nsource = "registry+https://example.invalid/index"\n'
                      b'checksum = "' + digest + b'"\n'
                      b'dependencies = [ # a comment with ]\r\n "two",\n "three",\n]\n'
                      b"[[package]]\nname = 'second'\nversion = '2.0.0'\n",
        "packages.manifest": b"# supplied checksums\r\nfirst 1.0.0 " + digest + b"\n",
        "settings.scene": b" # decimal data\r\n\tgain = -0.00 # exact sign\nx_2=0.0050\nn = 12",
        "plain.txt": "one\r\ntwo\nthree\rfour\r\r\n🌍".encode(),
        "empty.txt": b"",
        "wide.json": b"[" + b",".join([b'"x"'] * 50000) + b"]",
    }

    def update(files):
        for path, content in files.items():
            (repo / path).parent.mkdir(parents=True, exist_ok=True)
            (repo / path).write_bytes(content)
        run(*git, "add", ".")
        run(*git, "commit", "-qm", "Data fixtures")
        run(*cli, "ingest", repo)

    def verify(rc):
        return json.loads(run(*cli, "ingest", repo, "--verify", "--depth", "meaning", "--json", rc=rc))["result"]

    def rpc(method, fail=False, **params):
        result = json.loads(run(*cli, "call", method, json.dumps(params)))
        return result["error" if fail else "result"]

    def read(file, fmt, *path, fail=False):
        return rpc("data.read", format=fmt, sha256=hashlib.sha256(data[file]).hexdigest(),
                   path=path, fail=fail)

    update(data)
    report = verify(0)
    assert report["exactWrites"] == len(data) == report["levels"]["meaning"], report
    dest = tmp / "output"
    run(*cli, "checkout", report["tree"], dest, "--writers-only")
    assert {p.name: p.read_bytes() for p in dest.iterdir()} == data
    assert read("example.json", "json")["keys"] == ["z", "a"]
    assert read("example.json", "json", "a")["value"] == "😀"
    assert read("example.json", "json", "z", 1)["value"] == "-1.20e+2"
    assert read("example.json", "json", "z", 2)["value"] == "-0"
    assert read("example.json", "json", "z", 3)["value"] is None
    assert read("example.json", "json", "z", 4)["value"] is True
    assert read("stream.ndjson", "jsonl", 1, 0)["value"] == "1.125"
    assert read("table.tsv", "tsv", 0, 0)["value"] == ""
    assert read("table.tsv", "tsv", 0, 1)["value"] == "π"
    assert read("table.tsv", "tsv", 0, 2)["value"] == ""
    assert read("table.tsv", "tsv", 2, 0)["value"] == ""
    assert read("mapping.yaml", "yaml", 0, "label")["value"] == "it's me"
    assert read("mapping.yaml", "yaml", 0, "item")["value"] is True
    assert read("mapping.yaml", "yaml", 0, "qty")["value"] == "7"
    assert read("mapping.yaml", "yaml", 0, "body")["value"] == "first\nsecond"
    assert read("mapping.yaml", "yaml", 1, "label")["value"] == "yes"
    assert read("mapping.yaml", "yaml", 1, "item")["value"] is None
    assert read("flat.yml", "yaml", "value")["value"] is False
    assert read("settings.toml", "toml", "mode", "enabled")["value"] is True
    assert read("settings.toml", "toml", "limit")["value"] == "0"
    options = ("service", "local.test", "options")
    assert read("settings.toml", "toml", *options, "config", "label")["value"] == "before"
    assert read("settings.toml", "toml", *options, "config", "values", 0)["value"] == "7"
    assert read("settings.toml", "toml", *options, "config", "values", 2)["value"] is False
    assert read("settings.toml", "toml", *options, "tricky.key")["value"] == "hash # bracket ] and 🌍"
    assert read("Cargo.lock", "toml", "package", 0, "dependencies", 1)["value"] == "three"
    assert read("Cargo.lock", "toml", "package", 1, "name")["value"] == "second"
    assert read("packages.manifest", "manifest", 0, "sha256")["value"] == digest.decode()
    assert read("settings.scene", "assignments", "gain")["value"] == "-0.00"
    assert read("settings.scene", "assignments", "x_2")["value"] == "0.0050"
    assert read("settings.scene", "assignments", "n")["value"] == "12"
    assert read("digest.sha256", "sha256", 0, "sha256")["value"] == digest.decode()
    assert read("digest.sha256", "sha256", 0, "file")["value"] is None
    assert read("files.sha256", "sha256", 0, "file")["value"] == "one file"
    assert read("files.sha256", "sha256", 1, "mode")["value"] == "binary"
    assert read("files.sha256", "sha256", 1, "sha256")["value"] == "0" * 64
    manifest = hashlib.sha256(data["files.sha256"]).hexdigest()
    assert rpc("data.checkDigest", sha256=manifest, hex=b"abc".hex(), index=0)["matches"]
    assert not rpc("data.checkDigest", sha256=manifest, hex=b"abc".hex(), index=1)["matches"]
    rpc("data.checkDigest", sha256=manifest, hex="aa", index=2, fail=True)
    assert read(".gitignore", "gitignore", 0, "anchored")["value"] is True
    assert read(".gitignore", "gitignore", 3, "parents", 0)["value"] == "obj"
    assert read(".gitattributes", "gitattributes", 0, "attributes", 0, "value")["value"] == "auto"

    # Only the trusted rules in this fixture are compared with Git. Runtime
    # checks evaluate the data language without invoking Git on input rules.
    def match_rules(fmt, name, fail=False):
        return rpc("data.gitMatch", format=fmt, file=name, fail=fail,
                   sha256=hashlib.sha256(data["." + fmt]).hexdigest())

    for name in ("build", "build/main", "lib/build/main", "a.temp", "dir/cache/main", "dir/cache",
                 "obj/prepost", "obj/pre-more-post", "obj/pre/more/post", "src/obj/prepost"):
        code = subprocess.run([*git, "check-ignore", "--no-index", "-q", "--", name]).returncode
        assert code in (0, 1) and match_rules("gitignore", name)["ignored"] == (code == 0), name
    match_rules("gitignore", "../outside", fail=True)
    for name in ("lib/a.probe", "named.probe", "root.probe", "lib/root.probe", "other-file"):
        actual = match_rules("gitattributes", name)["attributes"]
        for attr in ("text", "eol"):
            value = actual.get(attr, {"state": "unspecified"})
            result = value.get("value") or value["state"]
            expected = run(*git, "check-attr", attr, "--", name).decode().strip().split(": ")[-1]
            assert result == expected, (name, attr, result, expected)
    assert read("plain.txt", "text", 5)["value"] == "🌍"
    assert read("empty.txt", "text")["length"] == 0
    assert read("wide.json", "json", 49999)["value"] == "x"
    read("example.json", "json", "z", -1, fail=True)
    read("example.json", "json", "missing", fail=True)

    # The manifest did not change, but its independently traced lock did.
    update({"Cargo.lock": data["Cargo.lock"].replace(digest, b"0" * 64)})
    missing = verify(1)
    assert [(r["path"], r["level"]) for r in missing["belowDepth"]] == [
        ("packages.manifest", "semantics")], missing
    update({"Cargo.lock": data["Cargo.lock"]})
    verify(0)

    root = "plugins/data/oracle/expected/"
    expected = root + "yaml/unavailable.yml.txt"
    diagnostic = root + "ini/missing.ini.txt"
    # Numeric keys use an extra d. The string key Б starts with a d hex digit.
    declarations = {
        expected: b"|o\n/kt|a\n/kt/i0|s6265666f7265\n/kd31|d2d302e30\n/kd091|n\n",
        diagnostic: b"REFUSED ini: missing section\n",
    }
    data.update(declarations)
    update(declarations)
    declared = verify(1)
    assert not declared["problems"] and declared["exactWrites"] == len(data)
    assert {r["path"]: r["level"] for r in declared["belowDepth"]} == {
        expected: "semantics", diagnostic: "semantics"}, declared
    tree = read(expected, "expectation")
    assert tree["keys"] == [True, {"number": "1"}, "Б"] and tree["evidence"] == "declaration"
    assert read(expected, "expectation", True, 0)["value"] == "before"
    assert read(expected, "expectation", {"number": "1"})["value"] == "-0.0"
    assert read(expected, "expectation", "Б")["value"] is None
    assert read(diagnostic, "expectation")["kind"] == "diagnostic"

    # No first-wins/last-wins interpretation of even an escaped duplicate name.
    bad = {"duplicate.json": b'{"a":0,"\\u0061":1}', "lines.jsonl": b"1\n\n2",
           "invalid.txt": b"\xff", "invalid.tsv": b"a\tb\rc\n",
           "duplicate.yaml": b"name: first\nname: last\n", "ambiguous.yml": b"key: yes\n",
           "flow.yaml": b"key: [a, b]\n",
           "duplicate.toml": b'key = 0\n"\\u006Bey" = 1\n',
           "nested.toml": b'a.b = 1\n[a]\nx = 2\n',
           "sealed.toml": b'a = { x = 1 }\na.y = 2\n',
           "array.toml": b'a = []\n[[a]]\nb = 1\n',
           "repeat.toml": b'[a.b]\nx = 1\n[a.b]\ny = 2\n',
           "inline.toml": b'x = { a = 1, a = 2 }\n',
           "broken.toml": b'x = [\n  1, 2\n',
           "unsupported.toml": b'date = 1979-05-27\n',
           "other.lock": b'version = 4\n',
           "short.sha256": b"1234\n",
           "mixed.sha256": digest + b"\n" + digest + b"  name\n",
           "dup.sha256": digest + b" *name\n" + digest + b"  name\n",
           "negation/.gitignore": b"*.bak\n!keep.bak\n",
           "macro/.gitattributes": b"*.bin binary\n",
           "duplicate.scene": b"k=1\nk=2\n",
           "scientific.scene": b"x=1e9\n",
           "wrong.manifest": b"second 2.0.0 " + digest + b"\n",
           "missing/packages.manifest": data["packages.manifest"],
           "duplicate.manifest": data["packages.manifest"] * 2,
           root + "json/indices.txt": b"|a\n/i1|n\n",
           root + "json/duplicate.txt": b"|o\n/k61|n\n/k61|f\n",
           root + "json/lost.txt": b"|o\n/k61/k62|f\n",
           root + "json/noncanonical.txt": b"|s6A\n",
           root + "json/scalar.txt": b"|f\n/i0|t\n",
           "plugins/data/oracle/expected/json/not-a-known-expectation.txt": b"not an oracle result"}
    update(bad)
    report = verify(1)
    below = {row["path"]: row["level"] for row in report["belowDepth"]}
    assert not report["problems"] and set(below) == set(bad) | set(declarations), report
    assert all(below[k] == "syntax" for k in bad if k.startswith(root))
    assert below["missing/packages.manifest"] == below["wrong.manifest"] == "semantics"
    rpc("data.read", format="json", sha256=hashlib.sha256(bad["duplicate.json"]).hexdigest(), fail=True)
    rpc("data.read", format="toml", sha256=hashlib.sha256(bad["duplicate.toml"]).hexdigest(), fail=True)

    # Change only the checked value, leaving the separate source model untouched.
    for file, fmt in [("example.json", "json"), ("settings.toml", "toml"), (expected, "expectation")]:
        key = read(file, fmt)["id"]
        obj = rpc("object.get", id=key)["object"]
        payload = bytes.fromhex(obj["value"]["hex"])
        assert payload.count(b"before") == 1
        obj["value"]["hex"] = payload.replace(b"before", b"edited").hex()
        assert rpc("txn.commit", authorizedChanges=[key], ops=[{"put": [key, obj]}])["committed"]
        read(file, fmt, fail=True)
        assert any(key in issue for issue in verify(1)["problems"])


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        check(Path(folder))
    print("PASS: typed data, exact round trips, independent decoding and tamper detection")
