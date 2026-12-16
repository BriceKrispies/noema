"""Prepare candidate blind challenges for source record projections in a trusted built checkout.

Use --module repeatedly to narrow the checked-definition catalog. The local
build is used for discovery only. Review inventory.json and the batches before
freezing their hashes. No calls, answers, independent checks or proofs are made
here. Keep this directory private and outside the checkout.
"""
import argparse
from functools import lru_cache
import importlib.util
import json
import os
from pathlib import Path, PurePosixPath
import re
import sys

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("challenge", Path(__file__).with_name("check-blind-lean.py"))
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
require = base.require
IDENT = re.compile(r"[A-Za-z][A-Za-z0-9_']*(\.[A-Za-z][A-Za-z0-9_']*)*")


def check_pin(commit, root):
    scope = base.pinned_scope(commit, root)
    require(base.git(base.REPO, "cat-file", "-t", commit).strip() == b"commit", "expected a pinned Git commit")
    return scope


def read_catalog(db, root, modules=None):
    exe = base.REPO / ".lake/build/bin" / ("noema" + base.EXE)
    params = dict(root=root)
    # The RPC supports one module filter. Multiple requests would each walk
    # the entire root, so select larger sets locally from a single response.
    if modules and len(set(modules)) == 1:
        params["module"] = modules[0]
    request = dict(jsonrpc="2.0", id=1, method="lean.sourceDeclarations", params=params)
    raw = base.run(base.REPO, exe, "--db", db.resolve(strict=True), "rpc",
                   data=json.dumps(request).encode() + b"\n")
    reply = base.parse(raw)
    require(reply.get("id") == 1 and "error" not in reply, "catalog query refused")
    # The RPC also includes historical call tables. Discard everything except
    # identity information before selecting candidates or inspecting layouts.
    report = reply["result"]
    return dict(sources=report["sources"], checkedDefinitions=[
        {k: row[k] for k in ("module", "name", "id")} for row in report["checkedDefinitions"]])


def catalog(report):
    groups, paths = {}, set()
    require(type(report["sources"]) is list and type(report["checkedDefinitions"]) is list,
            "invalid catalog")
    for source in report["sources"]:
        require(set(source) == {"module", "path", "sha256"}, "invalid source identity")
        module, path = source["module"], source["path"]
        require(type(module) is str and module and module not in groups and path not in paths,
                "ambiguous module or path")
        suffix = module.replace(".", "/") + ".lean"
        p = PurePosixPath(path)
        require(p.as_posix() == path and not p.is_absolute() and ".." not in p.parts and
                not any(c in path for c in "\\:\0") and (path == suffix or path.endswith("/" + suffix)),
                f"invalid source path for {module}")
        require(re.fullmatch("[a-f0-9]{64}", source["sha256"]), "invalid source digest")
        groups[module] = (source, set())
        paths.add(path)
    for row in report["checkedDefinitions"]:
        module, name = row["module"], row["name"]
        require(module in groups, "checked definition without a source")
        source, names = groups[module]
        require(type(name) is str and name and name not in names, "bad or duplicate definition")
        prefix = "lean.eval." + source["sha256"] + "."
        # Escaped names can have a different IR spelling. They are omitted
        # below and may never become challenges under an inferred spelling.
        require(type(row["id"]) is str and row["id"].startswith(prefix) and
                (not IDENT.fullmatch(name) or row["id"] == prefix + name),
                f"wrong executable binding for {module} {name}")
        names.add(name)
    return {m: (source, sorted(names)) for m, (source, names) in groups.items()}


@lru_cache(maxsize=1)
def registered_roots():
    listing = base.git(base.REPO, "worktree", "list", "--porcelain", "-z")
    return {Path(os.fsdecode(item[len(b"worktree "):])) for item in listing.split(b"\0")
            if item.startswith(b"worktree ")}


