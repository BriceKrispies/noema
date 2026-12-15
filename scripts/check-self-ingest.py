"""Exercise the Lean index and the Lean header, Noema clause and TSV writers.

Run from the project root after building Noema, noemaingest, noemadist, noemalang
and NoemaAuditFixture. Uses private stores and does not modify the checkout.
"""

import copy
import hashlib
import io
import json
import os
from pathlib import Path
import subprocess
import tempfile
import zipfile


def call(*args):
    return subprocess.run(["lake", "--no-build", "env", *args], check=True, stdout=subprocess.PIPE).stdout


def check_source_files(tmp, dist, lang):
    tree = tmp / "fixture"
    tree.mkdir()
    name = "examples/noema-lang/eidovra-slice/negative/dangling-id.nl"
    program = subprocess.check_output(["git", "show", "HEAD:" + name])
    table = b"\xef\xbb\xbfkey\tvalue\r\nx\t\ny\tz"
    (tree / "negative.nl").write_bytes(program)
    (tree / "mixed.tsv").write_bytes(table)
    git = ["git", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
           "-c", "commit.gpgsign=false", "-c", "core.autocrlf=false"]
    for args in [["init", "-q"], ["add", "."], ["commit", "-qm", "Source fixture"]]:
        subprocess.run(git + args, cwd=tree, check=True)
    store = tmp / "source.db"
    base = [dist, "--db", store]
    call(*base, "ingest", tree)
    verified = json.loads(call(*base, "ingest", tree, "--verify", "--depth", "syntax"))
    if not verified["ok"] or verified["exactWrites"] != 2:
        raise ValueError(f"missing syntax or exact writer: {verified}")
    dest = tmp / "checkout"
    call(*base, "checkout", verified["commit"], dest, "--writers-only")
    if (dest / "negative.nl").read_bytes() != program or (dest / "mixed.tsv").read_bytes() != table:
        raise ValueError("writers changed fixture bytes")

    # Re-running the syntax reader must preserve findings recorded by another plugin.
    revision = verified["commit"]
    status = json.loads(call(*base, "call", "ingest.status", json.dumps({"commit": revision})))["result"]
    entries = status["entries"]
    entry = next(e for e in entries if e["path"] == "mixed.tsv")
    entry.update(level="semantics", reason="fixture schema checked")
    census_id = f"census:{tree.name}:{revision}"
    replacement = {"repo": tree.name, "commit": revision, "entries": entries}
    update = {"ops": [{"put": [census_id, {"census": replacement}]}], "authorizedChanges": [census_id]}
    if not json.loads(call(*base, "call", "txn.commit", json.dumps(update)))["result"]["committed"]:
        raise ValueError("could not seed the existing semantic census entry")
    call(*base, "ingest", tree)
    reread = json.loads(call(*base, "call", "ingest.status", json.dumps({"commit": revision})))["result"]
    if entry not in reread["entries"]:
        raise ValueError("re-ingestion overwrote the existing semantic census entry")

    seed = {"ops": [
        {"put": ["eid.spec.root", {"defn": {"params": 0, "ty": "unit", "body": {"lit": {"unit": None}}}}]},
        {"put": ["eid.spec.cmd.sprite.create", {"note": {"target": "eid.spec.root", "text": "sprite.create"}}]},
    ]}
    receipt = json.loads(call(*base, "call", "txn.commit", json.dumps(seed)))
    if not receipt["result"]["committed"]:
        raise ValueError("could not seed the required command")
    failure = subprocess.run(["lake", "--no-build", "env", lang, "commit", "--db", store, "--in", dest / "negative.nl"],
                             capture_output=True)
    diagnostic = failure.stdout + failure.stderr
    if failure.returncode != 1 or b"REQ-ASE-99999" not in diagnostic or b"lang.dangling_id" not in diagnostic:
        raise ValueError(f"unexpected diagnostic for reconstructed program: {diagnostic!r}")

    # Ingest the versioned fixture under its repository path, with the checker's
    # source dependencies present even though they are outside the selected subtree.
    bad_lean = "NoemaAuditFixture/Bad.lean"
    archive = subprocess.check_output(["git", "archive", "--format=zip", "HEAD", "Noema",
                                       "NoemaShell/Audit.lean", "lean-toolchain", name, bad_lean])
    with zipfile.ZipFile(io.BytesIO(archive)) as tracked:
        tracked.extractall(tree)
    def ingest_revision(subtree=Path(name).parent.as_posix()):
        subprocess.run(git + ["add", "."], cwd=tree, check=True)
        subprocess.run(git + ["commit", "-qm", "Update fixture inputs"], cwd=tree, check=True)
        args = [*base, "ingest", tree, "--path", subtree]
        call(*args)
        p = subprocess.run([*args, "--verify", "--depth", "meaning", "--json"], capture_output=True)
        return p.returncode, json.loads(p.stdout)["result"]
    rc, report = ingest_revision()
    if rc or report["levels"]["meaning"] != 1 or report["exactWrites"] != 1:
        raise ValueError(report)
    checked = tmp / "checked-negative"
    call(*base, "checkout", report["commit"], checked, "--writers-only")
    if (checked / Path(name).name).read_bytes() != program:
        raise ValueError("diagnostic writer changed the fixture")
    # A pre-upgrade database can hold the same source checked by an older compiler.
    def rpc(method, params):
        return json.loads(call(*base, "call", method, json.dumps(params)))["result"]

    legacy = "nl.source.diagnostic:" + hashlib.sha256(program).hexdigest()
    row, = rpc("object.list", {"prefix": legacy})["objects"]
    current = row["id"]
    checker_sha = current.removeprefix(legacy + ":")
    if len(checker_sha) != 64 or len(bytes.fromhex(checker_sha)) != 32:
        raise ValueError("expected a checker-specific diagnostic")
    current_object = rpc("object.get", {"id": current})["object"]
    old = copy.deepcopy(current_object)
    payload = bytes.fromhex(old["value"]["hex"])
    if payload.count(checker_sha.encode()) != 1:
        raise ValueError("expected a single checker identity")
    old["value"]["hex"] = payload.replace(checker_sha.encode(), b"0" * 64).hex()
    if not rpc("txn.commit", {"authorizedChanges": [current], "ops": [
            {"put": [legacy, old]}, {"remove": current}]})["committed"]:
        raise ValueError("could not populate the legacy diagnostic")
    call(*base, "ingest", tree, "--path", Path(name).parent.as_posix())
    if (rpc("object.get", {"id": legacy})["object"] != old or
            rpc("object.get", {"id": current})["object"] != current_object):
        raise ValueError("re-ingestion did not preserve both checker results")
    fixture = tree / name
    fixture.write_bytes(program.replace(b"REQ-ASE-99999", b"REQ-ASE-99998"))
    rc, report = ingest_revision()
    if rc != 1 or "fixture changed" not in report["belowDepth"][0]["reason"]:
        raise ValueError(report)
    fixture.write_bytes(program)
    checker = tree / "Noema/Lang/File.lean"
    checker.write_bytes(checker.read_bytes() + b"\n")
    rc, report = ingest_revision()
    if rc != 1 or "Noema/Lang/File.lean" not in report["belowDepth"][0]["reason"]:
        raise ValueError(report)
    checker.write_bytes(subprocess.check_output(["git", "show", "HEAD:Noema/Lang/File.lean"]))
    rc, report = ingest_revision("NoemaAuditFixture")
    if rc or report["levels"]["meaning"] != 1 or report["exactWrites"] != 1:
        raise ValueError(report)
    printed = tmp / "checked-audit"
    call(*base, "checkout", report["commit"], printed, "--writers-only")
    bad_source = tree / bad_lean
    if (printed / "Bad.lean").read_bytes() != bad_source.read_bytes():
        raise ValueError("audit fixture writer differs from Git")
    bad_source.write_bytes(bad_source.read_bytes().replace(b"1 = 2 := sorry", b"1 = 1 := rfl"))
    rc, report = ingest_revision("NoemaAuditFixture")
    if rc != 1 or "fixture changed" not in report["belowDepth"][0]["reason"]:
        raise ValueError(report)

    folder = "manifest/capabilities.d"
    document = tree / folder / "fixture.json"
    document.parent.mkdir(parents=True)
    original = b'{\r\n "items" : [ true, null, -1.20e+2, "before" ], "\\u0061":"\\u0062" }\n'
    document.write_bytes(original)
    rc, report = ingest_revision(folder)
    if rc != 1 or report["levels"]["syntax"] != 1 or report["exactWrites"] != 1:
        raise ValueError(report)
    rendered = tmp / "original-json"
    call(*base, "checkout", report["commit"], rendered, "--writers-only")
    if (rendered / document.name).read_bytes() != original:
        raise ValueError("JSON writer changed spelling or layout")
    key = "data.json.source:" + hashlib.sha256(original).hexdigest()
    obj = json.loads(call(*base, "call", "object.get", json.dumps({"id": key})))["result"]["object"]
    encoded = bytes.fromhex(obj["value"]["hex"])
    if encoded.count(b"before") != 1:
        raise ValueError("JSON string must have one editable value in the store")
    obj["value"]["hex"] = encoded.replace(b"before", b"edited").hex()
    change = {"ops": [{"put": [key, obj]}], "authorizedChanges": [key]}
    if not json.loads(call(*base, "call", "txn.commit", json.dumps(change)))["result"]["committed"]:
        raise ValueError("edit to the stored JSON value failed")
    checked = subprocess.run([*base, "ingest", tree, "--path", folder, "--verify", "--depth", "syntax", "--json"],
                             capture_output=True)
    problems = json.loads(checked.stdout)["result"]["problems"]
    if checked.returncode != 1 or not any("writer output differs" in p for p in problems):
        raise ValueError("Git verification missed an edit to the stored JSON value")


