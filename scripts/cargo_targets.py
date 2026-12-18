"""Observe ordinary Cargo library, binary and example roots (WG-7171).

The caller supplies authenticated Git bytes and the regular-file inventory.
The target list does not establish compilation, module reachability or effects.
"""
from __future__ import annotations

from pathlib import Path
import re

from cargo_requirements import _NAME, _read, _require, _resolve


def project(files: list[str], manifest: str, raw: bytes) -> list[dict]:
    """Select explicit and default roots, then flat binaries and examples in path order."""
    doc, _, _, _ = _read(manifest, raw, [])
    package = doc["package"]["name"]
    base = manifest.removesuffix("Cargo.toml")
    index, bins, examples = {}, [], []
    _require(type(files) is list, "expected a regular-file inventory")
    for path in files:
        _require(type(path) is str and "\\" not in path and ":" not in path
                 and all(p not in ("", ".", "..") for p in path.split("/")), "invalid inventory path")
        key = path.casefold()
        index.setdefault(key, []).append(path)
        if not key.startswith(base.casefold()):
            continue
        relative = key[len(base):]
        _require(relative != "build.rs" and not relative.startswith(("tests/", "benches/")),
                 "unsupported automatic target")
        for directory, group in (("src/bin/", bins), ("examples/", examples)):
            if relative.startswith(directory):
                leaf = path.removeprefix(base + directory)
                _require("/" not in leaf and leaf.endswith(".rs") and _NAME.fullmatch(leaf[:-3]),
                         "unsupported automatic target path")
                group.append((path, leaf[:-3]))

    def present(path):
        candidates = index.get(path.casefold(), [])
        _require(not candidates or candidates == [path], "ambiguous or case-aliased target path")
        return bool(candidates)

    _require(present(manifest), "manifest absent from inventory")
    result, names, paths = [], set(), set()

    def add(name, kind, path):
        key = kind, name.lower().replace("-", "_")
        _require(present(path) and key not in names and path.casefold() not in paths,
                 "absent or aliased target")
        result.append(dict(name=name, kind=kind, path=path))
        names.add(key)
        paths.add(path.casefold())

    default_lib, main = base + "src/lib.rs", base + "src/main.rs"
    lib = doc.get("lib", {})
    has_lib = present(default_lib)
    if "lib" in doc or has_lib:
        path = _resolve(manifest, lib.get("path", "src/lib.rs"))
        _require(not has_lib or path == default_lib, "unused default library")
        add(lib.get("name", package.replace("-", "_")), lib.get("crate-type", ["lib"])[0], path)

    explicit = set()
    for binary in doc.get("bin", []):
        path = _resolve(manifest, binary["path"])
        add(binary["name"], "bin", path)
        explicit.add(path)
    if present(main):
        _require(not explicit or main in explicit, "unaccounted default binary")
        if not explicit:
            add(package, "bin", main)
    for path, name in sorted(bins):
        if path not in explicit:
            add(name, "bin", path)
    for path, name in sorted(examples):
        add(name, "example", path)
    _require(result, "no supported targets")
    return result


def verify(files: list[str], manifest: str, raw: bytes, claimed: object) -> list[dict]:
    """Require every target in order, including its normalized source path and kind."""
    expected = project(files, manifest, raw)
    _require(type(claimed) is list and claimed == expected, "Cargo target selection differs")
    return expected


