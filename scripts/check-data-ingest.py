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
    data = {
        "example.json": b' {"z": ["before",-1.20e+2,-0,null,true], "\\u0061": "\\ud83d\\ude00"}\r\n',
        "stream.ndjson": b'{"first":"one"}\r\n[1.125,2]',
        "table.tsv": "\ufeff\tπ\t\r\nx\t\n\nlast".encode(),
        "mapping.yaml": b"# comment\r\n- label: 'it''s me'\r\n  item: true\n  qty: 7\n"
                        b"  body: |-\n    first\n    second\n- label: \"yes\"\n  item: null\n",
        "flat.yml": b'Title: "text"\nvalue: false',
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
    assert read("plain.txt", "text", 5)["value"] == "🌍"
    assert read("empty.txt", "text")["length"] == 0
    assert read("wide.json", "json", 49999)["value"] == "x"
    read("example.json", "json", "z", -1, fail=True)
    read("example.json", "json", "missing", fail=True)

    # No first-wins/last-wins interpretation of even an escaped duplicate name.
    bad = {"duplicate.json": b'{"a":0,"\\u0061":1}', "lines.jsonl": b"1\n\n2",
           "invalid.txt": b"\xff", "invalid.tsv": b"a\tb\rc\n",
           "duplicate.yaml": b"name: first\nname: last\n", "ambiguous.yml": b"key: yes\n",
           "flow.yaml": b"key: [a, b]\n",
           "plugins/data/oracle/expected/json/not-a-known-expectation.txt": b"not an oracle result"}
    update(bad)
    report = verify(1)
    assert not report["problems"] and {row["path"] for row in report["belowDepth"]} == set(bad), report
    rpc("data.read", format="json", sha256=hashlib.sha256(bad["duplicate.json"]).hexdigest(), fail=True)

    # Change only the checked value, leaving the separate source model untouched.
    key = read("example.json", "json")["id"]
    obj = rpc("object.get", id=key)["object"]
    payload = bytes.fromhex(obj["value"]["hex"])
    assert payload.count(b"before") == 1
    obj["value"]["hex"] = payload.replace(b"before", b"edited").hex()
    assert rpc("txn.commit", authorizedChanges=[key], ops=[{"put": [key, obj]}])["committed"]
    read("example.json", "json", "z", 0, fail=True)
    assert any(key in issue for issue in verify(1)["problems"])


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        check(Path(folder))
    print("PASS: typed data, exact round trips, independent decoding and tamper detection")
