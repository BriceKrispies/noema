"""Check a stationary trusted Lake build against independently observed link inputs.

Lake hashes relate trace entries. SHA-256 binds the observed bytes. Neither
establishes that a compiler or linker produced the files. Source paths in a
compiler trace are labels only. No source from that path is opened here.
"""
from __future__ import annotations

import json
import os
from pathlib import Path
import re
import subprocess

from inventory_audit import parse
from inventory_native import _digest
from inventory_store import digest, require


def _file(root, label):
    require(label and "\\" not in label and ":" not in label and
            all(s not in ("", ".", "..") for s in label.split("/")), f"unsafe artifact {label}")
    path = root / label
    real = path.resolve(strict=True)
    require(real.is_relative_to(root) and real.relative_to(root).as_posix() == label and real.is_file(),
            f"redirected or invalid artifact {label}")
    return real


def _hash_batch(lean, mode, requests):
    worker = Path(__file__).resolve().with_name("InventoryArtifacts.lean")
    lean = Path(lean).resolve(strict=True)
    env = dict(os.environ, LEAN_SYSROOT=str(lean.parent.parent),
               PATH=str(lean.parent) + os.pathsep + os.environ["PATH"])
    for key in ("LEAN_PATH", "LEAN_SRC_PATH", "LEAN_PLUGIN_PATH"):
        env.pop(key, None)
    batch = b"".join(json.dumps(s, ensure_ascii=False).encode() + b"\n" for s in requests.values())
    raw = subprocess.run([lean, "--run", worker, mode], cwd=worker.parent, env=env,
                         input=batch, check=True, stdout=subprocess.PIPE).stdout
    result = {}
    for label, line in zip(requests, raw.splitlines(), strict=True):
        pair = parse(line)
        require(isinstance(pair, list) and len(pair) == 2 and pair[0] == label,
                f"unexpected Lake hash response for {label}")
        result[label] = pair[1]
    return result


def _lake_hashes(root, labels, lean):
    return _hash_batch(lean, root, {label: label for label in labels})


def _blob(data):
    try:
        return data.decode("utf-8")
    except UnicodeDecodeError:
        return list(data)


def _extra_leaves(inputs, name):
    """Recognize Lake's library or executable needs under the module's deps."""
    groups = [value for key, value in inputs if key == "deps"]
    reason = f"missing or opaque extra dependencies for {name}"
    require(len(groups) == 1 and isinstance(groups[0], list), reason)
    roots = [(k, v) for k, v in groups[0] if k.endswith(":extraDep")]
    require(len(roots) == 1, reason)
    label, leaves = roots[0]
    require(isinstance(leaves, list) and leaves and all(isinstance(v, str) for _, v in leaves), reason)
    package, sep, _ = label.partition("/")
    require(sep and package and leaves[0][0] == f"@{package}:extraDep", reason)
    return leaves


def verify_embedded_inputs(images, expected, files, sources, lean):
    """Reconstruct each linked owner's exact catalog rows from the build's
    extra dependencies and pinned Git blobs, including order and multiplicity.
    Only trace labels relative to the module's original checkout are allowed.
    """
    owners = {f["module"]: path for path, f in expected.items() if f["module"]}
    # Lake's empty package dependency has the same hash as an empty walk.
    requests = {"/": ["/", []]}
    observations = []
    for image in images.values():
        for member in image["modules"]:
            name = member["module"]
            owner = owners.get(name)
            artifact = image["artifactHashes"][member["generatedC"]["path"]]
            source = artifact["sourcePath"].replace("\\", "/")
            require(owner and (source == owner or source.endswith("/" + owner)),
                    f"unbound source for {name}")
            origin = source[:-len(owner)]
            package, *leaves = artifact["extraDeps"]
            observations.append((owner, "/", package[1]))
            rows = []
            for raw, lake_hash in leaves:
                raw = raw.replace("\\", "/")
                path = raw.removeprefix(origin)
                require(raw.startswith(origin) and ":" not in path and
                        all(p not in ("", ".", "..") for p in path.split("/")),
                        f"external or unsafe compiler input for {owner}")
                label = path if path in sources else path + "/"
                paths = [path] if path in sources else sorted(p for p in sources if p.startswith(label))
                require(paths and all(files[p][0] in ("100644", "100755") for p in paths),
                        f"missing or irregular compiler input {label}")
                # The exporter folds native path order but records Walk in Git order.
                ordered = sorted(paths, key=lambda p: p.replace("/", os.sep))
                rows.extend(("Input", 0, [p, digest(sources[p])]) for p in ordered)
                if label.endswith("/"):
                    rows.append(("Walk", 0, [label, paths]))
                if label not in requests:
                    requests[label] = [label, [_blob(sources[p]) for p in ordered]]
                observations.append((owner, label, lake_hash))
            require(rows == expected[owner].get("compilerInputs"),
                    f"catalog and traced compiler inputs disagree for {owner}")
    hashes = _hash_batch(lean, "--inputs", requests)
    for owner, label, value in observations:
        require(isinstance(hashes[label], list) and value in hashes[label],
                f"stale compiler input hash for {owner}: {label}")


