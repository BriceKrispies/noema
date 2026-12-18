"""Check a local library family against an authenticated full-root inventory.

Prepare a policy with an external inventory report pin, a selection document
{manifests, lock, other, selections, targetManifests}, and a trusted Cargo executable. Each
optional selection names a manifest, complete positive target facts, a defaults
switch and requested root features. An optional registry map associates exact
source IDs with absolute directories containing local crate archives. Freeze the resulting
policy hash outside the evidence directory before running check. This is a
partial build-input witness, never a closure verdict. Only use trusted tools.
"""
import argparse
from pathlib import Path
import runpy
import sqlite3
import subprocess
import sys

import cargo_archives
import cargo_requirements
import cargo_targets
from cargo_observer import compare, tomllib
from formal_replay import HERE, LIB, TEXT, _syntax, run_worker
from inventory_audit import authenticate, encode, git_sources, parse, verified_result
from inventory_compare import _pinned
from inventory_native import _digest
from inventory_store import digest, require, snapshot

FILES = runpy.run_path(str(HERE / "check-formal-files.py"))
CENSUS = FILES["CENSUS"]
SYNTAX = "elaborator:syntax"


def checker(lean, cargo):
    require((LIB / "NoemaDist/CargoProof.olean").is_file(), "missing build replay library")
    parser = Path(tomllib.__file__).resolve(strict=True).parent
    parser_files = {p.relative_to(parser).as_posix(): _digest(p) for p in parser.rglob("*")
                    if p.is_file() and p.suffix in (".py", ".so", ".pyd")}
    require(parser_files, "unbound TOML decoder")
    return dict(compiler=CENSUS["bindings"](lean), verifier=FILES["checker"](),
                cargo=_digest(cargo), toml=parser_files, scripts={p.name: _digest(p) for p in
                (Path(__file__), HERE / "check-formal-files.py", HERE / "BuildReplay.lean",
                 HERE / "cargo_observer.py", HERE / "cargo_lock.py", HERE / "cargo_archives.py",
                 HERE / "cargo_requirements.py", HERE / "cargo_targets.py", HERE / "challenge-build-inputs.py",
                 HERE / "challenge-formal-files.py", HERE / "check-blind-lean.py")})


def paths(plan):
    require(type(plan) is dict and set(plan) - {"selections", "targetManifests"} == {"manifests", "lock", "other"}
            and type(plan["manifests"]) is list and plan["manifests"]
            and type(plan["other"]) is list, "invalid selection")
    selected = [*plan["manifests"], plan["lock"], *plan["other"]]
    require(all(type(p) is str and p for p in selected) and len(selected) == len(set(selected)),
            "empty or duplicate path")
    targets = plan.get("targetManifests", [])
    require(type(targets) is list and len(set(targets)) == len(targets)
            and all(p in selected and p.split("/")[-1] == "Cargo.toml" for p in targets),
            "unexpected target manifest")
    selections = plan.get("selections", [])
    require(type(selections) is list and len({encode(s) for s in selections}) == len(selections),
            "ambiguous root configurations")
    for s in selections:
        require(type(s) is dict and set(s) == {"manifest", "facts", "defaults", "requested"}
                and s["manifest"] in selected and s["manifest"].split("/")[-1] == "Cargo.toml"
                and type(s["defaults"]) is bool and type(s["requested"]) is list and type(s["facts"]) is list,
                "unexpected root configuration")
    return selected


