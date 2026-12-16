#!/usr/bin/env python3
"""Run the C# export (WG-6542) through the Noema RPC, as tool runs (see export-quarry.sh):

  1. tool.dotnet-quarry-build: `msbuild -restore -t:Build` of the exporter; the files the export loads come back as
     output blobs (their paths are listed in out/csharp/published.txt);
  2. tool.dotnet-csharp-export: the staged dotnet.exe runs the built NoemaCsExport.dll, which loads the entry it is
     given (corpus/dotnet/Quarry.sln) through the SDK's MSBuild (NM-20); the blobs of step 1 and the sources are its
     inputs; the export comes back as an output blob and is copied to OUT.nsem. It runs twice, and the two exports
     must be the same bytes;
  2b. the same tool on the adversarial fixture project, to OUT-fixture.nsem;
  2c. the same tool on corpus/dotnet-depot/Quarry.Depot.slnx, to OUT-depot.nsem;
  3. tool.dotnet-quarry-agree: the agreement oracle on every cases file.
  4. (opt-in, --model-oracle) tool.dotnet-model-oracle: the runtime model oracle (NM-32) on the Depot solution, to
     OUT-model.tsv. It runs the program's own code (its ORM model), so it runs only when asked; twice, the same bytes.

    python -I plugins/csharp/scripts/run-export.py OUT.nsem [--model-oracle] [--depot-only] [--corpus DIR]

--depot-only runs steps 1 and 2c only (the change-impact head, NM-33). --corpus DIR reads the corpus sources from DIR (a
checkout of corpus/ with a change applied) while the tools still see them as corpus/...

Each RPC session commits the tool objects first (the revision is per session) and takes the revision from that
commit's reply.
"""
import json, os, shutil, subprocess, sys

NOEMA = os.environ.get("NOEMA", ".lake/build/bin/noema.exe")
TREES = ["plugins/csharp/exporter/NoemaCsExport", "plugins/csharp/fixture", "corpus/dotnet"]
ORACLE_TREE = "plugins/csharp/oracle"
DEPOT = "corpus/dotnet-depot"
CASES = ["plugins/csharp/agreement/" + n for n in ("ClrType.cases.tsv", "ToPascal.cases.tsv", "ReadBalanced.cases.tsv", "At.cases.tsv", "SqlColumn.ctor.cases.tsv", "SqlTable.ctor.cases.tsv", "models.cases.tsv", "regex.cases.tsv",
                                                      "TryFeeInputs.cases.tsv", "Shape.cases.tsv", "ReservedMinutes.cases.tsv", "OpenReservations.cases.tsv",
                                                      "WriteLog.cases.tsv", "AuditRunAsync.cases.tsv",
                                                      "Tools.cases.tsv", "Render.cases.tsv", "SplitTopLevel.cases.tsv", "RetiredToolRule.Apply.cases.tsv", "LaserHoursRule.Apply.cases.tsv")]
EXTRA = ["corpus/db/schema.sql"]
FIXTURE_CASES = sorted("plugins/csharp/agreement/fixture/" + n for n in os.listdir("plugins/csharp/agreement/fixture") if n.endswith(".cases.tsv"))
TOOLS = "out/csharp/tools.jsonl"
REV = 2
PUBLISHED = "out/csharp/published.txt"
CSPROJ = "plugins/csharp/exporter/NoemaCsExport/NoemaCsExport.csproj"

def corpus_dir():
    a = sys.argv[2:]
    return a[a.index("--corpus") + 1].replace("\\", "/").rstrip("/") if "--corpus" in a else "corpus"

def on_disk(p):
    """The file a tool input path names: corpus/... is read from --corpus."""
    return corpus_dir() + p[len("corpus"):] if p.startswith("corpus/") else p

def source_inputs(roots):
    inputs = {}
    for root in roots:
        for d, dirs, files in os.walk(on_disk(root)):
            dirs[:] = sorted(x for x in dirs if x not in ("bin", "obj"))
            for f in sorted(files):
                q = os.path.join(d, f).replace("\\", "/")
                p = root + q[len(on_disk(root)):]
                data = open(q, "rb").read()
                try:
                    inputs[p] = data.decode("utf-8")
                except UnicodeDecodeError:
                    inputs[p] = {"hex": data.hex()}
    for p in EXTRA:
        inputs[p] = open(on_disk(p), "rb").read().decode("utf-8")
    return inputs

