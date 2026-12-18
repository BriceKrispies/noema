"""Check a local library family against an authenticated full-root inventory.

Prepare a policy with an external inventory report pin, a selection document
{manifests, lock, other, selections, targetManifests}, and a trusted Cargo executable. Each
optional selection names a manifest, complete positive target facts, a defaults
switch and requested root features. An optional registry map associates exact
source IDs with absolute directories containing local crate archives.
For a production build include binaries [{"selection":0,"name":"nsyn-export"}],
the manifest in targetManifests, its Cargo.lock in other, all native rustc
cfg facts in the indexed selection, and --repo at preparation. Use the trusted
toolchain binaries directly. --rustc defaults to cargo's sibling rustc. The standard
registry/cache/<id> and registry/src/<id> layout is required. Freeze the resulting
policy hash outside the evidence directory before running check. This is a
partial build-input witness, never a closure verdict. Only use trusted tools.
For an inventory captured with an explicit installation, pass the same
--subject ABSOLUTE_BIN SHA256 and --repo at preparation, check and challenge.
"""
import argparse
from pathlib import Path
import runpy
import sqlite3
import subprocess
import sys

import cargo_archives
import cargo_items
import cargo_requirements
import cargo_targets
from cargo_observer import compare, native_probe, observe_binary, tomllib
from inventory_products import supplement
from inventory_roles import check_roles
from formal_replay import HERE, LIB, TEXT, SYNTAX as SYNTAX_EXE, _syntax, run_worker
from inventory_audit import authenticate, encode, git_sources, parse, verified_result
from inventory_compare import _pinned, runtime_images
from inventory_native import _digest
from inventory_store import Reader, capture_history, digest, require, snapshot

FILES = runpy.run_path(str(HERE / "check-formal-files.py"))
CENSUS = FILES["CENSUS"]
SYNTAX = "elaborator:syntax"


def checker(args, base, plan):
    # bindings() starts Lean. Resolve and separate every selected observer
    # before that first subprocess, even when the policy is being prepared.
    require(not args.subject or args.repo is not None, "explicit installation requires --repo")
    subject = CENSUS["select_subject"](args.subject, args.repo, args.lean)
    CENSUS["check_selection"](base, subject)
    scripts = (Path(__file__), HERE / "check-formal-files.py", HERE / "BuildReplay.lean",
               HERE / "cargo_observer.py", HERE / "cargo_lock.py", HERE / "cargo_archives.py",
               HERE / "cargo_products.py", HERE / "cargo_items.py", HERE / "formal_replay.py",
               HERE / "inventory_products.py", HERE / "inventory_ownership.py",
               HERE / "inventory_artifacts.py", HERE / "InventoryArtifacts.lean",
               HERE / "cargo_requirements.py", HERE / "cargo_targets.py", HERE / "challenge-build-inputs.py",
               HERE / "challenge-formal-files.py", HERE / "check-blind-lean.py")
    parser = Path(tomllib.__file__).resolve(strict=True).parent
    if subject.pin:
        require(_digest(subject.exe) == base["tools"]["executable"] and
                _digest(subject.catalog) == base["tools"]["catalog"], "different inventory executable or catalog")
        tools = [args.cargo]
        if plan.get("binaries") or args.rustc is not None:
            tools.append(_rustc(args))
        subject.separate_observers([*tools, *scripts, parser, SYNTAX_EXE])
        subject.check_libraries(parser)
    require((LIB / "NoemaDist/CargoProof.olean").is_file(), "missing build replay library")
    parser_files = {p.relative_to(parser).as_posix(): _digest(p) for p in parser.rglob("*")
                    if p.is_file() and p.suffix in (".py", ".so", ".pyd")}
    require(parser_files, "unbound TOML decoder")
    return dict(compiler=CENSUS["bindings"](args.lean, subject), verifier=FILES["checker"](),
                cargo=_digest(args.cargo), toml=parser_files, scripts={p.name: _digest(p) for p in scripts})


