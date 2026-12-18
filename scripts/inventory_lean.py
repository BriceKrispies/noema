"""Independent Lean inventory for WG-7156.

Commands come from parsing the supplied Git blobs. Declarations, including
private and generated constants without source ranges, come from a separately
pinned compiler catalog. Neither enumeration reads responses from the store.
The catalog is a trusted compiler input, not a proof of semantic agreement.
"""
from bisect import bisect_left, bisect_right
import json
import os
from pathlib import Path
import re
import subprocess

from inventory_store import Reader, digest, fields_of, require


def _names(xs):
    require(type(xs) is list and all(type(x) is str and x for x in xs),
            "invalid compiler name list")
    return xs


def graph_rows(m):
    """Decode a lean.graph.Module node, preserving order and multiplicity."""
    module, imports, rows = fields_of(m, "lean.graph.Module")
    require(type(module) is str and module and type(rows) is list, "invalid compiler module")
    declarations, seen = [], set()
    for ty, kind, fields in rows:
        require(ty == "lean.graph.Declaration" and type(kind) is int and 0 <= kind < 8,
                "unknown compiler declaration")
        name, unsafe, typ, body, span, type_uses, uses = fields
        require(type(name) is str and name and name not in seen,
                "missing or duplicate compiler declaration name")
        seen.add(name)
        require(type(unsafe) is bool and type(typ) is int and 0 <= typ < 2**64 and
                type(body) is int and -1 <= body < 2**64, "invalid declaration fields")
        require(type(span) is list and len(span) in (0, 4) and
                all(type(i) is int and i >= 0 for i in span), "invalid declaration range")
        declarations.append(dict(name=name, kind=kind, unsafe=unsafe, typeHash=typ,
                                 bodyHash=body, range=span, typeUses=_names(type_uses),
                                 uses=_names(uses)))
    return dict(module=module, imports=_names(imports), declarations=declarations)


def compare_graph(expected, actual):
    """Compare one authenticated SourceModule with its independent inventory.

    The caller also retains expected['blockers']. A structural match by itself
    cannot discharge an enumeration gap, replay or proof obligation.
    """
    if not expected["module"]:
        return ["lean/no-matching-catalog-module"]
    if not actual:
        return ["lean/missing-stored-module"]
    fields = ("path", "sha256", "module", "imports", "declarations")
    return ["lean/stored-mismatch/" + k for k in fields
            if json.dumps(expected[k], sort_keys=True) != json.dumps(actual.get(k), sort_keys=True)]


def _commands(sources, lean, result, pin):
    """Run one parser process without enabling a project search path."""
    worker = Path(__file__).resolve().with_name("InventoryLean.lean")
    lean = Path(lean).resolve(strict=True)
    root = lean.parent.parent
    env = dict(os.environ, LEAN_SYSROOT=str(root), PATH=str(lean.parent) + os.pathsep + os.environ["PATH"])
    for key in ("LEAN_PATH", "LEAN_SRC_PATH", "LEAN_PLUGIN_PATH"):
        env.pop(key, None)
    requests = {}
    for path, file in result.items():
        try:
            text = sources[path].decode().replace("\r\n", "\n")
        except UnicodeDecodeError:
            file["blockers"].append("lean/invalid-utf8")
            continue
        requests[path] = json.dumps([path, text], ensure_ascii=False).encode() + b"\n"
    output = subprocess.run([lean, "--run", worker], cwd=worker.parent, env=env,
                            input=b"".join(requests.values()), capture_output=True, check=True)
    version, *rows = output.stdout.splitlines()
    require(pin == "leanprover/lean4:v" + version.decode(), "Lean parser version mismatch")
    for path, raw in zip(requests, rows, strict=True):
        lake_hash, (owner, commands, imports, error) = json.loads(raw)
        require(owner == path, "Lean parser response out of order")
        file, data = result[path], sources[path]
        file["lakeHash"] = lake_hash
        file["imports"] = _names(imports)
        if error:
            file["blockers"].append("lean/syntax/" + error)
        # Lean normalizes CRLF before parsing. Restore physical UTF-8 offsets
        # so command IDs always refer to the bytes hashed in the Git tree.
        cr = [m.start() - i for i, m in enumerate(re.finditer(b"\r\n", data))]
        last = 0
        for kind, start, end in commands:
            require(kind and last <= start < end <= len(data) - len(cr), "invalid Lean command span")
            file["commands"].append(dict(kind=kind, startByte=start + bisect_left(cr, start),
                                         endByte=end + bisect_left(cr, end),
                                         normalizedStart=start, normalizedEnd=end))
            last = end


