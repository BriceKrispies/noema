"""Independent canonical expectation for ownership.record, and a read-only
check of its exact delta. Never relax the revision-2 inventory reader.
"""
from collections import defaultdict
from contextlib import closing, contextmanager
from pathlib import Path
import sqlite3
from typing import NamedTuple

from inventory_audit import REGULAR_MODES, encode
from inventory_lean import _check_extras, _decode, _text_hash
from inventory_receipts import GRAPH, _data_hash, _hashed
from inventory_store import KINDS, Reader, digest, fields_of, history, nat, require, snapshot_hash, string


class InputSchema(NamedTuple):
    path: str
    image: str
    generation: str
    produced: str
    relations: tuple


HISTORICAL = InputSchema("ownership.InputPath.v1", "ownership.Image.v1", "ownership.Generation.v1",
                         "ownership.Generation.v2", ("compiled-from", "include", "embedded", "build-recorder"))
CURRENT = InputSchema("ownership.InputPath.v2", "ownership.Image.v2", "ownership.Generation.v3",
                      "ownership.Generation.v4", HISTORICAL.relations + ("build-config", "toolchain-pin", "compiler-walk"))
PATH, IMAGE, GEN, PRODUCED, KINDS_INPUT = CURRENT
PRODUCER = "ownership.ImageProducer.v1"
CONTRIBUTOR = "ownership.Contributor.v1"
AUTHOR = "noema-ingest"
MESSAGE = "Record selected link inputs"


def catalog_owners(catalog, policy, sources, rpc, images, get):
    """Recover compiler ownership without running the candidate or a Lean worker."""
    raw = Path(catalog).read_bytes()
    require(digest(raw) == policy["tools"]["catalog"], "wrong source catalog")
    compiler, config, rows = fields_of(_decode(raw), "Catalog")
    require(compiler == sources["lean-toolchain"].decode().strip() and
            config == _text_hash(sources["lakefile.lean"]), "foreign catalog configuration")
    needed = {m["module"] for image in images.values() for m in image["modules"]}
    entries = {r["path"]: r for r in rpc["entries"]}
    expected, modules, paths = {}, set(), set()
    for item in rows:
        module, path, sha, _, extras, payload = fields_of(item, "Entry")
        require(module and path and module not in modules and path not in paths, "ambiguous catalog")
        modules.add(module)
        paths.add(path)
        if module not in needed:
            continue
        require(sha == _text_hash(sources[path]), "stale compiler source " + path)
        problems = []
        _check_extras(extras, sources, problems)
        require(not problems, "stale compiler dependencies " + path)
        records = [(s["plugin"], o["id"]) for s in entries[path]["steps"]
                   for o in s["outputs"] if o["id"].startswith(GRAPH)]
        require(len(records) == 1 and records[0][0] == "elaborator:lean-compiler-syntax",
                "missing or ambiguous stored compiler owner " + path)
        p, content, version, graph = fields_of(_hashed(records[0][1], GRAPH, get), "lean.graph.SourceModule")
        ty, tag, fields = _decode(payload)
        require((p, content, version) == (path, digest(sources[path]), rpc["leanVersion"]) and
                ty == "Module" and tag in (0, 1) and len(fields) == 3 + tag and
                fields_of(graph, "lean.graph.Module")[0] == module and
                _data_hash(graph) == _data_hash(fields[0]), "stored compiler graph mismatch " + path)
        expected[path] = dict(module=module, compilerInputs=extras)
    require(needed <= modules, "linked module outside catalog")
    return expected


