#!/usr/bin/env python3
"""Run the C# export (WG-6542) through the Noema RPC, as two tool runs (see export-quarry.sh):

  1. tool.dotnet-quarry-build: `msbuild -restore -t:Build` of the exporter; the files the export loads come back as
     output blobs (their paths are listed in out/csharp/published.txt);
  2. tool.dotnet-quarry-export: the staged dotnet.exe runs the built NoemaCsExport.dll on the corpus, the blobs of
     step 1 are its inputs; the export comes back as an output blob and is copied to OUT.nsem.

    python -I plugins/csharp/scripts/run-export.py OUT.nsem

Each RPC session commits the tool objects first (the revision is per session) and takes the revision from that
commit's reply.
"""
import json, os, shutil, subprocess, sys

NOEMA = os.environ.get("NOEMA", ".lake/build/bin/noema.exe")
TREES = ["plugins/csharp/exporter/NoemaCsExport", "plugins/csharp/fixture", "corpus/dotnet"]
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

def source_inputs(roots):
    inputs = {}
    for root in roots:
        for d, dirs, files in os.walk(root):
            dirs[:] = sorted(x for x in dirs if x not in ("bin", "obj"))
            for f in sorted(files):
                p = os.path.join(d, f).replace("\\", "/")
                data = open(p, "rb").read()
                try:
                    inputs[p] = data.decode("utf-8")
                except UnicodeDecodeError:
                    inputs[p] = {"hex": data.hex()}
    for p in EXTRA:
        inputs[p] = open(p, "rb").read().decode("utf-8")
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
            if o["path"].endswith("build.log"):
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
                                    source_inputs(TREES))])
    check("build", build)
    blobs = {o["path"]: o for o in build["outputs"]}
    missing = [p for p in published if p not in blobs]
    if missing:
        sys.exit(f"the build did not publish: {missing}")

    # 2. the export: the built program and its references are inputs (by blob), the corpus is text
    inputs = source_inputs(TREES[2:])
    for p in published:
        inputs[p] = {"blob": blobs[p]["sha256"]}
    (export,) = session([run_request(2, "tool.dotnet-quarry-export", ["out/exporter/NoemaCsExport.dll", "out/export.nsem"], inputs)])
    check("export", export)
    o = [x for x in export["outputs"] if x["path"].endswith("export.nsem")][0]
    shutil.copyfile(o["blob"], out)
    print("wrote", out, o["sha256"], o["size"])

    # 2b. the fixture export (WG-6691): the same program on the adversarial fixture project, to OUT-fixture.nsem
    finputs = {k: v for k, v in source_inputs(TREES[1:2]).items() if k.startswith("plugins/")}
    for p in published:
        finputs[p] = {"blob": blobs[p]["sha256"]}
    (fexp,) = session([run_request(2, "tool.dotnet-fixture-export", ["out/exporter/NoemaCsExport.dll", "out/fixture.nsem"], finputs)])
    check("fixture export", fexp)
    fo = [x for x in fexp["outputs"] if x["path"].endswith("fixture.nsem")][0]
    fixture_out = out.replace(".nsem", "-fixture.nsem")
    shutil.copyfile(fo["blob"], fixture_out)
    print("wrote", fixture_out, fo["sha256"], fo["size"])

    # 3. the agreements (WG-6542): each cases file runs in the built program (its name picks the function or the
    # library models); the outputs come back as a blob and are copied next to the cases
    for cases in CASES + FIXTURE_CASES:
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
