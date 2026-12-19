"""Author a batch of Lean declarations over a pinned Noema grammar projection.

Run in a trusted work area. Capture the exact writer view from a fresh self
ingest, then pass independently pinned edits to stage. The candidate store
holds typed compiler trees and their parent links. Printing a candidate does
not grant it elaboration, behavior, proof, build or deployment authority.

Bind the capture digest in the proposal's "capture" field. Map "files" to
lists of {"name": ..., "old": <command sha256>, "new": [...]} where each
replacement is {"name": ..., "command": <complete declaration>}. Use an
empty list for deletion. Pin the proposal and grammar worker separately.
Keep the receipt digest outside the candidate store. Use print to recover
the files without the proposal, then verify against a fresh successor ingest.
Grammar imports come solely from the captured project. Stage imported grammar
changes separately from their consumers. A mutual block requires a "group"
list in place of "name" on both sides, with all member names in source order.
"""
import argparse
import json
import re
from pathlib import Path
import subprocess
from types import SimpleNamespace
from inventory_store import Reader, digest, encode, fields_of, nat, require, snapshot_view, string
from inventory_regions import _Stream
from successor_tree import check_paths, render, safe

MODEL = "lean.grammar.Syntax"
WRITER = "elaborator:lean-compiler-syntax"
SEQ = "source.model.Sequence"
PREFIX = b"\x0e\x07" + string(MODEL) + nat(0)
COMMAND = "Lean.Parser.Command."
DECLARATION = COMMAND + "declaration"
MUTUAL = COMMAND + "mutual"
DECL_ID = COMMAND + "declId"
NAMED_FORMS = {COMMAND + k for k in ("abbrev", "definition", "theorem", "opaque", "axiom",
                                      "inductive", "coinductive", "classInductive", "structure")}


def capture(a):
    check_paths(a.path)
    require(all(p.endswith(".lean") for p in a.path), "expected Lean files")
    plan = json.loads(a.plan.read_bytes())["result"]
    require(digest(a.exe.read_bytes()) == plan["toolHashes"][0], "different generation reader")
    with snapshot_view(a.db, 2, a.snapshot, a.foundation) as (ids, get, _):
        root, = Reader(get("ingest.head:" + plan["repo"])).value("ingest.Head")
        owner, prefix, tree, census, tool, steps = Reader(get(root)).value("ingest.Root")
        require(root == plan["root"] == f"ingest.root:{owner}:{tree}:{tool.removeprefix('ingest.tool:')}"
                and prefix == "" and owner == plan["repo"] and census == f"census:{owner}:{ids[census]}",
                "wrong ingest root")
        from successor_tree import read_tree
        files = read_tree(get, owner, tree, census)
        args = SimpleNamespace(exe=a.exe, plan=a.plan, db=a.db, snapshot=a.snapshot,
                               insert=a.path, writer=WRITER, base=a.base)
        sources, selection = render(args, ids, get, root, steps, files, tree)
        rows = {}
        for path, data in sources.items():
            key = "lean.grammar.source:" + digest(data)
            raw = get(key)
            require(raw.startswith(PREFIX), "wrong compiler model")
            model = raw[len(PREFIX):].hex()
            text, spans = commands(model)
            require(text == data, "writer and compiler projection differ")
            rows[path] = dict(model=model, content=ids[key], source=digest(data), declarations=spans)
        worker = a.exe.resolve().with_name("noema-lean-index" + a.exe.suffix)
        parser = digest(worker.read_bytes())
        require(parser in plan["toolHashes"], "grammar worker outside ingest plan")
        modules = module_index(files)
        imports = capture_imports(worker, files, sources, rows, modules)
        bind_grammar_modules(rows, files, get, modules)
        result = dict(base=a.base, snapshot=a.snapshot, root=root, selection=selection,
                      reader=plan["toolHashes"][0], parser=parser, imports=imports, files=rows)
    return result


def grammar_stream(raw):
    r = Reader(raw)
    kinds, packed = fields_of(r.node_value(), MODEL)
    r.end()
    s = _Stream(packed)
    require(s.take(4) == b"NSYN" and s.number() == 1 and s.text() == "lean"
            and s.text().startswith("leanprover/lean4:v") and s.number() == 1
            and s.number() == len(kinds) and s.number() == 0, "invalid grammar")
    length = s.number()
    return kinds, s, length