def request(plan, rpc, regular, ids, get):
    objects = {}
    entries = {e["path"]: e for e in rpc["entries"]}
    require(len(entries) == len(rpc["entries"]) and set(paths(plan)) <= regular.keys(),
            "duplicate entry or nonregular input")

    def document(path):
        src = regular[path]
        sha = digest(src)
        entry = entries[path]
        steps = {s["plugin"]: s for s in entry["steps"]}
        require(entry["sha256"] == sha and entry["level"] == "meaning"
                and entry["exactWrite"] is True and entry["writer"] == TEXT
                and len(steps) == len(entry["steps"]) and set(steps) in ({TEXT}, {TEXT, SYNTAX}),
                "unexpected build reader for " + path)

        def outputs(plugin):
            step = steps[plugin]
            require(not step["reads"] and step["level"] == ("meaning" if plugin == TEXT else "syntax"),
                    "unexpected build dependency")
            keys = []
            for out in step["outputs"]:
                key, cid = out["id"], out["content"]
                raw = get(key, cid)
                # Independent schemas can emit the same type. Preserve every
                # occurrence in order. Only the live lookup table is unique.
                require(ids[key] == cid == digest(raw) and objects.setdefault(key, raw.hex()) == raw.hex(),
                        "stale or conflicting build object")
                keys.append(key)
            require(keys, "empty build step")
            return keys

        parsed = None
        if SYNTAX in steps:
            grammar = "json" if path.endswith(".json") else "toml"
            keys = outputs(SYNTAX)
            require(keys == ["syn.EncodedTree", f"syn.tree:{grammar}:{sha}"], "wrong syntax outputs")
            parsed = [_syntax(src, rpc, grammar), keys]
        return dict(path=path, source=src.hex(), outputs=outputs(TEXT), parsed=parsed)

    manifests = [document(p) for p in plan["manifests"]]
    lock = document(plan["lock"])
    other = [document(p) for p in plan["other"]]
    return dict(files=sorted(regular), objects=sorted(objects.items()), manifests=manifests,
                lock=lock, other=other, selections=plan.get("selections", []),
                targetManifests=plan.get("targetManifests", []))


def selections(batch, result, regular):
    checked = []
    for query, actual in zip(batch["selections"], result["selections"], strict=True):
        p = query["manifest"]
        require(actual["manifest"] == p and type(actual["active"]) is list
                and all(type(x) is str for x in actual["active"]), "wrong feature response")
        seen = set(actual["active"])
        require(len(seen) == len(actual["active"]), "noncanonical activated feature set")
        projection = dict(features=sorted(s for s in seen if not s.startswith("dep:")),
                          activatedDependencies=sorted(s[4:] for s in seen if s.startswith("dep:")),
                          requirements=actual["requirements"])
        cargo_requirements.verify(p, regular[p], query["facts"], query["defaults"], query["requested"],
                                  projection)
        checked.append(dict(query=query, **projection))
    return checked