def session(requests):
    """One RPC session: commit the tool objects, then the requests. Returns the replies (the last line of each)."""
    commit = open(TOOLS, encoding="utf-8").read()
    p = subprocess.run([NOEMA, "--permit", '[{"kind":"host.tool.run","scope":"any"}]', "rpc"],
                       input=(commit + "".join(json.dumps(r) + chr(10) for r in requests)).encode("utf-8"),
                       capture_output=True, timeout=900)
    lines = p.stdout.decode("utf-8").strip().splitlines()
    committed = json.loads(lines[0])["result"]["revision"]["rev"]
    if committed != REV:
        sys.exit(f"the tool objects committed at revision {committed}, the requests name {REV}")
    return [json.loads(l).get("result") for l in lines[1:]]

def run_request(rid, tool, values, inputs):
    return {"jsonrpc": "2.0", "id": rid, "method": "tool.run",
            "params": {"tool": tool, "rev": REV, "values": values, "inputs": inputs,
                       "grants": [{"kind": "host.tool.run", "scope": "any"}]}}

def check(label, res):
    print(label, "outcome:", res.get("outcome"), "exit:", res.get("exitCode"), "limits:", res.get("limits"))
    if res.get("outcome") != "ran" or res.get("exitCode") != 0:
        for o in res.get("outputs") or []:
            if o["path"].endswith(("build.log", ".err")):
                print("build log (tail):")
                print(open(o["blob"], encoding="utf-8", errors="replace").read()[-4000:])
        print("stdout:", (res.get("stdout") or "")[-3000:])
        print("stderr:", (res.get("stderr") or "")[-3000:])
        print("missing:", res.get("missingOutputs"))
        print("reply:", json.dumps(res)[:1500])
        sys.exit(1)