def checked_parts(parts):
    require(isinstance(parts, list) and parts and
            all(isinstance(p, str) and p not in ("", ".", "..") and not re.search(r"[/\\:\x00]", p)
                for p in parts), "invalid grammar import components")
    return tuple(parts)


def module_parts(name):
    """Read a stored header identifier or a pinned legacy worker's display name."""
    parts = re.findall(r"«[^»]*»|[^.«»]+", name)
    require(".".join(parts) == name, "invalid grammar import " + name)
    return checked_parts([part[1:-1] if part.startswith("«") else part for part in parts])


def import_parts(mod, row):
    # The compiler's Name components are authoritative. Only older pinned
    # workers and their captures have a display string alone.
    if "components" in row:
        return checked_parts(row["components"])
    # Lean's old display formatter disabled escaping for pseudo-syntax.
    # A displayed #A.B could mean either one filename or two components.
    lossy = (mod.startswith(("#", "?")) or "✝" in mod or
             (mod.count(".") >= 2 and mod.endswith(("._inaccessible", "._hyg"))))
    require(not (lossy and "." in mod and "«" not in mod),
            "ambiguous legacy grammar import, recapture the source")
    return module_parts(mod)


def module_index(files):
    """Index every project suffix by whole components for both import paths."""
    modules = {}
    for p in files:
        if p.endswith(".lean"):
            parts = p[:-5].split("/")
            for i in range(len(parts)):
                modules.setdefault(tuple(parts[i:]), []).append(p)
    return modules


def bind_grammar_modules(rows, files, get, modules):
    """Pin transitively imported project grammars, even on a parser fast path.

    A term macro can parse as an identifier without a worker import request.
    Walk the stored Lean headers and record any source defining a grammar
    form recognized by GrammarWorker.extend. This is still a syntax check.
    """
    cache = {}

    def module_info(path):
        if path in cache:
            return cache[path]
        sha = digest(files[path][2])
        model = get("lean.grammar.source:" + sha)
        require(model.startswith(PREFIX), "missing compiler grammar for " + path)
        kinds, stream, _ = grammar_stream(model[len(PREFIX):])
        code, form = divmod(stream.number(), 4)
        require(form == 1 and kinds[code] == "Lean.Parser.Module.module" and stream.number() == 2,
                "wrong compiler module")
        pending, deps = 1, []
        while pending:
            pending -= 1
            code, form = divmod(stream.number(), 4)
            if form == 1:
                pending += stream.number()
            elif form in (0, 2):
                token = stream.blob()
                if form == 0 and kinds[code] == "ident":
                    name = token.decode()
                    matches = modules.get(module_parts(name), [])
                    require(len(matches) <= 1, "ambiguous project import " + name)
                    deps.extend(matches)
        extends = any(COMMAND + form in kinds for form in ("macro", "syntax", "elab"))
        cache[path] = deps, sha if extends else None
        return cache[path]

    for path, row in rows.items():
        seen, todo, pins = {path}, list(module_info(path)[0]), {}
        while todo:
            p = todo.pop()
            if p in seen:
                continue
            seen.add(p)
            deps, grammar = module_info(p)
            if grammar:
                pins[p] = grammar
            todo.extend(deps)
        row["grammarModules"] = pins


