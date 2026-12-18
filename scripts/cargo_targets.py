"""Observe ordinary Cargo library, binary and example roots (WG-7171).

The caller supplies authenticated Git bytes and the regular-file inventory.
The target list does not establish compilation, module reachability or effects.
"""
from __future__ import annotations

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
