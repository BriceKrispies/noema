"""Exercise read-only workload selection, then require separately checked evidence.

Run from the built repository with LEAN_PATH pointing at its compiled library.
"""
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / ".lake/build/bin" / ("noema.exe" if os.name == "nt" else "noema")


def require(ok, detail):
    if not ok:
        raise AssertionError(detail)


def api(db, method, *, reject=None, **params):
    p = subprocess.run([CLI, "--db", db, "call", method, json.dumps(params, separators=(",", ":"))],
                       cwd=ROOT, capture_output=True)
    reply = json.loads(p.stdout)
    if reject is not None:
        require("result" not in reply and reply.get("error", {}).get("code") == reject,
                str(reply)[:300])
        return
    require(p.returncode == 0 and "result" in reply, str(reply)[:300])
    return reply["result"]


def extract(names):
    # The roots are fixed by this trusted test, never store-provided strings.
    expr = """
import Noema.Api.Codec
import Noema.Git.Repo
import Noema.Wasm.Interp
import NoemaShell.Ingest
open Noema
run_meta do
  let ir ← NoemaShell.Ingest.ingest [""" + ", ".join("``" + n for n in names) + """]
  for u in ir.unsupported do
    throwError "unexpected refusal {u.name}: {u.reason}"
  let .ok es := Noema.Ingest.translate "grp" ir.decls | throwError "translation failed"
  IO.println (Json.J.arr (es.map fun (k,v) => .arr [.str k, Api.encObject v])).render
"""
    return json.loads(subprocess.check_output(["lean", "-DwarningAsError=true", "--stdin"],
                                              cwd=ROOT, input=expr.encode()))


def seed(db, rows):
    result = api(db, "txn.commit", base=api(db, "rev.get")["rev"], ops=[{"put": r} for r in rows])
    require(result["committed"], "seed was rejected")
    return result["rev"]


def readback(db, rev, rows):
    actual = [[key, api(db, "object.get", rev=rev, id=key)["object"]] for key, _ in rows]
    require(actual == rows, "stored objects changed")
    return actual


def improve(db, rev, key, calls, rows):
    params = dict(rev=rev, id=key, family="registry", calls=calls)
    decision = api(db, "optimize.select", **params)
    require(decision["rev"] == rev and decision["id"] == key and decision["count"] > 0, "wrong target")
    pick = decision["selected"]
    before, after = decision["baseline"], pick["steps"]
    require(len(before) == len(after) == len(calls) and sum(after) < sum(before) and
            all(x <= y for x, y in zip(after, before)), "invalid measurement")
    require(pick["rule"] == "constant-fold", pick["rule"])
    op = [{"put": [key, pick["object"]]}]
    require(api(db, "rev.get")["rev"] == rev, "selection mutated the store")
    api(db, "txn.commit", reject=1, base=rev, ops=op)
    api(db, "txn.commit", reject=1, base=rev, ops=op,
        evidence=[["equiv:" + key, {"rewrite": [[pick["rule"], [999]]]}]])
    require(api(db, "rev.get")["rev"] == rev, "failed commit changed the revision")
    result = api(db, "txn.commit", base=rev, ops=op,
                 evidence=[["equiv:" + key, {"rewrite": [[pick["rule"], pick["path"]]]}]])
    require(result["committed"], "certificate rejected")
    next_rows = [[k, pick["object"] if k == key else o] for k, o in rows]
    verified = readback(db, result["rev"], next_rows)
    require(api(db, "optimize.select", **params) == decision, "pinned decision changed")
    return result["rev"], verified, decision


def prove(folder, old, new, decision, *, reject=False):
    env = os.environ.copy()
    env["LEAN_PATH"] = os.pathsep.join([str(folder), str(ROOT / ".lake/build/lib/lean")])
    helper = folder / "ReadbackProgram.olean"
    if not helper.exists():
        subprocess.run(["lean", "-DwarningAsError=true", "-R", "scripts", "-o", helper,
                        "scripts/ReadbackProgram.lean"], cwd=ROOT, env=env, check=True)
    for k, data in [("NOEMA_ORIGINAL_ROWS", old), ("NOEMA_MUTUAL_ROWS", new), ("NOEMA_SELECTION", decision)]:
        path = folder / (k + ".json")
        path.write_text(json.dumps(data, separators=(",", ":")), encoding="utf8")
        env[k] = str(path)
    p = subprocess.run(["lean", "-DwarningAsError=true", "scripts/CheckSelectedRewrite.lean"],
                       cwd=ROOT, env=env, capture_output=True)
    audit = (p.stdout + p.stderr).decode("utf8", "replace")
    if reject:
        require(p.returncode != 0 and "type mismatch" in audit.lower(), audit[:1500])
        return
    require(p.returncode == 0 and audit.strip() in {
        "'SelectedRewrite.verified' depends on axioms: [propext, Classical.choice, Quot.sound]",
        "'SelectedRewrite.verified' does not depend on any axioms"}, audit[:1500])
    return audit


def test(db):
    first, second = "Noema.Git.Inflate.maxExpansion", "Noema.Git.cacheBudget"
    rows = extract([first, second])
    x, y = "grp." + first, "grp." + second
    rev = seed(db, rows)
    rows = readback(db, rev, rows)
    calls = [[x, [{"int": n}]] for n in (2, 7, 37)]
    params = dict(rev=rev, id=x, family="registry", calls=calls)
    for mutation in [dict(calls=[]), dict(calls=[[x, []]]), dict(calls=[[x, [{"bool": True}]]]),
                     dict(calls=[["absent", []]]), dict(calls=[[x, [{"int": 1}, {"int": 1}]]]),
                     dict(maxTrials=0), dict(fuel=0), dict(id="absent"), dict(rev=9999), dict(family="?")]:
        expected = 2 if "id" in mutation or "rev" in mutation else -32602
        api(db, "optimize.select", reject=expected, **(params | mutation))
    for mutation in [dict(calls=[[y, []]]), dict(family="append")]:
        require(api(db, "optimize.select", **(params | mutation))["selected"] is None,
                "selected without a strict improvement")
    for key, args in [(x, calls), (y, [[y, []]])]:
        old = rows
        rev, rows, decision = improve(db, rev, key, args, rows)
        prove(db.parent, old, rows, decision)
        # Keep the real path and all dependencies, but replay against
        # the original store as if it were the new readback.
        prove(db.parent, old, old, decision, reject=True)
        print(key, decision["baseline"], "->", decision["selected"]["steps"])


if __name__ == "__main__":
    for check in ("CheckIngestRefusals", "CheckWorkload"):
        subprocess.run(["lean", "-DwarningAsError=true", f"scripts/{check}.lean"], cwd=ROOT, check=True)
    with tempfile.TemporaryDirectory() as folder:
        test(Path(folder) / "store.db")
