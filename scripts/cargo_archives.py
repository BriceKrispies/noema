"""Check archive bytes for an authenticated Cargo.lock projection (WG-7171).

The caller supplies a fixed local mapping of exact registry source IDs to
absolute archive directories. Keep these inputs stable for the check. No
cache discovery, directory search, extraction, downloads or build steps.
"""
from __future__ import annotations

from collections.abc import Mapping
import hashlib
import os
from pathlib import Path
import re
import stat
import tarfile

import cargo_lock
from inventory_store import require


def ar_members(raw: bytes) -> dict[str, str]:
    """Read ordinary GNU ar payloads in member order, including long names.

    No extraction or path lookup. This observes member bytes only. The
    linker symbol index is opaque and cannot establish member selection.
    """
    require(raw.startswith(b"!<arch>\n"), "unsupported or thin native archive")
    offset, names, members = 8, {}, {}
    while offset < len(raw):
        header = raw[offset:offset + 60]
        size = header[48:58].rstrip(b" ")
        require(header[58:] == b"`\n" and size.isdigit(), "invalid native archive header")
        name = header[:16].rstrip(b" ")
        start = offset + 60
        end = start + int(size)
        require(end <= len(raw) and (end % 2 == 0 or raw[end:end + 1] == b"\n"),
                "truncated native archive member")
        payload = raw[start:end]
        offset = end + end % 2
        if name == b"/":
            require(start == 68, "misplaced archive symbol index")
            continue
        if name == b"//":
            require(not names and not members and payload, "misplaced archive name table")
            cursor = 0
            while cursor < len(payload):
                stop = payload.find(b"/\n", cursor)
                require(stop > cursor, "malformed archive name table")
                names[cursor] = payload[cursor:stop]
                cursor = stop + 2
                if payload[cursor:] == b"\n":
                    break
            continue
        if name.startswith(b"/"):
            require(name[1:].isdigit() and int(name[1:]) in names, "invalid archive name offset")
            name = names[int(name[1:])]
        else:
            require(name.endswith(b"/"), "unknown native archive name format")
            name = name[:-1]
        label = name.decode("ascii")
        require(re.fullmatch(r"[A-Za-z0-9_.-]+", label) and label not in (".", "..")
                and label not in members and payload, "invalid or duplicate native archive member")
        members[label] = hashlib.sha256(payload).hexdigest()
    require(members, "empty native archive")
    return members


def _link(info):
    return (stat.S_ISLNK(info.st_mode)
            or getattr(info, "st_file_attributes", 0) & getattr(stat, "FILE_ATTRIBUTE_REPARSE_POINT", 0x400))


def _directory(root):
    """Reject redirects at any component, including Windows junctions."""
    path = Path(root.anchor)
    info = path.lstat()
    for component in root.parts[1:]:
        path /= component
        info = path.lstat()
        if _link(info) or not stat.S_ISDIR(info.st_mode):
            raise ValueError(f"unsafe registry directory: {path}")
    return info


def _roots(registries):
    if not isinstance(registries, Mapping):
        raise ValueError("expected an explicit source to directory mapping")
    roots, locations, identities = {}, set(), set()
    for source, location in registries.items():
        cargo_lock._registry(source)
        if not isinstance(location, (str, Path)):
            raise ValueError("expected a local registry directory")
        root = Path(location)
        if (not root.is_absolute() or ".." in root.parts or root.anchor.startswith(("//", "\\\\"))
                or (os.name == "nt" and any(":" in p or p.endswith((" ", ".")) for p in root.parts[1:]))):
            raise ValueError("expected an absolute local directory without traversal or aliases")
        key = str(root).casefold()
        if source in roots or key in locations:
            raise ValueError("duplicate registry or directory mapping")
        locations.add(key)
        try:
            info = _directory(root)
        except FileNotFoundError:
            info = None
        if info is not None:
            identity = info.st_dev, info.st_ino
            if identity in identities:
                raise ValueError("aliased registry directories")
            identities.add(identity)
        roots[source] = root, info
    return roots


def _regular(info):
    if _link(info) or not stat.S_ISREG(info.st_mode) or info.st_nlink != 1:
        raise ValueError("archive must be a single regular file without links")
    return info.st_dev, info.st_ino, info.st_size, info.st_mtime_ns


def _open(path, flags):
    return os.open(path, flags | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0))


