"""Exercise the whole proposal loop on a disposable trusted Lean package (WG-7117)."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


ROOT = Path(__file__).resolve().parents[1]
BIN = ROOT / ".lake/build/bin"
EXE = ".exe" if os.name == "nt" else ""


def check(tmp):
    project = tmp / "example"
    project.mkdir()
    tools = tmp / "trusted"
    tools.mkdir()
    system = Path(subprocess.check_output(["lean", "--print-prefix"], text=True).strip())
    env = dict(os.environ, LEAN_SYSROOT=str(system))
    env.pop("LEAN_PATH", None)
    env["PATH"] = str(system / "bin") + os.pathsep + env["PATH"]

    def run(*cmd, rc=0, error=None):
        p = subprocess.run(cmd, cwd=project, env=env, capture_output=True)
        if p.returncode != rc or (error and error not in p.stderr + p.stdout):
            raise AssertionError((cmd, p.returncode, p.stdout[-1800:], p.stderr[-700:]))
        return p.stdout

    git = ["git", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
           "-c", "commit.gpgsign=false", "-c", "core.autocrlf=false"]
    run(*git, "init", "-q")
    shutil.copy2(ROOT / "lean-toolchain", project)
    (project / "lakefile.lean").write_bytes(
        b"import Lake\nopen Lake DSL\npackage exampleProject\nlean_lib Fixture\n")
    source = ("-- λ physical bytes\r\nnamespace Example\r\n"
              "def pending : Nat := Nat.rec (motive := fun _ => Nat) 0 (fun _ n => n + 1) 4\r\n"
              "def caller : Nat := pending + 1\r\n"
              "theorem sanity : pending = 4 := rfl\r\n"
              "def answer : Nat := 40 + 2 -- retain me\r\n"
              "def inc (x : Nat) := x + 1\r\n"
              "def applyOne (f : Nat → Nat) := f 1\r\n"
              "@[inline] def flag : Bool := true\r\n"
              "end Example\r\n").encode()
    path = "Fixture.lean"
    (project / path).write_bytes(source)
    run(*git, "add", path, "lean-toolchain", "lakefile.lean")
    run(*git, "commit", "-qm", "Initial trusted fixture")
    initial = run(*git, "rev-parse", "HEAD")
    run("lake", "build", "Fixture")
    for name in ("noema", "noema-lean-index"):
        shutil.copy2(BIN / (name + EXE), tools)
    cli = tools / ("noema" + EXE)
    db = tmp / "baseline.db"
    lib = project / ".lake/build/lib/lean"
    index = tools / ("noema-lean-index" + EXE)
    catalog = tools / "lean.catalog"
    run(index, "--build-catalog", catalog, project, lib, system, "Fixture")

    # An identical file at a different path cannot stand in for the source
    # named by a local build trace, even when its name is a matching suffix.
    table = tmp / "sources.json"

    def check_binding(declared, error=None):
        table.write_text(json.dumps([["Fixture", declared]]), encoding="utf8")
        dest = tmp / ("refused.catalog" if error else "bound.catalog")
        run(index, "--build-catalog", dest, project, lib, system, "Fixture", "--sources", table,
            rc=1 if error else 0, error=error)
        if error:
            assert not dest.exists()
        else:
            assert dest.read_bytes() == catalog.read_bytes()

    trace = lib / "Fixture.trace"
    original = trace.read_bytes()
    mismatch = b"missing, ambiguous or stale source in build trace"
    with tempfile.TemporaryDirectory(dir=project) as folder:
        alias = Path(folder) / path
        alias.write_bytes(source)
        check_binding(path)
        check_binding(alias.relative_to(project).as_posix(), mismatch)
        try:
            data = json.loads(original)
            row, = [r for r in data["inputs"] if Path(r[0]).name == path]
            row[0] = str(alias.resolve())
            trace.write_text(json.dumps(data), encoding="utf8")
            check_binding(path, mismatch)
            # A moved build has no trusted checkout prefix. Neither of two
            # matching suffixes may be selected by order or by the manifest.
            row[0] = str(tmp / "relocated" / alias.relative_to(project))
            trace.write_text(json.dumps(data), encoding="utf8")
            check_binding(path, mismatch)
            # Keep every real input and output hash, changing only provenance.
            trace.write_text(json.dumps(dict(json.loads(original), synthetic=True)), encoding="utf8")
            check_binding(path, b"synthetic build trace")
            data = json.loads(original)
            data["outputs"]["m"] = not data["outputs"]["m"]
            trace.write_text(json.dumps(data), encoding="utf8")
            check_binding(path, b"module kind differs from compiled data")
        finally:
            trace.write_bytes(original)

    receipt = json.loads(run(cli, "--db", db, "ingest", project))
    root = receipt["root"]
    target = dict(root=root, path=path, name="Example.pending")

    def rpc(method, fail=False, **params):
        r = json.loads(run(cli, "--db", db, "call", method, json.dumps(params)))
        if fail:
            assert "error" in r, str(r)[:500]
            return
        assert "result" in r, str(r)[:500]
        return r["result"]

    inventory = rpc("ingest.verify", root=str(project), inventory=True)
    fixture, = [e for e in inventory["entries"] if e["path"] == path]
    assert fixture["writer"] == "elaborator:lean-compiler-syntax", fixture
    assert any(o["id"].startswith("lean.diagnostics:") for step in fixture["steps"]
               for o in step["outputs"]), fixture
    report = rpc("lean.blockers", **target)
    assert report["total"] == 1 and report["blockers"][0]["kernelLiteral"], report
    rank, = report["ranking"]
    assert rank["direct"] == 1 and rank["downstreamBlocked"] >= 1, rank
    assert rank["dependentProofs"] >= 1, rank
    all_rows = rpc("lean.blockers", root=root, limit=500)
    assert any(r["stage"] == "command" for r in all_rows["blockers"]), all_rows
    assert any(r["name"] == "Example.applyOne" for r in all_rows["blockers"])
    assert not any(r["name"] == "Example.inc" for r in all_rows["blockers"])
    only = rpc("lean.blockers", root=root, proposalsOnly=True, limit=1)
    assert only["total"] >= 1 and len(only["blockers"]) == 1
    assert rpc("lean.blockers", root=root, limit=0)["blockers"] == []
    assert not rpc("lean.compareCoverage", before=root, after=root)["gained"]
    rpc("lean.compareCoverage", before=root, after=root + "bad", fail=True)
    rpc("lean.sourceDeclarations", **target, arguments=[], fail=True)
    proposal = rpc("lean.proposeEdit", **target)
    assert proposal["strategy"] == "kernelLiteral" and proposal["replacement"] == "4", proposal
    assert proposal["verified"] is False and proposal["sourceSha256"] == hashlib.sha256(source).hexdigest()
    assert proposal["impact"]["scope"] == "indexedIngestRoot"
    assert {"module": "Fixture", "name": "Example.sanity"} in proposal["impact"]["affectedProofs"]
    a, b = proposal["startByte"], proposal["endByte"]
    assert source[a:b].decode() == proposal["original"]
    expected = source[:a] + b"4" + source[b:]
    assert proposal["candidateSha256"] == hashlib.sha256(expected).hexdigest()
    assert rpc("lean.proposeEdit", root=root, path=path, name="Example.answer")["replacement"] == "42"
    inc = dict(root=root, path=path, name="Example.inc")
    assert rpc("lean.proposeEdit", **inc)["strategy"] == "checkedType"
    assert rpc("lean.proposeEdit", **inc, replacement="x + 2")["strategy"] == "explicit"
    rpc("lean.proposeEdit", **target, sourceSha256="00" * 32, fail=True)
    rpc("lean.proposeEdit", **inc, replacement="0\n#eval 1", fail=True)
    rpc("lean.proposeEdit", **inc, replacement="notBound", fail=True)
    rpc("lean.proposeEdit", root=root, path=path, name="Example.flag", replacement="false", fail=True)

    preview = tmp / "proposal.json"
    out = tmp / "new"
    command = [sys.executable, ROOT / "scripts/verify-lean-proposal.py", "--repo", project,
               "--noema", cli, "--db", db, "--proposal", preview, "--root-module", "Fixture",
               "--allow-build", "--out", out]
    preview.write_text(json.dumps(dict(proposal, startByte=a + 1)), encoding="utf8")
    assert not json.loads(run(*command, rc=1))["ok"] and not out.exists()
    omitted = dict(proposal, impact=dict(proposal["impact"], affectedProofs=[]))
    preview.write_text(json.dumps(omitted), encoding="utf8")
    assert "trusted proposal replay differs" in json.loads(run(*command, rc=1))["error"] and not out.exists()
    preview.write_text(json.dumps(proposal), encoding="utf8")
    result = json.loads(run(*command))
    assert result["targetGained"] and result["behavior"] == "matchingClosedResult", result
    assert not result["accepted"] and not result["regression"]
    assert (out / path).read_bytes() == expected and (project / path).read_bytes() == source
    assert run(*git, "rev-parse", "HEAD") == initial
    assert not rpc("lean.sourceDeclarations", **target)["checkedDefinitions"]
    changed = rpc("lean.proposeEdit", root=root, path=path, name="Example.answer", replacement="43")
    preview.write_text(json.dumps(changed), encoding="utf8")
    rejected = json.loads(run(*command[:-2], "--allow-no-gain", rc=1))
    assert rejected["behavior"] == "changedClosedResult" and not rejected["ok"], rejected
    assert not rejected["accepted"] and (project / path).read_bytes() == source
    # Alter a stored diagnostic without changing its key. No stale proposal,
    # rank or coverage comparison should survive.
    rows = rpc("object.list", prefix="lean.diagnostics:")["objects"]
    key = next(r["id"] for r in rows if b"Example.pending" in bytes.fromhex(
        rpc("object.get", id=r["id"])["object"]["value"]["hex"]))
    obj = rpc("object.get", id=key)["object"]
    payload = bytes.fromhex(obj["value"]["hex"])
    obj["value"]["hex"] = payload.replace(b"Example.pending", b"Example.changed", 1).hex()
    assert rpc("txn.commit", authorizedChanges=[key], ops=[{"put": [key, obj]}])["committed"]
    rpc("ingest.verify", root=str(project), inventory=True, fail=True)
    rpc("lean.proposeEdit", **target, fail=True)
    rpc("lean.blockers", root=root, fail=True)
    rpc("lean.compareCoverage", before=root, after=root, fail=True)
    print("PASS: refusal impact, source-bound synthesis, independent candidate rebuild and tamper rejection")
    print("Gained", [row["name"] for row in result["coverage"]["gained"]])


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        check(Path(folder))