def _types(produced=False, *, schema=CURRENT):
    def seq(inner):
        return b"\x07" + string("source.model.Sequence") + b"\x01\x07" + string(inner) + b"\0"

    def decl(ctors, fields):
        return b"\0\0" + nat(len(ctors)) + b"".join(
            string(k) + nat(len(fields)) + b"".join(fields) for k in ctors)

    i, s = b"\0", b"\x02"
    types = {schema.path: decl(schema.relations, [i, s, s, i, s, s, i, s, s, s]),
             schema.image: decl(["Image"], [s, s, s, seq(schema.path)]),
             schema.generation: decl(["Generation"], [s] * 7 + [seq(schema.image)])}
    if produced:
        strings = b"\x07" + string("source.model.Sequence") + b"\x01" + s
        types.update({CONTRIBUTOR: decl(["Selected", "UnresolvedSection"], [s, s]),
                      PRODUCER: decl(["ImageProducer"], [s] * 6 + [seq(CONTRIBUTOR)]),
                      schema.produced: decl(["Generation"], [s] * 7 + [seq(schema.image), strings])})
    return types


def selected_providers(label, image):
    selection = image.get("selection") if type(image) is dict else None
    providers = selection.get("providers") if type(selection) is dict else None
    require(type(providers) is dict and any(providers.values()),
            "missing selected-provider observation for " + label)
    return sorted("artifact:" + k for k, symbols in providers.items() if symbols)


def _native_inputs(row, entries):
    """Use depfile order, including repeated Git headers. The indexes only bind identities."""
    source, build = row["nativeSource"], row["nativeCompilation"]
    owner, recorder = source["path"], build["recorderPath"]
    cwd = Path(build["cwd"])
    require(cwd.is_absolute() and build["inputs"] and
            Path(build["inputs"][0]["path"]) == cwd / owner and
            (source["mode"], source["sha256"]) == (entries[owner]["mode"], entries[owner]["sha256"]) and
            build["recorderSha256"] == entries[recorder]["sha256"], "wrong native owner or recorder")
    rows = [("compiled-from", "source:" + owner), ("build-recorder", "source:" + recorder)]
    git, system = {}, {}
    for i, item in enumerate(build["inputs"]):
        path, sha = Path(item["path"]), item["sha256"]
        require(path.is_absolute() and ".." not in path.parts, "invalid depfile path")
        if not path.is_relative_to(cwd):
            require(build["systemInputs"].get(str(path)) == sha, "wrong external input")
            system[str(path)] = sha
            continue
        name = path.relative_to(cwd).as_posix()
        require((name == owner) == (i == 0) and entries[name]["sha256"] == sha, "wrong Git input")
        git[name] = dict(mode=entries[name]["mode"], sha256=sha)
        if i:
            rows.append(("include", "source:" + name))
    require(git == build["gitInputs"] and system == build["systemInputs"], "different depfile indexes")
    return rows


def _provider_inputs(image, live, catalog, entries, schema):
    """Recover selected units and ordered Git inputs without consulting ownership edges."""
    owners = {row["module"]: path for path, row in catalog.items()}
    require(len(owners) == len(catalog), "ambiguous compiler owner")
    result = {}
    for member in image["modules"]:
        obj = member["selectedObject"]
        provider = "artifact:" + obj
        unit = member["generatedC"]["path"]
        owner = owners[member["module"]]
        require(provider not in result and obj != unit and
                obj in {r["object"] for r in member["objectCandidates"]} and
                image["artifactHashes"][unit]["sha256"] == member["generatedC"]["sha256"],
                "ambiguous or stale generated unit")
        # catalog_owners checked the config digest and the toolchain
        # designation against these exact Git files before graph replay.
        inputs = [("compiled-from", "source:" + owner)]
        if schema == CURRENT:
            inputs.extend([("build-config", "source:lakefile.lean"), ("toolchain-pin", "source:lean-toolchain")])
        for kind, tag, data in catalog[owner]["compilerInputs"]:
            if (kind, tag) == ("Input", 0):
                path, sha = data
                require(entries[path]["sha256"] == sha, "wrong catalog input")
                inputs.append(("embedded", "source:" + path))
            else:
                require((kind, tag) == ("Walk", 0), "unsupported catalog input")
                if schema == CURRENT:
                    inputs.append(("compiler-walk", "directory:**/" + data[0]))
        result[provider] = ("artifact:" + unit, inputs)
    selected, seen = set(live), set()
    for obj in image["objects"]:
        name = obj["object"]
        provider = "artifact:" + name
        if provider not in selected:
            continue
        row = image["artifactHashes"][name]
        require(provider not in seen and row["sha256"] == obj["sha256"], "ambiguous or stale selected unit")
        seen.add(provider)
        if provider not in result:
            require(not name.startswith("ir/"), "selected object lacks a compiler owner")
            result[provider] = (provider, _native_inputs(row, entries))
    require(result.keys() == selected == seen, "different selected units")
    return result