def commands(model):
    """Recover named command boundaries from the compiler's preorder syntax tree."""
    kinds, s, length = grammar_stream(bytes.fromhex(model))
    source, spans = bytearray(), []

    def branch(name):
        code, form = divmod(s.number(), 4)
        require(form == 1 and kinds[code] == name, "unexpected grammar node")
        return s.number()

    def walk(count, top=None):
        # Follow only the name slots of Command.declaration and direct mutual
        # members. An unselected subtree still contributes all its source bytes.
        owner = top if (top, count) in ((DECLARATION, 2), (MUTUAL, 3)) else None
        stack, first, last, names = [(count, 0, owner)], None, None, []
        expected = 1
        while stack:
            n, index, parent = stack.pop()
            if not n:
                continue
            stack.append((n - 1, index + 1, parent))
            code, form = divmod(s.number(), 4)
            kind = kinds[code]
            # declId ::= ident optionalUniverses. GrammarWorker wraps a
            # physical token and its preceding gap in a "leading trivia" node.
            name_slot = (parent == DECL_ID and index == 0) or (parent == "leading trivia" and index == 1)
            if form == 1:
                size, role = s.number(), None
                if parent == MUTUAL and index == 1 and kind == "null":
                    role, expected = "members", size
                elif parent == "members" and kind == DECLARATION and size == 2:
                    role = DECLARATION
                elif parent == DECLARATION and index == 1:
                    if kind in NAMED_FORMS or kind == COMMAND + "instance":
                        role = kind
                elif parent == COMMAND + "instance" and index == 3 and kind == "null" and size == 1:
                    role = "instance name"
                elif kind == DECL_ID and size == 2 and (
                        (parent in NAMED_FORMS and index == 1) or (parent == "instance name" and index == 0)):
                    role = DECL_ID
                elif parent == DECL_ID and index == 0 and kind == "leading trivia" and size == 2:
                    role = kind
                stack.append((size, 0, role))
            elif form in (0, 2):
                body = s.blob()
                if form == 0:
                    if name_slot and kind == "ident":
                        names.append(body.decode())
                    if first is None:
                        first = len(source)
                    last = len(source) + len(body)
                source.extend(body)
            else:
                require(form == 3, "unsupported node")
        if top is not None and first is not None and last > first:
            span = dict(names=names, kind=top, start=first, end=last, sha256=digest(source[first:last]))
            if len(names) != expected or len({name_key(n) for n in names}) != expected:
                # A mixed group is uneditable, but its named members still
                # participate in ambiguity checks on the rest of the file.
                if names:
                    span["blocked"] = names
                span["names"] = []
            spans.append(span)

    require(branch("Lean.Parser.Module.module") == 2, "wrong module")
    walk(1)
    for _ in range(branch("null")):
        code, form = divmod(s.number(), 4)
        require(form == 1, "missing command")
        walk(s.number(), kinds[code])
    s.end()
    require(length == len(source), "wrong syntax extent")
    return bytes(source), spans


def pinned(path, sha):
    raw = path.read_bytes()
    require(digest(raw) == sha, "changed pinned input")
    return json.loads(raw)


def name_key(name):
    """Compare surface names, including escapes around single components.

    Keep quoted dots intact. Resolving namespaces is left to elaboration.
    """
    return re.sub(r"«([^«».]+)»", r"\1", name)


def selector(edit, keys):
    if set(edit) == keys | {"name"} and isinstance(edit["name"], str) and edit["name"]:
        return DECLARATION, [edit["name"]]
    require(set(edit) == keys | {"group"}, "invalid declaration selector")
    group = edit["group"]
    require(isinstance(group, list) and group and all(isinstance(n, str) and n for n in group)
            and len({name_key(n) for n in group}) == len(group), "invalid mutual group")
    return MUTUAL, group


def anchor(edit):
    return edit["name"] if "name" in edit else encode(edit["group"]).decode()


def edit_commands(source, spans, changes):
    """Replace, remove or expand complete named commands. Reject ambiguous origins."""
    output, cursor, expected = bytearray(), 0, []
    by_index = {}
    owners = {}
    for i, s in enumerate(spans):
        for name in s.get("blocked", s["names"]):
            owners.setdefault(name_key(name), set()).add(i)
    for change in changes:
        kind, names = selector(change, {"old", "new"})
        matches = set().union(*(owners.get(name_key(n), set()) for n in names))
        require(len(matches) == 1, "missing or ambiguous declaration " + anchor(change))
        i, = matches
        old = spans[i]
        require(i not in by_index and old["sha256"] == change["old"] and
                old["kind"] == kind and old["names"] == names, "stale, duplicate or grouped declaration")
        require(type(change["new"]) is list, "expected declaration list")
        if kind == MUTUAL:
            require(len(change["new"]) == 1 and selector(change["new"][0], {"command"}) == (kind, names),
                    "mutual replacement must preserve every member in order")
        by_index[i] = change["new"]
    retained = {key for key, indices in owners.items() if indices.difference(by_index)}
    for i, s in enumerate(spans):
        if i not in by_index:
            expected.append((s["kind"], s["names"], s["sha256"]))
            continue
        output.extend(source[cursor:s["start"]])
        cursor = s["end"]
        parts = []
        for item in by_index[i]:
            kind, names = selector(item, {"command"})
            require(kind == s["kind"], "changed declaration kind")
            for name in names:
                key = name_key(name)
                require(key not in retained, "ambiguous replacement " + name)
                retained.add(key)
            raw = item["command"].encode()
            parts.append(raw)
            expected.append((kind, names, digest(raw)))
        output.extend(b"\n\n".join(parts))
    output.extend(source[cursor:])
    require(output != source, "empty edit")
    return bytes(output), expected