def paths(plan):
    require(type(plan) is dict and set(plan) - {"selections", "targetManifests", "binaries"}
            == {"manifests", "lock", "other"}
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
    binaries = plan.get("binaries", [])
    require(type(binaries) is list and len({encode(b) for b in binaries}) == len(binaries),
            "invalid or duplicate binary request")
    for b in binaries:
        require(type(b) is dict and set(b) == {"selection", "name"} and type(b["selection"]) is int
                and 0 <= b["selection"] < len(selections) and type(b["name"]) is str,
                "invalid production binary")
        p = selections[b["selection"]]["manifest"]
        require(p in targets and p.removesuffix("Cargo.toml") + "Cargo.lock" in selected,
                "production manifest and lock must both be replayed")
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
                targetManifests=plan.get("targetManifests", []), binaries=plan.get("binaries", []))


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
        pkg = tomllib.loads(regular[p].decode())["package"]
        require(actual["package"] == [pkg["name"], pkg["version"]], "wrong selected package")
        checked.append(dict(query=query, package=actual["package"], **projection))
    return checked


def binaries(args, plan, regular, registries):
    return [observe_binary(args.repo, regular, b["name"], plan["selections"][b["selection"]],
                           registries, args.lean) for b in plan.get("binaries", [])]


def _rustc(args):
    cargo = args.cargo.resolve(strict=True)
    compiler = getattr(args, "rustc", None) or cargo.with_name("rustc" + cargo.suffix)
    return compiler.resolve(strict=True)


def rust_owners(observed, rpc, regular, ids, get, probe):
    if not observed:
        return []
    worker = _digest(SYNTAX_EXE)
    require(worker in rpc["toolHashes"], "unbound Rust syntax worker")
    data = subprocess.run([SYNTAX_EXE, "kinds", "--grammar", "rust"], capture_output=True,
                          check=True, timeout=30).stdout
    kinds = []
    for line in data.decode().splitlines():
        code, named, kind = line.split("\t", 2)
        require(code == str(len(kinds)) and named in ("0", "1"), "invalid Rust grammar table")
        kinds.append(kind if named == "1" else "")
    require(kinds and _digest(SYNTAX_EXE) == worker, "missing or changed Rust syntax worker")
    entries = {e["path"]: e for e in rpc["entries"]}
    owners, trees = {}, {}
    for path in sorted({s["path"] for b in observed for s in b["sources"] if s["path"].endswith(".rs")}):
        entry = entries[path]
        tree = "syn.tree:rust:" + digest(regular[path])
        step, = [s for s in entry["steps"] if s["plugin"] == SYNTAX]
        require([o["id"] for o in step["outputs"]] == ["syn.EncodedTree", tree],
                "unowned Rust syntax " + path)
        raw, = Reader(get(tree, ids[tree])).value("syn.EncodedTree")
        require(raw.hex() == _syntax(regular[path], rpc, "rust"), "stale Rust syntax tree " + path)
        trees[path] = cargo_targets.syntax_tree(raw, regular[path], kinds)
        owners[path] = dict(path=path, mode=entry["mode"], source=entry["source"], tree=tree,
                            content=ids[tree], grammarSha256=digest(data), configurations=[])
    require(_digest(SYNTAX_EXE) == worker, "Rust syntax worker changed during replay")
    for binary in observed:
        binding = digest(encode(binary))
        for path, projection in cargo_items.select(binary, regular, trees, probe).items():
            owners[path]["configurations"].append(dict(binarySha256=binding, **projection))
    return list(owners.values())