def _entries(inputs):
    """Preserve nesting, multiplicity and order. Lake trace leaves are hashes."""
    require(isinstance(inputs, list), "invalid Lake trace inputs")
    for pair in inputs:
        require(isinstance(pair, list) and len(pair) == 2 and isinstance(pair[0], str),
                "invalid Lake trace entry")
        key, value = pair
        yield key, value
        if isinstance(value, list):
            yield from _entries(value)
        else:
            require(isinstance(value, str) and re.fullmatch("[0-9a-f]{16}", value),
                    f"invalid Lake hash for {key}")


def _trace(root, label):
    raw = _file(root, label).read_bytes()
    data = parse(raw)
    require(isinstance(data, dict) and data.get("synthetic") is False and
            isinstance(data.get("inputs"), list) and "outputs" in data, f"invalid trace {label}")
    entries = list(_entries(data["inputs"]))
    require(entries, f"empty trace {label}")
    return data, entries, digest(raw)


def _local(entries):
    return [(k.replace("\\", "/").rsplit("/.lake/build/", 1)[1], v) for k, v in entries
            if "/.lake/build/" in k.replace("\\", "/")]


def _entry(data, entries, modules, direct):
    jobs = [(k, v) for k, v in entries if k.endswith(":linkInfo")]
    require(len(jobs) == 1, "expected one Lake linkInfo job")
    key, tree = jobs[0]
    require([key, tree] in data["inputs"] and _local(list(_entries(tree))) == _local(entries),
            "link inputs outside root job")
    name = key.removesuffix(":linkInfo")
    matches = [row for row in modules if row["module"] == name]
    require(len(matches) == 1 and any(c["direct"] and c["object"] == direct[0]
                                     for c in matches[0]["objectCandidates"]),
            f"unlinked or displaced entry module {name}")
    return name


