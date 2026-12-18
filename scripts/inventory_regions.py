"""Open source, embedded-language and data obligations for the ordinary ingest.

The source scan is a second, conservative inventory of candidate sites. It is
not a parser or a completeness proof. The ordinary syntax reader embeds child
NSYN streams in syn.EncodedTree. Its flat item stream needs no Python AST.
"""
import re

from inventory_store import Reader, digest, require, string


LAYOUT = {
    "json": "data.json.source", "jsonl": "data.json.lines", "tsv": "tsv.source",
    "toml": "data.toml.source", "yaml": "data.yaml.layout", "text": "data.text.endings",
    "assignments": "data.assignments.source", "sha256": "data.sha256.source",
    "manifest": "data.registry.source", "gitignore": "data.git.source:gitignore",
    "gitattributes": "data.git.source:gitattributes",
}
HOSTS = {"md": "markdown", "markdown": "markdown", "htm": "html", "html": "html",
         "js": "javascript", "cjs": "javascript", "mjs": "javascript", "ts": "typescript",
         "tsx": "tsx", "ps1": "powershell", "psm1": "powershell", "xml": "xml", "svg": "xml"}
FORMATS = {"json": "json", "jsonl": "jsonl", "ndjson": "jsonl", "tsv": "tsv",
           "toml": "toml", "yaml": "yaml", "yml": "yaml", "txt": "text",
           "sha256": "sha256", "scene": "assignments", "manifest": "manifest"}
ALIASES = {"js": "javascript", "ts": "typescript", "py": "python", "md": "markdown",
           "rs": "rust", "cs": "csharp", "yml": "yaml", "htm": "html", "sh": "bash",
           "noema": "operator-terms", "formal": "operator-terms", "test": "operator-terms",
           "text": "utf8-lines", "plaintext": "utf8-lines", "txt": "utf8-lines"}

# Independently pin the standalone grammar routes. Region-only readers and
# semantic compiler fallbacks cannot establish a template's source identity.
TEMPLATE_GRAMMARS = {
    "rust": ("rs", "tree-sitter-rust 0.24.2"),
    "javascript": ("js mjs cjs jsx", "tree-sitter-javascript 0.25.0"),
    "typescript": ("ts mts cts", "tree-sitter-typescript 0.23.2 (LANGUAGE_TYPESCRIPT)"),
    "tsx": ("tsx", "tree-sitter-typescript 0.23.2 (LANGUAGE_TSX)"),
    "csharp": ("cs", "tree-sitter-c-sharp 0.23.5"),
    "python": ("py", "tree-sitter-python 0.25.0"),
    "go": ("go", "tree-sitter-go 0.25.0"),
    "html": ("html htm", "tree-sitter-html 0.23.2"),
    "css": ("css", "tree-sitter-css 0.25.0"),
    "json": ("json jsonc", "tree-sitter-json 0.24.8"),
    "yaml": ("yaml yml", "tree-sitter-yaml 0.7.1"),
    "toml": ("toml scene", "tree-sitter-toml-ng 0.7.0"),
    "markdown": ("md markdown", "tree-sitter-md 0.3.2"),
    "sql": ("sql", "tree-sitter-sequel 0.3.13"),
    "bash": ("sh bash", "tree-sitter-bash 0.25.1"),
    "c": ("c h inc", "tree-sitter-c 0.24.2"),
    "xml": ("xml svg csproj vbproj fsproj props targets config slnx nuspec resx",
            "tree-sitter-xml 0.7.0 (LANGUAGE_XML)"),
    "powershell": ("ps1 psm1", "tree-sitter-powershell 0.26.6"),
    "java": ("java", "tree-sitter-java 0.23.5"),
    "command-lines": ("script batch trace transcript", "command-lines 2"),
    "operator-terms": ("noema", "operator-terms 2"),
}


