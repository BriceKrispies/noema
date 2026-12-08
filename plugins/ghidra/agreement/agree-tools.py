"""Helpers of plugins/ghidra/agreement/run.sh (WG-6578), run with `python -I`.

    agree-tools.py prep CASES LINKMAP OUT       append each case's RVA (from the link map) to the case line
    agree-tools.py gcc COMMIT HARNESS.c OUT     the JSON-RPC lines that compile the native harness: the pinned MinGW gcc
                                                tool object of the valley build (its link tool, one source) and the run
    agree-tools.py blob ANSWER                  sha256 of the first output blob of the last answer
The image base is 0x140000000 (the exe's preferred base, `noema-ghidra check` compares it with the PE header)."""
import json, sys

BASE = 0x140000000


def prep(cases, linkmap, out):
    syms = {}
    for line in open(linkmap, encoding="utf-8", errors="replace"):
        w = line.split()
        if len(w) == 2 and w[0].startswith("0x0000000") and w[1].startswith("nyn."):
            syms.setdefault(w[1], int(w[0], 16))
    miss = 0
    with open(out, "w", newline="\n") as f:
        for line in open(cases, encoding="utf-8"):
            w = line.split()
            if w[0] not in syms:
                miss += 1
                continue
            f.write(line.rstrip("\n") + " %x\n" % (syms[w[0]] - BASE))
    print("cases written; symbols missing from the link map:", miss)


def gcc(commit, harness, out):
    tool = None
    for l in open(commit, encoding="utf-8"):
        for o in json.loads(l)["params"]["ops"]:
            if isinstance(o, dict) and "put" in o and o["put"][0] == "tool.mingw-gcc-link":
                tool = o["put"][1]["tool"]
    keep = [a for a in tool["args"] if a[0].get("lit") in ("-fno-use-linker-plugin", "-nostdinc", "-isystem", "-B", "-L")]
    libs = [a for a in tool["args"] if str(a[0].get("lit", "")).startswith("-l")]
    tool["name"] = "ghidra-harness-gcc"
    tool["args"] = [[{"lit": "-O1"}]] + keep + [[{"in": None}], [{"lit": "-o"}], [{"out": None}]] + libs
    commit_req = {"jsonrpc": "2.0", "id": 1, "method": "txn.commit",
                  "params": {"message": "the valley build's pinned gcc as the native-harness compiler",
                             "ops": [{"put": ["tool.ghidra-harness-gcc", {"tool": tool}]}]}}
    run = {"jsonrpc": "2.0", "id": 2, "method": "tool.run",
           "params": {"tool": "tool.ghidra-harness-gcc", "values": ["in/harness.c", "out/harness.exe"],
                      "inputs": {"in/harness.c": open(harness, encoding="utf-8").read()},
                      "grants": [{"kind": "host.tool.run", "scope": {"path": "tool.ghidra-harness-gcc"}}]}}
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write(json.dumps(commit_req) + "\n" + json.dumps(run) + "\n")


def blob(answer):
    r = json.loads(open(answer, encoding="utf-8").read().splitlines()[-1])["result"]
    print(r["outcome"], r.get("exitCode"), (r.get("stderr") or "")[:800].replace("\n", " "), file=sys.stderr)
    print(r["outputs"][0]["sha256"] if r.get("outputs") else "")


{"prep": lambda: prep(*sys.argv[2:5]), "gcc": lambda: gcc(*sys.argv[2:5]), "blob": lambda: blob(sys.argv[2])}[sys.argv[1]]()
