"""Check native gate readback and Lean toolchain selection in an isolated Git tree."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile


def check(root):
    repo = Path(__file__).resolve().parents[1]
    cli = [repo / ".lake/build/bin" / ("noema.exe" if os.name == "nt" else "noema"),
           "--db", root / "native.db"]
    project = root / "project"
    project.mkdir()
    git = ["git", "-c", "user.name=Testing", "-c", "user.email=test@example.invalid",
           "-c", "commit.gpgsign=false", "-c", "core.autocrlf=false"]

    def run(*args, rc=0):
        result = subprocess.run(args, cwd=project, capture_output=True)
        if result.returncode != rc:
            raise RuntimeError((args, result.returncode, result.stdout[-1200:], result.stderr[-1200:]))
        return result.stdout

    run(*git, "init", "-q")
    pin = (repo / "lean-toolchain").read_bytes().strip()
    (project / "lean-toolchain").write_bytes(pin + b"\r\n")
    (project / "nested").mkdir()
    (project / "nested/lean-toolchain").write_bytes(b"leanprover/lean4:v0.0.0\n")
    (project / "unknown").mkdir()
    (project / "unknown/lean-toolchain").write_bytes(b"untrusted/example:nightly\n")
    base = "def cmd:toggle :: arrow(int, [], int).\ncmd:toggle(N) := N.\n"
    gate = "note cmd:toggle :: gate([TEST-CHK-123]).\n"
    decided = ("contract AC-CHK-123.1 :: holds(lit(bool(false))).\n"
               "evidence(TEST-CHK-123, AC-CHK-123.1, decide(1000)).\n"
               "note TEST-CHK-123 :: verifies([AC-CHK-123.1]).\n")
    files = {
        "absent": base + gate,
        "refuted": base + decided + gate,
        "proven": base + decided.replace("false", "true") + gate,
        "blocked": ("def origin :: arrow(str, [], str).\norigin(_) := hole(str, \"required\").\n"
                    "def exposed :: arrow(str, [], str).\nexposed(S) := app(ref(origin), S).\n"),
        "external": ("def start :: arrow(unit, [], adt(example.State, [])).\n"
                     "start(_) := ref(example.init).\n"),
        "unknown-type": ("def unpack :: arrow(adt(type:Box, []), [], int).\n"
                         "unpack(Mk(N)) := N.\n"),
        "broken": "def broken :: arrow(unit, [], bool).\nbroken(_) := lit(int(3)).\n",
    }
    for name, source in files.items():
        (project / (name + ".nl")).write_bytes(source.encode())
    (project / "library.noema").write_bytes(
        b"module math.\r\ndef $same :: arrow(int, [], int).\r\n$same(X) := X.\r\n")
    run(*git, "add", ".")
    run(*git, "commit", "-qm", "Native inputs")
    run(*cli, "ingest", project)
    report = json.loads(run(*cli, "ingest", project, "--verify", "--depth", "meaning",
                            "--json", rc=1))["result"]
    assert not report["problems"], report
    levels = {row["path"]: row["level"] for row in report["belowDepth"]}
    assert "lean-toolchain" not in levels and "blocked.nl" not in levels, levels
    assert "library.noema" not in levels, levels
    assert levels["nested/lean-toolchain"] == "semantics", levels
    assert levels["unknown/lean-toolchain"] == "bytes", levels
    assert levels["broken.nl"] == "syntax", levels
    for name in ["refuted", "proven", "absent", "external", "unknown-type"]:
        assert levels[name + ".nl"] == "semantics", levels

    def facts(name, kind):
        sha = hashlib.sha256(files[name].encode()).hexdigest()
        result = json.loads(run(*cli, "call", "nl.analysis", json.dumps({"sha256": sha})))["result"]
        assert result["complete"] == (name == "blocked"), result
        return [row for row in result["facts"] if row["kind"] == kind]

    assert any("has no `verifies` note" in row["diagnostic"] for row in facts("absent", "Problem"))
    for name, expected in [("refuted", "disproven"), ("proven", "proven")]:
        decision, = facts(name, "Decision")
        gate_row, = facts(name, "Gate")
        assert decision["status"] == expected and decision["claim"] == gate_row["claim"], decision
    assert any(row["root"] == "exposed" and row["definition"] == "origin"
               and row["reason"] == "hole:required" for row in facts("blocked", "ReachableHole"))
    assert {"example.State", "example.init"} <= {row["id"] for row in facts("external", "External")}
    assert facts("unknown-type", "Signature")[0]["definition"] == "unpack"

    def rpc(method, **params):
        return json.loads(run(*cli, "call", method, json.dumps(params)))

    sha = hashlib.sha256(files["blocked"].encode()).hexdigest()
    key = "nl.analysis:" + sha
    record = rpc("object.get", id=key)["result"]["object"]
    contents = bytes.fromhex(record["value"]["hex"])
    assert b"hole:required" in contents
    record["value"]["hex"] = contents.replace(b"hole:required", b"hole:modified", 1).hex()
    assert rpc("txn.commit", authorizedChanges=[key], ops=[{"put": [key, record]}])["result"]["committed"]
    assert "error" in rpc("nl.analysis", sha256=sha)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        check(Path(tmp))
    print("PASS: native gate diagnostics, open dependencies, emission refusal and Lean selections")