def main():
    suffix = ".exe" if os.name == "nt" else ""
    bin_dir = Path(".lake/build/bin").resolve()
    ingest = bin_dir / ("noema-ingest" + suffix)
    dist = bin_dir / ("noema-dist" + suffix)
    module = "NoemaAuditFixture.Bad"
    axiom = "Noema.AuditFixture.customAxiom"
    theorem = "Noema.AuditFixture.usesCustomAxiom"
    arguments = ["--module", module, "--const", axiom]
    actual = call(ingest, "--export-elab", *arguments)
    reference = call("leanexport", "--export-unsafe", "--export-mdata", module, "--", axiom)
    if actual != reference:
        raise ValueError("standalone kernel export differs from leanexport")

    with tempfile.TemporaryDirectory() as tmp:
        db = Path(tmp) / "index.db"

        def query(method, **params):
            return json.loads(call(dist, "--db", db, "call", method, json.dumps(params)))["result"]

        receipt = query("lean.ingestModule", module=module)
        rows = query("lean.declarations", module=module)
        if not receipt["commit"]["committed"] or len(rows) != receipt["declarations"]:
            raise ValueError("stored declaration count differs from the module")
        uses = query("lean.declarations", module=module, uses=axiom)
        if theorem not in {row["name"] for row in uses} or theorem not in query("lean.affectedTheorems", name=axiom):
            raise ValueError("missing dependency on the fixture axiom")
        if not any(row["kind"] == "theorem" and row["range"] and "sorryAx" in row["uses"] for row in rows):
            raise ValueError("missing source range or sorryAx dependency")
        records = query("lean.kernelRecords", module=module)
        if not records or "meta" not in records[0]:
            raise ValueError("stored kernel export is missing its compiler metadata")
        print(f"{len(rows)} declarations and {len(records)} kernel records")
        blob = subprocess.check_output(["git", "show", "HEAD:Noema.lean"])
        digest = hashlib.sha256(blob).hexdigest()
        receipt = query("lean.ingestModule", module="Noema", sourceSha256=digest)
        if not receipt["exactHeader"]:
            raise ValueError("the import-only root module has no exact writer")
        if query("lean.writeHeader", module="Noema")["source"].encode("utf-8") != blob:
            raise ValueError("root module reconstructed from compiler imports differs from the Git blob")
        requests = [{"jsonrpc": "2.0", "id": i, "method": "lean.ingestModule", "params": {"module": name}}
                    for i, name in enumerate(["Noema", "NoemaShell"], 1)]
        stream = "".join(json.dumps(r) + "\n" for r in requests).encode("utf-8")
        process = subprocess.run(["lake", "--no-build", "env", dist, "--db", db, "rpc"],
                                 input=stream, stdout=subprocess.PIPE, check=True)
        replies = [json.loads(line) for line in process.stdout.splitlines()]
        if [r.get("result", {}).get("module") for r in replies] != ["Noema", "NoemaShell"]:
            raise ValueError("consecutive compiler imports did not both return on the same RPC connection")
        check_source_files(Path(tmp), dist, bin_dir / ("noema-lang" + suffix))

    result = json.loads(call(ingest, "--module", "Noema.Wasm.GenBase", "--const",
                             "Noema.Wasm.Gen.importName", "--no-objects"))
    if not result["ok"] or result["summary"]["agree"] != 1:
        raise ValueError("the lowered importName function disagrees with Lean")


if __name__ == "__main__":
    main()
