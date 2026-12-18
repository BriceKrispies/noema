"""Count recorded Lean evidence bound to an independent compiler catalog.

The catalog authenticates the entire receipt, including opaque exported terms
and program member digests. This reader does no kernel or execution replay.
"""
from hashlib import sha256
import re

from inventory_store import Reader, digest, fields_of, nat, require, string


GRAPH = "lean.resolved:"
SOURCE = "lean.proof.source:"
PROOF = "lean.proof.checked:"
CALL = "lean.calls:"
PROOF_HELPERS = "lean.proof.TheoremsWithMatchAuxiliaries"
SCHEMAS = {
    "lean.proof.ReplayedModule": ("CheckedDeclaration", range(2)),
    "lean.proof.CheckedMatchModule": ("CheckedDeclaration", range(2)),
    PROOF_HELPERS: ("CheckedDeclaration", range(2)),
    "lean.proof.LogicalModule": ("LogicalDeclaration", range(6)),
    "lean.proof.CheckedFamilyModule": ("FamilyDeclaration", range(14)),
    "lean.proof.ReplayedDerivations": ("DerivedDeclaration", (0, 1, 14)),
    "lean.proof.CheckedDerivedFamily": ("DerivedDeclaration", range(15)),
}
KINDS = (2, 1, 1, 5, 6, 7, 5, 6, 7, 1, 1, 1, 1, 1, 1)
WRAPPERS = ("lean.proof.WithObservations", "lean.proof.WithEqualityObservations")
BASES = ("lean.proof.ReplayedModule", "lean.proof.ReplayedDerivations",
         "lean.proof.CheckedDerivedFamily")

# Proof.check uses Lean.isPrivateName n.toName. A malformed suffix makes
# the whole name anonymous. Mirror Lean 4.36 Init.Meta.Defs (isIdFirst,
# isIdRest, splitNameLitAux), including numeric and escaped components.
# Generator identity is established separately by the compiler worker.
_ID_FIRST = (r"A-Za-z_\u00c0-\u00d6\u00d8-\u00f6\u00f8-\u017f"
             r"\u0391-\u039f\u03a1-\u03a2\u03a4-\u03a9\u03b1-\u03ba\u03bc-\u03fb"
             r"\u1f00-\u1ffe\u2100-\u214f\U0001d49c-\U0001d59f")
_ID_REST = _ID_FIRST + r"0-9'!?\u2080-\u2089\u2090-\u209c\u1d62-\u1d6a\u2c7c"
_PRIVATE_NAME = re.compile(rf"(?:_private|«_private»)(?:\.(?:[0-9]+|«[^»]*»|[{_ID_FIRST}][{_ID_REST}]*))*")


