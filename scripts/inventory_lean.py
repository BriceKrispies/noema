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
        require(set(_names(type_uses)).issubset(_names(uses)), "type dependency absent from declaration uses")
        declarations.append(dict(name=name, kind=kind, unsafe=unsafe, typeHash=typ,
                                 bodyHash=body, range=span, typeUses=type_uses, uses=uses))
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


def _commands(sources, lean, result, pin, owners=None):
    """Run one isolated parser in catalog dependency order.

    Names are assigned by the pinned module table, never by searching a
    checkout for an import. A file outside that table cannot supply syntax.
    """
    worker = Path(__file__).resolve().with_name("InventoryLean.lean")
    lean = Path(lean).resolve(strict=True)
    root = lean.parent.parent
    env = dict(os.environ, LEAN_SYSROOT=str(root), PATH=str(lean.parent) + os.pathsep + os.environ["PATH"])
    for key in ("LEAN_PATH", "LEAN_SRC_PATH", "LEAN_PLUGIN_PATH"):
        env.pop(key, None)
    requests = {}
    providers = {path: name for name, path in (owners or {}).items() if path in result}
    for path in dict.fromkeys([*providers, *result]):
        file = result[path]
        try:
            text = sources[path].decode().replace("\r\n", "\n")
        except UnicodeDecodeError:
            file["blockers"].append("lean/invalid-utf8")
            continue
        requests[path] = json.dumps([path, text, providers.get(path, "")], ensure_ascii=False).encode() + b"\n"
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
        file["commands"] = command_spans(data, commands)


def _token_digest(tokens):
    return digest(json.dumps(tokens, separators=(",", ":")).encode())


def command_spans(data, commands):
    """Map disjoint, scalar-aligned spans from Lean's LF text into Git bytes."""
    cr = [m.start() - i for i, m in enumerate(re.finditer(b"\r\n", data))]
    result, last = [], 0

    def physical(i):
        n = i + bisect_left(cr, i)
        require(n == len(data) or data[n] & 0xc0 != 0x80, "Lean command splits a Unicode scalar")
        return n

    for kind, start, end, *extra in commands:
        require(type(kind) is str and kind and type(start) is type(end) is int and
                last <= start < end <= len(data) - len(cr), "invalid Lean command span")
        row = dict(kind=kind, startByte=physical(start), endByte=physical(end),
                   normalizedStart=start, normalizedEnd=end)
        if extra:
            tokens, = extra
            leaves, prev = [], start
            for ident, a, b in tokens:
                require(type(ident) is bool and type(a) is type(b) is int and prev <= a <= b <= end,
                        "invalid Lean token extent")
                leaves.append((ident, physical(a), physical(b)))
                prev = b
            row["tokensSha256"] = _token_digest(leaves)
        result.append(row)
        last = end
    return result


def _check_coordinates(source, commands):
    spans = command_spans(source, ((c["kind"], c["normalizedStart"], c["normalizedEnd"])
                                   for c in commands))
    for expected, row in zip(spans, commands):
        if "tokensSha256" in row:
            pin = row["tokensSha256"]
            require(type(pin) is str and re.fullmatch("[0-9a-f]{64}", pin), "invalid Lean token digest")
            expected["tokensSha256"] = pin
    require(spans == commands and all(type(c[k]) is int for c in commands
                                      for k in ("startByte", "endByte")),
            "inconsistent Lean command coordinates")


def command_bindings(source, commands, declarations):
    """Containment of compiler ranges in independently parsed commands.

    Lean uses one-based lines and zero-based Unicode scalar columns. A
    generated member may have no range or share a range with its parent.
    Containment is positional evidence only, never proof of a generator.
    """
    result = {}
    if not commands:
        return result
    _check_coordinates(source, commands)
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

    seen = set()
    for d in declarations:
        require(d["name"] not in seen, "ambiguous compiler declaration")
        seen.add(d["name"])
        if not d["range"]:
            continue
        a, b, c, e = d["range"]
        require(all(type(i) is int for i in (a, b, c, e)), "invalid declaration coordinates")
        start, end = position(a, b), position(c, e)
        if start is None or end is None or end <= start:
            continue
        i = bisect_right(starts, start) - 1
        if i >= 0 and end <= commands[i]["normalizedEnd"]:
            result[d["name"]] = i
    return result


