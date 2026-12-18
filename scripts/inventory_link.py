"""Correlate a trusted Lake executable's defined initializers with local object bytes.

Supply a stationary .lake/build tree. Only installed LLVM observers run. The
executable, response files and traces are observations of a trusted build, not
proof that a linker ran, that a source produced an object or that code ran.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import re
import subprocess

from inventory_native import (_digest, _inside, _llvm, _observe, _paths, _sha, _sidecar,
                              _symbols, _trace)
from inventory_store import require


_ARCHIVES = (".a", ".lib")
_OBJECTS = (".o", ".obj", ".o.export", ".o.noexport")
_NM = ("--extern-only", "--defined-only", "--format=posix", "--no-sort")


def _job(root, path):
    """Match occurrences in order, before rebasing historical checkout paths."""
    label = path.relative_to(root).as_posix()
    rsp = _sidecar(root, path, ".rsp")
    trace, inputs = _trace(root, path)
    local, external = [], []
    for line in rsp.splitlines():
        if not line.strip():
            continue
        arg = json.loads(line)
        require(isinstance(arg, str) and arg and "\0" not in arg, f"invalid argument in {label}")
        name = arg.replace("\\", "/")
        if "/.lake/build/" in name:
            require(not name.startswith(("-", "@")) and name.endswith(_OBJECTS + _ARCHIVES),
                    f"unsupported local link argument {name}")
            local.append(name)
        else:
            require(not name.startswith("@") and not name.lower().endswith(_OBJECTS + _ARCHIVES),
                    f"unsupported external input {name}")
            external.append(arg)
    require(local and local == [s for s in inputs if "/.lake/build/" in s],
            f"trace and response inputs differ for {label}")
    paths = [_inside(root, s) for s in local]
    require(len(set(paths)) == len(paths), f"duplicate link input in {label}")
    for p in paths:
        require(p.is_file(), f"missing link input {p}")
    return paths, dict(path=label, sha256=_digest(path), traceSha256=trace,
                       responseSha256=_sha(rsp), inputs=[p.relative_to(root).as_posix() for p in paths],
                       externalArguments=external)


def _archive(ar, archive, members):
    """Check names, order, individual boundaries and every byte, even for unused members."""
    with archive.open("rb") as stream:
        require(stream.read(8) == b"!<arch>\n", f"unsupported or thin archive {archive}")
    # llvm-ar p without a member argument emits all payloads in archive order.
    # Explicit sizes from tv prevent a shifted member boundary going unnoticed.
    listing = _observe(ar, archive, "tv").decode().splitlines()
    require(len(listing) == len(members), f"archive member count differs for {archive}")
    payload = memoryview(_observe(ar, archive, "p"))
    offset = 0
    for line, member in zip(listing, members, strict=True):
        fields = line.split(maxsplit=7)
        require(len(fields) == 8 and fields[7] == member.name and fields[2].isdecimal(),
                f"archive member mismatch for {member}")
        end = offset + int(fields[2])
        require(end <= len(payload) and payload[offset:end] == member.read_bytes(),
                f"archive member bytes differ for {member}")
        offset = end
    require(offset == len(payload), f"unexpected archive data for {archive}")


def _initializers(symbols):
    found = set()
    for name, code in symbols:
        if name.startswith(("initialize_", "_initialize_")):
            require(code == "T" and name not in found, f"ambiguous initializer {name}")
            found.add(name)
    return found


def _object_symbols(nm, paths):
    """Batch absolute paths below the Windows command line limit."""
    start = 0
    while start < len(paths):
        end, size = start, 0
        while end < len(paths) and size < 12000:
            size += len(str(paths[end])) + 3
            end += 1
        batch = paths[start:end]
        raw = _observe(nm, batch[-1], *_NM, "--print-file-name", *batch[:-1])
        rows = {str(p).encode(): [] for p in batch}
        for line in raw.splitlines():
            label, sep, symbol = line.partition(b": ")
            require(sep and label in rows, "unrecognized object in llvm-nm output")
            rows[label].append(symbol)
        for path in batch:
            symbols = b"\n".join(rows[str(path).encode()])
            require(symbols, f"missing symbol table for {path}")
            yield path, symbols
        start = end


def _generated_input(root, path, module):
    """Read the C path and Lake hash as a pair nested under this module's C job."""
    raw = _sidecar(root, path, ".trace")
    data = json.loads(raw)
    reason = f"module trace mismatch for {path}"
    require(isinstance(data, dict) and data.get("synthetic") is False and
            isinstance(data.get("inputs"), list), reason)
    inputs = data["inputs"]
    labels = list(_paths(inputs))
    job = module + ":c"
    require([s for s in labels if s.endswith(":c")] == [job], reason)
    jobs = [pair[1] for pair in inputs if isinstance(pair, list) and len(pair) == 2 and pair[0] == job]
    require(len(jobs) == 1 and isinstance(jobs[0], list), reason)
    sources = [pair for pair in jobs[0] if isinstance(pair, list) and len(pair) == 2
               and isinstance(pair[0], str) and pair[0].endswith(".c")]
    require(len(sources) == 1, reason)
    name, lake_hash = sources[0]
    name = name.replace("\\", "/")
    require([s for s in labels if s.endswith(".c")] == [name] and
            isinstance(lake_hash, str) and re.fullmatch("[0-9a-f]{16}", lake_hash), reason)
    source = _inside(root, name)
    require(source == root / "ir" / (module.replace(".", "/") + ".c"), reason)
    require(source.is_file(), f"missing generated C input for {path}")
    return _sha(raw), dict(path=source.relative_to(root).as_posix(), tracePath=name,
                           lakeHash=lake_hash, sha256=_digest(source))


