"""Exercise the whole proposal loop on a disposable trusted Lean package (WG-7117)."""
from contextlib import contextmanager
import hashlib
import json
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
import tempfile
from types import SimpleNamespace

from inventory_receipts import _data_parts
from inventory_store import Reader, fields_of, nat, string


ROOT = Path(__file__).resolve().parents[1]
BIN = ROOT / ".lake/build/bin"
EXE = ".exe" if os.name == "nt" else ""


def step_outputs(obj):
    reader = Reader(bytes.fromhex(obj["value"]["hex"]))
    outputs = fields_of(reader.node_value(), "ingest.Step")[6]
    reader.end()
    return [tuple(fields_of(row, "ingest.Out")) for row in outputs]


def change_outputs(obj, outputs):
    # Keep the actual compiler step identity and read trace. Only replace
    # its balanced sequence of output (identity, content digest) pairs.
    value = obj["value"]
    data = bytes.fromhex(value["hex"])
    reader = Reader(data)
    assert reader.number() == 1
    table = [(reader.text(), reader.number(), reader.number()) for _ in range(reader.number())]
    single, join = [nat(14 + table.index(("source.model.Sequence", i, i))) for i in (1, 2)]
    out = nat(14 + table.index(("ingest.Out", 0, 2)))

    def pack(rows):
        if len(rows) == 1:
            key, content = rows[0]
            return single + out + b"\x03" + string(key) + b"\x03" + string(content)
        mid = len(rows) // 2
        return join + pack(rows[:mid]) + pack(rows[mid:])

    original = pack(step_outputs(obj))
    assert outputs and data.count(original) == 1
    changed = {"value": value | {"hex": data.replace(original, pack(outputs)).hex()}}
    assert step_outputs(changed) == outputs
    return changed


def rekey_step(puts, root, sid, *, omit_read=None, mode=None, blob=None):
    """Select a changed compiler step under its correct identity and trace digest."""
    def decode(key, schema):
        reader = Reader(bytes.fromhex(puts[key]["value"]["hex"]))
        node = reader.node_value()
        reader.end()
        assert encode(key, node) == puts[key]
        return node, fields_of(node, schema)

    def encode(key, node):
        return {"value": puts[key]["value"] | {"hex": b"".join(_data_parts(node)).hex()}}

    def step_id(fields):
        identity = hashlib.sha256("\0".join(fields[:5]).encode()).hexdigest()
        trace = "".join(("w" if k else "b") + "\0" + "\0".join(row) + "\n" for _, k, row in fields[5])
        return "ingest.step:" + identity + ":" + hashlib.sha256(trace.encode()).hexdigest()

    step, fields = decode(sid, "ingest.Step")
    assert step_id(fields) == sid
    assert sum(x is not None for x in (omit_read, mode, blob)) == 1
    if omit_read is not None:
        fields[5] = [r for r in fields[5] if r[:2] != ("ingest.Read", 0) or r[2][0] != omit_read]
    elif mode is not None:
        fields[3] = mode
    else:
        fields[4] = blob
    replacement = step_id(fields)
    assert replacement != sid and replacement not in puts
    candidate, fields = decode(root, "ingest.Root")
    steps = fields[5]
    assert steps.count(sid) == 1
    steps[steps.index(sid)] = replacement
    altered = dict(puts)
    del altered[sid]
    altered[replacement] = encode(sid, step)
    altered[root] = encode(root, candidate)
    return altered


def unindex_step(puts, root, sid):
    """Leave a source in the census but remove its compiler step from the active root."""
    value = puts[root]["value"]
    reader = Reader(bytes.fromhex(value["hex"]))
    node = reader.node_value()
    reader.end()
    steps = fields_of(node, "ingest.Root")[5]
    assert steps.count(sid) == 1
    steps.remove(sid)
    altered = {k: v for k, v in puts.items() if k != sid}
    altered[root] = {"value": value | {"hex": b"".join(_data_parts(node)).hex()}}
    return altered


def compiler_closure(read, rev, root, target):
    """Compute the least set of callers from the revision's raw compiler records."""
    def value(key, typ, digest=None):
        obj = read("object.get", dict(rev=rev, id=key))["result"]
        assert digest is None or obj["contentId"] == digest
        reader = Reader(bytes.fromhex(obj["object"]["value"]["hex"]))
        fields = fields_of(reader.node_value(), typ)
        reader.end()
        return fields

    modules, refs, reasons = {}, {}, {}
    for sid in value(root, "ingest.Root")[5]:
        step = value(sid, "ingest.Step")
        if step[0] != "elaborator:lean-compiler-syntax":
            continue
        for out in step[6]:
            key, digest = fields_of(out, "ingest.Out")
            if not key.startswith("lean.resolved:"):
                continue
            path, _, _, graph = value(key, "lean.graph.SourceModule", digest)
            module, imports, declarations = fields_of(graph, "lean.graph.Module")
            assert path == step[2] and module not in modules
            modules[module] = imports, step
            for tag, kind, row in declarations:
                name = (module, row[0])
                assert tag == "lean.graph.Declaration" and name not in refs
                refs[name] = set(row[6])
                reasons[name] = "target" if name == target else "proof" if kind == 2 else "caller"
    assert target in refs
    visible = {m: {m} | (set(imports) & modules.keys()) for m, (imports, _) in modules.items()}
    for _ in modules:
        visible = {m: set().union(*(visible[i] for i in scope)) for m, scope in visible.items()}
    for module, scope in visible.items():
        reads = modules[module][1][5]
        positive = {p for _, kind, (p, mode, blob) in reads if kind == 0 and mode and blob}
        assert {"lean-toolchain", "lakefile.lean"} <= positive
        assert {m for m, (_, step) in modules.items() if step[2] in positive} == scope
        for provider in scope:
            assert ("ingest.Read", 0, modules[provider][1][2:5]) in reads
    reached = {target}
    while True:
        more = {key for key, deps in refs.items()
                if any(owner in visible[key[0]] and name in deps for owner, name in reached)}
        if more <= reached:
            return {key: reasons[key] for key in reached}
        reached.update(more)