def check(args, policy):
    require(policy["version"] == 1, "unsupported build policy")
    plan = policy["selection"]
    doc = _pinned(args.out / "report.json", policy["inventory"])
    base = doc["policy"]
    require(encode(checker(args, base, plan)) == encode(policy["checker"]), "changed build verifier")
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
    check_roles(base, files, sources, args.role_pin)
    regular = {p: sources[p] for p, (mode, _) in files.items() if mode in ("100644", "100755")}
    require(len(regular) == len(files), "build topology includes nonregular files")
    with snapshot(args.out / "store.db", 2, doc["snapshot"], base["foundation"],
                  history_pin=capture_history(doc)) as (ids, get):
        authenticate(rpc, repo=base["repo"], commit=base["commit"], tree=tree, files=files,
                     sources=sources, exclusions=base["exclusions"], tool_hashes=base["toolHashes"],
                     ids=ids, get=get)
        batch = request(plan, rpc, regular, ids, get)
        observed_bins = binaries(args, plan, regular, policy["registries"])
        require([digest(encode(b)) for b in observed_bins] == policy.get("binaryPins", []),
                "production Cargo observation changed")
        probe = None
        if observed_bins:
            probe = native_probe(_rustc(args), policy["rustc"]["sha256"])
            require(encode(probe) == encode(policy["rustc"]), "changed native compiler configuration")
        owners = rust_owners(observed_bins, rpc, regular, ids, get, probe)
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
    for query, binary, root in zip(batch["binaries"], observed_bins, result["binaryRoots"], strict=True):
        config = configs[query["selection"]]
        require(root == [binary["target"]["path"], binary["lock"], binary["units"][binary["root"]]["lockIndex"]]
                and binary["package"] == config["package"] and binary["target"] in products[binary["manifest"]]
                and binary["lock"] in graphs and all(binary["configuration"][k] == config[k]
                for k in ("features", "activatedDependencies", "requirements")), "wrong replayed binary")
    observed = compare(args.cargo, policy["checker"]["cargo"], result["packages"], regular)
    require(encode(checker(args, base, plan)) == encode(policy["checker"]), "changed verifier")
    ownership = supplement((args.out / "ownership.json").read_bytes(), doc, observed_bins, owners,
                           args.role_pin, rpc=rpc,
                           runtime_images=runtime_images(args.out, doc["policy"])) if observed_bins else None
    return dict(policySha256=args.pin, inventorySha256=policy["inventory"], root=base["root"],
                productOwnership=ownership,
                commit=base["commit"], snapshot=doc["snapshot"], requestSha256=digest(encode(batch)),
                documents=paths(plan), localMetadata=observed, lockGraphs=graphs, directRequirements=configs,
                targets=products, binaries=observed_bins, rustOwners=owners, rustc=probe,
                rules=["NoemaDist.CargoProof.check_sound", "NoemaDist.CargoProof.checkLock_sound",
                       "NoemaDist.StructuredProof.check_sound", "NoemaDist.CargoProof.syntaxCheck_sound",
                       "DataFormats.CargoRequirements.check_sound", "DataFormats.CargoRequirements.activation_sound",
                       "DataFormats.CargoTargets.check_sound"],
                scope="Rust source items are classified by native cfg before macro expansion. "
                      "Transitive feature resolution, compiler provenance, linking, execution and behavior "
                      "remain unproved.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_subparsers(dest="mode", required=True)
    for mode in ("prepare", "check"):
        sub = modes.add_parser(mode)
        for name in ("lean", "cargo", "policy", "out"):
            sub.add_argument("--" + name, type=Path, required=True)
        sub.add_argument("--rustc", type=Path)
        sub.add_argument("--subject", nargs=2, metavar=("BIN", "SHA256"))
        if mode == "prepare":
            sub.add_argument("--repo", type=Path)
            sub.add_argument("--selection", type=Path, required=True)
            sub.add_argument("--registry-map", type=Path)
            sub.add_argument("--report-pin", required=True)
        else:
            sub.add_argument("--repo", type=Path, required=True)
            sub.add_argument("--pin", required=True)
            sub.add_argument("--role-pin", help="independent role authority SHA-256 for a classified inventory")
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
                      checker=checker(args, doc["policy"], plan))
        if plan.get("binaries"):
            require(args.repo is not None, "binary observation requires --repo")
            base = doc["policy"]
            tree, files, regular, _ = git_sources(args.repo.resolve(), base["commit"], base["exclusions"])
            require(tree == base["tree"] and all(m in ("100644", "100755") for m, _ in files.values()),
                    "wrong or nonregular build tree")
            rustc = _rustc(args)
            policy["rustc"] = native_probe(rustc, _digest(rustc))
            policy["binaryPins"] = [digest(encode(b)) for b in binaries(args, plan, regular, registries)]
        result = dict(pin=FILES["write_new"](args.policy, policy), selected=selected, root=doc["root"])
    else:
        result = check(args, CENSUS["pinned"](args.policy, args.pin))
    print(encode(result).decode())


if __name__ == "__main__":
    try:
        main()
    except (ValueError, TypeError, KeyError, OSError, IndexError, sqlite3.Error, subprocess.SubprocessError) as exc:
        sys.exit("build replay refused: " + str(exc)[:1600])
