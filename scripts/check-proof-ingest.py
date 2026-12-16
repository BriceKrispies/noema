"""Regression for the general Lean proof catalog, run after building noemacli.

Only the explicit fixture build compiles source. Repository ingestion consumes
its installed catalog and must discard stale evidence in a populated store.
"""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


def check(tmp):
    project = tmp / "example"
    package = project / "Fixture"
    package.mkdir(parents=True)
    binaries = tmp / "bin"
    binaries.mkdir()
    root = Path(__file__).resolve().parents[1]
    system = Path(subprocess.check_output(["lean", "--print-prefix"], text=True).strip())
    exe = ".exe" if os.name == "nt" else ""
    env = dict(os.environ, LEAN_SYSROOT=str(system))
    env.pop("LEAN_PATH", None)
    env["PATH"] = str(system / "bin") + os.pathsep + env["PATH"]
    for name in ["noema", "noema-lean-index"]:
        shutil.copy2(root / ".lake/build/bin" / (name + exe), binaries)

    def run(*args, rc=0):
        result = subprocess.run(args, cwd=project, env=env, capture_output=True)
        if result.returncode != rc:
            raise RuntimeError((args, result.returncode, result.stderr[-1000:], result.stdout[-1000:]))
        return result.stdout

    git = ["git", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
           "-c", "commit.gpgsign=false", "-c", "core.autocrlf=false"]
    run(*git, "init", "-q")
    shutil.copy2(root / "lean-toolchain", project)
    (project / "lakefile.lean").write_text("import Lake\nopen Lake DSL\npackage fixture\n"
                                           "input_file evidenceText where\n  path := \"message.txt\"\n"
                                           "lean_lib Embedded where\n  needs := #[evidenceText]\n"
                                           "lean_lib Fixture\n", encoding="utf-8")
    (project / "Embedded.lean").write_bytes(b'def embeddedText : String := include_str "message.txt"\n')
    (project / "message.txt").write_bytes(b"original\n")
    fixture = {
        "WithEmbedded": 'import Embedded\ntheorem embedded_matches : embeddedText = "original\\n" := rfl\n',
        "Seed": "namespace Fixture\ndef n : Nat := 3\ndef flip (b : Bool) : Bool := !b\nend Fixture\n",
        "Evidence": "import Fixture.Seed\nnamespace Fixture\n"
                    "theorem equal : n = 3 := rfl\nend Fixture\n",
        "Header": "import Fixture.Evidence\n",
        "Untrusted": "axiom untrusted : False\n",
        "Dependent": "import Fixture.Untrusted\ntheorem wrong : False := untrusted\n",
        "Diagnostic": "#check Nat\n",
        "Mixed": "theorem other : True := True.intro\n#check Nat\n",
        "Checked": "def negateIt (b : Bool) := !b\n"
                   "theorem negate_true : negateIt true = false := rfl\n",
        "Partial": "def passThrough (a : List Nat) := a\n"
                   "theorem pass_nil : passThrough [] = [] := rfl\n",
        "Assumed": "axiom unknownFact : False\n"
                   "theorem cannotTrust : False := unknownFact\n"
                   "theorem independent : True := True.intro\n",
        "Annotated": "@[inline] def flag : Bool := true\n",
        "Conditional": "def bump (n : Nat) : Nat := n + 1\n"
                       "theorem bump_zero : bump 0 = 1 := rfl\n",
        "Record": "structure Packet where\n  name : String\n  pairs : List (String × List String)\n",
        "Payload": 'import Fixture.Record\n'
                   'def nested : Packet := {name := "demo", pairs := [("x", ["one","two"])]}\n'
                   'theorem payload_name : nested.name = "demo" := rfl\n',
        "Payloads": "import Fixture.Payload\ndef many : List Packet := [nested, nested]\n",
        "Classify": "def classify (p : Option Bool) : Bool := match p with\n"
                    "  | none => true\n  | some _ => false\n",
        "Split": "import Fixture.Classify\n"
                 "theorem classify_cases (p : Option Bool) : classify p = true ∨ classify p = false := by\n"
                 "  unfold classify\n  split <;> decide\n",
        "Private": "private def hidden (a : List Nat) := a\n"
                   "theorem hidden_nil : hidden [] = [] := rfl\n",
    }
    for mod, text in fixture.items():
        (package / (mod + ".lean")).write_bytes(text.encode())
    (project / "Fixture.lean").write_bytes(
        "".join(f"import Fixture.{mod}\n" for mod in fixture).encode())
    # The same qualified name in two independent programs. Only the left
    # binding calls Seed.n. A name-only graph reports both theorems or fails.
    extra = []
    for side, body in [("Left", "Fixture.n"), ("Right", "4")]:
        (package / (side + ".lean")).write_text(
            "import Fixture.Seed\ndef shared : Nat := " + body + "\n", encoding="utf-8")
        (package / (side + "User.lean")).write_text(
            f"import Fixture.{side}\ntheorem {side}Law : shared = shared := rfl\n", encoding="utf-8")
        extra.append(f"Fixture.{side}User")
    run("lake", "build", "Fixture", *extra)
    run(binaries / ("noema-lean-index" + exe), "--build-catalog", binaries / "lean.catalog",
        project, project / ".lake/build/lib/lean", system, "Fixture", "--modules", *extra)
    # Git's physical encoding may differ from the source used in the build.
    header = package / "Header.lean"
    header.write_bytes(header.read_bytes().replace(b"\n", b"\r\n"))
    run(*git, "add", "Fixture", "Fixture.lean", "lean-toolchain", "lakefile.lean",
        "Embedded.lean", "message.txt")
    run(*git, "commit", "-qm", "Fixture")
    cli = [binaries / ("noema" + exe), "--db", tmp / "proofs.db"]

    def ingest():
        receipt = json.loads(run(*cli, "ingest", project))
        report = json.loads(run(*cli, "ingest", project, "--verify", "--depth", "meaning",
                                "--json", rc=1))["result"]
        assert not report["problems"], report
        levels = {r["path"]: r["level"] for r in report["belowDepth"]}
        return receipt["root"], levels

    initial, levels = ingest()
    assert levels["Embedded.lean"] == "semantics", levels
    for name in ["Evidence", "Header", "WithEmbedded", "Seed", "Checked", "Conditional",
                 "Payload", "Payloads", "Split"]:
        assert f"Fixture/{name}.lean" not in levels, levels
    for name in ["Untrusted", "Dependent", "Diagnostic", "Mixed", "Partial", "Assumed", "Annotated",
                 "Private", "Classify"]:
        assert levels[f"Fixture/{name}.lean"] == "semantics", levels

    def query(snapshot):
        params = dict(root=snapshot, path="Fixture/Evidence.lean", name="Fixture.equal",
                      module="Fixture.Evidence", termsFrom=0)
        return json.loads(run(*cli, "call", "lean.sourceDeclarations", json.dumps(params)))

    proof, = query(initial)["result"]["proofs"]
    assert proof["checked"] == 1 and proof["matches"][0]["axioms"] == [], proof
    assert proof["imports"][-1]["module"] == "Fixture.Seed"
    assert proof["matches"][0]["type"]
    assert 0 < len(proof["terms"]) <= 64 and proof["termCount"] >= len(proof["terms"])
    assert any("thm" in row and "value" in row["thm"] for row in proof["terms"]), proof
    params = dict(root=initial, path="Fixture/Seed.lean")
    checked = json.loads(run(*cli, "call", "lean.sourceDeclarations", json.dumps(params)))["result"]
    tables = {row["name"]: row["calls"] for row in checked["checkedDefinitions"]}
    assert tables["Fixture.n"] == [{"args": [], "result": {"int": 3}}], tables
    assert tables["Fixture.flip"] == [
        {"args": [{"bool": b}], "result": {"bool": not b}} for b in (False, True)
    ], tables

    def evidence(module):
        params = dict(root=initial, path=f"Fixture/{module}.lean", module=f"Fixture.{module}", termsFrom=0)
        return json.loads(run(*cli, "call", "lean.sourceDeclarations", json.dumps(params)))["result"]

    complete = evidence("Checked")
    mixed, = complete["kernelBodies"]
    assert mixed["checked"] == mixed["checkedBodies"] == mixed["agreements"] == 1, mixed
    assert mixed["commandsCovered"] and mixed["definitions"][0]["executableAgreement"], mixed
    assert mixed["matches"][0]["name"] == "negate_true", mixed
    assert any("value" in row.get("def", {}) for row in mixed["terms"]), mixed
    partial, = evidence("Partial")["kernelBodies"]
    assert partial["checked"] == 1 and partial["agreements"] == 0, partial
    assert not partial["definitions"][0]["executableAgreement"], partial
    assert not evidence("Mixed")["proofs"][0]["commandsCovered"]
    independent, = evidence("Assumed")["proofs"]
    assert [item["name"] for item in independent["matches"]] == ["independent"], independent
    symbolic, = evidence("Conditional")["checkedDefinitions"]
    assert symbolic["agreement"] == "kernelDefEq" and symbolic["domains"] == ["Nat"], symbolic
    assert symbolic["calls"] == [], symbolic
    payload, = evidence("Payload")["checkedDefinitions"]
    assert payload["agreement"] == "closedKernelDefEq" and payload["name"] == "nested", payload
    call, = payload["calls"]
    assert call["args"] == []
    packet = call["result"]["con"]
    assert packet["ctor"] == 0 and packet["args"][0] == {"str": "demo"}, packet
    pair = packet["args"][1]["con"]["args"][0]["con"]["args"]
    assert pair[0] == {"str": "x"} and pair[1]["con"]["args"][0] == {"str": "one"}, pair
    assert pair[1]["con"]["args"][1]["con"]["args"][0] == {"str": "two"}, pair
    many, = evidence("Payloads")["checkedDefinitions"]
    first, rest = many["calls"][0]["result"]["con"]["args"]
    assert first == rest["con"]["args"][0] and rest["con"]["args"][1]["con"]["args"] == [], many
    split, = evidence("Split")["proofs"]
    assert split["commandsCovered"] and split["proofAuxiliaries"] == split["checkedBodies"] > 0, split
    assert all(d["proofAuxiliary"] and not d["executableAgreement"] for d in split["definitions"]), split
    private, = evidence("Private")["proofs"]
    assert private["proofAuxiliaries"] == private["agreements"] == 0, private

    def impact(symbol, **kwargs):
        params = dict(root=initial, impact=symbol, **kwargs)
        return json.loads(run(*cli, "call", "lean.sourceDeclarations", json.dumps(params)))

    reached = impact("Fixture.n")["result"]["affectedProofs"]
    assert {"module": "Fixture.LeftUser", "name": "LeftLaw"} in reached, reached
    assert not any(row["name"] == "RightLaw" for row in reached), reached
    assert "error" in impact("shared")
    assert "error" in impact("Fixture.n", module="Fixture.Right")
    selected = impact("shared", module="Fixture.Right")["result"]
    assert selected["affectedTheorems"] == ["RightLaw"]
    assert not selected["proofs"]
    assert all(row["module"] == "Fixture.Right" for row in selected["checkedDefinitions"])
    # The Lean sources are unchanged. A binary input must preserve even CRLF.
    (project / "message.txt").write_bytes(b"original\r\n")
    run(*git, "commit", "-qam", "Change embedded bytes")
    _, levels = ingest()
    assert levels["Embedded.lean"] == levels["Fixture/WithEmbedded.lean"] == "syntax", levels
    assert "Fixture/Evidence.lean" not in levels, levels
    (package / "Seed.lean").write_bytes(fixture["Seed"].replace(":= 3", ":= 4").encode())
    run(*git, "commit", "-qam", "Change imported assumption")
    changed, levels = ingest()
    for name in ["Evidence", "Header"]:
        assert levels[f"Fixture/{name}.lean"] == "syntax", levels
    assert "error" in query(changed)
    assert query(initial)["result"]["proofs"] == [proof]

    # A damaged term record must not become evidence just because the old
    # snapshot still carries a correct syntax model and source fingerprint.
    def rpc(method, **params):
        return json.loads(run(*cli, "call", method, json.dumps(params)))["result"]

    for item in rpc("object.list", prefix="lean.proof.checked:")["objects"]:
        key = item["id"]
        obj = rpc("object.get", id=key)["object"]
        payload = bytes.fromhex(obj["value"]["hex"])
        if b'"thm"' not in payload or b"Fixture.Evidence" not in payload:
            continue
        obj["value"]["hex"] = payload.replace(b'"thm"', b'"bad"', 1).hex()
        assert rpc("txn.commit", authorizedChanges=[key], ops=[{"put": [key, obj]}])["committed"]
        assert "error" in query(initial)
        break
    else:
        raise AssertionError("no stored theorem record")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        check(Path(folder))
    print("PASS: proof replay, assumption and command refusals, CRLF and transitive invalidation")
