"""Replay two store-directed edits on the production reference traversal.

Run from a trusted built checkout with --allow-build --out NEW_DIR --base REV.
Use --base to pin the built dependencies. With --source REV, replay that
revision's IR.lean in this environment (for example --base HEAD --source b1e1662c).
Only the traversal and its translated closure are under test. This never
promotes a store revision.
"""
import argparse
from hashlib import sha256
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
from traversal_pair import paired_source, PAIRED_AXIOMS

HERE = Path(__file__).resolve().parent
REPO = HERE.parent
LIB = REPO / ".lake/build/lib/lean"
CLI = REPO / ".lake/build/bin" / ("noema.exe" if os.name == "nt" else "noema")
MODULE = Path("Noema/Ingest/IR.lean")
DECL = "Noema.Ingest.IngestTerm.refs"
KEY = "grp." + DECL
SPEC = importlib.util.spec_from_file_location("translations", HERE / "prove-lean-translations.py")
tr = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(tr)
require = tr.require
AXIOMS = ["ArrayRefCases.ev_refs"] + ["TermTraversal." + k for k in
          ("layouts", "reject_substitution", "complete", "linked", "inLargerStore", "verified")]


def write(path, obj):
    path.write_text(json.dumps(obj, ensure_ascii=False, separators=(",", ":")), encoding="utf8")


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def run(*args, env=None, source=None):
    p = subprocess.run(args, input=source, env=env, cwd=REPO, capture_output=True)
    require(not p.returncode, f"{args[:2]} failed\n" + (p.stdout + p.stderr).decode("utf8", "replace")[-3000:])
    return p.stdout


def lean(env, *args, source=None):
    return run("lean", "-DwarningAsError=true", *args, env=env, source=source).decode("utf8")


def inputs():
    # Only workload data is specific to the experiment. The optimizer sees
    # ordinary calls. Include empty lists, duplicates, nested branches and
    # type arguments. There is no path or expected choice in this workload.
    def con(ty, ctor, *args):
        return {"con": {"type": "grp." + ty, "ctor": ctor, "args": list(args)}}

    def seq(*xs):
        v = con("List", 0)
        for x in reversed(xs):
            v = con("List", 1, x, v)
        return v

    def term(k, *args):
        return con("Noema.Ingest.IngestTerm", k, *args)

    def ty(s):
        return con("Noema.Ingest.IngestTy", 7, {"str": s}, seq())

    def call(s):
        return term(11, {"str": s}, seq(ty(s)), seq())

    empty = term(6)
    nested = term(14, call("before"), call("middle"), call("after"))
    lam = term(8, {"str": "x"}, ty("in"), ty("out"), nested)
    return [[KEY, [x]] for x in (
        empty, term(14, empty, empty, empty), nested, lam, term(14, lam, nested, call("before")),
        term(15, {"str": "get?"}, ty("element"), seq(lam, nested)),
    )]


def environment(gen, lib):
    # The generated source tree also has a Noema directory. Resolve that
    # package from the compiled overlay before looking up the proof scripts.
    return dict(os.environ, LEAN_PATH=os.pathsep.join(map(str, (lib, gen, LIB))))


def compile_ir(gen):
    # Keep every generation outside the shared Lake cache. Lean resolves a
    # whole top-level package from one search root. Copy supporting oleans,
    # never overwrite them or mix two versions of IR in one environment.
    lib = gen / "lib"
    obj = MODULE.with_suffix(".olean")
    for src in (LIB / "Noema").rglob("*.olean"):
        rel = src.relative_to(LIB)
        if rel != obj:
            dst = lib / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(src, dst)
    shutil.copyfile(LIB / "Noema.olean", lib / "Noema.olean")
    env = environment(gen, lib)
    lean(env, "-R", gen, "-o", lib / obj, gen / MODULE)
    for mod in ("ReadbackProgram", "CheckArrayRefCases", "CheckMutualTraversal", "CheckTermContract", "AppendTree"):
        audit = lean(env, "-R", HERE, "-o", gen / (mod + ".olean"), HERE / (mod + ".lean"))
        if mod == "CheckMutualTraversal":
            tr.audit(audit.splitlines(), ["Traversal." + k for k in
                     ("linked", "verified", "stored", "layouts", "replayed", "uniqueOutput", "inLargerStore")])
        else:
            require(not audit.strip(), audit[:500])
    return env