def projection(doc, rpc, graph, images, catalog, *, schema=CURRENT):
    """Join per-image selections to ordered occurrences, independently of
    the candidate's stored value, proposed CIDs and responses.
    """
    entries = {r["path"]: r for r in rpc["entries"]}
    subject = dict(policy=doc["policySha256"], commit=doc["policy"]["commit"], tree=rpc["tree"],
                   revision=2, snapshot=doc["snapshot"], root=rpc["root"],
                   rootContent=rpc["rootContent"], toolContent=rpc["toolContent"])
    generation = digest(encode(subject))
    require(encode(subject) == encode(graph["subject"]) and generation == doc["ownership"]["generation"],
            "foreign graph subject")
    pinned = {digest(encode([label, image])): image for label, image in images.items()}
    require(pinned and len(pinned) == len(images) and
            {k for k, es in graph["observations"].items() if any(e[0] == "image" for e in es)} == pinned.keys(),
            "missing or extra image")
    image_pins, image_rows, answers = [], [], []
    directories = {}
    for origin, image in sorted(pinned.items()):
        exe = "artifact:" + image["exe"]
        artifacts = {"artifact:" + path: n["sha256"] for path, n in image["artifactHashes"].items()}
        require(artifacts[exe] == image["sha256"], "wrong image digest")
        image_pins.append([origin, exe, artifacts[exe]])
        edges = graph["observations"][origin]
        require(edges[0] == ["image", "generation:" + rpc["root"], exe], "wrong image origin")
        live = selected_providers(exe, image)
        observed = _provider_inputs(image, live, catalog, entries, schema)
        selected = [(i, b) for i, (r, a, b) in enumerate(edges) if r == "selected-provider" and a == exe]
        require(live and [b for _, b in selected] == live, "different selected provider list")
        by_unit = defaultdict(list)
        for i, (rel, a, b) in enumerate(edges):
            if rel in KINDS_INPUT or rel == "generated-from":
                by_unit[a].append((i, rel, b))
        rows = []
        for position, provider in selected:
            generated = [(i, b) for i, rel, b in by_unit[provider] if rel == "generated-from"]
            require(not generated or len(by_unit[provider]) == 1, "ambiguous generated source")
            via, unit = generated[0] if generated else (-1, provider)
            inputs = by_unit[unit]
            require((unit, [(rel, key) for _, rel, key in inputs]) == observed[provider],
                    "different selected input occurrences for " + provider)
            for index, relation, key in inputs:
                if relation == "compiler-walk":
                    # Store the typed membership event, including empty or
                    # repeated walks. File queries return only Git inputs.
                    prefix = key.removeprefix("directory:**/")
                    directory = graph["nodes"][key]
                    if prefix not in directories:
                        directories[prefix] = digest("".join(sorted(
                            f"{p}\t{e['mode']}\n" for p, e in entries.items()
                            if p.startswith(prefix) and e["mode"] in REGULAR_MODES)).encode())
                    membership = directories[prefix]
                    require(directory == dict(kind="directory", prefix=prefix, content=membership),
                            "stale selected directory")
                    values = [position, provider, artifacts[provider], via, unit, artifacts[unit], index,
                              prefix, key, membership]
                    rows.append((schema.path, schema.relations.index(relation), values))
                    continue
                require(relation in KINDS_INPUT and key.startswith("source:"), "unsupported selected input")
                path = key.removeprefix("source:")
                e = entries[path]
                require(e["mode"] in REGULAR_MODES, "nonregular selected input")
                values = [position, provider, artifacts[provider], via, unit, artifacts[unit], index,
                          path, e["source"], e["sourceContent"]]
                rows.append((schema.path, schema.relations.index(relation), values))
                answers.append(dict(origin=origin, image=exe, imageSha256=artifacts[exe],
                                    provider=provider, providerSha256=artifacts[provider],
                                    unit=unit, unitSha256=artifacts[unit], relation=relation,
                                    ordinals=[0, position] + ([] if via == -1 else [via]) + [index],
                                    **{k: e[k] for k in ("path", "source", "sourceContent", "gitBlob", "mode", "sha256")}))
        image_rows.append((schema.image, 0, [origin, exe, artifacts[exe], rows]))
    pin = doc["ownership"]["sha256"]
    value = [pin, subject["policy"], subject["snapshot"], subject["commit"], subject["root"],
             subject["rootContent"], generation, image_rows]
    return image_pins, value, answers