def _image(root, image, report):
    exe = report["exe"]
    require(exe == "bin/" + Path(exe).name and image == "lake-image/" + Path(exe).name,
            f"unexpected link image {image}")
    records, edges = {}, []

    def record(label, output, ext, trace, trace_hash, **fields):
        path = _file(root, label)
        lake_hash = _file(root, label + ".hash").read_bytes().decode("ascii")
        require(re.fullmatch("[0-9a-f]{16}", lake_hash) and output == lake_hash + ext,
                f"Lake trace output mismatch for {label}")
        require(label not in records, f"duplicate artifact {label}")
        records[label] = dict(lakeHash=lake_hash, sha256=_digest(path), trace=trace,
                              traceSha256=trace_hash, **fields)
        return records[label]

    entry = None
    for job in report["jobs"]:
        path = job["path"]
        trace = path + ".trace"
        data, entries, sha = _trace(root, trace)
        require(sha == job["traceSha256"] and _digest(_file(root, path + ".rsp")) == job["responseSha256"],
                f"changed link job {path}")
        inputs = _local(entries)
        require(inputs and [s for s, _ in inputs] == job["inputs"], f"changed link inputs {path}")
        edges.extend(inputs)
        if path == exe:
            entry = _entry(data, entries, report["modules"], job["inputs"])
            ext = ".exe" if os.name == "nt" else ""
        else:
            ext = ".a"
        row = record(path, data["outputs"], ext, trace, sha)
        require(row["sha256"] == job["sha256"], f"changed link output {path}")
    require(entry is not None and records[exe]["sha256"] == report["sha256"], "missing or changed image")

    candidates = {}
    selected = {m["module"] for m in report["modules"]}
    for module in report["modules"] + report["unselectedModules"]:
        name, source = module["module"], module["generatedC"]
        stem = "lib/lean/" + name.replace(".", "/")
        trace, olean = stem + ".trace", stem + ".olean"
        data, entries, sha = _trace(root, trace)
        names = [k for k, _ in entries if k.startswith("Module.name: ")]
        # Nested input_file dependencies can also end in .lean. Only the
        # direct source determines the checkout prefix for their labels.
        sources = [(k, v) for k, v in data["inputs"] if k.endswith(".lean")]
        require(names == ["Module.name: " + name] and len(sources) == 1 and isinstance(sources[0][1], str),
                f"ambiguous compiler inputs for {name}")
        outputs = data["outputs"]
        require(isinstance(outputs, dict) and isinstance(outputs.get("o"), list) and
                outputs["o"] and all(isinstance(s, str) for s in outputs["o"]) and
                sum(s.endswith(".olean") for s in outputs["o"]) == 1, f"missing or ambiguous olean for {name}")
        record(olean, outputs["o"][0], ".olean", trace, sha, module=name)
        c = source["path"]
        require(c == "ir/" + name.replace(".", "/") + ".c", f"wrong generated input for {name}")
        row = record(c, outputs.get("c"), ".c", trace, sha, module=name, olean=olean,
                     sourcePath=sources[0][0], sourceLakeHash=sources[0][1])
        if name in selected:
            row["extraDeps"] = _extra_leaves(data["inputs"], name)
        require(row["sha256"] == source["sha256"] and row["lakeHash"] == source["lakeHash"],
                f"changed generated input {c}")
        for candidate in module["objectCandidates"]:
            obj = candidate["object"]
            require(obj not in candidates, f"ambiguous object {obj}")
            candidates[obj] = (c, candidate)

    linked = {p for p, _ in edges}
    for obj in report["objects"]:
        path = obj["object"]
        trace = path + ".trace"
        data, entries, sha = _trace(root, trace)
        row = record(path, data["outputs"], ".o", trace, sha)
        require(row["sha256"] == obj["sha256"], f"changed object {path}")
        inputs = _local(entries)
        if path in candidates:
            c, candidate = candidates.pop(path)
            require(sha == candidate["traceSha256"] and candidate["sha256"] == row["sha256"] and
                    inputs == [(c, records[c]["lakeHash"])], f"changed C dependency for {path}")
        else:
            require(not inputs and not path.startswith("ir/"), f"unbound local object {path}")
    require(not candidates and linked == ({x["object"] for x in report["objects"]} |
            {j["path"] for j in report["jobs"] if j["path"] != exe}), "link input set mismatch")
    for path, lake_hash in edges:
        require(records[path]["lakeHash"] == lake_hash, f"Lake link input hash mismatch for {path}")
    return dict(entryModule=entry, artifactHashes=records)


def bind_artifacts(build: Path, images: dict, lean: Path) -> None:
    """Augment observe_link reports only after validating every image and every byte hash."""
    root = Path(build).resolve(strict=True)
    require(images and root.is_dir(), "missing Lake build or link reports")
    checked = {image: _image(root, image, report) for image, report in images.items()}
    labels = sorted({s for result in checked.values() for s in result["artifactHashes"]})
    actual = _lake_hashes(root, labels, lean)
    for result in checked.values():
        for label, row in result["artifactHashes"].items():
            require(actual[label] == row["lakeHash"], f"Lake byte hash mismatch for {label}")
    for image, result in checked.items():
        images[image].update(result)
