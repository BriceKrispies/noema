"""Replay a separately authorized source classification for one configuration.

The authority is canonical JSON. Its configurationSha256 is the policy digest
with sourceRoles set to null, i.e. the result of diagnostic preparation. The
caller must supply its SHA-256 independently, including on every replay.
release lists the Git paths claimed as release inputs. products lists hashes
of the permitted, configuration-specific Cargo binary observations. Neither
list establishes complete observation of a build or an execution.

Each source record binds mode, sha256, sorted roles and a basis per role.
Each basis cites a Git path and its sha256. A generated basis additionally
names a producer source and ordered input paths. These are attestations by
the authority. We check references and observed contradictions, never infer
semantic truth from a file name, a citation or a matching payload hash.
"""
from collections import Counter
from graphlib import TopologicalSorter
import re

from inventory_audit import REGULAR_MODES, encode
from inventory_store import digest, require


ROLES = {"authored", "generated", "vendored", "tool", "contract", "oracle", "fixture", "catalog-only"}


def _ordered(values, valid):
    return (type(values) is list and all(type(x) is str and valid(x) for x in values)
            and values == sorted(set(values)))


def authority(policy, bindings, pin):
    """bindings maps the independently authenticated Git paths to (mode, SHA-256)."""
    manifest = policy["sourceRoles"]
    if manifest is None:
        require(pin is None, "missing pinned role authority")
        return None
    require(type(pin) is str and digest(encode(manifest)) == pin, "independent role pin mismatch")
    require(type(manifest) is dict and set(manifest) == {
        "schema", "configurationSha256", "release", "products", "sources"}
        and encode(manifest["schema"]) == b"1", "invalid role authority")
    require(manifest["configurationSha256"] == digest(encode(dict(policy, sourceRoles=None))),
            "role configuration mismatch")
    records = manifest["sources"]
    require(type(records) is dict and records and records.keys() == bindings.keys(),
            "incomplete source role manifest")
    from inventory_ownership import _paths
    _paths(records)
    require(_ordered(manifest["release"], records.__contains__) and
            _ordered(manifest["products"], lambda p: re.fullmatch("[0-9a-f]{64}", p)),
            "invalid role release scope")
    release = set(manifest["release"])
    for path, row in records.items():
        require(type(row) is dict and set(row) == {"mode", "sha256", "roles", "basis"}
                and row["mode"] in (*REGULAR_MODES, "120000") and type(row["sha256"]) is str
                and re.fullmatch("[0-9a-f]{64}", row["sha256"])
                and bindings[path] == (row["mode"], row["sha256"]), "stale source role " + path)
        labels = row["roles"]
        require(_ordered(labels, ROLES.__contains__) and labels and type(row["basis"]) is dict
                and set(labels) == row["basis"].keys(), "unknown, duplicate or unsupported role " + path)
        require(path not in release or "catalog-only" not in labels, "catalog-only release input " + path)

    dependencies = TopologicalSorter()
    for path, row in records.items():
        for label, evidence in row["basis"].items():
            fields = {"path", "sha256"}
            if label == "generated":
                fields.update(("producer", "inputs"))
            require(type(evidence) is dict and evidence.keys() == fields
                    and type(evidence["path"]) is str and evidence["path"] in records
                    and records[evidence["path"]]["sha256"] == evidence["sha256"],
                    "unbound role evidence " + path)
            if label != "generated":
                continue
            producer, inputs = evidence["producer"], evidence["inputs"]
            require(type(producer) is str and producer in records and type(inputs) is list and
                    all(type(p) is str and p in records for p in inputs) and
                    records[producer]["mode"] in REGULAR_MODES and "tool" in records[producer]["roles"],
                    "unbound generator or input " + path)
            require(path not in release or {producer, *inputs} <= release,
                    "generator outside release scope " + path)
            dependencies.add(path, producer, *inputs)
    dependencies.prepare()  # Reject circular generation claims, even for equal payloads.
    return records


def check_roles(policy, files, sources, pin=None):
    if policy["sourceRoles"] is None:
        return authority(policy, {}, pin)
    return authority(policy, {p: (m, digest(sources[p])) for p, (m, _) in files.items()}, pin)


def role_summary(manifest, pin):
    records = manifest["sources"] if manifest else {}
    return dict(roleAuthoritySha256=pin, classified=len(records), releaseComplete=False,
                releasePaths=len(manifest["release"]) if manifest else 0,
                roles=dict(Counter(r for row in records.values() for r in row["roles"])))


def declarations(records):
    for path, record in sorted((records or {}).items()):
        if "generated" in record["roles"]:
            basis = record["basis"]["generated"]
            yield ["declared-generator", "source:" + path, "source:" + basis["producer"]]
            for name in basis["inputs"]:
                yield ["declared-input", "source:" + path, "source:" + name]


def check_live(manifest, observations):
    """Catalog traversal and matching hashes alone do not establish release use."""
    if manifest is None:
        return
    release = {"source:" + path for path in manifest["release"]}
    for rows in observations.values():
        for relation, parent, child in rows:
            if relation in ("compiled-from", "embedded", "include", "build-recorder",
                            "build-config", "toolchain-pin", "stages"):
                require(child in release, f"{relation} outside release scope: {child}")
                if relation == "build-recorder":
                    require("tool" in manifest["sources"][child.removeprefix("source:")]["roles"],
                            "build recorder lacks tool role")
            elif relation == "parsed-as":
                require(parent in release, "product source outside release scope: " + parent)


def check_projection(policy, graph, summary, pin):
    """Recheck imported source endpoints and role claims before extending or comparing a graph."""
    require(graph["subject"]["policy"] == digest(encode(policy)), "wrong role projection policy")
    nodes = {key.removeprefix("source:"): node for key, node in graph["nodes"].items()
             if key.startswith("source:")}
    bindings = {path: (node["mode"], node["sha256"]) for path, node in nodes.items()}
    records = authority(policy, bindings, pin)
    for path, node in nodes.items():
        require(node["kind"] == "source" and node["classification"] == (records and records[path]),
                "wrong projected source role " + path)
    expected = role_summary(policy["sourceRoles"], pin)
    require(expected.keys() <= summary.keys() and encode({k: summary[k] for k in expected}) == encode(expected),
            "wrong role summary")
    require(graph["observations"].get(pin, []) == list(declarations(records)),
            "wrong declared generator occurrences")
    require(not any(edge[0] in ("declared-generator", "declared-input")
                    for origin, rows in graph["observations"].items() if origin != pin for edge in rows),
            "unauthorized generator occurrence")
    check_live(policy["sourceRoles"], graph["observations"])
