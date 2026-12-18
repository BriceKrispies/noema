"""Commit or judge blind lock graph probes and authenticated local selections.

Use a frozen batch naming the exact policy, commit, root and a nonempty task
list. Every task has an id, inputs (TOML lock strings) and changes (queries
for outgoing edges, target kinds or active direct requirements). These pointwise comparisons
are separate from the proofs and confer no coverage.
Repeat the inventory's explicit --subject ABSOLUTE_BIN SHA256 when applicable.
"""
import argparse
from pathlib import Path
import runpy

import cargo_lock
from formal_replay import HERE, run_worker
from inventory_store import require

BUILD = runpy.run_path(str(HERE / "check-build-inputs.py"))
CHALLENGE = runpy.run_path(str(HERE / "challenge-formal-files.py"))


def query(result, rows, item):
    kind, key = item
    if kind == "edges":
        return [d[0] for d in rows[key]["dependencies"]]
    if kind == "targets":
        return [t["kind"] for t in result["targets"][key]]
    if kind == "active":
        require(type(key) is int and key >= 0, "invalid selection index")
        config = result["directRequirements"][key]
        return sorted(r["name"] for r in config["requirements"])
    raise ValueError("unknown build probe")


def observe(batch, args):
    args.pin = batch["policy"]
    policy = BUILD["CENSUS"]["pinned"](args.policy, args.pin)
    result = BUILD["check"](args, policy)
    require(batch["commit"] == result["commit"] and batch["root"] == result["root"], "wrong subject")
    rows = {p["manifest"]: p for p in result["localMetadata"]}
    tasks = batch["tasks"]
    require(tasks and len({t["id"] for t in tasks}) == len(tasks), "empty or repeated task")
    docs = [raw for t in tasks for raw in t["inputs"]]
    require(docs and all(type(s) is str for s in docs), "expected lock documents")
    outcomes = iter(run_worker(docs, "BuildReplay.lean", "--lock-probes"))
    answers = {}
    for task in tasks:
        probes = []
        for text in task["inputs"]:
            graph = next(outcomes)
            if graph is None:
                try:
                    cargo_lock.project(text.encode())
                except ValueError:
                    probes.append(None)
                    continue
                raise ValueError("independent decoder accepted a rejected input")
            cargo_lock.verify(text.encode(), graph)
            probes.append([node["dependencies"] for node in graph])
        edges = [query(result, rows, item) for item in task["changes"]]
        answers[task["id"]] = [probes, edges]
    return answers


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["observe", "judge"])
    for name in ("repo", "out", "policy", "lean", "cargo", "producer", "batch"):
        parser.add_argument("--" + name, type=Path, required=True)
    parser.add_argument("--reviewer", type=Path)
    parser.add_argument("--rustc", type=Path)
    parser.add_argument("--subject", nargs=2, metavar=("BIN", "SHA256"))
    parser.add_argument("--role-pin", help="independent role authority SHA-256 for a classified inventory")
    parser.add_argument("--pins", nargs="+", required=True)
    args = parser.parse_args()
    args.cargo = args.cargo.resolve(strict=True)
    CHALLENGE["challenge"](args, observe)


if __name__ == "__main__":
    main()