def producer_records(images, value, *, schema=CURRENT):
    """Recreate each typed producer directly from the pinned LLD observation.

    Check the exact projection without trusting its graph edges. A section
    with no selected public symbol is an unresolved contributor, not a
    discarded input and not a source path we can claim to have resolved.
    """
    origins = {digest(encode([label, image])): (label, image) for label, image in images.items()}
    require(len(origins) == len(images) and origins, "missing or repeated producer images")
    raw, objects, records = [], {}, []
    for image_row in value[7]:
        origin, exe, sha, paths = fields_of(image_row, schema.image)
        require(origin in origins, "unbound or repeated producer")
        label, image = origins.pop(origin)
        require(label.startswith("lake-image/") and image["exe"] == "bin/" + label.removeprefix("lake-image/")
                and exe == "artifact:" + image["exe"] and sha == image["sha256"], "wrong producer identity")
        raw.append(encode([label, image]).decode())
        selection = image["selection"]
        symbols = dict(selection["providers"])
        loaded = set(selection["direct"]) | {r["object"] for r in selection["extracted"]}
        contributing = loaded - set(selection["discarded"])
        contributors, selected, gaps = [], {}, []
        for row in image["objects"]:
            name, content = row["object"], row["sha256"]
            require(name in symbols and type(symbols[name]) is list and
                    type(row["selectedDefinitions"]) is int and row["selectedDefinitions"] == len(symbols[name])
                    and row["contributesSections"] is (name in contributing) and
                    image["artifactHashes"][name]["sha256"] == content, "inconsistent producer object")
            live = bool(symbols.pop(name))
            require(not live or name in contributing, "selected provider without sections")
            if name not in contributing:
                continue
            contributing.remove(name)
            provider = "artifact:" + name
            contributors.append((CONTRIBUTOR, 0 if live else 1, [provider, content]))
            if live:
                selected[provider] = content
            else:
                gaps.append([provider, content])
        require(selected and not symbols and not contributing, "incomplete producer objects")
        owners = []
        ordinal = 0
        for ty, tag, path in paths:
            name, content = path[1:3]
            require(ty == schema.path and selected.get(name) == content, "unobserved provider")
            if tag == 0:
                require(path[0] > ordinal, "repeated or reordered producer owner")
                owners.append(name)
                ordinal = path[0]
            else:
                require(owners and owners[-1] == name and ordinal == path[0], "detached producer input")
        require(owners == sorted(selected), "missing or reordered producer owner")
        fields = [origin, exe, sha, value[4], value[1], value[2], contributors]
        cid = _data_hash((PRODUCER, 0, fields), prefix=b"\x0e\x07" + string(PRODUCER) + b"\0")
        objects["ownership.producer:" + origin] = (cid, fields)
        records.append([origin, exe, cid, len(selected), gaps])
    require(not origins, "missing producer image")
    return raw, objects, records


def additions(value, producers=None, *, schema=CURRENT):
    """Derive the entire allowed object set before contacting the plugin."""
    extra = {k: digest(v) for k, v in _types(bool(producers), schema=schema).items()}
    ty = schema.produced if producers else schema.generation
    if producers:
        require(len(value) == 9 and value[8] == [cid for cid, _ in producers.values()],
                "wrong ordered producer pins")
        extra.update({k: cid for k, (cid, _) in producers.items()})
    else:
        require(len(value) == 8, "missing producer records")
    extra["ownership.generation:" + value[0]] = _data_hash(
        (ty, 0, value), prefix=b"\x0e\x07" + string(ty) + b"\0")
    return extra