def _digest(root, directory, filename):
    # One direct child per node, never a wildcard or a recursive walk. Only
    # an initially absent file is missing. A change during the read fails.
    path = root / filename
    if not os.path.samestat(directory, _directory(root)):
        raise ValueError("registry directory changed during verification")
    try:
        before = _regular(path.lstat())
    except FileNotFoundError:
        return None, None
    if path.resolve(strict=True).name != filename:
        raise ValueError("archive filename does not match the exact package identity")
    digest = hashlib.sha256()
    with open(path, "rb", opener=_open) as archive:
        if before != _regular(os.fstat(archive.fileno())):
            raise ValueError("archive changed before hashing")
        remaining = before[2]
        while remaining:
            block = archive.read(min(remaining, 1024 * 1024))
            if not block:
                raise ValueError("truncated archive")
            digest.update(block)
            remaining -= len(block)
        if before != _regular(os.fstat(archive.fileno())):
            raise ValueError("archive changed during hashing")
    if not os.path.samestat(directory, _directory(root)) or before != _regular(path.lstat()):
        raise ValueError("archive path changed during verification")
    return digest.hexdigest(), before[2]


def check(raw: bytes, claimed: object, registries: Mapping[str, Path | str]) -> dict:
    """Report one observation per registry node, including disconnected nodes.

    Invalid inputs, aliases and access failures raise ValueError. A missing
    mapping, directory or archive leaves an explicit missing observation.
    """
    nodes = cargo_lock.verified(raw, claimed)
    rows, seen = [], set()
    try:
        roots = _roots(registries)
        for index, node in enumerate(nodes):
            source = node["source"]
            if source is None:
                continue
            filename = f'{node["name"]}-{node["version"]}.crate'
            key = source, filename.casefold()
            if key in seen:
                raise ValueError("aliased package archive names")
            seen.add(key)
            actual = size = None
            status = "missing"
            if source not in roots:
                reason = "unmapped-source"
            else:
                root, directory = roots[source]
                reason = "missing-directory"
                if directory is not None:
                    actual, size = _digest(root, directory, filename)
                    if actual is None:
                        reason = "missing-archive"
                    elif actual != node["checksum"]:
                        status, reason = "mismatch", "sha256-differs"
                    else:
                        status, reason = "checked", "sha256-matches"
            rows.append(dict(index=index, source=source, name=node["name"], version=node["version"],
                             checksum=node["checksum"], actual=actual, bytes=size, status=status, reason=reason))
    except OSError as exc:
        raise ValueError("cannot safely read registry archives") from exc
    return dict(checked=sum(r["status"] == "checked" for r in rows),
                missing=sum(r["status"] == "missing" for r in rows),
                mismatches=sum(r["status"] == "mismatch" for r in rows), rows=rows)


def package_sources(node, registries):
    """Index a live crate directly from the verified Cargo cache. Never
    extract it or open paths supplied by dep-info. The returned root is
    the corresponding standard unpacked registry location.
    """
    cache, directory = _roots(registries)[node["source"]]
    stem = f'{node["name"]}-{node["version"]}'
    filename = stem + ".crate"
    if (cache.parent.name != "cache" or directory is None
            or _digest(cache, directory, filename)[0] != node["checksum"]):
        raise ValueError("missing or changed live registry package " + stem)
    members, manifest = {}, None
    try:
        with tarfile.open(cache / filename, "r|gz") as archive:
            for entry in archive:
                if entry.isdir():
                    continue
                name = entry.name.removeprefix(stem + "/")
                if (not entry.isfile() or name == entry.name or name in members
                        or any(p in ("", ".", "..") for p in name.split("/"))
                        or "\\" in name or ":" in name):
                    raise ValueError("unsupported registry archive entry")
                stream = archive.extractfile(entry)
                if name == "Cargo.toml":
                    manifest = stream.read()
                    members[name] = hashlib.sha256(manifest).hexdigest()
                else:
                    h = hashlib.sha256()
                    for block in iter(lambda: stream.read(1024 * 1024), b""):
                        h.update(block)
                    members[name] = h.hexdigest()
    except tarfile.TarError as exc:
        raise ValueError("malformed registry archive " + stem) from exc
    if manifest is None or _digest(cache, directory, filename)[0] != node["checksum"]:
        raise ValueError("missing manifest or changed live archive " + stem)
    return cache.parent.parent / "src" / cache.name / stem, members, manifest
