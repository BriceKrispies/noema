"""Attach authenticated package observations to the exact generation that consumed them.

Keep the original capture immutable. A separately replayed extension references
its digest and node identities, and is itself covered by the build report pin.
Build dependencies are not observations of runtime execution.
"""
from pathlib import PurePosixPath

from inventory_audit import encode, parse
from inventory_ownership import Graph
from inventory_roles import check_live, check_projection
from inventory_store import digest, require


def supplement(raw, doc, binaries, owners, role_pin=None):
    pin = digest(raw)
    require(pin == doc["ownership"]["sha256"], "wrong ownership graph")
    base = parse(raw)
    subject = base["subject"]
    generation = digest(encode(subject))
    require(generation == doc["ownership"]["generation"] and subject["snapshot"] == doc["snapshot"]
            and subject["root"] == doc["root"] and subject["policy"] == doc["policySha256"],
            "foreign build generation")
    policy = doc["policy"]
    require(digest(encode(policy)) == subject["policy"], "changed build policy")
    check_projection(policy, base, doc["ownership"], role_pin)
    manifest = policy["sourceRoles"]
    g = Graph()
    imported = set()

    def existing(key, content, **fields):
        node = base["nodes"].get(key)
        require(node and node["kind"] == key.partition(":")[0] and node["content"] == content
                and all(node[k] == v for k, v in fields.items()), "stale generation endpoint " + key)
        g.nodes[key] = node
        imported.add(key)
        return key

    root = existing("generation:" + doc["root"], generation)
    selections = {}
    for binary in binaries:
        origin = digest(encode(binary))
        require(manifest is None or origin in manifest["products"], "product outside role configuration")
        for item in binary["sources"]:
            if item["path"].endswith(".rs"):
                selections.setdefault(item["path"], []).append(origin)
    trees = {}
    for owner in owners:
        path = owner["path"]
        require(path not in trees, "duplicate Rust syntax owner")
        require([c["binarySha256"] for c in owner.get("configurations", [])] == selections.get(path),
                "stale or missing Rust configuration " + path)
        tree = existing("object:" + owner["tree"], owner["content"])
        trees[path] = tree
        source = existing("source:" + path, base["nodes"]["source:" + path]["content"],
                          source=owner["source"], mode=owner["mode"])
        g.append(digest(encode(owner)), "parsed-as", source, tree)

    expected_trees, products = set(), set()
    for binary in binaries:
        origin = digest(encode(binary))
        image = binary["installed"]
        path, sha = image["path"], image["sha256"]
        require(path not in products and PurePosixPath(path).parts[:3] == (".lake", "build", "bin")
                and len(PurePosixPath(path).parts) == 4, "duplicate or misplaced Cargo installation")
        products.add(path)
        installed = g.node("artifact", PurePosixPath(path).relative_to(".lake/build").as_posix(),
                           sha, trace=image["traceSha256"])
        g.append(origin, "image", root, installed)
        slots = [i for i, h in enumerate(doc["toolHashes"]) if h == sha]
        require(slots, "installed product not registered by this generation")
        for i in slots:
            tool = existing("tool:registered/" + str(i), sha)
            g.append(origin, "registered-image", tool, installed)
        units = binary["units"]
        provider = binary["root"]
        require(provider in units and units[provider]["role"] == "target"
                and sha in units[provider]["products"].values(), "missing installed Cargo provider")
        keys = {k: g.node("build-unit", origin + "/" + k, digest(encode(v)), role=v["role"])
                for k, v in units.items()}
        g.append(origin, "built-by", installed, keys[provider])
        reached, pending = set(), [provider]
        while pending:
            key = pending.pop()
            if key in reached:
                continue
            reached.add(key)
            unit = units[key]
            for child in unit["dependencies"]:
                require(child in keys, "missing build prerequisite")
                g.append(origin, "build-input", keys[key], keys[child])
                pending.append(child)
            for name, value in sorted(unit.get("outputs", {}).items()):
                output = g.node("artifact", origin + "/" + name, value)
                g.append(origin, "built-by", output, keys[key])
        require(reached == units.keys(), "detached build units")
        inputs = {}
        for item in image["inputs"]:
            name = item["path"]
            require(name not in inputs, "duplicate installation input")
            key = "source:" + name
            source = existing(key, base["nodes"][key]["content"], sha256=item["sha256"])
            inputs[name] = item["sha256"]
            g.append(origin, "compiled-from", installed, source)
        require(binary["manifest"] in inputs and inputs.get(binary["lock"]) == binary["lockSha256"],
                "missing Cargo metadata binding")
        for row in binary["sources"]:
            name = row["path"]
            require(inputs.get(name) == row["sha256"], "missing local Cargo source")
            if name.endswith(".rs"):
                expected_trees.add(name)
    require(expected_trees == trees.keys(), "unreconciled Rust syntax owners")
    check_live(manifest, g.events)
    return dict(schema=1, generation=generation, baseSha256=pin, imports=sorted(imported),
                nodes={k: v for k, v in g.nodes.items() if k not in imported}, observations=g.events)
