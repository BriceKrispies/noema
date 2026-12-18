"""Blind probes of already certified files. These observations award no credit.

Record the SHA-256 of the batch before either role starts. The batch names a
pinned policy and formal report and contains a list of {id,path,inputs,changes}.
Use observe to create the producer seal, record both salted hashes before
reveal, then judge to authenticate both answers and repeat the measurements.
The caller supplies the trusted repository and verifier, never the batch.
For separate certificates use --out for the formal pair and --capture for
the original inventory in both modes. Keep the producer seal outside both.
"""
import argparse
from pathlib import Path
import re
import runpy

from formal_replay import _request, _worker
from inventory_audit import authenticate, encode, git_sources, parse, verified_result
from inventory_native import _digest
from inventory_store import capture_history, digest, require, snapshot

HERE = Path(__file__).resolve().parent
BLIND = runpy.run_path(str(HERE / "check-blind-lean.py"))
FILES = runpy.run_path(str(HERE / "check-formal-files.py"))


def change(req, variant):
    """Perturb one premise while leaving the rest of the request fixed."""
    if variant == "original":
        return req
    if variant == "missingOutput":
        return dict(req, outputs=req["outputs"][:-1])
    if variant == "wrongSource":
        return dict(req, source=req["source"] + "20")
    if variant == "staleObject":
        key = req["outputs"][-1]
        return dict(req, objects=[(k, v + "00" if k == key else v) for k, v in req["objects"]])
    if variant == "wrongCompiler":
        return dict(req, compiler=req["compiler"] + "-changed")
    if variant == "differentExclusions":
        return dict(req, exclusions=req["exclusions"] + ["extra/"])
    raise ValueError("unknown negative control")


def observe(batch, args):
    subject = FILES["CENSUS"]["select_subject"](args.subject, args.repo, args.lean)
    pinned = FILES["CENSUS"]["pinned"]
    policy = pinned(args.policy, batch["policy"])
    require(encode(policy["checker"]) == encode(FILES["checker"]()), "changed proof worker")
    base = policy["inventory"]
    FILES["CENSUS"]["check_selection"](base, subject)
    folder, summary = FILES["read_formal"](args, base, batch["report"])
    require(summary["policySha256"] == batch["policy"] and summary["commit"] == batch["commit"]
            == base["commit"] and summary["root"] == batch["root"] == base["root"], "wrong subject")
    if getattr(args, "capture", None) is not None:
        if args.mode == "observe":
            parent = args.producer.parent.resolve(strict=True)
            require(not any(FILES["inside"](parent, root) for root in (folder, args.out)),
                    "producer seal overlaps retained evidence")
        require(_digest(args.out / "formal.jsonl") == summary["graphSha256"], "changed formal table")
    doc = pinned(folder / "report.json", summary["inventorySha256"])
    rpc = verified_result(parse((folder / "response.json").read_bytes()))
    require(digest(encode(rpc)) == doc["reportSha256"] and rpc["snapshot"] == doc["snapshot"]
            == summary["snapshot"], "changed reply")
    tree, files, sources, _ = git_sources(args.repo.resolve(), base["commit"], base["exclusions"])
    require(tree == base["tree"], "wrong Git tree")
    FILES["CENSUS"]["anchor"](base, args.lean, args.repo.resolve(), files, sources, subject, args.role_pin)
    entries = {e["path"]: e for e in rpc["entries"]}
    requests = []
    tasks = batch["tasks"]
    require(tasks and len({t["id"] for t in tasks}) == len(tasks), "empty or duplicate challenge")
    with snapshot(folder / "store.db", 2, doc["snapshot"], base["foundation"],
                  history_pin=capture_history(doc)) as (ids, get):
        authenticate(rpc, repo=base["repo"], commit=base["commit"], tree=tree, files=files,
                     sources=sources, exclusions=base["exclusions"], tool_hashes=base["toolHashes"],
                     ids=ids, get=get)
        for t in tasks:
            p = t["path"]
            require(p in summary["closedPaths"] and t["changes"] and t["changes"][0] == "original"
                    and all(type(n) is int for n in t["inputs"]), "invalid challenge")
            req = _request(entries[p], sources[p], rpc, ids, get, policy["claims"][p], t["inputs"])
            requests.extend(change(req, v) for v in t["changes"])
    answers = iter(_worker(requests))
    result = {}
    for t in tasks:
        outcomes = [next(answers) for _ in t["changes"]]
        first = outcomes[0]
        require(first is not None, "original refused")
        calls = first[-1] if t["inputs"] else []
        require(len(calls) == len(t["inputs"]), "missing input observation")
        result[t["id"]] = [calls, [v is not None for v in outcomes]]
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["observe", "judge"])
    for arg in ("batch", "producer", "policy", "out", "lean", "repo"):
        parser.add_argument("--" + arg, type=Path, required=True)
    parser.add_argument("--reviewer", type=Path)
    parser.add_argument("--capture", type=Path, help="original inventory for separate certificates")
    parser.add_argument("--subject", nargs=2, metavar=("BIN", "SHA256"))
    parser.add_argument("--role-pin", help="independent role authority SHA-256 for a classified inventory")
    parser.add_argument("--pins", nargs="+", required=True)
    args = parser.parse_args()
    challenge(args, observe)


def challenge(args, run):
    """Commit or re-run one pinned, independently specified observation batch."""
    require(len(args.pins) == (1 if args.mode == "observe" else 3), "wrong number of pins")
    raw = args.batch.read_bytes()
    require(digest(raw) == args.pins[0], "changed challenge")
    batch = parse(raw)
    if args.mode == "observe":
        BLIND["seal"](args.producer, "producer", args.pins[0], run(batch, args))
        return
    seals = [args.reviewer.read_bytes(), args.producer.read_bytes()]
    require([digest(s) for s in seals] == args.pins[1:], "changed seals")
    records = [parse(s) for s in seals]
    for role, rec in zip(("reviewer", "producer"), records, strict=True):
        require(set(rec) == {"batch", "salt", "role", "answers"} and rec["batch"] == args.pins[0]
                and rec["role"] == role and re.fullmatch("[0-9a-f]{64}", rec["salt"]), "bad seal")
    expected = encode(run(batch, args))
    require(all(encode(rec["answers"]) == expected for rec in records), "blind disagreement")
    print(encode(dict(ok=True, pins=args.pins, commit=batch["commit"], root=batch["root"],
                      inputs=sum(len(t["inputs"]) for t in batch["tasks"]),
                      challenges=sum(len(t["changes"]) for t in batch["tasks"]))).decode())


if __name__ == "__main__":
    main()