def check_command_tree(source, commands, compiler, kinds, packed):
    """Cross-check the stored Lean NSYN command roots against the parser.

    Compare the actual bytes, top-level branch kinds and token extents. A
    match says nothing about the meaning or ownership of internal nodes.
    """
    from inventory_regions import _Stream

    _check_coordinates(source, commands)
    require(type(packed) is bytes and _names(kinds) and len(kinds) == len(set(kinds)),
            "invalid Lean syntax dictionary")
    r = _Stream(packed)
    require(r.take(4) == b"NSYN" and r.number() == 1 and r.text() == "lean" and
            r.text() == "leanprover/lean4:v" + compiler and r.number() == 1 and r.number() == len(kinds) and
            r.number() == 0 and r.number() == len(source), "wrong Lean syntax header")
    pos, cursor = 0, 0

    def branch(expected=None):
        k, form = divmod(r.number(), 4)
        require(k < len(kinds) and form == 1 and (expected is None or kinds[k] == expected),
                "wrong Lean syntax branch")
        return kinds[k], r.number()

    def command(expected=None, label=None):
        nonlocal cursor, pos
        kind, pending = branch(expected)
        start = end = None
        leaves = []
        while pending:
            k, form = divmod(r.number(), 4)
            require(k < len(kinds) and form != 3, "unknown or missing Lean syntax node")
            pending -= 1
            if form == 1:
                pending += r.number()
                continue
            data = r.blob()
            require(source.startswith(data, pos), "stored Lean source differs from Git")
            if form == 0:
                require(kinds[k] in ("ident", "atom"), "unknown Lean token")
                if start is None:
                    start = pos
                end = pos + len(data)
                leaves.append((kinds[k] == "ident", pos, end))
            else:
                require(k == 0, "invalid Lean trivia")
            pos += len(data)
        if kind == "Lean.Parser.Command.eoi":
            require(expected == kind and leaves == [(False, len(source), len(source))],
                    "misplaced Lean end marker")
            return
        require(cursor < len(commands), "extra stored Lean command")
        row = commands[cursor]
        require((label or kind, start, end) == (row["kind"], row["startByte"], row["endByte"]),
                f"stored Lean command differs at index {cursor}")
        require(row.get("tokensSha256") == _token_digest(leaves),
                f"stored Lean tokens differ at index {cursor}")
        cursor += 1

    require(kinds[0] == "Lean.Parser.Module.module" and branch(kinds[0])[1] == 2 and
            branch("Lean.Parser.Module.header")[1] == 3, "wrong Lean module shape")
    for node, label in (("moduleTk", "module"), ("prelude", "prelude"), ("import", "import")):
        _, size = branch("null")
        require(label == "import" or size <= 1, "duplicate Lean header directive")
        for _ in range(size):
            command("Lean.Parser.Module." + node, label)
    _, size = branch("null")
    require(size >= 1, "missing Lean end marker")
    for _ in range(size - 1):
        command()
    command("Lean.Parser.Command.eoi")
    r.end()
    require(cursor == len(commands) and pos == len(source), "incomplete stored Lean commands")


def command_owner(source, file, steps, ids, get, compiler):
    """Return the unique matching compiler syntax output or a named gap."""
    key = "lean.grammar.source:" + digest(source)
    matches = [(step["plugin"], out["id"], out["content"]) for step in steps
               for out in step["outputs"] if out["id"].startswith("lean.grammar.source:")]
    if not matches:
        return None, "missing Lean syntax tree"
    if key not in ids or matches != [("elaborator:lean-compiler-syntax", key, ids[key])]:
        return None, "ambiguous or stale Lean syntax tree"
    if any(b.startswith(("lean/syntax/", "lean/invalid-utf8")) for b in file["blockers"]):
        return None, "incomplete Lean parse"
    try:
        kinds, packed = Reader(get(key)).value("lean.grammar.Syntax")
        check_command_tree(source, file["commands"], compiler, kinds, packed)
    except (ValueError, TypeError, RecursionError) as exc:
        return None, "invalid Lean syntax tree/" + str(exc)
    return key, None


def _decode(raw):
    reader = Reader(raw)
    obj = reader.node_value()
    reader.end()
    return obj


def catalog_roles_pin(notes):
    """Only an unambiguous compiler auxiliary table may identify generated families."""
    from inventory_receipts import _data_hash

    if type(notes) is not list:
        return None
    tables = [n for n in notes if type(n) is tuple and n[0] == "DependencyRoles"]
    if len(tables) != 1 or tables[0][1] != 0 or len(tables[0][2]) != 1:
        return None
    return _data_hash(tables[0][2][0])


def _missing_family_range(declarations):
    return any(d["kind"] in (5, 6, 7) and not d["range"] for d in declarations)