@contextmanager
def readonly(path):
    require(not path.is_symlink() and path.is_file() and path.stat().st_nlink == 1, "aliased database")
    with closing(sqlite3.connect(path.resolve(strict=True).as_uri() + "?mode=ro", uri=True)) as db:
        db.execute("PRAGMA trusted_schema=OFF")
        db.execute("PRAGMA query_only=ON")
        db.execute("BEGIN")
        yield db.execute


def _additive_edits(expected, extra):
    """Predict diffEdits for disjoint additions. Each unchanged run is one keep."""
    rows = []
    kept = 0
    for key, cid in expected:
        if key not in extra:
            kept += 1
            continue
        if kept:
            rows.append((len(rows), "k", kept, None, None))
            kept = 0
        rows.append((len(rows), "i", 0, key, cid))
    if kept:
        rows.append((len(rows), "k", kept, None, None))
    return rows


def verify_delta(before, after, ids, value, history_pin, producers=None, *, schema=CURRENT):
    extra = additions(value, producers, schema=schema)
    require(ids.keys().isdisjoint(extra), "ownership would replace existing objects")
    expected = sorted((ids | extra).items())
    pin = snapshot_hash(expected)
    require(not before.samefile(after), "alias of original store")
    with readonly(before) as old, readonly(after) as new:
        original = history(old, 2)
        require(digest(encode(original)) == history_pin and original == history(new, 3) and
                original[1][2][2] == value[2] and
                snapshot_hash(sorted(ids.items())) == value[2], "changed parent or schema")
        metadata = (string(AUTHOR) + string(MESSAGE) + nat(3) + nat(3) + nat(0)).hex()
        require(new("SELECT id,parents,snapshot_id,meta FROM revisions WHERE id=3").fetchall() ==
                [(3, "0102", pin, metadata)], "foreign revision or verification summary")
        edits = new("SELECT seq,op,n,obj_id,content_id FROM revision_edits WHERE rev=3 ORDER BY seq").fetchall()
        require(all(type(seq) is int and type(n) is int for seq, _, n, _, _ in edits) and
                edits == _additive_edits(expected, extra), "not the exact additive revision")
        parent_cids = set(ids.values())
        expected_cids = parent_cids | set(extra.values())
        seen = set()
        objects = "SELECT content_id,kind,bytes FROM objects ORDER BY content_id"
        parent_rows = old(objects)
        for cid, kind, text in new(objects):
            b = bytes.fromhex(text)
            require(cid in expected_cids and cid not in seen and b and b[0] < len(KINDS)
                    and kind == KINDS[b[0]] and text == b.hex() and digest(b) == cid,
                    "foreign or corrupt object")
            seen.add(cid)
            if cid in parent_cids:
                require(next(parent_rows, None) == (cid, kind, text), "changed parent object")
        require(seen == expected_cids and next(parent_rows, None) is None, "missing or extra stored objects")
        for key, raw in _types(bool(producers), schema=schema).items():
            require(new("SELECT bytes FROM objects WHERE content_id=?", (extra[key],)).fetchone() == (raw.hex(),),
                    "changed ownership schema")
        for content, fields in (producers or {}).values():
            raw, = new("SELECT bytes FROM objects WHERE content_id=?", (content,)).fetchone()
            require(encode(Reader(bytes.fromhex(raw)).value(PRODUCER)) == encode(fields), "different stored producer")
        generation = extra["ownership.generation:" + value[0]]
        raw, = new("SELECT bytes FROM objects WHERE content_id=?", (generation,)).fetchone()
        ty = schema.produced if producers else schema.generation
        require(encode(Reader(bytes.fromhex(raw)).value(ty)) == encode(value),
                "different stored projection")
    return pin