def check_commands(path, model, new, wanted):
    rendered, after = commands(model)
    actual = [(s["kind"], s["names"], s["sha256"]) for s in after]
    require(new == rendered and actual == wanted, "unapproved command changes in " + path)


def rpc(exe, db, requests):
    data = b"".join(json.dumps(dict(jsonrpc="2.0", id=i, method=name, params=p),
                               separators=(",", ":")).encode() + b"\n"
                    for i, (name, p) in enumerate(requests))
    raw = subprocess.check_output([exe, "--db", db, "rpc"], input=data)
    rows = list(map(json.loads, raw.splitlines()))
    require(len(rows) == len(requests), "missing RPC response")
    for i, row in enumerate(rows):
        require(row.get("id") == i and "result" in row and "error" not in row,
                str(row.get("error", "invalid response"))[:500])
    return [row["result"] for row in rows]


def commit(exe, db, base, rows):
    ops = [{"put": pair} for pair in rows]
    result, = rpc(exe, db, [("txn.commit", dict(base=base, ops=ops))])
    require(result["committed"] and result["rev"] == base + 1, "refused candidate")
    # A new process must resolve every key through the persisted revision.
    actual = rpc(exe, db, [("object.get", dict(rev=base + 1, id=k)) for k, _ in rows])
    for row, (k, obj) in zip(actual, rows, strict=True):
        require(row["id"] == k and row["rev"] == base + 1 and row["object"] == obj,
                "changed readback " + k)
    return result["revision"]["snapshot"], {r["id"]: r["object"] for r in actual}


def schema():
    t = {"tvar": 0}
    seq = {"adt": [SEQ, [t]]}
    def ty(name, n, ctors):
        return [name, {"type": dict(arity=n, ctors=[dict(name=k, fields=v) for k, v in ctors])}]
    return [ty(SEQ, 1, [("Empty", []), ("Item", [t]), ("Join", [seq, seq])]),
            ty(MODEL, 0, [("CompilerTree", [{"adt": [SEQ, ["str"]]}, "bytes"])]),
            ty("lean.author.Change", 0, [("Change", ["str"] * 8)])]


def value(ty, data):
    return {"value": dict(ty={"adt": [ty, []]}, hex=data)}


def link(fields):
    ty = "lean.author.Change"
    raw = nat(1) + nat(1) + string(ty) + nat(0) + nat(len(fields)) + nat(14)
    raw += b"".join(nat(3) + string(s) for s in fields)
    return value(ty, raw.hex())


def parse(worker, path, text, resolve=None):
    """Speak the grammar worker protocol, including nested project imports."""
    seen = set()
    request = [path, text.decode()]
    while True:
        worker.stdin.write(json.dumps(request, ensure_ascii=False).encode() + b"\n")
        worker.stdin.flush()
        row = json.loads(worker.stdout.readline())
        require(isinstance(row, dict), "invalid grammar worker response")
        if set(row) not in ({"import"}, {"import", "components"}):
            require(set(row) == {"tree"}, "compiler refused " + path + ": " + str(row)[:500])
            return row["tree"]["value"]["hex"]
        mod = row["import"]
        require(resolve is not None and isinstance(mod, str) and mod and mod not in seen,
                "unexpected grammar import " + str(mod))
        seen.add(mod)
        request = resolve(mod, import_parts(mod, row))