def family_origins(pin, graph, declarations, commands, keys, positions, steps, ids, get):
    """Explain spanless kernel family members without granting range or proof credit.

    The catalog and stored role table must agree on the exact family edges.
    A constructor is listed by its inductive. A recursor lists its entire
    inductive group. Keep every anchor and require one common command.
    Never use an inferred origin as another member's range.
    """
    from inventory_receipts import _data_hash

    if not pin or not graph or not _missing_family_range(declarations):
        return {}
    outputs = [(s["plugin"], o["id"], o["content"]) for s in steps for o in s["outputs"]
               if o["id"].startswith("lean.roles:")]
    if len(outputs) != 1:
        return {}
    plugin, key, cid = outputs[0]
    if plugin != "elaborator:lean-compiler-syntax" or key not in ids or ids[key] != cid:
        return {}
    try:
        raw = get(key)
        require(digest(raw) == cid and raw[:2] == b"\x0e\x0f", "invalid Lean role object")
        payload = _decode(raw[2:])
        require(type(payload) is bytes and key == "lean.roles:" + digest(payload), "stale Lean roles")
        link, rows = fields_of(_decode(payload), "DependencyRoles")
        require(link == graph and type(rows) is list and _data_hash(rows) == pin,
                "unbound Lean dependency roles")
        indexed = {d["name"]: d for d in declarations}
        families, parents = {}, {}
        for row in rows:
            name, body, family, derived = fields_of(row, "Roles")
            require(name in indexed and name not in families and type(derived) is bool,
                    "invalid Lean dependency role")
            d = indexed[name]
            require(len(set(_names(family))) == len(family) and
                    set(d["uses"]) == set(d["typeUses"]) | set(_names(body)) | set(family),
                    "inconsistent Lean dependencies")
            require((d["kind"] in (5, 6, 7) or not family) and
                    (d["kind"] not in (5, 6) or not body) and
                    (d["kind"] not in (5, 6, 7) or not derived), "inconsistent Lean family role")
            families[name] = family
            if d["kind"] == 5:
                for child in family:
                    require(child in indexed and indexed[child]["kind"] == 6 and child not in parents,
                            "ambiguous Lean constructor")
                    parents[child] = name
        require(families.keys() == indexed.keys(), "incomplete Lean dependency roles")
    except (ValueError, TypeError, RecursionError):
        return {}

    def safe(name, kind):
        d = indexed.get(name)
        return d is not None and d["kind"] == kind and not d["unsafe"] and d["bodyHash"] == -1

    result = {}
    for name, d in indexed.items():
        if d["range"] or d["kind"] not in (5, 6, 7) or not safe(name, d["kind"]):
            continue
        if d["kind"] == 5:
            # Each constructor belongs to exactly one inductive. An empty,
            # partially ranged or split constructor list supplies no anchor.
            anchors = families[name]
            if not anchors or not all(safe(c, 6) and families[c] == [c] and
                                      name in indexed[c]["typeUses"] for c in anchors):
                continue
            evidence = dict(constructors=anchors)
        else:
            if d["kind"] == 6:
                if families[name] != [name] or name not in parents:
                    continue
                anchors = [parents[name]]
            else:
                anchors = families[name]
            if not anchors or not all(safe(p, 5) and p in d["typeUses"] for p in anchors):
                continue
            evidence = dict(parent=anchors[0]) if len(anchors) == 1 else dict(parents=anchors)
        i = positions.get(anchors[0])
        if (type(i) is not int or not 0 <= i < min(len(commands), len(keys)) or
                any(not indexed[a]["range"] or type(positions.get(a)) is not int or
                    positions[a] != i for a in anchors)):
            continue
        kind = commands[i]["kind"]
        if kind != "Lean.Parser.Command.mutual" and (
                kind != "Lean.Parser.Command.declaration" or "parents" in evidence):
            continue
        result[name] = dict(kind="family", **evidence, command=keys[i], roles=key,
                            catalogRolesSha256=pin)
    return result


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


def _catalog_rows(sources, catalog, catalog_sha256, pin):
    raw = Path(catalog).read_bytes()
    require(digest(raw) == catalog_sha256, "catalog digest mismatch")
    compiler, config, rows = fields_of(_decode(raw), "Catalog")
    del raw
    require(compiler == pin, "catalog toolchain mismatch")
    require("lakefile.lean" in sources and _text_hash(sources["lakefile.lean"]) == config,
            "catalog lakefile mismatch")
    require(type(rows) is list and rows, "empty compiler catalog")
    owners, paths, providers = {}, set(), {}
    for row in rows:
        module, path, sha, *_ = fields_of(row, "Entry")
        require(type(module) is str and module and type(path) is str and path
                and module not in owners and path not in paths,
                "duplicate or missing catalog module or path")
        owners[module] = path
        paths.add(path)
        # A stale row still participates in catalog reconciliation, but
        # cannot lend its module identity to syntax in another Git blob.
        if path in sources and _text_hash(sources[path]) == sha:
            providers[module] = path
    return rows, owners, providers


def _catalog(sources, rows, owners, result):
    from inventory_receipts import receipt_id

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
            if tag == 1 and _missing_family_range(graph["declarations"]):
                file["catalogRolesSha256"] = catalog_roles_pin(fields[3])
        except (ValueError, TypeError, RecursionError) as exc:
            problems.append("lean/invalid-compiler-graph/" + str(exc))
        if not problems:
            live.add(module)
        file["blockers"].extend(problems)
    for path in result.keys() - set(owners.values()):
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
    try:
        rows, owners, providers = _catalog_rows(sources, catalog, catalog_sha256, pin)
    except (OSError, ValueError, TypeError, RecursionError) as exc:
        _commands(sources, lean, result, pin)
        for file in result.values():
            file["blockers"].append("lean/invalid-catalog/" + str(exc))
        return result
    _commands(sources, lean, result, pin, providers)
    try:
        _catalog(sources, rows, owners, result)
    except (OSError, ValueError, TypeError, RecursionError) as exc:
        for file in result.values():
            file["blockers"].append("lean/invalid-catalog/" + str(exc))
    return result
