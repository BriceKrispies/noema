"""Independently project local and HTTPS registry Cargo.lock graphs (WG-7171).

The caller supplies the authenticated Git blob. No Cargo invocation, target
configuration, package lookup or network access. Agreement checks the graph
only; package contents, activation, build behavior and host effects are separate.
"""
from __future__ import annotations

from collections import defaultdict
import re

_NAME = re.compile(r"[A-Za-z_][A-Za-z0-9_-]*")
_IDENTIFIER = re.compile(r"[A-Za-z0-9-]+")
_LABEL = re.compile(r"[a-z0-9-]+")
_SEGMENT = re.compile(r"[A-Za-z0-9._-]+")
_CHECKSUM = re.compile(r"[0-9a-f]{64}")
_PACKAGE_FIELDS = {"name", "version", "source", "checksum", "dependencies"}
_MAX_U64 = str(2**64 - 1)


def _name(text):
    if type(text) is not str or text == "_" or not _NAME.fullmatch(text):
        raise ValueError("invalid package name")
    return text


def _version(text):
    if type(text) is not str:
        raise ValueError("expected a version string")
    release, plus, metadata = text.partition("+")
    core, dash, prerelease = release.partition("-")
    numbers = core.split(".")
    if len(numbers) != 3 or any(
        not p.isascii() or not p.isdigit() or (len(p) > 1 and p[0] == "0")
        or (len(p), p) > (len(_MAX_U64), _MAX_U64) for p in numbers
    ):
        raise ValueError("invalid package version")
    if dash:
        for part in prerelease.split("."):
            if not _IDENTIFIER.fullmatch(part) or (part.isdigit() and len(part) > 1 and part[0] == "0"):
                raise ValueError("invalid prerelease identifier")
    if plus and any(not _IDENTIFIER.fullmatch(part) for part in metadata.split(".")):
        raise ValueError("invalid build metadata")
    return text


def _registry(source):
    if type(source) is not str or not source.startswith("registry+https://"):
        raise ValueError("unsupported package source")
    host, *path = source.removeprefix("registry+https://").split("/")
    if any(not _LABEL.fullmatch(p) or p.startswith("-") or p.endswith("-") for p in host.split(".")):
        raise ValueError("invalid registry host")
    if any(p in (".", "..") or not _SEGMENT.fullmatch(p) for p in path):
        raise ValueError("unsupported registry path")
    return source


def _package(row):
    if type(row) is not dict or row.keys() - _PACKAGE_FIELDS:
        raise ValueError("unknown package fields or malformed package")
    name, version = _name(row.get("name")), _version(row.get("version"))
    source = checksum = None
    if "source" in row:
        source = _registry(row["source"])
        checksum = row.get("checksum")
        if type(checksum) is not str or not _CHECKSUM.fullmatch(checksum):
            raise ValueError("missing or invalid registry checksum")
    elif "checksum" in row:
        raise ValueError("checksum on a local package")
    refs = row.get("dependencies", [])
    if type(refs) is not list or any(type(ref) is not str for ref in refs):
        raise ValueError("dependencies must be an array of package references")
    return dict(name=name, version=version, source=source, checksum=checksum, dependencies=refs)


def _resolve(index, ref):
    parts = ref.split(" ")
    if len(parts) not in (1, 2, 3):
        raise ValueError("malformed package reference")
    versions = index.get(_name(parts[0]))
    if not versions:
        raise ValueError("unknown dependency name")
    if len(parts) == 1:
        if len(versions) != 1:
            raise ValueError("ambiguous dependency version")
        sources = next(iter(versions.values()))
    else:
        sources = versions.get(_version(parts[1]))
        if not sources:
            raise ValueError("unknown dependency version")
    if len(parts) == 3:
        qualified = parts[2]
        if not (qualified.startswith("(") and qualified.endswith(")")):
            raise ValueError("malformed source qualification")
        source = _registry(qualified[1:-1])
        if source not in sources:
            raise ValueError("unknown dependency source")
        return sources[source]
    # Cargo resolves an unqualified source to the local package first,
    # after resolving the version. Otherwise one registry must match.
    if None in sources:
        return sources[None]
    if len(sources) != 1:
        raise ValueError("ambiguous dependency source")
    return next(iter(sources.values()))


def project(raw: bytes) -> list[dict]:
    """Return every package in document order, with zero-based targets in reference order."""
    try:
        import tomllib
    except ModuleNotFoundError:  # Python 3.10
        import tomli as tomllib

    if type(raw) is not bytes:
        raise ValueError("expected Git blob bytes")
    try:
        doc = tomllib.loads(raw.decode("utf-8"))
    except (ValueError, RecursionError, OverflowError) as exc:
        raise ValueError("invalid Cargo.lock TOML") from exc
    if set(doc) != {"version", "package"} or type(doc["version"]) is not int or doc["version"] not in (3, 4):
        raise ValueError("unsupported lock schema or version")
    if type(doc["package"]) is not list or not doc["package"]:
        raise ValueError("expected a nonempty package array")
    nodes = [_package(row) for row in doc["package"]]
    index = defaultdict(dict)
    for i, row in enumerate(nodes):
        sources = index[row["name"]].setdefault(row["version"], {})
        if row["source"] in sources:
            raise ValueError(f"duplicate package identity at row {i}")
        sources[row["source"]] = i
    for i, row in enumerate(nodes):
        targets = [_resolve(index, ref) for ref in row["dependencies"]]
        if len(set(targets)) != len(targets):
            raise ValueError(f"duplicate resolved dependency at row {i}")
        row["dependencies"] = targets
    return nodes


def verified(raw: bytes, claimed: object) -> list[dict]:
    """Reject any shape, type, order or edge change in the claimed JSON projection."""
    expected = project(raw)
    if type(claimed) is not list or len(claimed) != len(expected):
        raise ValueError("wrong package table")
    for i, (node, actual) in enumerate(zip(expected, claimed)):
        if (type(actual) is not dict or actual.keys() != _PACKAGE_FIELDS
                or type(actual["dependencies"]) is not list
                or any(type(target) is not int for target in actual["dependencies"])
                or actual != node):
            raise ValueError(f"lock graph differs at row {i}")
    return expected


def verify(raw: bytes, claimed: object) -> None:
    """Check the claimed graph without exposing the reconstructed projection."""
    verified(raw, claimed)