def check_invalidation(read, relation, old, new, delta, original, inc):
    # Recompute reverse reachability from each revision's direct edges.
    # Never consult query.rdeps or the invalidator's own affected sets.
    impact = relation["snapshotImpact"]
    assert impact["diff"] == delta and not delta["removed"]
    seeds = set(delta["added"] + delta["changed"])
    for row in relation["identities"]:
        if row["old"] != row["new"]:
            seeds.update((row["old"], row["new"]))
    for rev, key in ((old, "affectedOld"), (new, "affectedNew")):
        records = read("object.list", dict(rev=rev, limit=10000))["result"]
        assert not records["page"]["more"]
        users = {}
        keys = {r["id"] for r in records["objects"]}
        for k in keys:
            direct = read("query.deps", dict(rev=rev, id=k, limit=10000))["result"]
            assert not direct["page"]["more"]
            for dep in direct["deps"]:
                users.setdefault(dep, set()).add(k)
        reached, work = set(seeds), list(seeds)
        while work:
            for k in users.get(work.pop(), ()):
                if k not in reached:
                    reached.add(k)
                    work.append(k)
        assert impact[key] == sorted(keys & reached)

    ledger = relation["invalidation"]
    assert ledger["state"] == "pending"
    fresh = read("lean.sourceDeclarations", inc | {"root": relation["after"], "impact": inc["name"]})["result"]
    for side, rev, report in (("before", old, original), ("after", new, fresh)):
        assert ledger[side] == {k: report[k] for k in ("impactSha256", "unindexedLean", "unindexedImports")}
        assert [r[side] for r in ledger["obligations"]] == report["affectedDeclarations"]
        expected = compiler_closure(read, rev, relation[side], ("Fixture", inc["name"]))
        observed = {(r[side]["module"], r[side]["name"]): r["reason"] for r in ledger["obligations"]}
        assert expected == observed and len(observed) == len(ledger["obligations"])
    rows = {(r["before"]["module"], r["before"]["name"]): r for r in ledger["obligations"]}
    assert len(rows) == len(ledger["obligations"])
    assert rows["Fixture", inc["name"]]["reason"] == "target"
    assert rows["Fixture", inc["name"]]["identity"] == "rekeyed"
    assert rows["Fixture", "Example.twice"]["reason"] == "caller"
    assert rows["Consumer", "callerOfInc"]["reason"] == "caller"
    assert rows["Consumer", "bound"]["reason"] == "proof"
    relay = rows["Relay", "relayBound"]
    assert relay["reason"] == "proof" and relay["identity"] == "retained"
    assert relay["before"]["checkedMember"] == relay["after"]["checkedMember"]
    assert relay["before"]["checkedMember"] and relay["after"]["storedProgram"] is None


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
        b"import Lake\nopen Lake DSL\npackage exampleProject\nlean_lib Fixture\nlean_lib Bridge\n"
        b"lean_lib Relay\nlean_lib Consumer\n")
    source = ("-- λ physical bytes\r\nnamespace Example\r\n"
              "def pending : Nat := Nat.rec (motive := fun _ => Nat) 0 (fun _ n => n + 1) 4\r\n"
              "def caller : Nat := pending + 1\r\n"
              "theorem sanity : pending = 4 := rfl\r\n"
              "def answer : Nat := 40 + 2 -- retain me\r\n"
              "def inc (x : Nat) := x  +   1 -- retain λ too\r\n"
              "def grouped (x : Nat) := (x + 7)\r\n"
              "def twice (x : Nat) := inc (inc x)\r\n"
              "def applyOne (f : Nat → Nat) := f 1\r\n"
              "@[inline] def flag : Bool := true\r\n"
              "end Example\r\n").encode()
    path = "Fixture.lean"
    (project / path).write_bytes(source)
    (project / "Bridge.lean").write_bytes(b"import Fixture\n")
    (project / "Relay.lean").write_bytes(
        b"import Bridge\ntheorem relayBound : Example.inc 0 < 4 := by decide\n")
    consumer = (b"import Fixture\nimport Relay\ndef callerOfInc (x : Nat) := Example.inc x + 1\n"
                b"theorem bound : Example.inc 0 < 3 := by decide\n")
    (project / "Consumer.lean").write_bytes(consumer)
    run(*git, "add", path, "Bridge.lean", "Relay.lean", "Consumer.lean", "lean-toolchain", "lakefile.lean")
    run(*git, "commit", "-qm", "Initial trusted fixture")
    initial = run(*git, "rev-parse", "HEAD")
    run("lake", "build", "Consumer")
    for name in ("noema", "noema-lean-index"):
        shutil.copy2(BIN / (name + EXE), tools)
    cli = tools / ("noema" + EXE)
    db = tmp / "baseline.db"
    lib = project / ".lake/build/lib/lean"
    index = tools / ("noema-lean-index" + EXE)
    catalog = tools / "lean.catalog"
    run(index, "--build-catalog", catalog, project, lib, system, "Consumer")

    # An identical file at a different path cannot stand in for the source
    # named by a local build trace, even when its name is a matching suffix.
    table = tmp / "sources.json"

    def check_binding(declared, error=None):
        table.write_text(json.dumps([["Fixture", declared], ["Bridge", "Bridge.lean"],
                                     ["Relay", "Relay.lean"], ["Consumer", "Consumer.lean"]]), encoding="utf8")
        dest = tmp / ("refused.catalog" if error else "bound.catalog")
        run(index, "--build-catalog", dest, project, lib, system, "Consumer", "--sources", table,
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
            return r["error"]
        assert "result" in r, str(r)[:500]
        return r["result"]

    @contextmanager
    def live_rpc(store=db):
        with subprocess.Popen([cli, "--db", store, "rpc"], cwd=project, env=env,
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE, encoding="utf8") as process:
            def request(name, params):
                process.stdin.write(json.dumps(dict(jsonrpc="2.0", id=1, method=name, params=params)) + "\n")
                process.stdin.flush()
                return json.loads(process.stdout.readline())

            try:
                yield request
            finally:
                process.stdin.close()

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
               "--noema", cli, "--db", db, "--proposal", preview, "--root-module", "Consumer",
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
    # WG-7206. Derive every pin from the original store. Each call reopens it.
    parent = rpc("rev.get")
    report = rpc("lean.sourceDeclarations", **inc, impact=inc["name"])
    executable, = report["checkedDefinitions"]
    entry = executable["id"]
    before = rpc("object.get", id=entry)
    root_before = rpc("object.get", id=root)
    rule = {"kind": "replaceNatAddend", "path": path, "name": inc["name"],
            "sourceSha256": hashlib.sha256(source).hexdigest(),
            "impactSha256": report["impactSha256"], "from": 1, "to": 2}
    stage = dict(mode="stage", base=parent["rev"], snapshot=parent["snapshot"],
                 root=root, rootContent=root_before["contentId"], target=entry,
                 targetContent=before["contentId"], branch="candidate/increment",
                 authorizedChanges=[entry], intent="Increase the Nat addend", rule=rule)
    method = "lean.stageEdit"
    runpy.run_path(str(ROOT / "scripts/check-lean-recovery.py"))["check"](cli, db, stage, project, env)
    branches, proposals = rpc("branch.list"), rpc("proposal.list")
    dry = rpc(method, **(stage | {"mode": "preview"}))
    diff = {"added": [], "changed": [entry], "removed": []}
    assert dry["state"] == "preview" and dry["preview"]["diff"] == diff
    assert not dry["preview"]["problems"] and not dry["change"]["promotionAuthorized"]
    for invalid in ({"base": 1}, {"snapshot": "bad"}, {"rootContent": "bad"},
                    {"targetContent": "bad"}, {"branch": "main"}, {"authorizedChanges": []},
                    {"authorizedChanges": [entry, entry]}, {"authorizedChanges": [root]},
                    {"role": "admin"}, {"rule": {"replacement": "x + 2"}},
                    {"rule": rule | {"to": 1}}, {"rule": rule | {"from": 3}},
                    {"rule": rule | {"from": True}}, {"rule": rule | {"to": False}},
                    {"rule": rule | {"impactSha256": "bad"}}, {"rule": rule | {"to": -1}},
                    {"rule": rule | {"name": "Example.answer"}},
                    {"rule": rule | {"replacement": "x + 2"}},
                    {"target": "meta.List", "authorizedChanges": ["meta.List"]},
                    {"target": root, "authorizedChanges": [root], "targetContent": root_before["contentId"]}):
        rpc(method, **(stage | invalid), fail=True)
    kernel = stage | {"rule": rule | {"path": "Noema/Core/Syntax.lean"}}
    assert "kernel" in rpc(method, **kernel, fail=True)["message"]
    duplicate = json.dumps(stage)[:-1] + ', "target": ' + json.dumps(entry) + '}'
    assert "error" in json.loads(run(cli, "--db", db, "call", method, duplicate))
    duplicate = json.dumps(stage).replace('"from": 1', '"from": 0, "from": 1')
    assert "error" in json.loads(run(cli, "--db", db, "call", method, duplicate))
    assert rpc("branch.list") == branches and rpc("proposal.list") == proposals

    # Duplicate the actual writer's output, keeping both the ID and digest
    # correct. Refresh the impact pin so a stale receipt cannot explain refusal.
    verifier = runpy.run_path(str(ROOT / "scripts/verify-lean-proposal.py"))
    writer, = [s for s in fixture["steps"] if s["plugin"] == "elaborator:lean-compiler-syntax"]
    sid = writer["id"]
    original_step = rpc("object.get", id=sid)["object"]
    outputs = step_outputs(original_step)
    owner = (entry, before["contentId"])
    assert [row for row in outputs if row[0] == entry] == [owner]
    for label, rows in (("single-owner", outputs), ("duplicate-owner", outputs + [owner])):
        store = tmp / (label + ".db")
        verifier["copy_db"](db, store)
        with live_rpc(store) as request:
            put = {"put": [sid, change_outputs(original_step, rows)]}
            tx = dict(base=parent["rev"], authorizedChanges=[sid], ops=[put])
            current = request("txn.commit", tx)["result"]["revision"]
            assert current["parents"] == [parent["rev"]]
            evidence = request("lean.sourceDeclarations", inc | {"impact": inc["name"]})["result"]
            assert evidence["checkedDefinitions"] == [executable]
            assert (evidence["impactSha256"] == rule["impactSha256"]) == (label == "single-owner")
            attempt = stage | {"base": current["rev"], "snapshot": current["snapshot"],
                               "rule": rule | {"impactSha256": evidence["impactSha256"]}}
            heads = request("branch.list", {})["result"]
            reply = request(method, attempt)
            if label == "single-owner":
                assert reply["result"]["state"] == "pending" and reply["result"]["preview"]["diff"] == diff
            else:
                assert reply.get("error", {}).get("message") == "ambiguous or stale target identity", reply
        with live_rpc(store) as read:
            assert read("rev.get", {})["result"] == current
            assert read("rev.get", {"rev": current["rev"]})["result"] == current
            assert step_outputs(read("object.get", {"id": sid})["result"]["object"]) == rows
            assert read("object.get", {"id": entry})["result"]["object"] == before["object"]
            if label == "duplicate-owner":
                assert read("branch.list", {})["result"] == heads
                assert read("proposal.list", {})["result"] == proposals

    # A writer with an old proposal table must not erase a new review, even
    # when the main revision, its snapshot and all branch heads still match.
    with live_rpc() as request:
        assert request("proposal.list", {})["result"] == proposals
        other = rpc("txn.propose", ops=[], draft=True)["proposal"]
        assert request(method, stage)["error"]["code"] == 4
        assert request("proposal.list", {})["result"][-1]["proposal"] == other
    assert rpc("branch.list") == branches and rpc("proposal.list")[-1]["proposal"] == other
    staged = rpc(method, **stage)
    assert staged["state"] == "pending" and not staged["verified"]
    assert dry["change"]["proposal"] == other and staged["change"]["proposal"] == staged["proposal"]
    assert staged["preview"] == dry["preview"]
    assert staged["change"] == dry["change"] | {"proposal": staged["proposal"]}
    revision = rpc("rev.get", branch=stage["branch"])
    assert revision["rev"] == staged["rev"] and revision["parents"] == [parent["rev"]]
    assert rpc("rev.diff", a=parent["rev"], b=staged["rev"]) == diff
    draft = rpc("proposal.list")[-1]
    assert draft["proposal"] == staged["proposal"] and draft["state"].endswith("pending")
    assert draft["message"] == revision["message"] and draft["preview"] == staged["preview"]
    assert json.loads(draft["message"].split("/", 2)[2]) == staged["change"]
    assert not draft["approvals"]
    assert rpc("object.get", rev=staged["rev"], id=entry)["contentId"] == staged["change"]["newContent"]
    # WG-7207. Render from the typed draft, including the original trivia.
    # The verifier reopens the copied store, regenerates without a splice,
    # builds from scratch and compares the entire newly ingested inventory.
    pins = {k: staged[k] for k in ("rev", "proposal")}
    generated = rpc("lean.regenerateEdit", **pins)
    written = generated["source"].encode()
    assert written == source.replace(b"x  +   1 --", b"x  +   2 --")
    assert generated["candidateSha256"] == hashlib.sha256(written).hexdigest()
    assert not generated["verified"]
    rpc("lean.regenerateEdit", **(pins | {"rev": parent["rev"]}), fail=True)
    rpc("lean.regenerateEdit", **(pins | {"proposal": other}), fail=True)
    rpc("lean.regenerateEdit", **pins, replacement="x + 2", fail=True)
    rpc("lean.rebindEdit", **pins, after=root, fail=True)
    typed = command[:-2].copy()
    typed[typed.index("--proposal")] = "--staged"
    response = dict(jsonrpc="2.0", id=1, result=staged)
    for ambiguous in (dict(staged, proposal=other, result=staged),
                      dict(response, error={"code": 1, "message": "rejected"})):
        preview.write_text(json.dumps(ambiguous), encoding="utf8")
        assert "unambiguous JSON-RPC success" in json.loads(run(*typed, rc=1))["error"]
    for changed in ({"newContent": "bad"}, {"rule": rule | {"from": True}},
                    {"rule": rule | {"to": 2.0}}, {"promotionAuthorized": 0}, {"proposal": other}):
        preview.write_text(json.dumps(staged | {"change": staged["change"] | changed}), encoding="utf8")
        assert "submitted change differs" in json.loads(run(*typed, rc=1))["error"]
    preview.write_text(json.dumps(staged).replace('"from": 1', '"from": 0, "from": 1'), encoding="utf8")
    assert "duplicate JSON field" in json.loads(run(*typed, rc=1))["error"]
    preview.write_text(json.dumps(dict(response, result=staged | {"preview": {}})), encoding="utf8")
    assert "submitted preview differs" in json.loads(run(*typed, rc=1))["error"]
    preview.write_text(json.dumps(staged), encoding="utf8")
    # Keep the verifier's private database until we have read the actual
    # transaction. Reuse this successful build for all correspondence tests.
    args = SimpleNamespace(repo=project, db=db, noema=cli, staged=preview, out=None,
                           root_module=["Consumer"], allow_no_gain=False, allow_build=True)
    args.ledger_db = tmp / "ledger.db"
    with verifier["verification_directory"]() as directory:
        rebuilt = verifier["verify"](args, directory)
        with live_rpc(directory / "verification.db") as read:
            head = read("rev.get", {})["result"]
            assert head["parents"] == [parent["rev"]]
            delta = read("rev.diff", {"a": parent["rev"], "b": head["rev"]})["result"]
            assert not delta["removed"]
            fresh = {key: read("object.get", {"id": key})["result"]
                     for key in delta["added"] + delta["changed"]}
            puts = {key: obj["object"] for key, obj in fresh.items()}
            check_invalidation(read, rebuilt["relation"], parent["rev"], head["rev"], delta, report, inc)
    runpy.run_path(str(ROOT / "scripts/check-lean-ledger.py"))["check"](args, rebuilt, live_rpc, verifier, puts)
    relation = rebuilt["relation"]
    assert rebuilt["ok"] and not rebuilt["accepted"] and not relation["promotionAuthorized"]
    rows = relation["identities"]
    identities = {row["old"]: row for row in rows}
    assert len(identities) == len({row["new"] for row in rows}) == len(rows)
    old_key, new_key = [hashlib.sha256(s.replace(b"\r\n", b"\n")).hexdigest() for s in (source, written)]
    assert relation["normalizedSha256"] == old_key and relation["candidateNormalizedSha256"] == new_key
    assert identities[root]["new"] == rebuilt["after"]["root"]
    assert relation["target"] == identities[entry]["new"] == entry.replace(old_key, new_key)
    assert identities[entry]["newContent"] == staged["change"]["newContent"]
    expected_ids = {inventory[k]: inventory[k + "Content"] for k in ("root", "tool", "census")}
    for record in inventory["entries"]:
        key = record["source"]
        expected_ids[key] = record["sourceContent"]
        assert (identities[key]["new"] != key) == (record["path"] == path)
        for step in record["steps"]:
            if step["plugin"] != "elaborator:lean-compiler-syntax":
                continue
            expected_ids[step["id"]] = step["content"]
            for output in step["outputs"]:
                key = output["id"]
                expected_ids[key] = output["content"]
                if key.startswith("lean.eval."):
                    assert identities[key]["new"] == key.replace(old_key, new_key)
                    assert (identities[key]["new"] != key) == (record["path"] == path)
    assert {k: row["oldContent"] for k, row in identities.items()} == expected_ids
    for row in rows:
        key = row["new"]
        assert row["newContent"] == (fresh[key]["contentId"] if key in fresh else expected_ids[key])
    sibling = identities[f"lean.eval.{old_key}.Example.answer"]
    assert sibling["oldContent"] == sibling["newContent"] and sibling["old"] != sibling["new"]
    imported = identities[f"lean.eval.{hashlib.sha256(consumer).hexdigest()}.Example.inc"]
    assert imported["old"] == imported["new"] and imported["newContent"] == staged["change"]["newContent"]
    assert imported["oldContent"] == before["contentId"]
    assert any(k.startswith("lean.calls:") and identities[k]["new"] != k for k in identities)
    assert any(k.startswith("lean.proof.source:") and identities[k]["new"] != k for k in identities)
    assert (project / path).read_bytes() == source and rpc("rev.get") == parent

    def challenge(label, objects, refusal=None, *, overwrite=(), remove=()):
        # A second commit on top of the candidate would always fail the
        # parent check. Replay one transaction on a fresh copy of the draft.
        store = tmp / (label + ".db")
        verifier["copy_db"](db, store)
        with live_rpc(store) as request:
            assert request("lean.regenerateEdit", pins)["result"] == generated
            result = request("txn.commit", dict(base=parent["rev"],
                             authorizedChanges=[k for k in delta["changed"] if k in objects] +
                                               list(overwrite) + list(remove),
                             ops=[{"put": [k, v]} for k, v in objects.items()] +
                                 [{"remove": k} for k in remove]))
            assert result.get("result", {}).get("committed"), str(result)[:500]
            current = request("rev.get", {})["result"]
            assert current["parents"] == [parent["rev"]]
            reply = request("lean.rebindEdit", pins | {"after": relation["after"]})
            if refusal is None:
                assert current["snapshot"] == head["snapshot"]
                assert reply["result"] == relation
            else:
                assert current["snapshot"] != head["snapshot"]
                assert reply.get("error", {}).get("message") == refusal, (label, str(reply)[:500])
            assert request("rev.get", {})["result"] == current

    def compiler_step(file):
        record, = [e for e in inventory["entries"] if e["path"] == file]
        step, = [s for s in record["steps"] if s["plugin"] == "elaborator:lean-compiler-syntax"]
        return identities[step["id"]]["new"], [(o["id"], o["content"]) for o in step["outputs"]]

    challenge("intact", puts)
    # A proof-only consumer has no executable copy of the changed helper.
    # Remove a mandatory read from BOTH snapshots, preserving the complete
    # proof and graph and rekeying each step, root and draft pin. Comparing
    # read lists alone would accept the same omission on each side.
    relay_step, _ = compiler_step("Relay.lean")
    old_relay, = [key for key, row in identities.items() if row["new"] == relay_step]
    original = {root: root_before["object"], old_relay: rpc("object.get", id=old_relay)["object"]}

    def matched_omission(label, weak_parent, weak_candidate, refusal):
        stale = tmp / f"matched-omissions-{label}.db"
        verifier["copy_db"](db, stale)
        with live_rpc(stale) as request:
            current = request("txn.commit", dict(base=parent["rev"], authorizedChanges=[root],
                              ops=[{"put": [k, v]} for k, v in weak_parent.items()]))["result"]["revision"]
            pin = request("object.get", dict(id=root))["result"]["contentId"]
            weak_impact = request("lean.sourceDeclarations", inc | {"impact": inc["name"]})["result"]
            assert pin != root_before["contentId"] and weak_impact["impactSha256"] != rule["impactSha256"]
            if label in ("unindexed-bridge", "unindexed-bridge-and-read"):
                assert "Bridge.lean" in weak_impact["unindexedLean"] and "Bridge" in weak_impact["unindexedImports"]
                assert not any(r["name"] == "relayBound" for r in weak_impact["affectedDeclarations"])
            weak_stage = stage | dict(base=current["rev"], snapshot=current["snapshot"], rootContent=pin,
                                      branch="candidate/matched-omissions",
                                      rule=rule | {"impactSha256": weak_impact["impactSha256"]})
            weak_draft = request(method, weak_stage)["result"]
            weakened = {k: weak_draft[k] for k in ("proposal", "rev")} | {"after": relation["after"]}
            for key in weak_candidate.keys() & weak_parent.keys():
                assert weak_candidate.pop(key) == weak_parent[key]
            changed_tx = dict(base=current["rev"], authorizedChanges=delta["changed"],
                              ops=[{"put": [k, v]} for k, v in weak_candidate.items()])
            candidate_head = request("txn.commit", changed_tx)["result"]["revision"]
            for operation in ("lean.rebindEdit", "lean.prepareInvalidation"):
                response = request(operation, weakened)
                assert response["error"]["message"] == refusal, response
            assert request("rev.get", {})["result"] == candidate_head

    for required in (path, "lean-toolchain", "lakefile.lean"):
        matched_omission(required, rekey_step(original, root, old_relay, omit_read=required),
                         rekey_step(puts, relation["after"], relay_step, omit_read=required),
                         f"missing compiler input {required} in Relay.lean")

    # Both endpoints and all reads survive. Only the indexed import path
    # from Relay's proof to Fixture disappears. Consumer also imports
    # Fixture directly, so its executable copy cannot mask this case.
    bridge, _ = compiler_step("Bridge.lean")
    old_bridge, = [k for k, row in identities.items() if row["new"] == bridge]
    matched_omission("unindexed-bridge", unindex_step({root: root_before["object"]}, root, old_bridge),
                     unindex_step(puts, relation["after"], bridge),
                     "unresolved indexed caller of Example.inc from Fixture")

    # Erase the provider read too, on both sides. The remaining reference
    # still needs a unique owner even though the trace no longer names it.
    matched_omission("unindexed-bridge-and-read",
                     unindex_step(rekey_step(original, root, old_relay, omit_read=path), root, old_bridge),
                     unindex_step(rekey_step(puts, relation["after"], relay_step, omit_read=path),
                                  relation["after"], bridge),
                     "unresolved indexed caller of Example.inc from Fixture")

    # The old key still belongs to the original snapshot. Even a candidate
    # with every current writer and proof intact cannot rewrite its history.
    challenge("overwrite-original", puts | {entry: puts[relation["target"]]},
              "unrelated parent object changed " + entry, overwrite=[entry])
    challenge("unrelated-addition", puts | {"unrelated": before["object"]},
              "unrelated candidate object unrelated")
    challenge("drop-original-root", puts, "removed parent object " + root, remove=[root])
    sid, _ = compiler_step(path)
    outputs = step_outputs(puts[sid])
    answer = (sibling["new"], sibling["newContent"])
    assert outputs.count(answer) == 1
    for label, changed, error in (
            ("omitted", [o for o in outputs if o != answer], "missing program member " + answer[0]),
            ("ambiguous", outputs + [answer], "ambiguous program in Fixture.lean: Example.answer"),
            ("foreign", outputs + [(sibling["old"], sibling["oldContent"])], "foreign program member")):
        challenge(label, puts | {sid: change_outputs(puts[sid], changed)}, error)

    # A syntax-only step has no resolved graph to cross-check its subject.
    # Keep all reads and outputs and independently change each Git field.
    config = "lakefile.lean"
    sid, config_outputs = compiler_step(config)
    config_file, = [e for e in inventory["entries"] if e["path"] == config]
    changed_mode = "100755" if config_file["mode"] == "100644" else "100644"
    assert config in relation["invalidation"]["after"]["unindexedLean"]
    assert not any(k.startswith("lean.resolved:") for k, _ in config_outputs)
    for field, value in (("mode", changed_mode), ("blob", fixture["gitBlob"])):
        challenge("stale-subject-" + field, rekey_step(puts, relation["after"], sid, **{field: value}),
                  "stale compiler subject " + config)

    sid, old_outputs = compiler_step("Consumer.lean")
    consumer_outputs = step_outputs(puts[sid])
    # All compiler outputs, imports, graph edges and receipts remain fresh.
    # Checking the reads that happen to remain cannot detect this omission.
    for dependency in (path, "Relay.lean", "Bridge.lean"):
        challenge("omitted-import-" + dependency, rekey_step(puts, relation["after"], sid, omit_read=dependency),
                  f"missing compiler input {dependency} in Consumer.lean")
    # The old provider object still resolves in the new snapshot. It cannot
    # stand in for the consumer-local copy named by the fresh proof.
    local = (imported["new"], imported["newContent"])
    provider = (entry, before["contentId"])
    assert entry not in puts and provider not in consumer_outputs
    assert consumer_outputs.count(local) == 1
    redirected = [provider if row == local else row for row in consumer_outputs]
    challenge("stale-import-id", puts | {sid: change_outputs(puts[sid], redirected)},
              "missing program member " + local[0])

    # Distinguish an output whose object was never committed from a schema
    # omitted by just one writer. The latter still exists in both the store
    # and the other compiler step, so a global set of output IDs misses it.
    proof, = [k for k, _ in consumer_outputs if k.startswith("lean.proof.checked:")]
    assert proof in delta["added"]
    challenge("missing-proof-object", {k: v for k, v in puts.items() if k != proof},
              "missing compiler output " + proof)
    schema, = [row for row in consumer_outputs if row[0] == "lean.graph.SourceModule"]
    assert schema in outputs and schema in old_outputs
    incomplete = [row for row in consumer_outputs if row != schema]
    challenge("omitted-shared-schema", puts | {sid: change_outputs(puts[sid], incomplete)},
              "changed compiler inventory")

    # Replay a coherent but outdated import. Retain the consumer's old
    # executable, call tables, proof and receipt together, under the fresh
    # step's exact read trace. All individual object hashes still agree.
    retained = {k for k, _ in old_outputs}
    assert imported["old"] in retained and imported["old"] in puts
    stale = {k: v for k, v in puts.items() if k not in retained}
    stale[sid] = change_outputs(puts[sid], old_outputs)
    challenge("stale-import", stale, "rebound program differs at " + imported["old"])

    # The kernel sees the same addition through parentheses. The writer
    # cannot invert that token shape and must refuse an otherwise valid draft.
    name = "Example.grouped"
    grouped = rpc("lean.sourceDeclarations", root=root, path=path, name=name, impact=name)
    definition, = grouped["checkedDefinitions"]
    key = definition["id"]
    unsupported = rpc(method, **(stage | {
        "branch": "candidate/grouped", "target": key, "authorizedChanges": [key],
        "targetContent": rpc("object.get", id=key)["contentId"],
        "rule": rule | {"name": name, "from": 7, "to": 8, "impactSha256": grouped["impactSha256"]}}))
    assert unsupported["state"] == "pending"
    error = rpc("lean.regenerateEdit", proposal=unsupported["proposal"], rev=unsupported["rev"], fail=True)
    assert error["message"] == "unsupported inverse for Nat addition", error
    rpc("proposal.reject", proposal=unsupported["proposal"])
    assert rpc("rev.get") == parent
    # An imported proof is a real elaboration gate. A candidate invalidating
    # that proof must never produce a successful relation or alter the parent.
    invalid = rpc(method, **(stage | {"branch": "candidate/invalid", "rule": rule | {"to": 3}}))
    preview.write_text(json.dumps(invalid), encoding="utf8")
    failure = json.loads(run(*typed, rc=1))
    assert not failure["ok"] and "Consumer.lean" in failure["error"] and "relation" not in failure
    assert not failure["accepted"] and rpc("rev.get") == parent
    expr = {"app": [{"ref": [entry, []]}, {"lit": {"int": 11}}]}
    for rev, value in ((parent["rev"], 12), (staged["rev"], 13)):
        assert rpc("expr.eval", rev=rev, expr=expr)["result"] == {"outcome": "value", "value": {"int": value}}
    rpc(method, **stage, fail=True)
    rpc("proposal.approve", proposal=staged["proposal"], approver="reviewer", fail=True)
    rpc("proposal.land", proposal=staged["proposal"], fail=True)
    rpc("merge", source=stage["branch"], target="main", fail=True)
    rpc("rev.rollback", target=staged["rev"], fail=True)
    rpc("branch.create", name="alias", rev=staged["rev"])
    rpc("merge", source="alias", target="main", fail=True)
    child = rpc("txn.commit", branch="alias", ops=[])["rev"]
    # A review changes neither branch heads nor the number of proposals.
    # An already materialized session must stop rendering a rejected draft.
    with live_rpc() as request:
        assert request("lean.regenerateEdit", pins)["result"] == generated
        rpc("proposal.reject", proposal=staged["proposal"])
        assert request("lean.regenerateEdit", pins)["error"]["code"] == 4
        assert "inactive draft" in request("lean.regenerateEdit", pins)["error"]["message"]
    rpc("lean.regenerateEdit", **pins, fail=True)
    # A rejected edit cannot be revived by proposing the same transaction
    # against its old base, or by issuing its marker on a generic commit.
    edited = rpc("object.get", rev=staged["rev"], id=entry)["object"]
    copied = dict(branch=stage["branch"], base=parent["rev"], message=revision["message"],
                  authorizedChanges=[entry], ops=[{"put": [entry, edited]}])
    assert "reserved" in rpc("txn.propose", draft=True, **copied, fail=True)["message"]
    assert "reserved" in rpc("txn.commit", **(copied | {"branch": "main"}), fail=True)["message"]
    copied["message"] = "ordinary draft"
    clone = rpc("txn.propose", draft=True, **copied)["proposal"]
    rpc("lean.regenerateEdit", proposal=clone, rev=staged["rev"], fail=True)
    rpc("lean.rebindEdit", proposal=clone, rev=staged["rev"], after=root, fail=True)
    rpc("merge", source="alias", target="main", fail=True)
    rpc("rev.rollback", target=child, fail=True)
    assert "isolated" in rpc("deploy.create", name="test", machine="unused", rev=child, fail=True)["message"]
    assert rpc("rev.get") == parent == rpc("rev.get", rev=parent["rev"])
    assert rpc("object.get", id=root) == root_before and rpc("object.get", id=entry) == before
    assert (project / path).read_bytes() == source and run(*git, "rev-parse", "HEAD") == initial
    # Old root objects survive in subsequent snapshots. Even current revision
    # and snapshot pins cannot turn an inactive root back into the ingest head.
    head_key = "ingest.head:" + receipt["repo"]
    old_head = rpc("object.get", id=head_key)["object"]
    # Both demand reads and previews must notice a changed parent before
    # returning results, even though neither call attempts a database write.
    trial = stage | {"mode": "preview", "branch": "candidate/preview"}
    with live_rpc() as preview_session, live_rpc() as reader:
        assert preview_session(method, trial)["result"]["state"] == "preview"
        assert reader("rev.get", {})["result"] == parent
        assert rpc("txn.commit", authorizedChanges=[head_key], ops=[{"remove": head_key}])["committed"]
        moved = rpc("rev.get")
        assert preview_session(method, trial)["error"]["code"] == 4
        assert "stale" in preview_session(method, trial)["error"]["message"]
        assert reader("rev.get", {})["error"]["code"] == 4
        assert reader("rev.get", {})["result"] == moved
    stale_root = stage | {"branch": "candidate/historical", "base": moved["rev"], "snapshot": moved["snapshot"]}
    assert "stale ingest root" in rpc(method, **stale_root, fail=True)["message"]
    assert rpc("txn.commit", authorizedChanges=[head_key], ops=[{"put": [head_key, old_head]}])["committed"]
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
    stale_edit = stage | {"branch": "candidate/stale"}
    assert "stale" in rpc(method, **stale_edit, fail=True)["message"]
    rpc("lean.proposeEdit", **target, fail=True)
    rpc("lean.blockers", root=root, fail=True)
    rpc("lean.compareCoverage", before=root, after=root, fail=True)
    print("PASS: refusal impact, source-bound synthesis, independent candidate rebuild and tamper rejection")
    print("Gained", [row["name"] for row in result["coverage"]["gained"]])


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as folder:
        check(Path(folder))