def _sites(grammar, data):
    """Yield candidate body starts in the original byte coordinate system."""
    if grammar == "markdown":
        fence = None
        for line in re.finditer(rb"(?m)^ {0,3}(\x60{3,}|~{3,})([^\r\n]*)(?:\r?\n|$)", data):
            delim, info = line.groups()
            words = info.strip().split()
            if fence is None:
                fence = delim
                if words:
                    lang = words[0].decode("utf-8", "replace").lower()
                    yield line.end(), ALIASES.get(lang, lang)
            elif delim.startswith(fence) and not words:
                fence = None
    elif grammar in ("html", "xml"):
        for tag in re.finditer(rb"(?i)<(script|style|foreignobject|usingtask|exec)\b[^>]*>", data):
            kind = tag[1].lower()
            language = "css" if kind == b"style" else None
            if kind == b"script":
                language = "json" if re.search(rb"(?i)json|importmap", tag[0]) else "javascript"
            yield tag.end(), language
        for attr in re.finditer(rb"""(?i)\s(style|on[\w:-]+)\s*=\s*["']""", data):
            yield attr.end(), "css" if attr[1].lower() == b"style" else "javascript"
    elif grammar in ("javascript", "typescript", "tsx"):
        for tag in re.finditer(rb"\b(html|css)\s*\x60", data):
            yield tag.end(), tag[1].decode()
    elif grammar == "powershell":
        for tag in re.finditer(rb"""(?i)\bAdd-Type\s+(?:-TypeDefinition\s+)?@['"]""", data):
            yield tag.end(), "csharp"


class _Stream(Reader):
    def number(self):
        start = self.pos
        n = super().number()
        require(self.pos - start <= 10, "oversized NSYN integer")
        return n

    def blob(self):
        return self.take(self.number())


def _map(raw, child):
    """Replay host spelling, consuming both the entire map and the decoded child."""
    r = _Stream(raw)
    host, cursor, escaped = bytearray(), 0, False
    for _ in range(r.number()):
        tag, n = r.number(), r.number()
        require(tag in (0, 1) and cursor + n <= len(child), "invalid decoding map segment")
        host.extend(r.blob() if tag else child[cursor:cursor + n])
        escaped |= tag == 1
        cursor += n
    r.end()
    require(cursor == len(child), "decoding map omits child bytes")
    return bytes(host), escaped


def _tree(raw, expected, prefix, emit, depth=0, *, template_pin=None):
    """Walk without building a node list. Only embedded language boundaries recurse."""
    require(depth < 64, "deeply nested NSYN")
    r = _Stream(raw)
    require(r.take(4) == b"NSYN", "bad NSYN signature")
    version, language, pin = r.number(), r.text(), r.text()
    abi, kinds, base, size = (r.number() for _ in range(4))
    require(version in (1, 2) and language and (expected is None or language == expected)
            and pin and abi and kinds, "unexpected NSYN grammar or header")
    if template_pin is not None:
        require(version == 1 and pin == template_pin, "embedded or unpinned template grammar")
    has_token = False
    width = 4 if version == 1 else 8
    text, regions, pending, first = bytearray(), [], 1, True
    while pending:
        kind, form = divmod(r.number(), width)
        require(kind < kinds and (form not in (2, 4) or kind == 0), "invalid NSYN kind")
        if first:
            require(form == 1, "NSYN root is not a branch")
            first = False
        pending -= 1
        if form == 1:
            pending += r.number()
        elif form in (0, 2):
            part = r.blob()
            if template_pin is not None:
                require(form == 0 or not part.strip(b" \t\r\n"), "non-whitespace template gap")
                has_token |= form == 0 and bool(part)
            text.extend(part)
        elif form == 4:
            grammar, lo, hi = r.text(), r.number(), r.number()
            mapping, blob = r.blob(), r.blob()
            require(lo == base + len(text) and lo <= hi <= base + size, "misplaced NSYN region")
            label = f"{prefix}/{len(regions)} {grammar} [{lo},{hi})"
            child_base, child, _ = _tree(blob, grammar, label, emit, depth + 1)
            host, escaped = _map(mapping, child)
            # Cooked templates and attributes use local coordinates even
            # when a particular input needs no escapes.
            bases = (0,) if escaped else (lo,) if language == "markdown" else (0, lo)
            require(len(host) == hi - lo and child_base in bases,
                    "region map or child extent mismatch")
            regions.append((lo, hi, grammar, digest(child)))
            text.extend(host)
            emit("semantics", label + " decoded " + digest(child), "embedded semantics unproved")
            if escaped:
                emit("unsupported", label + " map " + digest(mapping), "escape interpretation unproved")
        else:
            raise ValueError("NSYN recovery or unknown node")
    r.end()
    require(len(text) == size and bool(regions) == (version == 2), "NSYN length or version mismatch")
    require(template_pin is None or has_token, "missing template token")
    if depth:
        _unmatched(language, text, regions, base, prefix, emit)
    return base, bytes(text), regions