def check(args, policy):
    require(policy["version"] == 1 and encode(checker(args.lean, args.cargo)) == encode(policy["checker"]),
            "changed build verifier")
    plan = policy["selection"]
    doc = _pinned(args.out / "report.json", policy["inventory"])
    base = doc["policy"]
    require(sorted(base["assumptions"]) == ["Classical.choice", "Quot.sound", "propext"],
            "unexpected assumptions")
    current = policy["checker"]["compiler"]
    require(base["tools"]["compiler"] == current["tools"]["compiler"]
            and base["observers"]["leanImports"] == current["observers"]["leanImports"],
            "different Lean installation")
    rpc = verified_result(parse((args.out / "response.json").read_bytes()))
    require(digest(encode(rpc)) == doc["reportSha256"] and rpc["snapshot"] == doc["snapshot"]
            and rpc["root"] == base["root"] and encode(rpc["revision"]) == b"2", "changed reply")
    tree, files, sources, skipped = git_sources(args.repo.resolve(), base["commit"], base["exclusions"])
    require(tree == base["tree"] and len(files) == base["files"] and skipped == base["excludedCounts"],
            "changed build scope")
    regular = {p: sources[p] for p, (mode, _) in files.items() if mode in ("100644", "100755")}
    require(len(regular) == len(files), "build topology includes nonregular files")
    with snapshot(args.out / "store.db", 2, doc["snapshot"], base["foundation"]) as (ids, get):
        authenticate(rpc, repo=base["repo"], commit=base["commit"], tree=tree, files=files,
                     sources=sources, exclusions=base["exclusions"], tool_hashes=base["toolHashes"],
                     ids=ids, get=get)
        batch = request(plan, rpc, regular, ids, get)
    result, = run_worker([batch], "BuildReplay.lean")
    require(type(result) is dict and result["lock"] == plan["lock"]
            and result["documents"] == plan["other"]
            and [p["manifest"] for p in result["packages"]] == plan["manifests"],
            "build replay refused or changed selection")
    locks = [p for p in [plan["lock"], *plan["other"]] if p.split("/")[-1] == "Cargo.lock"]
    require([p for p, _ in result["graphs"]] == locks, "missing or reordered lock graph")
    graphs = {}
    for p, nodes in result["graphs"]:
        archives = cargo_archives.check(regular[p], nodes, policy["registries"])
        graphs[p] = dict(sha256=digest(encode(nodes)), packages=len(nodes),
                         edges=sum(len(n["dependencies"]) for n in nodes),
                         registry=sum(n["source"] is not None for n in nodes), archives=archives)
    configs = selections(batch, result, regular)
    require([p for p, _ in result["targets"]] == batch["targetManifests"], "wrong target selection")
    products = {p: cargo_targets.verify(batch["files"], p, regular[p], ts) for p, ts in result["targets"]}
    observed = compare(args.cargo, policy["checker"]["cargo"], result["packages"], regular)
    require(encode(checker(args.lean, args.cargo)) == encode(policy["checker"]), "changed verifier")
    return dict(policySha256=args.pin, inventorySha256=policy["inventory"], root=base["root"],
                commit=base["commit"], snapshot=doc["snapshot"], requestSha256=digest(encode(batch)),
                documents=paths(plan), localMetadata=observed, lockGraphs=graphs, directRequirements=configs,
                targets=products,
                rules=["NoemaDist.CargoProof.check_sound", "NoemaDist.CargoProof.checkLock_sound",
                       "NoemaDist.StructuredProof.check_sound", "NoemaDist.CargoProof.syntaxCheck_sound",
                       "DataFormats.CargoRequirements.check_sound", "DataFormats.CargoRequirements.activation_sound",
                       "DataFormats.CargoTargets.check_sound"],
                scope="Typed inputs, lock edges, direct selections and archive observations. Build and execution remain open.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_subparsers(dest="mode", required=True)
    for mode in ("prepare", "check"):
        sub = modes.add_parser(mode)
        for name in ("lean", "cargo", "policy", "out"):
            sub.add_argument("--" + name, type=Path, required=True)
        if mode == "prepare":
            sub.add_argument("--selection", type=Path, required=True)
            sub.add_argument("--registry-map", type=Path)
            sub.add_argument("--report-pin", required=True)
        else:
            sub.add_argument("--repo", type=Path, required=True)
            sub.add_argument("--pin", required=True)
    args = parser.parse_args()
    args.cargo = args.cargo.resolve(strict=True)
    if args.mode == "prepare":
        plan = parse(args.selection.read_bytes())
        selected = paths(plan)
        doc = _pinned(args.out / "report.json", args.report_pin)
        require(set(selected) <= doc["paths"].keys(), "selection outside inventory")
        registries = parse(args.registry_map.read_bytes()) if args.registry_map else {}
        require(type(registries) is dict and all(type(v) is str and Path(v).is_absolute()
                                                for v in registries.values()), "invalid registry map")
        policy = dict(version=1, inventory=args.report_pin, selection=plan, registries=registries,
                      checker=checker(args.lean, args.cargo))
        result = dict(pin=FILES["write_new"](args.policy, policy), selected=selected, root=doc["root"])
    else:
        result = check(args, CENSUS["pinned"](args.policy, args.pin))
    print(encode(result).decode())


if __name__ == "__main__":
    try:
        main()
    except (ValueError, TypeError, KeyError, OSError, IndexError, sqlite3.Error, subprocess.SubprocessError) as exc:
        sys.exit("build replay refused: " + str(exc)[:1600])