def main():
    out = sys.argv[1]
    published = [f"out/exporter/{n}" for n in open(PUBLISHED).read().split()]

    # 1. the build: the published files come back as output blobs
    (build,) = session([run_request(2, "tool.dotnet-quarry-build", [CSPROJ, "out/build.log"] + published,
                                    source_inputs(TREES + [ORACLE_TREE]))])
    check("build", build)
    blobs = {o["path"]: o for o in build["outputs"]}
    missing = [p for p in published if p not in blobs]
    if missing:
        sys.exit(f"the build did not publish: {missing}")

    depot_only = "--depot-only" in sys.argv[2:]

    # 2. the export: the built program and its references are inputs (by blob), the corpus is text; run twice, and
    # the two exports must be the same bytes
    inputs = source_inputs(TREES[2:])
    for p in published:
        inputs[p] = {"blob": blobs[p]["sha256"]}
    shas = []
    for run in (() if depot_only else (1, 2)):
        (export,) = session([run_request(2, "tool.dotnet-csharp-export",
                                         ["out/exporter/NoemaCsExport.dll", "corpus/dotnet/Quarry.sln", "out/export.nsem"], inputs)])
        check(f"export (run {run})", export)
        o = [x for x in export["outputs"] if x["path"].endswith("export.nsem")][0]
        shas.append(o["sha256"])
    if not depot_only:
        if shas[0] != shas[1]:
            sys.exit(f"exporting twice gave different bytes: {shas[0]} {shas[1]}")
        shutil.copyfile(o["blob"], out)
        print("wrote", out, o["sha256"], o["size"], "(identical in both runs)")

    # 2b. the fixture export (WG-6691): the same program on the adversarial fixture project, to OUT-fixture.nsem
    finputs = {k: v for k, v in source_inputs(TREES[1:2]).items() if k.startswith("plugins/")}
    for p in published:
        finputs[p] = {"blob": blobs[p]["sha256"]}
    if not depot_only:
        (fexp,) = session([run_request(2, "tool.dotnet-csharp-export",
                                       ["out/exporter/NoemaCsExport.dll", "plugins/csharp/fixture/Semantics/Semantics.csproj", "out/fixture.nsem"], finputs)])
        check("fixture export", fexp)
        fo = [x for x in fexp["outputs"] if x["path"].endswith("fixture.nsem")][0]
        fixture_out = out.replace(".nsem", "-fixture.nsem")
        shutil.copyfile(fo["blob"], fixture_out)
        print("wrote", fixture_out, fo["sha256"], fo["size"])

    # 2c. the Depot solution (NM-20): six projects, two on .NET Framework 4.8 (one a non-SDK web project with
    # packages.config), to OUT-depot.nsem; it too must export to the same bytes twice
    dinputs = source_inputs([DEPOT])
    for p in published:
        dinputs[p] = {"blob": blobs[p]["sha256"]}
    dshas = []
    for run in (1, 2):
        (dexp,) = session([run_request(2, "tool.dotnet-csharp-export",
                                       ["out/exporter/NoemaCsExport.dll", DEPOT + "/Quarry.Depot.slnx", "out/depot.nsem"], dinputs)])
        check(f"depot export (run {run})", dexp)
        do = [x for x in dexp["outputs"] if x["path"].endswith("depot.nsem")][0]
        dshas.append(do["sha256"])
    if dshas[0] != dshas[1]:
        sys.exit(f"exporting the Depot twice gave different bytes: {dshas[0]} {dshas[1]}")
    depot_out = out.replace(".nsem", "-depot.nsem")
    shutil.copyfile(do["blob"], depot_out)
    print("wrote", depot_out, do["sha256"], do["size"], "(identical in both runs)")

    # 2d. the runtime model oracle (NM-32), only when the ingest asks for it (owner decision 5 of
    # docs/design/csharp-parity.md): it loads the Depot's built assemblies and asks their ORM for its mapping
    if "--model-oracle" in sys.argv[2:] and not depot_only:
        mshas = []
        for run in (1, 2):
            (mexp,) = session([run_request(2, "tool.dotnet-model-oracle",
                                           ["out/exporter/NoemaCsExport.dll", DEPOT + "/Quarry.Depot.slnx", "out/model.tsv"], dinputs)])
            check(f"model oracle (run {run})", mexp)
            mo = [x for x in mexp["outputs"] if x["path"].endswith("model.tsv")][0]
            mshas.append(mo["sha256"])
        if mshas[0] != mshas[1]:
            sys.exit(f"the model oracle gave different bytes twice: {mshas[0]} {mshas[1]}")
        model_out = out.replace(".nsem", "-model.tsv")
        shutil.copyfile(mo["blob"], model_out)
        print("wrote", model_out, mo["sha256"], mo["size"], "(identical in both runs)")

    # 3. the agreements (WG-6542): each cases file runs in the built program (its name picks the function or the
    # library models); the outputs come back as a blob and are copied next to the cases
    for cases in ([] if depot_only else CASES + FIXTURE_CASES):
        agree_inputs = {p: {"blob": blobs[p]["sha256"]} for p in published}
        agree_inputs[cases] = open(cases, "rb").read().decode("utf-8")
        # the export beside the program: the oracle applies the program's start-up state from it
        agree_inputs["out/exporter/export.nsem"] = open(out, "rb").read().decode("utf-8")
        # the members that read a database build it from the schema, which the oracle finds above its own folder
        agree_inputs["corpus/db/schema.sql"] = open("corpus/db/schema.sql", "rb").read().decode("utf-8")
        name = os.path.basename(cases).replace(".cases.tsv", "")
        outp = f"out/{name}.outputs.tsv"
        if cases in FIXTURE_CASES:
            name = "fixture/" + name
            outp = f"out/{os.path.basename(outp)}"
        (agree,) = session([run_request(2, "tool.dotnet-quarry-agree",
                                        ["out/exporter/NoemaCsExport.dll", cases, outp], agree_inputs)])
        check("agree " + name, agree)
        a = [x for x in agree["outputs"] if x["path"].endswith(os.path.basename(outp))][0]
        os.makedirs(os.path.dirname(f"out/csharp/{name}.outputs.tsv"), exist_ok=True)
        shutil.copyfile(a["blob"], f"out/csharp/{name}.outputs.tsv")
        print("wrote out/csharp/" + name + ".outputs.tsv", a["sha256"], a["size"])


main()