def template_writer(step, path, source, get):
    """Check the exact projected objects without crediting a generated program."""
    name = path.rsplit("/", 1)[-1]
    stem, _, ext = name[:-3].rpartition(".")
    require(name.lower().endswith(".in") and stem.strip(".") and step["plugin"] == "elaborator:syntax"
            and step["level"] == "syntax" and step["reads"] == [], "wrong template route")
    routes = [(tag, pin) for tag, (extensions, pin) in TEMPLATE_GRAMMARS.items()
              if ext.lower() in extensions.split()]
    require(len(routes) == 1, "ambiguous or unsupported template grammar")
    grammar, pin = routes[0]
    sha = digest(source)
    key, tree = f"syn.template:{sha}:{path}", f"syn.tree:{grammar}:{sha}"
    ty = "syn.TemplateInput"
    require([o["id"] for o in step["outputs"]] == ["syn.EncodedTree", tree, ty, key],
            "wrong template outputs")
    require(get(ty) == b"\0\0\1" + string("Input") + b"\3\2\2\2" and
            get("syn.EncodedTree") == b"\0\0\1" + string("Tree") + b"\1\x0f", "wrong template schema")
    raw, = Reader(get(tree)).value("syn.EncodedTree")
    require(type(raw) is bytes and Reader(get(key)).value(ty) == [path, tree, digest(raw)],
            "wrong template binding")
    base, printed, _ = _tree(raw, grammar, "NSYN", None, template_pin=pin)
    require(base == 0 and printed == source and b"\0" not in source, "wrong template source")
    source.decode("utf-8")
    return key, grammar


def _unmatched(grammar, data, regions, base, prefix, emit):
    observed = {(lo, lang) for lo, _, lang, _ in regions}
    for pos, lang in _sites(grammar, data):
        if (base + pos, lang) not in observed:
            emit("unsupported", f"{prefix} candidate {lang or 'unknown'} at {base + pos}",
                 "source site has no matching syntax region")


def _markdown(raw, length, regions, emit):
    r = Reader(raw)
    require(r.take(2) == b"\x0e\x07" and r.text() == "source.model.Sequence"
            and r.take(2) == b"\x01\x07" and r.text() == "markdown.Region"
            and r.number() == 0, "unexpected Markdown region table")
    links = r.node_value()
    r.end()
    require(type(links) is list, "expected Markdown region list")
    data, matched = set(), set()
    for i, (schema, tag, fields) in enumerate(links):
        lo, hi, lang, *payload = fields
        require(schema == "markdown.Region" and 0 <= tag <= 5 and type(lo) is type(hi) is int
                and 0 <= lo <= hi <= length and type(lang) is str and lang
                and len(payload) == (1, 2, 1, 0, 0, 0)[tag]
                and all(type(x) is str for x in payload), "invalid Markdown region record")
        label = f"Markdown site {i} {lang} [{lo},{hi})"
        if tag == 0:
            emit("unsupported", label, "unresolved Markdown region: " + payload[0])
            matched.update(j for j, (a, b, _, _) in enumerate(regions) if lo <= a and b <= hi)
        elif tag == 1:
            fmt, sha = payload
            grammar = ALIASES.get(lang, lang)
            require(fmt in ("json", "toml", "text", "yaml") and ALIASES.get(fmt, fmt) == grammar,
                    "Markdown data dialect mismatch")
            candidates = [j for j, (a, b, g, h) in enumerate(regions)
                          if lo <= a and b <= hi and g == grammar and h == sha]
            require(len(candidates) == 1 and candidates[0] not in matched, "unbound or repeated Markdown data")
            matched.add(candidates[0])
            data.add((fmt, sha))
            emit("semantics", label, "embedded data semantics unproved")
        else:
            require(lang == "html", "invalid passive markup language")
            emit("semantics", label, "markup interpretation unproved")
    for j, (a, b, g, _) in enumerate(regions):
        if g != "gfm-table" and j not in matched:
            emit("unsupported", f"Markdown syntax {j} {g} [{a},{b})", "missing Markdown interpretation")
    return data