def _data_parts(root):
    """Encode the canonical data header and body without copying the body."""
    table, body = {}, bytearray()

    def constructor(ty, tag, arity):
        body.extend(nat(14 + table.setdefault((ty, tag, arity), len(table))))

    def sequence(xs, lo, n):
        constructor("source.model.Sequence", min(n, 2), min(n, 2))
        if n == 1:
            node(xs[lo])
        elif n > 1:
            sequence(xs, lo, n // 2)
            sequence(xs, lo + n // 2, n - n // 2)

    def node(x):
        if type(x) is list:
            sequence(x, 0, len(x))
        elif type(x) is tuple:
            ty, tag, fields = x
            constructor(ty, tag, len(fields))
            for child in fields:
                node(child)
        elif type(x) is str:
            body.extend(b"\x03" + string(x))
        elif type(x) is bytes:
            body.extend(b"\x0d" + nat(len(x)))
            body.extend(x)
        elif type(x) is bool:
            body.append(1 + x)
        else:
            require(type(x) is int, "unsupported compiler literal")
            body.extend(b"\0" + nat(2 * x if x >= 0 else -2 * x - 1))

    node(root)
    header = b"\x01" + nat(len(table))
    header += b"".join(string(t) + nat(k) + nat(n) for t, k, n in table)
    return header, body


def _data_hash(root, *, prefix=b""):
    """Hash a nested value, optionally including its canonical object header."""
    header, body = _data_parts(root)
    h = sha256(prefix)
    h.update(header)
    h.update(body)
    return h.hexdigest()


def _unwrap(value):
    require(type(value) is tuple, "invalid compiler proof")
    ty, tag, fields = value
    observations = []
    if ty in WRAPPERS:
        value, observations = fields
        require(tag < len(BASES) and type(value) is tuple and value[0] == BASES[tag]
                and type(observations) is list and observations, "invalid observed receipt")
    require(value[0] in SCHEMAS and value[1] == 0 and len(value[2]) == 9,
            "unsupported proof schema")
    return value[0], value[2], observations


def receipt_id(proofs):
    """Derive the expected checked object ID from a pinned catalog Module."""
    require(type(proofs) is list and len(proofs) <= 1, "ambiguous catalog proof")
    if not proofs:
        return None
    _unwrap(proofs[0])
    return PROOF + _data_hash(proofs[0])


def _hashed(key, prefix, read):
    raw = Reader(read(key))
    require(raw.take(2) == b"\x0e\x07", "invalid compiler value")
    ty = raw.text()
    require(raw.number() == 0 and key == prefix + digest(memoryview(raw.raw)[raw.pos:]),
            "invalid compiler object key")
    value = raw.node_value()
    raw.end()
    require(type(value) is tuple and value[0] == ty, "wrong compiler value type")
    return value


def _program(name, links, calls, prefix, outputs, read):
    members = {}
    for link in links:
        key, cid = fields_of(link, "lean.proof.ProgramMember")
        require(key in outputs and outputs[key] == cid and key not in members,
                "duplicate, stale or detached checked program member")
        members[key] = cid
    key = next(iter(members))
    require(key in calls, "missing or reused agreement table")
    calls.remove(key)
    del members[key]
    ty, tag, fields = _hashed(key, CALL, read)
    owner, entry, domain, checks = fields
    require(tag == 0 and owner == name and type(entry) is str and entry.startswith(prefix)
            and entry in members and read(entry)[0] == 2, "wrong checked program owner")
    require(all(read(k)[0] in (0, 2) for k in members), "invalid checked program member")
    # The catalog receipt pins the exact bytes of the table and every program
    # member. Only identify supported agreement formats here.
    if ty == "lean.checked.ScalarDefinition":
        require(type(domain) is list and all(d in ("Bool", "Unit") for d in domain)
                and domain.count("Bool") <= 6 and type(checks) is list
                and len(checks) == 2 ** domain.count("Bool"), "incomplete scalar table")
        for row in checks:
            args, result = fields_of(row, "lean.checked.ScalarCall")
            require(type(args) is list and len(args) == len(domain) and type(result) is str,
                    "invalid scalar call")
    elif ty == "lean.checked.EnumeratedDefinition":
        require(type(domain) is str and type(checks) is list and 0 < len(checks) <= 64,
                "invalid enumerated table")
        for row in checks:
            args, result = fields_of(row, "lean.checked.EnumeratedCall")
            require(type(args) is list and all(type(a) is bytes for a in args)
                    and type(result) is bytes, "invalid enumerated call")
    elif ty == "lean.checked.ClosedData":
        require(domain == members[entry] and type(checks) is bytes and checks, "invalid closed data")
    elif ty == "lean.checked.ScalarBody":
        require(type(domain) is list and domain and checks == members[entry], "invalid scalar body")
    elif ty == "lean.checked.ParametricProjection":
        require(type(domain) is str and domain and type(checks) is list and checks,
                "invalid parametric projection")
    else:
        if ty == "lean.checked.StructuralDefinitionV2":
            domain, _, _ = fields_of(domain, "lean.checked.StructuralScope")
        else:
            require(ty == "lean.checked.StructuralDefinition", "unknown agreement type")
        require(type(domain) is list and entry in domain and len(domain) == len(set(domain))
                and set(domain) <= members.keys() and type(checks) is str, "invalid structural table")
    return key


def _observations(rows, outer, recorded, linked, prefix, read):
    dictionaries, decisions = set(), False
    equality = outer == WRAPPERS[1]
    for ty, tag, fields in rows:
        dictionary, carrier, method, key, *extra = fields
        require(ty == ("lean.proof.EqualityObservation" if equality else "lean.proof.BEqProjection")
                and dictionary not in dictionaries and dictionary != method and dictionary not in linked
                and dictionary in recorded and method in recorded and type(carrier) is str,
                "invalid observed method")
        dictionaries.add(dictionary)
        if tag == 0:
            require(not extra and linked.get(method) == key and key, "unlinked BEq observation")
        else:
            ctor, fields = extra
            require(tag == 1 and type(ctor) is str and type(fields) is list and method not in linked
                    and recorded[dictionary]["role"] == recorded[method]["role"] == 14
                    and key == prefix + method + "._decision" and read(key)[0] == 2
                    and read(prefix + carrier)[0] == 0,
                    "unlinked decision observation")
            decisions = True
    require(decisions == equality, "wrong observation schema")


def read_receipts(path, file, steps, ids, get, compiler, sources):
    """Return declaration records, actual graph, command flag, axioms and linked names."""
    from inventory_lean import compare_graph

    recorded, actual, commands, used, links, proof = stored_receipts(path, steps, ids, get, compiler, sources)
    if not proof:
        if actual and file.get("receiptId"):
            file["blockers"].append("lean/stored-mismatch/receiptId")
        return {}, actual, False, [], []
    require(proof == file.get("receiptId"), "receipt differs from pinned compiler catalog")
    if file["blockers"] or compare_graph(file, actual):
        return {}, actual, False, [], []
    return recorded, actual, commands, used, links


def check_declaration(schema, declaration, row):
    """Check one proof row against its compiler declaration and module schema.

    The same numeric tag can denote an executable definition in an ordinary
    module and a predicate in a logical family. Mirror LeanElab.Proof.check.
    """
    ty, tag, (name, statement, assumptions, links) = row
    row_type, roles = SCHEMAS[schema]
    require(ty == "lean.proof." + row_type and type(tag) is int and tag in roles and name == declaration["name"]
            and type(statement) is str and statement, "invalid proof membership")
    require(not declaration["unsafe"] and declaration["kind"] == KINDS[tag]
            and (declaration["bodyHash"] >= 0) == (declaration["kind"] < 5),
            "wrong checked declaration kind")
    require(type(assumptions) is list and len(set(assumptions)) == len(assumptions)
            and set(assumptions) <= {"propext", "Classical.choice", "Quot.sound"},
            "invalid recorded assumptions")
    require(type(links) is list and (not links or tag in (1, 10, 11, 14)),
            "unexpected checked program")
    logical = row_type in ("LogicalDeclaration", "FamilyDeclaration") or schema == BASES[2]
    if logical and tag != 14:
        require(bool(links) == (tag in (10, 11)), "incorrect executable role")
    if schema == PROOF_HELPERS and tag == 1:
        require(not links, "executable proof helper")
        require(_PRIVATE_NAME.fullmatch(name) and declaration["range"] == [],
                "proof helper must be private and have no source range")


def checked_rows(schema, fields, actual):
    """Validate the receipt as a module before selecting executable rows.

    This checks export coverage and recorded roles, not the opaque kernel
    terms themselves. The compiler replay remains responsible for those.
    """
    _, _, _, is_module, imports, rows, terms, _, commands = fields
    require(type(is_module) is bool and type(commands) is bool and type(imports) is list
            and type(rows) is list, "invalid proof header")
    names = []
    for item in imports:
        name, *flags = fields_of(item, "lean.elab.Import")
        require(len(flags) == 3 and all(type(f) is bool for f in flags), "invalid checked import")
        names.append(name)
    require(names == actual["imports"], "different checked imports")
    size, data = fields_of(terms, "lean.proof.KernelTerms")
    require(type(size) is int and size >= len(rows) and type(data) is bytes
            and bool(size) == bool(data) == bool(rows)
            and data.count(b"\n") + int(bool(data) and not data.endswith(b"\n")) == size,
            "invalid proof term coverage")
    declarations = {d["name"]: d for d in actual["declarations"]}
    row_type, _ = SCHEMAS[schema]
    extended = row_type == "FamilyDeclaration" or schema == BASES[2]
    logical = row_type == "LogicalDeclaration" or extended
    if logical or schema in (PROOF_HELPERS, "lean.proof.CheckedMatchModule"):
        require(commands and len(rows) == len(declarations), "incomplete checked module")
    checked = {}
    for row in rows:
        _, tag, (name, statement, assumptions, links) = row
        require(name not in checked and name in declarations, "invalid proof membership")
        check_declaration(schema, declarations[name], row)
        checked[name] = tag, statement, assumptions, links
    tags = [r[0] for r in checked.values()]
    if schema == PROOF_HELPERS:
        require(0 in tags and 1 in tags, "expected both theorem and proof helper")
    require((row_type == "DerivedDeclaration") == (14 in tags), "wrong derivation schema")
    if logical:
        families = tags.count(3) + tags.count(6)
        require((families or (not extended and 1 in tags)) and families <= tags.count(5) + tags.count(8),
                "incomplete logical family")
    return checked


def stored_receipts(path, steps, ids, get, compiler, sources):
    """Reopen stored compiler evidence. This alone cannot attest to a catalog match."""
    from inventory_lean import graph_rows

    outputs, seen = {}, False
    for step in steps:
        if step["plugin"] != "elaborator:lean-compiler-syntax":
            require(not any(o["id"].startswith((GRAPH, SOURCE, PROOF, CALL)) for o in step["outputs"]),
                    "non-compiler step holds a compiler record")
            continue
        require(not seen, "ambiguous compiler step")
        seen = True
        for output in step["outputs"]:
            key, cid = output["id"], output["content"]
            require(key in ids and ids[key] == cid, "stale compiler step output")
            if key.startswith((GRAPH, SOURCE, PROOF, CALL, "lean.eval.")):
                require(key not in outputs, "duplicate compiler record")
            outputs[key] = cid

    def read(key):
        require(key in outputs, "detached compiler object")
        return get(key)

    graphs, receipts, proofs, calls = ({k for k in outputs if k.startswith(prefix)}
                                       for prefix in (GRAPH, SOURCE, PROOF, CALL))
    require(len(graphs) <= 1 and len(receipts) == len(proofs) <= len(graphs)
            and (not calls or proofs), "ambiguous or incomplete compiler records")
    if not graphs:
        return {}, None, False, [], [], None
    graph, = graphs
    p, sha, version, model = fields_of(_hashed(graph, GRAPH, read), "lean.graph.SourceModule")
    require((p, sha, version) == (path, digest(sources[path]), compiler), "wrong compiler graph owner")
    actual = dict(graph_rows(model), path=p, sha256=sha)
    if not proofs:
        return {}, actual, False, [], [], None
    proof, = proofs
    receipt, = receipts
    require(receipt == SOURCE + sha + ":" + path and Reader(read(receipt)).value("lean.proof.Source")
            == [path, sha, proof, graph, ids[graph]], "wrong proof source link")
    value = _hashed(proof, PROOF, read)
    schema, fields, observations = _unwrap(value)
    module, version, lf, _, _, _, _, graph_hash, commands = fields
    require(module == actual["module"] and version == compiler
            and lf == digest(sources[path].replace(b"\r\n", b"\n")) and graph_hash == _data_hash(model),
            "wrong proof compiler, source or graph")
    recorded, used, linked = {}, set(), {}
    prefix = "lean.eval." + lf + "."
    for name, (tag, statement, assumptions, links) in checked_rows(schema, fields, actual).items():
        if links:
            linked[name] = _program(name, links, calls, prefix, outputs, read)
        used.update(assumptions)
        recorded[name] = dict(role=tag, typeHash=digest(statement.encode()), assumptions=assumptions,
                              linkedMembers=len(links))
    require(not calls, "agreement without a kernel declaration")
    _observations(observations, value[0], recorded, linked, prefix, read)
    return recorded, actual, commands, sorted(used), sorted(linked), proof
