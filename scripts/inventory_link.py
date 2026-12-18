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

from inventory_native import (_digest, _inside, _llvm, _observe, _sha, _sidecar,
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
            yield path, _initializers(_symbols(symbols)), _sha(symbols)
        start = end


def _module(root, path, names):
    """Require a Lake module job, generated C input and matching object symbol."""
    label = path.relative_to(root).as_posix()
    generated = re.fullmatch(r"ir/(.+)\.c\.o(?:\.noexport|\.export)?", label)
    if not generated:
        require(not names, f"initializer without a supported Lean object in {label}")
        return None
    trace, inputs = _trace(root, path)
    module = generated[1].replace("/", ".")
    require(re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*(?:\.[A-Za-z][A-Za-z0-9_]*)*", module)
            and module.replace(".", "/") == generated[1], f"unsupported module path {label}")
    jobs = [s for s in inputs if s.endswith(":c")]
    sources = [_inside(root, s) for s in inputs if "/.lake/build/" in s and s.endswith(".c")]
    require(jobs == [module + ":c"] and sources == [root / "ir" / (generated[1] + ".c")],
            f"module trace mismatch for {label}")
    require(len(names) == 1, f"expected one module initializer in {label}")
    symbol, = names
    suffix = module.replace("_", "__").replace(".", "_")
    prefix = symbol.removesuffix(suffix)
    require(prefix != symbol and re.fullmatch(r"_?initialize_(?:[A-Za-z0-9_]+_)?", prefix),
            f"module and initializer disagree in {label}")
    return module, symbol, prefix, trace


def observe_link(exe: Path) -> dict:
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
                      "External arguments and other initializer prefixes are unresolved.",
                  ])
    del raw
    seen, modules, prefixes = set(), set(), set()
    direct = set(direct)
    for path, names, digest in _object_symbols(nm, sorted(objects)):
        row = dict(object=path.relative_to(root).as_posix(), sha256=_digest(path),
                   direct=path in direct, archives=objects[path], symbolsSha256=digest)
        report["objects"].append(row)
        info = _module(root, path, names)
        if info is None:
            continue
        module, symbol, prefix, trace = info
        require(symbol not in seen and module not in modules, f"ambiguous module {module}")
        seen.add(symbol)
        modules.add(module)
        prefixes.add(prefix)
        require(symbol in image or path not in direct, f"missing direct initializer {symbol}")
        key = "modules" if symbol in image else "unselectedModules"
        report[key].append(dict(row, module=module, symbol=symbol, traceSha256=trace))
    require(report["modules"], "no matching Lean module initializers")
    external = sorted(image - seen)
    for name in external:
        require(not name.startswith(tuple(prefixes)), f"unaccounted local initializer {name}")
    report["externalInitializers"] = external
    for key in ("modules", "unselectedModules"):
        report[key].sort(key=lambda row: row["module"])
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("exe", type=Path, help="trusted executable under .lake/build/bin")
    args = parser.parse_args()
    try:
        report = observe_link(args.exe)
    except (ValueError, OSError, subprocess.SubprocessError, RecursionError) as exc:
        parser.error(str(exc))
    print(json.dumps(report, sort_keys=True))


if __name__ == "__main__":
    main()