def capture_imports(worker, files, sources, rows, modules):
    """Replay the original parse and retain only the imported bytes it requested.

    Resolve module names against the *whole* authenticated census, just like
    LeanElab.Grammar.sourceOf. Never look them up in the local working tree.
    """
    imports = {}
    with subprocess.Popen([worker, "--lean-grammar-worker"], stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as proc:
        try:
            for path, data in sources.items():
                deps = {}

                def resolve(mod, parts):
                    matches = modules.get(parts, [])
                    require(len(matches) == 1, "missing or ambiguous grammar module " + mod)
                    p, = matches
                    raw = files[p][2]
                    deps[mod] = dict(path=p, source=digest(raw), components=list(parts))
                    imports[p] = raw.decode()
                    return [p, imports[p]]

                require(parse(proc, path, data, resolve) == rows[path]["model"],
                        "different parent grammar " + path)
                if deps:
                    rows[path]["dependencies"] = deps
            proc.stdin.close()
            require(proc.wait() == 0, "grammar capture failed")
        finally:
            if proc.poll() is None:
                proc.kill()
    return imports


def grammar_pins(row):
    pins = row.get("grammarModules")
    require(isinstance(pins, dict), "missing grammar pins, recapture the source")
    return pins


def grammar_dependencies(row):
    """Validate each path and normalize pins from string-only workers."""
    deps = {}
    for mod, dep in row.get("dependencies", {}).items():
        parts = import_parts(mod, dep)
        path = dep.get("path")
        require(isinstance(path, str) and path.endswith(".lean") and
                tuple(path[:-5].split("/")[-len(parts):]) == parts,
                "wrong grammar dependency path for " + mod)
        safe(path)
        deps[mod] = dict(dep, components=list(parts))
    return deps


def parse_candidate(proc, path, data, parent, edited):
    deps = grammar_dependencies(parent["files"][path])
    require(not set(edited).intersection(grammar_pins(parent["files"][path])),
            "edited grammar dependency for " + path)
    used = set()

    def resolve(mod, parts):
        require(mod in deps, "uncaptured grammar import " + mod)
        require(list(parts) == deps[mod]["components"], "changed grammar import components " + mod)
        p = deps[mod]["path"]
        require(p not in edited, "edited grammar dependency " + p)
        text = parent.get("imports", {}).get(p)
        require(isinstance(text, str) and digest(text.encode()) == deps[mod]["source"],
                "missing or changed grammar input " + p)
        used.add(mod)
        return [p, text]

    model = parse(proc, path, data, resolve)
    require(used == deps.keys(), "changed grammar dependencies " + path)
    return model


def stage(a):
    parent = pinned(a.capture, a.capture_sha256)
    plan = pinned(a.edits, a.edits_sha256)
    require(set(plan) == {"capture", "files"} and plan["capture"] == a.capture_sha256 and
            plan["files"] and set(plan["files"]) <= set(parent["files"]), "unbound edits")
    check_paths(plan["files"])
    exe = a.exe.resolve(strict=True)
    require(digest(exe.read_bytes()) == parent["reader"], "wrong reader")
    worker = exe.with_name("noema-lean-index" + exe.suffix)
    require(digest(worker.read_bytes()) == a.parser_sha256 == parent.get("parser"),
            "wrong grammar worker")
    require(not a.out.exists() and not a.db.exists() and not a.receipt.exists(),
            "expected fresh candidate and destination")
    rows = schema()
    for p in plan["files"]:
        src = parent["files"][p]
        grammar_pins(src)
        require(digest(PREFIX + bytes.fromhex(src["model"])) == src["content"], "stale compiler value")
        rows.append(["lean.author.parent:" + p, value(MODEL, src["model"])])
    base, original = commit(exe, a.db, 1, rows)
    writes, expected = [], {}
    with subprocess.Popen([worker, "--lean-grammar-worker"], stdin=subprocess.PIPE,
                          stdout=subprocess.PIPE) as proc:
        try:
            for p, edits in plan["files"].items():
                old = parent["files"][p]
                data, spans = commands(original["lean.author.parent:" + p]["value"]["hex"])
                require(digest(data) == old["source"] and spans == old["declarations"], "bad origin")
                new, wanted = edit_commands(data, spans, edits)
                hexval = parse_candidate(proc, p, new, parent, plan["files"])
                check_commands(p, hexval, new, wanted)
                expected[p] = dict(source=digest(new), content=digest(PREFIX + bytes.fromhex(hexval)),
                                   declarations=[anchor(e) for e in edits])
                writes.append(["lean.author.candidate:" + p, value(MODEL, hexval)])
                if old.get("dependencies"):
                    expected[p]["dependencies"] = grammar_dependencies(old)
                expected[p]["grammarModules"] = grammar_pins(old)
                for edit in edits:
                    fields = [parent["root"], parent["snapshot"], p, old["content"], anchor(edit),
                              edit["old"], expected[p]["content"], a.edits_sha256]
                    writes.append(["lean.author.change:" + digest(encode(fields)), link(fields)])
            proc.stdin.close()
            require(proc.wait() == 0, "compiler worker failed")
        finally:
            if proc.poll() is None:
                proc.kill()
    snapshot, _ = commit(exe, a.db, 2, writes)
    receipt = dict(origin=parent["snapshot"], capture=a.capture_sha256, edits=a.edits_sha256,
                   base=base, snapshot=snapshot, files=expected, revision=3)
    print_candidate(exe, a.db, a.out, receipt)
    return receipt


def print_candidate(exe, db, out, receipt):
    expected = receipt["files"]
    check_paths(expected)
    require(expected and db.is_file() and not out.exists(), "missing candidate or occupied output")
    head, = rpc(exe, db, [("rev.get", {})])
    require(head["rev"] == receipt["revision"] == 3 and head["snapshot"] == receipt["snapshot"],
            "unexpected candidate revision")
    keys = ["lean.author.candidate:" + p for p in expected]
    rows = rpc(exe, db, [("object.get", dict(rev=3, id=k)) for k in keys])
    # Only readbacks enter the writer. The approved replacement text is never a fallback.
    import tempfile
    with tempfile.TemporaryDirectory() as tmp:
        args = ["lean", "-DwarningAsError=true", "--run", Path(__file__).with_name("PrintLeanModel.lean")]
        for i, (p, row) in enumerate(zip(expected, rows, strict=True)):
            data = row["object"]["value"]["hex"]
            require(row["id"] == keys[i] and row["rev"] == 3 and row["object"] == value(MODEL, data)
                    and digest(PREFIX + bytes.fromhex(data)) == expected[p]["content"],
                    "different stored candidate " + p)
            src = Path(tmp) / f"{i}.hex"
            src.write_bytes(data.encode())
            args.extend([src, Path(tmp) / str(i)])
        subprocess.run(args, check=True)
        bodies = {p: (Path(tmp) / str(i)).read_bytes() for i, p in enumerate(expected)}
        require(all(digest(v) == expected[p]["source"] for p, v in bodies.items()), "wrong writer result")
        out.mkdir()
        for p, data in bodies.items():
            dest = out / p
            dest.parent.mkdir(parents=True, exist_ok=True)
            with dest.open("xb") as f:
                f.write(data)


def verify(receipt, successor):
    require(receipt["files"] and receipt["origin"] != successor["snapshot"] and
            receipt["files"].keys() == successor["files"].keys(), "expected fresh, complete ingest")
    for path, row in receipt["files"].items():
        current = successor["files"][path]
        require(grammar_pins(row) == grammar_pins(current),
                "changed successor grammar dependencies " + path)
        require(grammar_dependencies(row) == grammar_dependencies(current),
                "changed successor grammar dependencies " + path)
        require(row["content"] == current["content"] and row["source"] == current["source"],
                "changed successor model or source " + path)
    return dict(candidate=receipt["snapshot"], successor=successor["snapshot"],
                root=successor["root"], base=successor["base"], files=sorted(receipt["files"]))


def save(path, value):
    data = encode(value) + b"\n"
    with path.open("xb") as f:
        f.write(data)
    print(digest(data))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="mode", required=True)
    for mode in ("capture", "verify", "print"):
        p = sub.add_parser(mode)
        for key in ("db", "exe", "out"):
            p.add_argument("--" + key, type=Path, required=True)
        if mode != "print":
            p.add_argument("--plan", type=Path, required=True)
            for key in ("base", "snapshot", "foundation"):
                p.add_argument("--" + key, required=True)
        if mode == "capture":
            p.add_argument("--path", action="append", required=True)
        else:
            p.add_argument("--receipt", type=Path, required=True)
            p.add_argument("--receipt-sha256", required=True)
    p = sub.add_parser("stage")
    for key in ("capture", "edits", "db", "exe", "out", "receipt"):
        p.add_argument("--" + key, type=Path, required=True)
    for key in ("capture-sha256", "edits-sha256", "parser-sha256"):
        p.add_argument("--" + key, required=True)
    a = parser.parse_args()
    if a.mode == "capture":
        save(a.out, capture(a))
    elif a.mode == "stage":
        save(a.receipt, stage(a))
    else:
        receipt = pinned(a.receipt, a.receipt_sha256)
        if a.mode == "print":
            print_candidate(a.exe.resolve(strict=True), a.db, a.out, receipt)
        else:
            a.path = list(receipt["files"])
            save(a.out, verify(receipt, capture(a)))


if __name__ == "__main__":
    main()