def discovery_origin(out, path, blob):
    # A local Lake cache can retain the build worktree's absolute prefix.
    # Only discovery may use such a trace. The kernel verifier always
    # requires a fresh build with the exact original path in its own tree.
    trace = out.with_suffix(".trace")
    require(trace.is_file() and trace.resolve() == trace, "missing Lake input trace")
    inputs = [Path(k) for k, _ in base.parse(trace.read_bytes())["inputs"] if k.endswith(".lean")]
    require(len(inputs) == 1, "ambiguous Lake input")
    origin, = inputs
    base.check_origin(out, origin)
    if origin != path:
        rel = path.relative_to(base.REPO)
        require(any(root / rel == origin for root in registered_roots()) and
                origin.is_file() and origin.read_bytes() == blob,
                f"unverified Lake cache origin for {path}")
    return origin


def check_source(commit, source):
    path = base.REPO / source["path"]
    blob = base.git(base.REPO, "cat-file", "blob", commit + ":" + source["path"])
    require(base.digest(blob) == source["sha256"] and path.resolve() == path and path.read_bytes() == blob,
            f"catalog, Git or live source mismatch for {path}")
    out = base.REPO / ".lake/build/lib/lean" / (source["module"].replace(".", "/") + ".olean")
    require(out.is_file() and out.resolve() == out, f"missing built module {out}")
    return discovery_origin(out, path, blob)


def toolchain(commit):
    pin = base.git(base.REPO, "cat-file", "blob", commit + ":lean-toolchain")
    require((base.REPO / "lean-toolchain").read_bytes() == pin, "toolchain pin changed")
    env = {k: v for k, v in os.environ.items() if not k.startswith(("LEAN_", "LAKE_"))}
    system = Path(base.run(base.REPO, "lean", "--print-prefix", env=env).decode().strip()).resolve()
    lean = system / "bin" / ("lean" + base.EXE)
    env["PATH"] = str(lean.parent) + os.pathsep + env["PATH"]
    version = base.run(base.REPO, lean, "--version", env=env).decode().split()[2].rstrip(",")
    require(pin.decode().strip() == "leanprover/lean4:v" + version, "unexpected Lean version")
    env["LEAN_PATH"] = str(base.REPO / ".lake/build/lib/lean")
    return lean, env


def read_shapes(module, names, lean, env):
    requests = [dict(module=module, name=n) for n in names]
    raw = base.run(base.REPO, lean, "--run", "scripts/ProjectionShapes.lean",
                   env=env, data=base.encode(requests) + b"\n")
    return base.parse(raw)