def command_bindings(source, commands, declarations):
    """Containment of compiler ranges in independently parsed commands.

    Lean uses one-based lines and zero-based Unicode scalar columns. A
    generated member may have no range or share a range with its parent.
    Containment is positional evidence only, never proof of a generator.
    """
    result = {}
    if not commands:
        return result
    text = source.replace(b"\r\n", b"\n").decode("utf-8")
    lines = text.split("\n")
    offsets, offset = [], 0
    for line in lines:
        offsets.append(offset)
        offset += len(line.encode()) + 1
    starts = [c["normalizedStart"] for c in commands]

    def position(line, column):
        if 1 <= line <= len(lines) and 0 <= column <= len(lines[line - 1]):
            return offsets[line - 1] + len(lines[line - 1][:column].encode())
        return None

    for d in declarations:
        if not d["range"]:
            continue
        a, b, c, e = d["range"]
        start, end = position(a, b), position(c, e)
        if start is None or end is None or end <= start:
            continue
        i = bisect_right(starts, start) - 1
        if i >= 0 and end <= commands[i]["normalizedEnd"]:
            result[d["name"]] = i
    return result


def _decode(raw):
    reader = Reader(raw)
    obj = reader.node_value()
    reader.end()
    return obj


def _text_hash(data):
    return digest(data.replace(b"\r\n", b"\n"))


def _check_extras(extras, sources, blockers):
    require(type(extras) is list, "invalid compiler inputs")
    for name, tag, fields in extras:
        if (name, tag) == ("Input", 0):
            path, sha = fields
            if path not in sources or digest(sources[path]) != sha:
                blockers.append("lean/stale-extra-input/" + path)
        elif (name, tag) == ("Walk", 0):
            prefix, paths = fields
            if sorted(p for p in sources if p.startswith(prefix)) != _names(paths):
                blockers.append("lean/stale-input-directory/" + prefix)
        else:
            blockers.append("lean/unknown-compiler-input")


def _catalog(sources, catalog, catalog_sha256, result, pin):
    from inventory_receipts import receipt_id

    raw = Path(catalog).read_bytes()
    require(digest(raw) == catalog_sha256, "catalog digest mismatch")
    compiler, config, rows = fields_of(_decode(raw), "Catalog")
    del raw
    require(compiler == pin, "catalog toolchain mismatch")
    require("lakefile.lean" in sources and _text_hash(sources["lakefile.lean"]) == config,
            "catalog lakefile mismatch")
    require(type(rows) is list and rows, "empty compiler catalog")
    owners, paths = {}, set()
    for row in rows:
        module, path, *_ = fields_of(row, "Entry")
        require(module and path and module not in owners and path not in paths,
                "duplicate or missing catalog module or path")
        owners[module] = path
        paths.add(path)
    # The trusted build records local imports before importers. Reject
    # transitive stale inputs even if the current module's own hash matches.
    live = set()
    for row in rows:
        module, path, sha, deps, extras, payload = fields_of(row, "Entry")
        if path not in result:
            continue
        file = result[path]
        if _text_hash(sources[path]) != sha:
            file["blockers"].append("lean/stale-compiler-source")
            continue
        problems = []
        for name in _names(deps):
            if name not in live:
                problems.append("lean/unverified-compiler-import/" + name)
        _check_extras(extras, sources, problems)
        file["compilerInputs"] = extras
        try:
            ty, tag, fields = _decode(payload)
            require(ty == "Module" and tag in (0, 1) and len(fields) == tag + 3,
                    "invalid catalog payload")
            graph = graph_rows(fields[0])
            require(graph["module"] == module, "catalog module mismatch")
            require([n for n in graph["imports"] if n in owners] == deps,
                    "catalog dependency list mismatch")
            if graph["imports"] != file["imports"]:
                problems.append("lean/source-imports-disagree")
            file.update(graph)
            file["receiptId"] = receipt_id(fields[1])
        except (ValueError, TypeError, RecursionError) as exc:
            problems.append("lean/invalid-compiler-graph/" + str(exc))
        if not problems:
            live.add(module)
        file["blockers"].extend(problems)
    for path in result.keys() - paths:
        result[path]["blockers"].append("lean/outside-compiler-catalog")


def read_inventory(sources, catalog, catalog_sha256, lean):
    """Return an entry for every Git .lean path, including unresolved ones.

    sources maps full Git paths to bytes, including compiler inputs and the
    toolchain pin. lean is the pinned compiler executable under its sysroot.
    """
    result = {path: dict(path=path, sha256=digest(data), module=None, receiptId=None, imports=[],
                         declarations=[], commands=[], blockers=[])
              for path, data in sources.items() if path.endswith(".lean")}
    if not result:
        return result
    pin = sources.get("lean-toolchain", b"").decode().strip()
    _commands(sources, lean, result, pin)
    try:
        _catalog(sources, catalog, catalog_sha256, result, pin)
    except (OSError, ValueError, TypeError, RecursionError) as exc:
        for file in result.values():
            file["blockers"].append("lean/invalid-catalog/" + str(exc))
    return result