def extract(env):
    return json.loads(lean(env, "--stdin", source="""
import Noema.Api.Codec
import LeanElab.MutualExtract
open Noema Noema.Ingest
run_meta do
  let es ← LeanElab.MutualGroup.extract ``IngestTerm.refs "grp"
  IO.println (Json.J.arr (es.map fun (k,v) => .arr [.str k, Api.encObject v])).render
""".encode("utf8")))


def prove(env, path, original=None):
    # Check each writer's full extraction. Additionally compare both database
    # readbacks in the original environment under a single frozen contract.
    if original:
        proof, names = paired_source(), PAIRED_AXIOMS
        env = dict(env, NOEMA_ORIGINAL_ROWS=str(original))
    else:
        names = AXIOMS + ["exact_revision", "stored_result"]
        template = (HERE / "CheckTermTraversal.lean").read_text(encoding="utf8")
        proof = "import ReadbackProgram\n" + template + """
def retrieved : List (Noema.ObjId × Noema.SemObject) := readback%
theorem exact_revision : retrieved = TermTraversal.entries := rfl
theorem stored_result (s : Noema.Snapshot)
    (live : ∀ row ∈ retrieved, s.get? row.1 = some row.2) (i : TermTraversal.Input) :
    TermTraversal.Correct s.toProgram i :=
  TermTraversal.inLargerStore s (exact_revision ▸ live) i
#print axioms exact_revision
#print axioms stored_result
"""
    prefix = path.parent / ("AgainstOriginal" if original else "AgainstWriter")
    prefix.with_suffix(".lean").write_text(proof, encoding="utf8")
    report = lean(dict(env, NOEMA_MUTUAL_ROWS=str(path)), "--stdin", source=proof.encode())
    prefix.with_suffix(".audit").write_text(report, encoding="utf8")
    return tr.audit(report.splitlines(), names)


def reject_swapped(env, original, observed):
    # Preserve operator, types and call counts. Only the second and third
    # inputs to the already rotated conditional change order.
    rows = json.loads(observed.read_bytes())
    cases = dict(rows)[KEY]["defn"]["body"]["fn"]["body"]["case"][1]
    right = cases[14]["app"][1]["app"]
    lhs = right[0]["app"]
    lhs[1], right[1] = right[1], lhs[1]
    bad = observed.with_name("swapped.json")
    write(bad, rows)
    require(bad.read_bytes() != observed.read_bytes(), "ineffective operand control")
    p = subprocess.run(
        ["lean", "-DwarningAsError=true", "--stdin"], cwd=REPO, capture_output=True,
        env=dict(env, NOEMA_ORIGINAL_ROWS=str(original), NOEMA_MUTUAL_ROWS=str(bad)),
        input=paired_source().encode(),
    )
    errors = (p.stdout + p.stderr).decode("utf8", "replace")
    bad.with_suffix(".log").write_text(errors, encoding="utf8")
    require(p.returncode != 0 and "error:" in errors and
            ("type mismatch" in errors.lower() or "unsolved goals" in errors.lower()),
            "swapped operand proof did not fail as expected: " + errors[:500])


def call(db, method, **params):
    msg = json.dumps(params, ensure_ascii=False, separators=(",", ":"))
    response = json.loads(run(CLI, "--db", db, "call", method, msg))
    require("result" in response, str(response)[:500])
    return response["result"]


def read(db, rev, expected):
    actual = [[k, call(db, "object.get", rev=rev, id=k)["object"]] for k, _ in expected]
    require(actual == expected, "unexpected object readback")
    return actual


def reject_stale_operator(out):
    # Same type, symbol and argument count, different implementation. This
    # database must have no authority over the measured revisions.
    db = out / "stale.db"
    rows = json.loads((out / "0/rows.json").read_bytes())
    op = dict(rows)["grp.List.append"]["defn"]
    op["body"]["fn"]["body"]["fn"]["body"] = {"var": 0}
    tx = call(db, "txn.commit", base=call(db, "rev.get")["rev"],
              ops=[{"put": row} for row in rows])
    require(tx["committed"], "stale operator control was not installed")
    read(db, tx["rev"], rows)
    query = call(db, "optimize.appendCandidates", rev=tx["rev"], id=KEY)
    require(query["candidates"] == [], "accepted a different append implementation")
    write(out / "stale-query.json", query)