def samples(domain):
    """Use a distinct column for every occurrence of each scalar, even inside repeated records."""
    base.record_types(domain)
    require(type(domain) is dict, "expected a record")
    counts = dict.fromkeys(base.SCALARS, 0)

    def row(t, mode):
        if type(t) is dict:
            return [row(field, mode) for field in t["fields"]]
        i = counts[t]
        counts[t] += 1
        if mode == -2:
            return {"Bool": False, "String": ""}.get(t, 0)
        if mode == -1:
            return {"Bool": True, "String": "λ", "Int": -1, "UInt8": 255, "Nat": 1}[t]
        if t == "Bool":
            return bool(i & (1 << mode))
        if t == "UInt8":
            return (127 + (i >> (8 * mode))) & 255
        if t == "String":
            return f"λ{i}"
        return i + (257 if t == "Nat" else 1)

    rows = [row(domain, -2)]
    # Columns for finite carriers use digits in base two or base 256.
    digits = max(1, (counts["Bool"] - 1).bit_length(), ((counts["UInt8"] - 1).bit_length() + 7) // 8)
    for mode in range(-1, digits):
        counts = dict.fromkeys(base.SCALARS, 0)
        values = row(domain, mode)
        if values not in rows:
            rows.append(values)
    return rows


def challenge(source, shape):
    require(set(shape) == {"module", "name", "domain", "result", "index"} and
            shape["module"] == source["module"] and IDENT.fullmatch(shape["name"]), "wrong projection identity")
    domain, index = shape["domain"], shape["index"]
    inputs = samples(domain)
    require(shape["name"].rpartition(".")[0] == domain["record"], "unexpected projection owner")
    require(type(index) is int and 0 <= index < len(domain["fields"]) and
            domain["fields"][index] == shape["result"], "invalid projection position or result")
    opaque = base.digest(base.encode([source, shape["name"]]))[:20]
    return dict(**source, name=shape["name"], id=opaque, domain=domain, result=shape["result"],
                spec=f"For each input array, return the element at zero-based index {index}. "
                     "Preserve nested arrays unchanged.", inputs=inputs)


def plan(commit, root, report, modules=None):
    scope = check_pin(commit, root)
    groups = catalog(report)
    selected = sorted(set(modules) if modules else groups)
    require(selected and set(selected) <= groups.keys(), "unknown module or empty catalog")
    lean, env = toolchain(commit)
    batches, summaries, omitted, relocated = {}, [], [], []
    total = 0
    for module in selected:
        source, names = groups[module]
        require(not scope or PurePosixPath(source["path"]).is_relative_to(scope),
                "module is outside the pinned subtree")
        total += len(names)
        candidates = []
        for name in names:
            if IDENT.fullmatch(name) and IDENT.fullmatch(module):
                candidates.append(name)
            else:
                omitted.append(dict(module=module, name=name, reason="unsupported Lean identifier"))
        if not candidates:
            continue
        origin = check_source(commit, source)
        if origin != base.REPO / source["path"]:
            relocated.append(module)
        shapes = read_shapes(module, candidates, lean, env)
        require(type(shapes) is list and len(shapes) == len(candidates), "incomplete shape inventory")
        tasks, positions, layouts = [], [], {}
        for name, shape in zip(candidates, shapes):
            require(shape["module"] == module and shape["name"] == name, "unexpected shape identity")
            if "reason" in shape:
                reason = shape["reason"]
                require(set(shape) == {"module", "name", "reason"} and type(reason) is str and reason.strip(),
                        "invalid omission")
                require(reason not in {"missing declaration", "declaration belongs to another module",
                                       "module import failed"}, f"{module} {name}: {reason}")
                omitted.append(shape)
                continue
            task = challenge(source, shape)
            for layout in base.record_types(task["domain"]):
                require(layouts.setdefault(layout["record"], layout) == layout, "conflicting record layouts")
            tasks.append(task)
            positions.append(dict(id=task["id"], name=name, index=shape["index"]))
        if tasks:
            batch = dict(commit=commit, root=root, tasks=tasks)
            base.validate(batch)
            filename = f"batch-{len(batches) + 1:04d}.json"
            batches[filename] = batch
            summaries.append(dict(module=module, file=filename, sha256=base.digest(base.encode(batch)),
                                  tasks=len(tasks), positions=positions))
    planned = sum(summary["tasks"] for summary in summaries)
    require(planned + len(omitted) == total, "unaccounted checked definitions")
    inventory = dict(commit=commit, root=root, modules=selected, checkedDefinitions=total,
                     scope="Candidates only, limited to checked definitions in selected modules.",
                     planned=planned, omitted=omitted, batches=summaries, relocatedInputs=relocated)
    return inventory, batches


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db", type=Path, required=True)
    parser.add_argument("--root", required=True)
    parser.add_argument("--commit", required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--module", action="append")
    args = parser.parse_args()
    require(not os.path.lexists(args.out) and not args.out.resolve().is_relative_to(base.REPO),
            "choose a new output directory outside the project")
    report = read_catalog(args.db, args.root, args.module)
    inventory, batches = plan(args.commit, args.root, report, args.module)
    args.out.mkdir(mode=0o700)
    for filename, batch in batches.items():
        (args.out / filename).write_bytes(base.encode(batch))
    (args.out / "inventory.json").write_bytes(base.encode(inventory))
    print(json.dumps(dict(inventory=str(args.out / "inventory.json"), batches=len(batches),
                          planned=inventory["planned"], omitted=len(inventory["omitted"]))))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, TypeError, KeyError, IndexError, RecursionError) as exc:
        print(json.dumps(dict(ok=False, error=str(exc))))
        sys.exit(1)