def dep_info(raw: bytes, outputs: list[Path], *, rustc: bool) -> list[Path]:
    """Check every rule of one Cargo or rustc depfile, including rustc's
    empty source rules. Keep Windows drive colons and directory separators.
    Only the literal path dialect emitted by these producers is supported.
    """
    rows, leaves = [], []
    for line in raw.decode("utf-8").splitlines():
        if not line or (rustc and line.startswith("# env-dep:")):
            continue
        left, sep, right = line.partition(": ")
        if not sep:
            _require(rustc and line.endswith(":"), "unexpected dep-info rule")
            leaves.append(line[:-1].replace("\\ ", " "))
            continue
        _require(not leaves and right and not re.search(r"[$#\t\x00]", line),
                 "unsupported dep-info spelling")
        paths = [s.replace("\\ ", " ") for s in re.split(r"(?<!\\) ", right)]
        _require(all(paths) and len(paths) == len(set(paths)), "duplicate or empty dep-info input")
        rows.append((left.replace("\\ ", " "), paths))
    _require(rows and [out for out, _ in rows] == list(map(str, outputs))
             and all(paths == rows[0][1] for _, paths in rows)
             and (not rustc or leaves == rows[0][1]), "inconsistent dep-info outputs or inputs")
    return [Path(p) for p in rows[0][1]]


def fingerprint_inputs(raw: bytes) -> list[tuple[int, str]]:
    """Cargo's v1 binary dep-info for native, non-checksummed builds.

    Root 0 denotes the package, 1 the target directory. Registry sources
    are immutable to Cargo and omitted here. Their rustc inputs are checked
    separately against the locked archive. Refuse environment observations
    until their values can be independently reconciled.
    """
    offset = 0

    def take(size):
        nonlocal offset
        end = offset + size
        _require(end <= len(raw), "truncated Cargo dep-info")
        data = raw[offset:end]
        offset = end
        return data

    def number():
        return int.from_bytes(take(4), "little")

    _require(take(6) == b"\x01\x00\x00\x00\xff\x01", "unknown Cargo dep-info format")
    paths = []
    for _ in range(number()):
        base = take(1)[0]
        name = take(number()).decode("utf8")
        path = Path(name)
        _require(base in (0, 1) and not path.anchor and path.parts and ".." not in path.parts
                 and str(path) == name and not any(c in name for c in ":\x00\r\n")
                 and "\\" not in path.as_posix() and take(1) == b"\x00",
                 "unsupported Cargo dep-info input")
        paths.append((base, path.as_posix()))
    _require(number() == 0 and offset == len(raw) and len(paths) == len(set(paths)),
             "unexpected Cargo dep-info environment, extra bytes or duplicate input")
    return sorted(paths)


def declarations(raw, source, kinds):
    """Index Rust syntax item occurrences by byte range. These include
    cfg-inactive items. Dep-info only establishes file membership.
    """
    from inventory_regions import _Stream
    from inventory_store import digest

    reader = _Stream(raw)
    _require(reader.take(4) == b"NSYN" and reader.number() == 1 and reader.text() == "rust"
             and reader.text() and reader.number() and reader.number() == len(kinds)
             and reader.number() == 0 and reader.number() == len(source), "wrong Rust syntax header")
    cursor, items, stack = 0, [], [[1, None]]
    while stack:
        count, item = stack[-1]
        if not count:
            if item is not None:
                item["end"] = cursor
                item["sha256"] = digest(source[item["start"]:cursor])
            stack.pop()
            continue
        stack[-1][0] -= 1
        index, form = divmod(reader.number(), 4)
        _require(index < len(kinds) and (form != 2 or index == 0), "invalid Rust syntax kind")
        kind = kinds[index]
        if len(stack) == 1:
            _require(kind == "source_file" and form == 1, "missing Rust source root")
        if form == 1:
            entry = None
            if kind.endswith("_item") or kind in ("macro_definition", "macro_invocation",
                                                  "use_declaration", "extern_crate_declaration"):
                entry = dict(kind=kind, start=cursor)
                items.append(entry)
            stack.append([reader.number(), entry])
        else:
            _require(form in (0, 2), "Rust syntax recovery")
            value = reader.blob()
            _require(source[cursor:cursor + len(value)] == value, "stale Rust syntax bytes")
            cursor += len(value)
    reader.end()
    _require(cursor == len(source), "incomplete Rust syntax")
    return items