def measure(env, rows, calls):
    return json.loads(lean(env, "--run", HERE / "MeasureAppend.lean", rows, calls))


def measure_ingested(env, out, *, modules=False):
    # Keep selection independent of this workload. Run exactly the same
    # original bodies on each retrieved program, including unchanged cases.
    tag = "modules" if modules else "ingested"
    sample = json.loads(lean(dict(env, NOEMA_TRAVERSAL_MODULES=str(int(modules))),
                             HERE / "TraversalWorkload.lean"))
    calls = out / f"{tag}.json"
    require(sample["calls"] and len(sample["calls"]) == len(sample["names"]), "empty or unbound workload")
    write(calls, sample["calls"])
    totals = []
    for n in range(3):
        gen = out / str(n)
        result = json.loads(lean(env, "--run", HERE / "MeasureAppend.lean", "--encoded",
                                 gen / "rows.json", calls))["baseline"]
        write(gen / f"{tag}-results.json", result)
        if n == 0:
            original = result["outputs"]
            require(len(original) == len(sample["calls"]), "incomplete workload results")
        require(len(result["steps"]) == len(original), "incomplete workload costs")
        require(result["outputs"] == original, "changed result on an ingested function")
        if n:
            require(all(a <= b for a, b in zip(result["steps"], previous)), "per-call regression")
        previous = result["steps"]
        totals.append(sum(result["steps"]))
    report = dict(roots=sample["roots"], names=sample["names"], refusals=sample["refusals"],
                  blockers=sample["blockers"], acceptedRoots=sample["acceptedRoots"], steps=totals)
    write(out / f"{tag}-report.json", report)
    if modules:
        require(totals[-1] < totals[0], "no improvement on the module workload")
    print(f"{tag}: {len(original)} bodies, steps {totals}, {len(sample['refusals'])} refusals", flush=True)


def check_selection(query, measured, decision):
    # Noema chooses the edit. Independently replay every candidate from
    # readback and require that the returned path and minimum agree.
    baseline = measured["baseline"]
    require(decision["rev"] == query["rev"] and decision["id"] == query["id"] and
            decision["family"] == "append" and decision["baseline"] == baseline["steps"],
            "unbound optimizer result")
    available = [c for c in measured["candidates"] if c["id"] == KEY]
    require(len(available) == len(query["candidates"]) == decision["count"], "candidate count changed")
    eligible = []
    for i, candidate in enumerate(query["candidates"]):
        item = available[i]
        require(candidate == {"path": item["path"], "object": item["object"]},
                "candidate differs from its measurement")
        require(item["outputs"] == baseline["outputs"], "candidate changed workload result")
        require(len(item["steps"]) == len(baseline["steps"]), "missing cost")
        if (sum(item["steps"]) < sum(baseline["steps"]) and
                all(x <= y for x, y in zip(item["steps"], baseline["steps"]))):
            eligible.append((sum(item["steps"]), i))
    selected = decision["selected"]
    if not eligible:
        require(selected is None, "selected a non-improving edit")
        return None
    _, i = min(eligible)
    require(selected == dict(query["candidates"][i], ordinal=i, rule="List.append_assoc",
                             steps=available[i]["steps"]), "wrong measured choice")
    return dict(selected, outputs=baseline["outputs"])