def enumerate_regions(sources, by_path, ids, get):
    """Emit open obligations. Object links must belong to the file's authenticated steps."""
    for path, source in sorted(sources.items()):
        sha = digest(source)
        steps = by_path.get(path, [])
        outputs = {item["id"] for s in steps for item in s["outputs"]}
        rows = []

        def emit(kind, statement, reason, key=None):
            row = dict(owner=path, kind=kind, statement=statement, reason=reason, deps=[])
            if key is not None:
                row["objectId"] = key
            rows.append(row)

        def fetch(key):
            require(key in outputs and key in ids, "missing reader output " + key)
            return get(key)

        emit("source", f"Git source [0,{len(source)}) {sha}", "source correspondence unproved")
        if not any(s["level"] != "bytes" and s["outputs"] for s in steps):
            emit("unsupported", "source reader", "no successful source reader")
        name = path.rsplit("/", 1)[-1]
        suffix = name.rpartition(".")[2].lower() if "." in name else ""
        host = HOSTS.get(suffix)
        regions, embedded = [], set()
        trees = sorted(k for k in outputs if k.startswith("syn.tree:"))
        if not trees and any(s["plugin"] == "elaborator:syntax" and s["level"] != "bytes" for s in steps):
            emit("unsupported", "syntax tree", "reader has no ordinary NSYN tree")
        for key in trees:
            try:
                if suffix == "in":
                    step, = steps
                    _, host = template_writer(step, path, source, fetch)
                    emit("source", "unexpanded syntax " + key, "template grammar correspondence unproved", key)
                    continue
                _, grammar, binding = key.split(":")
                require(binding == sha and len(trees) == 1 and host in (None, grammar), "wrong host tree binding")
                blob, = Reader(fetch(key)).value("syn.EncodedTree")
                require(type(blob) is bytes, "expected NSYN payload")
                base, printed, nested = _tree(blob, grammar, "NSYN", lambda *args: emit(*args, key))
                require(base == 0 and printed == source, "NSYN does not reproduce Git bytes")
                regions, host = nested, grammar
            except (ValueError, TypeError, RecursionError) as error:
                emit("unsupported", "syntax tree " + key, str(error))
        _unmatched(host, source, regions, 0, "Git", emit)
        if host == "markdown":
            key = "markdown.regions:" + sha
            try:
                require("markdown.document:" + sha in outputs and "markdown.document:" + sha in ids,
                        "missing Markdown document")
                embedded = _markdown(fetch(key), len(source), regions, lambda *args: emit(*args, key))
            except (ValueError, TypeError, RecursionError) as error:
                emit("unsupported", "Markdown region inventory", str(error))

        data = {k for k in outputs if k.startswith("data.value:")}
        expected = {f"data.value:{fmt}:{h}" for fmt, h in embedded}
        fmt = {".gitignore": "gitignore", ".gitattributes": "gitattributes",
               "Cargo.lock": "toml"}.get(name, FORMATS.get(suffix))
        if fmt:
            expected.add(f"data.value:{fmt}:{sha}")
        for key in sorted(data | expected):
            try:
                _, fmt, h = key.split(":")
                require(fmt in LAYOUT and key in expected, "unbound data value")
                layout = LAYOUT[fmt] + ":" + h
                model = Reader(fetch(key))
                require(model.take(2) == b"\x0e\x07" and model.text() == "data.config.Value"
                        and model.number() == 0 and fetch(layout).startswith(b"\x0e"), "wrong data model")
                emit("semantics", "data value " + key, "data interpretation unproved", key)
                emit("source", "data layout " + layout, "layout correspondence unproved", layout)
            except (ValueError, TypeError) as error:
                emit("unsupported", "data binding " + key, str(error))
        for key in sorted(k for k in outputs if k.startswith(("syn.file:", "syn.item:", "syn.region:"))):
            emit("unsupported", "linked syntax " + key, "linked syntax needs a separate reference check", key)
        yield from rows
