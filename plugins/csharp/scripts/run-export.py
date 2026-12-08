#!/usr/bin/env python3
"""Run the C# export tool (WG-6542) through the Noema RPC: the sources go in as text inputs, the export comes back
as a hashed output blob, and is copied to the file named on the command line.

    python -I plugins/csharp/scripts/run-export.py REV OUT.nsem

REV is the revision the tool objects were committed at (scripts/export-quarry.sh writes out/csharp/tools.jsonl).
The inputs are the exporter project (plugins/csharp/exporter/NoemaCsExport, without its bin and obj) and the
corpus solution (corpus/dotnet, without bin and obj) and corpus/db/schema.sql, at the same relative paths, so
the project references resolve inside the work directory exactly as in the repository.
"""
import json, os, shutil, subprocess, sys

NOEMA = os.environ.get("NOEMA", ".lake/build/bin/noema.exe")
TREES = ["plugins/csharp/exporter/NoemaCsExport", "corpus/dotnet"]
EXTRA = ["corpus/db/schema.sql"]
TOOLS = "out/csharp/tools.jsonl"

def gather():
    inputs = {}
    for root in TREES:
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

def main():
    rev, out = int(sys.argv[1]), sys.argv[2]
    inputs = gather()
    values = ["plugins/csharp/exporter/NoemaCsExport/NoemaCsExport.csproj", "out/build.log", "out/export.nsem"]
    req = {"jsonrpc": "2.0", "id": 2, "method": "tool.run",
           "params": {"tool": "tool.dotnet-quarry-export", "rev": rev, "values": values, "inputs": inputs,
                      "grants": [{"kind": "host.tool.run", "scope": "any"}]}}
    # the tool objects are committed in the same RPC session first (the revision is per session)
    commit = open(TOOLS, encoding="utf-8").read()
    p = subprocess.run([NOEMA, "--permit", '[{"kind":"host.tool.run","scope":"any"}]', "rpc"],
                       input=(commit + json.dumps(req) + "\n").encode("utf-8"), capture_output=True, timeout=900)
    lines = p.stdout.decode("utf-8").strip().splitlines()
    print("commit reply:", lines[0][:300])
    reply = json.loads(lines[-1])
    res = reply.get("result", reply)
    print("outcome:", res.get("outcome"), "exit:", res.get("exitCode"))
    if res.get("outcome") != "ran" or res.get("exitCode") != 0:
        for o in res.get("outputs") or []:
            if o["path"].endswith("build.log"):
                print("build log (tail):")
                print(open(o["blob"], encoding="utf-8", errors="replace").read()[-6000:])
        print("stdout:", (res.get("stdout") or "")[-3000:])
        print("stderr:", (res.get("stderr") or "")[-3000:])
        print("reply:", json.dumps(reply)[:1500])
        sys.exit(1)
    outs = res.get("outputs") or []
    for o in outs:
        print("output", o["path"], o["sha256"], o["size"])
    o = [x for x in outs if x["path"].endswith("export.nsem")][0]
    shutil.copyfile(o["blob"], out)
    print("wrote", out)

main()