def cycle(out, base, source=None):
    out.mkdir(parents=True)
    db, calls = out / "cycle.db", out / "calls.json"
    write(calls, inputs())
    original = run("git", "rev-parse", "--verify", base + "^{commit}").decode().strip()
    source_rev = run("git", "rev-parse", "--verify", (source or original) + "^{commit}").decode().strip()
    require(not run("git", "diff", "--name-only", original, "--", "Noema", "NoemaShell",
                    "plugins/lean", "lean-toolchain", "lakefile.lean", ":!" + MODULE.as_posix()),
            "baseline dependencies changed")
    history = []
    rev = call(db, "rev.get")["rev"]
    for n in range(3):
        gen = out / str(n)
        src = gen / MODULE
        src.parent.mkdir(parents=True)
        log = {"generation": n, "base": original, "sourceRevision": source_rev}
        if n == 0:
            src.write_bytes(run("git", "show", source_rev + ":" + MODULE.as_posix()))
        else:
            require(selected is not None, "no measured improvement")
            proposal, ordinal = selected, selected["ordinal"]
            # Source order is a hint only. The candidate must round-trip to
            # the exact proposed object and every other entry must match.
            anchor = json.loads(lean(env, "--run", HERE / "LeanReassociate.lean",
                                     previous / MODULE, src, DECL, str(ordinal)))
            require(anchor["ordinal"] == ordinal and anchor["declaration"] == DECL,
                    "unbound writer anchor")
            log.update(anchor=anchor, path=proposal["path"])
            require(read(db, rev, rows) == rows, "stale dependencies")
        print(f"Generation {n}: extracting writer output", flush=True)
        env = compile_ir(gen)
        exported = extract(env)
        if n == 0:
            frozen = env
            audit = lean(frozen, "-R", HERE, "-o", gen / "CheckTermTraversal.olean",
                         HERE / "CheckTermTraversal.lean")
            tr.audit(audit.splitlines(), AXIOMS)
            params = {"ops": [{"put": pair} for pair in exported]}
        else:
            expected = [[k, proposal["object"] if k == KEY else v] for k, v in rows]
            require(exported == expected and expected != rows, "writer changed the wrong object")
            # Prove the intended edit before authorizing that key in a private
            # database. The transaction API does not verify Lean certificates.
            write(gen / "proposal.json", expected)
            log["originalAxioms"] = prove(frozen, gen / "proposal.json", out / "0/rows.json")
            params = {"ops": [{"put": [KEY, proposal["object"]]}], "authorizedChanges": [KEY]}
        tx = call(db, "txn.commit", base=rev, **params)
        require(tx["committed"], str(tx)[:500])
        rev = tx["rev"]
        rows = read(db, rev, exported)
        path = gen / "rows.json"
        write(path, rows)
        print(f"Generation {n}: proving revision {rev}", flush=True)
        log.update(revision=rev, source=digest(src), objects=digest(path),
                   resultAxioms=prove(env, path))
        if n:
            require(path.read_bytes() == (gen / "proposal.json").read_bytes(),
                    "readback does not match the proved revision")
        query = call(db, "optimize.appendCandidates", rev=rev, id=KEY)
        decision = call(db, "optimize.select", rev=rev, id=KEY, family="append",
                        calls=json.loads(calls.read_bytes()), fuel=1000000)
        measured = measure(env, path, calls)
        selected = check_selection(query, measured, decision)
        write(gen / "selection.json", decision)
        candidates = [{"path": c["path"], "object": c["object"]}
                      for c in measured["candidates"] if c["id"] == KEY]
        require(query == {"rev": rev, "id": KEY, "candidates": candidates},
                "stored proposals disagree with independently replayed paths or bodies")
        write(gen / "query.json", query)
        write(gen / "search.json", measured)
        result = measured["baseline"]
        if n:
            require(result["outputs"] == proposal["outputs"] and result["steps"] == proposal["steps"],
                    "persisted workload disagrees with proposal")
        log.update(steps=result["steps"], total=sum(result["steps"]),
                   candidates=len(measured["candidates"]))
        history.append(log)
        write(out / "history.json", history)
        print(f"Revision {rev}: {log['total']} reference steps, {log['candidates']} candidates", flush=True)
        previous = gen
    require((REPO / MODULE).read_bytes() in ((out / "0" / MODULE).read_bytes(),
                                            (out / "2" / MODULE).read_bytes()),
            "working source matches neither the original nor the verified writer output")
    measure_ingested(frozen, out)
    measure_ingested(frozen, out, modules=True)
    reject_stale_operator(out)
    reject_swapped(frozen, out / "0/rows.json", out / "2/rows.json")
    return history


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--base", required=True)
    parser.add_argument("--source", help="trusted historical revision supplying only the original IR source")
    parser.add_argument("--allow-build", action="store_true", required=True)
    args = parser.parse_args()
    cycle(args.out.resolve(), args.base, args.source)
