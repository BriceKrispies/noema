"""Coordinator coverage for model package linkage and isolated kernel objects."""
import json
import os
from pathlib import Path
import subprocess
import tempfile


EXE = Path(".lake/build/bin", "noema.exe" if os.name == "nt" else "noema").resolve()


def run(*args, rc=0):
    p = subprocess.run(args, capture_output=True)
    if p.returncode != rc:
        raise RuntimeError((args[:5], p.returncode, p.stdout[:1200], p.stderr[-500:]))
    return p.stdout


def check(tmp):
    tree = tmp / "input"
    tree.mkdir()
    git = ["git", "-C", tree, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
           "-c", "core.autocrlf=false", "-c", "commit.gpgsign=false"]
    run(*git, "init", "-q")
    cli = [EXE, "--db", tmp / "models.db"]
    ingest = [*cli, "ingest", tree]
    folder = "lib/models"
    provider = folder + "/provider.nm"
    user = folder + "/use.nm"
    table = "lib/census/ids.tsv"
    files = {
        provider: b'; producer\r\n[def "A" value () int 7]\r\n',
        user: b'(def "B" () int value)\n(def text () str "\\u{0041}\\t;[]\\\"") ; spelling',
        table: b"A\talpha\t1\tfn\nB\tbeta\t1\tfn\n",
        "other/single.nm": b"(@each ($v) (true false) (def bool.$v () bool $v))\n",
        "ordered/a.nm": b'(def "one" () int 1)\n(same "alias" "one")\n',
        "ordered/b.nm": b'(def "two" () bool true)\n(sames ("alias") "two")\n',
    }

    def update(changes):
        for relative, data in changes.items():
            path = tree / relative
            path.parent.mkdir(exist_ok=True, parents=True)
            path.write_bytes(data)
        run(*git, "add", ".")
        run(*git, "commit", "-qm", "model inputs")
        return json.loads(run(*ingest))["root"]

    def verify(rc):
        return json.loads(run(*ingest, "--verify", "--depth", "meaning", "--json", rc=rc))["result"]

    def rpc(method, fail=False, **params):
        reply = json.loads(run(*cli, "call", method, json.dumps(params)))
        return reply["error" if fail else "result"]

    def program(root, file=user, name="rust.std.beta", fail=False):
        return rpc("model.program", root=root, path=file, id=name, fail=fail)

    initial = update(files)
    report = verify(0)
    assert report["levels"]["meaning"] == len(files) == report["exactWrites"], report
    result = program(initial)
    assert result["definitions"] == 3 and len(result["matches"]) == 1, result
    assert {row["path"] for row in result["sources"]} == {provider, user}
    assert program(initial, "other/single.nm", "rust.std.h.bool.true")["definitions"] == 2
    aliases = program(initial, "ordered/a.nm", "rust.std.extra:alias")
    assert aliases["definitions"] == 4 and aliases["shadowed"] == 1
    assert [row["source"] for row in aliases["aliases"]] == ["ordered/a.nm", "ordered/b.nm"]
    assert [row["target"] for row in aliases["aliases"]] == ["rust.std.extra:one", "rust.std.extra:two"]
    assert [row["effective"] for row in aliases["aliases"]] == [False, True]
    assert [row["ordinal"] for row in aliases["aliases"]] == [1, 3]
    assert len(aliases["matches"]) == 2 and aliases["matches"][0] != aliases["matches"][1]
    rpc("object.get", id="rust.std.beta", fail=True)
    dest = tmp / "out"
    run(*cli, "checkout", report["tree"], dest, "--writers-only")
    assert {f.relative_to(dest).as_posix(): f.read_bytes() for f in dest.rglob("*") if f.is_file()} == files

    # A later alias cannot conceal a broken earlier one. Unrelated census
    # paths also cannot collide just because alias replacement is supported.
    collision = update({"ordered/a.nm": b'(same "alias" "unknown")',
                        table: files[table].replace(b"beta", b"alpha")})
    report = verify(1)
    assert {x["path"] for x in report["belowDepth"]} == {provider, user, "ordered/a.nm", "ordered/b.nm"}, report
    program(collision, "ordered/b.nm", "rust.std.extra:alias", fail=True)
    program(collision, fail=True)

    # The unchanged consumer loses its package when a producer no longer typechecks.
    broken = update({provider: b'(def "A" value () int true)', "ordered/a.nm": files["ordered/a.nm"],
                     table: files[table]})
    report = verify(1)
    assert {x["path"] for x in report["belowDepth"]} == {provider, user}, report
    assert all(x["level"] == "syntax" and x["exactWrite"] for x in report["belowDepth"])
    program(broken, fail=True)
    assert program(initial)["package"] == result["package"]

    # A changed identity map and an added sibling are both traced inputs.
    remapped = update({provider: files[provider], table: files[table].replace(b"beta", b"gamma")})
    assert not program(remapped)["matches"]
    replacement = program(remapped, name="rust.std.gamma")
    assert replacement["package"] != result["package"] and len(replacement["matches"]) == 1
    invalid = folder + "/invalid.nm"
    added = update({invalid: b"(def malformed () int 1]"})
    report = verify(1)
    assert {x["path"] for x in report["belowDepth"]} == {provider, user, invalid}, report
    assert next(x for x in report["belowDepth"] if x["path"] == invalid)["level"] == "bytes"
    program(added, fail=True)
    fixed = update({invalid: b'(refuse "unavailable" "no implementation")'})
    report = verify(1)
    assert [(x["path"], x["level"]) for x in report["belowDepth"]] == [(invalid, "semantics")], report
    checked = program(fixed)
    assert checked["refusals"] == [{"path": "unavailable", "reason": "no implementation"}]

    # Corrupt only the stored package through the public transaction surface.
    key = checked["package"]
    obj = rpc("object.get", id=key)["object"]
    payload = bytes.fromhex(obj["value"]["hex"])
    assert b"no implementation" in payload
    obj["value"]["hex"] = payload.replace(b"no implementation", b"my implementation").hex()
    assert rpc("txn.commit", authorizedChanges=[key], ops=[{"put": [key, obj]}])["committed"]
    program(fixed, fail=True)
    assert any(key in issue for issue in verify(1)["problems"])


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        check(Path(folder))
    print("PASS: S-expression writers, model package linkage and kernel checks")