def _module(root, path, names):
    """Require a Lake module job, generated C input and matching object symbol."""
    label = path.relative_to(root).as_posix()
    generated = re.fullmatch(r"ir/(.+)\.c\.o(?:\.noexport|\.export)?", label)
    if not generated:
        require(not names, f"initializer without a supported Lean object in {label}")
        return None
    module = generated[1].replace("/", ".")
    require(re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*(?:\.[A-Za-z][A-Za-z0-9_]*)*", module)
            and module.replace(".", "/") == generated[1], f"unsupported module path {label}")
    trace, source = _generated_input(root, path, module)
    require(len(names) == 1, f"expected one module initializer in {label}")
    symbol, = names
    suffix = module.replace("_", "__").replace(".", "_")
    prefix = symbol.removesuffix(suffix)
    require(prefix != symbol and re.fullmatch(r"_?initialize_(?:[A-Za-z0-9_]+_)?", prefix),
            f"module and initializer disagree in {label}")
    return module, symbol, prefix, trace, source


def _variants(previous, candidate, symbol, source):
    """Allow only a direct and an archived export/noexport pair. Neither wins."""
    existing = previous["objectCandidates"]
    if len(existing) != 1 or previous["symbol"] != symbol or previous["generatedC"] != source:
        return False
    pair = [existing[0], candidate]
    roles = {(p["direct"], len(p["archives"])) for p in pair}
    return roles == {(True, 0), (False, 1)} and {p["object"] for p in pair} == {
        source["path"] + ".o.export", source["path"] + ".o.noexport"}


def observe_link(exe: Path, *, require_selection=False) -> dict:
    """Return JSON-ready evidence or refuse incomplete or ambiguous local matches."""
    exe = Path(exe).resolve(strict=True)
    root = exe.parent.parent
    require(exe.parent.name == "bin" and root.name == "build" and root.parent.name == ".lake",
            "expected an executable under .lake/build/bin")
    nm, ar = _llvm("llvm-nm"), _llvm("llvm-ar")
    require(nm, "missing LLVM symbol observer")
    direct, job = _job(root, exe)
    jobs = [job]
    objects = {p: [] for p in direct if not p.name.endswith(_ARCHIVES)}
    for archive in direct:
        if not archive.name.endswith(_ARCHIVES):
            continue
        members, record = _job(root, archive)
        require(not record["externalArguments"] and all(p.name.endswith(_OBJECTS) for p in members),
                f"unsupported archive inputs for {archive}")
        _archive(ar, archive, members)
        jobs.append(record)
        for member in members:
            objects.setdefault(member, []).append(record["path"])

    raw = _observe(nm, exe, *_NM)
    image = _initializers(_symbols(raw))
    report = dict(exe=job["path"], sha256=job["sha256"], nmSha256=_digest(nm),
                  arSha256=_digest(ar) if len(jobs) > 1 else None, symbolsSha256=_sha(raw),
                  jobs=jobs, objects=[], modules=[], unselectedModules=[],
                  externalArguments=job["externalArguments"], limitations=[
                      "Stationary trusted Lake build and LLVM observations assumed.",
                      "No source provenance, link replay, archive selection or execution proof.",
                      "Multiple object candidates leave the providing object unresolved.",
                      "External arguments and other initializer prefixes are unresolved.",
                  ])
    definitions = {}
    seen, modules, prefixes = set(), {}, set()
    direct = set(direct)
    for path, symbols in _object_symbols(nm, sorted(objects)):
        names = _initializers(_symbols(symbols))
        row = dict(object=path.relative_to(root).as_posix(), sha256=_digest(path),
                   direct=path in direct, archives=objects[path], symbolsSha256=_sha(symbols))
        if require_selection:
            definitions[row["object"]] = {s for s, _ in _symbols(symbols)}
        report["objects"].append(row)
        info = _module(root, path, names)
        if info is None:
            continue
        module, symbol, prefix, trace, source = info
        candidate = dict(row, traceSha256=trace)
        if module in modules:
            require(_variants(modules[module], candidate, symbol, source), f"ambiguous module {module}")
            modules[module]["objectCandidates"].append(candidate)
        else:
            require(symbol not in seen, f"ambiguous module {module}")
            modules[module] = dict(module=module, symbol=symbol, generatedC=source,
                                   objectCandidates=[candidate])
        seen.add(symbol)
        prefixes.add(prefix)
        require(symbol in image or path not in direct, f"missing direct initializer {symbol}")
    for name in sorted(modules):
        entry = modules[name]
        key = "modules" if entry["symbol"] in image else "unselectedModules"
        report[key].append(entry)
    require(report["modules"], "no matching Lean module initializers")
    external = sorted(image - seen)
    for name in external:
        require(not name.startswith(tuple(prefixes)), f"unaccounted local initializer {name}")
    report["externalInitializers"] = external
    if require_selection:
        from inventory_selection import select_providers
        select_providers(root, exe, report, definitions, raw)
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("exe", type=Path, help="trusted executable under .lake/build/bin")
    parser.add_argument("--require-selection", action="store_true",
                        help="require a mapped Windows deployment image and verified startup relocations")
    args = parser.parse_args()
    try:
        report = observe_link(args.exe, require_selection=args.require_selection)
    except (ValueError, OSError, subprocess.SubprocessError, RecursionError) as exc:
        parser.error(str(exc))
    print(json.dumps(report, sort_keys=True))


if __name__ == "__main__":
    main()
