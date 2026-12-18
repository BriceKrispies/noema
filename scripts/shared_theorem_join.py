"""Read-only join of two independently pinned compiler captures to a stored diagnostic.

Call with an authenticated ingest.verify inventory and inventory_store.snapshot
view for the same Git inputs. The sidecar digest must come from the caller's
trusted capture. This reader checks consistency, never runs Lean, certifies a
proof, authorizes edits or changes the strict impact resolver.
"""
from collections import defaultdict
from copy import copy
from io import BytesIO
import re

from inventory_audit import parse
from inventory_lean import _check_extras, _decode, _names, _text_hash, graph_rows
from inventory_receipts import (GRAPH, PROOF, _data_hash, _data_parts, _hashed, _unwrap,
                                receipt_id, stored_receipts)
from inventory_store import Reader, digest, encode, fields_of, require, snapshot_hash


KINDS = "axiom definition theorem opaque quotient inductive constructor recursor".split()
IMPORT = "module importAll isExported isMeta".split()


def _fields(row, keys):
    require(type(row) is dict and row.keys() == set(keys.split()), "unexpected fields for " + keys)


def _name(text):
    # Compare structural names, including numeric components and escaped dots.
    parts = re.findall(r"«[^»]*»|[^.«»]+", text)
    require(parts and ".".join(parts) == text, "ambiguous printed Lean name")
    return tuple(s[1:-1] if s.startswith("«") else int(s) if s.isascii() and s.isdecimal() else s
                 for s in parts)


def _at(table, i):
    require(type(i) is int and 0 <= i < len(table), "invalid kernel reference")
    return table[i]


def _terms(rows, *, single=False):
    """Resolve local LeanExport indices before comparing selected theorem roots.

    Ordinary LeanExport can merge alpha-equivalent binders. Compare by de
    Bruijn index there, retaining the separate exact observation and receipt
    hashes. Walk each observed root for its own role-specific constants.
    """
    names, levels, exprs, nodes, results = [()], [0], [], [], {}

    def constants(i):
        todo, seen, used = [i], set(), set()
        while todo:
            j = todo.pop()
            if j not in seen:
                seen.add(j)
                children, symbol = nodes[j]
                todo.extend(children)
                if symbol:
                    used.add(symbol)
        return used

    for row in rows:
        require(type(row) is dict and not (single and results), "unexpected kernel row")
        if "thm" in row:
            _fields(row, "thm")
            t = row["thm"]
            _fields(t, "name levelParams type value all")
            require(type(t["levelParams"]) is list and type(t["all"]) is list, "invalid theorem name lists")
            name = _at(names, t["name"])
            require(name and name not in results, "duplicate theorem root")
            signature = [[_at(names, i) for i in t[k]] for k in ("levelParams", "all")]
            signature.append(_at(exprs, t["type"]))
            pair = signature, _at(exprs, t["value"])
            results[name] = (pair, constants(t["type"]), constants(t["value"])) if single else pair
            continue
        indices = row.keys() & {"in", "il", "ie"}
        if not indices and not single:
            continue  # Receipt metadata and other declarations were pinned as a whole.
        require(len(indices) == 1 and len(row) == 2, "invalid kernel row")
        key, = indices
        op, = row.keys() - indices
        table = {"in": names, "il": levels, "ie": exprs}[key]
        require(type(row[key]) is int and row[key] == len(table), "invalid kernel index order")
        v = row[op]
        if key == "in":
            require(op in ("str", "num"), "invalid name tag")
            field = "str" if op == "str" else "i"
            _fields(v, "pre " + field)
            part = v[field]
            require(type(part) is str if op == "str" else type(part) is int and part >= 0,
                    "invalid name component")
            names.append(_at(names, v["pre"]) + (part,))
            continue
        if key == "il":
            if op in ("param", "succ"):
                v = _at(names if op == "param" else levels, v)
            else:
                require(op in ("max", "imax") and type(v) is list and len(v) == 2, "invalid level")
                v = [_at(levels, i) for i in v]
        else:
            refs, symbol = (), None
            if op in ("app", "lam", "forallE", "letE", "proj", "mdata", "const"):
                shape = {"app": "fn arg", "lam": "name type body binderInfo",
                         "forallE": "name type body binderInfo", "letE": "name type value body nondep",
                         "proj": "typeName idx struct", "mdata": "expr data", "const": "name us"}
                _fields(v, shape[op])
                v = dict(v)
                children = v.keys() & {"fn", "arg", "type", "body", "value", "struct", "expr"}
                refs = [v[k] for k in children]
                for k in children:
                    v[k] = _at(exprs, v[k])
                if op in ("const", "proj"):
                    k = "name" if op == "const" else "typeName"
                    symbol = v[k] = _at(names, v[k])
                    require(symbol, "anonymous kernel constant")
                    if op == "const":
                        require(type(v["us"]) is list, "invalid constant levels")
                        v["us"] = [_at(levels, i) for i in v["us"]]
                    else:
                        require(type(v["idx"]) is int and v["idx"] >= 0, "invalid projection")
                elif op in ("lam", "forallE", "letE"):
                    _at(names, v.pop("name"))
                    if op == "letE":
                        require(type(v["nondep"]) is bool, "invalid let binder")
                    else:
                        require(v.pop("binderInfo") in ("default", "implicit", "strictImplicit",
                                                        "instImplicit"), "invalid binder")
                elif op == "mdata":
                    require(type(v["data"]) is dict and all(type(s) is str for s in v["data"].values()),
                            "invalid expression metadata")
            elif op == "sort":
                v = _at(levels, v)
            elif op == "bvar":
                require(type(v) is int and v >= 0, "invalid index")
            else:
                require(type(v) is str and (op == "strVal" or
                        (op == "natVal" and re.fullmatch("0|[1-9][0-9]*", v))), "invalid literal")
            if single:
                nodes.append((refs, symbol))
        table.append(digest(encode([op, v])))
    return results


def _roles(notes, graph, steps, ids, get, decls):
    tables = [n for n in notes if type(n) is tuple and n[0] == "DependencyRoles"]
    outputs = [(s["plugin"], o["id"], o["content"]) for s in steps for o in s["outputs"]
               if o["id"].startswith("lean.roles:")]
    if not tables and not outputs:
        return {}
    require(len(tables) == len(outputs) == 1, "missing or ambiguous role table")
    rows, = fields_of(tables[0], "DependencyRoles")
    payload = b"".join(_data_parts(("DependencyRoles", 0, [graph, rows])))
    key = "lean.roles:" + digest(payload)
    raw = b"\x0e\x0f" + b"".join(_data_parts(payload))
    require(outputs == [("elaborator:lean-compiler-syntax", key, digest(raw))]
            and ids.get(key) == digest(raw) and get(key) == raw, "wrong stored roles")
    roles = {}
    for row in rows:
        name, body, family, derived = fields_of(row, "Roles")
        require(name in decls and name not in roles and type(derived) is bool, "wrong role owner")
        roles[name] = set(_names(body)), set(_names(family))
        require(set(decls[name]["uses"]) == set(decls[name]["typeUses"]).union(body, family),
                "incomplete dependency roles")
    require(roles.keys() == decls.keys(), "incomplete role table")
    return roles


class _CatalogReader(Reader):
    """Share payload slices of the pinned outer catalog. Decode text as usual."""

    def text(self):
        return self.take(self.number()).tobytes().decode()


def _catalog(raw):
    require(type(raw) is bytes, "expected immutable catalog bytes")
    with memoryview(raw) as view:
        reader = _CatalogReader(view)
        result = reader.node_value()
        reader.end()
    # Each Entry payload has its own read-only slice of the original bytes.
    return fields_of(result, "Catalog")


def _modules(catalog, headers, inventory, sources, ids, get):
    compiler = inventory["leanVersion"]
    pin, config, entries = _catalog(catalog)
    require(pin == sources["lean-toolchain"].decode().strip() == "leanprover/lean4:v" + compiler
            and config == _text_hash(sources["lakefile.lean"]), "wrong compiler inputs")
    files = {e["path"]: e for e in inventory["entries"]}
    require(len(files) == len(inventory["entries"]) and files.keys() == sources.keys()
            and all(e["sha256"] == digest(sources[p]) for p, e in files.items()), "different Git inputs")
    rows = [fields_of(e, "Entry") for e in entries]
    names, paths = {r[0] for r in rows}, {r[1] for r in rows}
    require(rows and len(rows) == len(names) == len(paths) and type(headers) is list,
            "ambiguous catalog membership")
    indexed = {p for p, e in files.items() for s in e["steps"] for o in s["outputs"]
               if o["id"].startswith(GRAPH)}
    require(indexed == paths, "stored and captured module sets differ")
    modules = {}
    for (module, path, sha, deps, extras, payload), header in zip(rows, headers, strict=True):
        problems = []
        _check_extras(extras, sources, problems)
        require(not problems and sha == _text_hash(sources[path]), "stale compiler sources")
        require(type(payload) is memoryview, "invalid catalog module payload")
        # Keep inner literal and receipt types identical to the ordinary reader.
        kind, tag, fields = _decode(payload.tobytes())
        require(kind == "Module" and tag in (0, 1) and len(fields) == tag + 3, "bad catalog module")
        model, proofs = fields[:2]
        data = graph_rows(model)
        require(data["module"] == module and deps == [n for n in data["imports"] if n in names]
                and set(deps) <= modules.keys(), "wrong module or ordered imports")
        steps = files[path]["steps"]
        checked, actual, _, _, _, proof = stored_receipts(path, steps, ids, get, compiler, sources)
        source = files[path]["sha256"]
        graph = GRAPH + _data_hash(("lean.graph.SourceModule", 0, [path, source, compiler, model]))
        require(actual == dict(data, path=path, sha256=source) and proof == receipt_id(proofs)
                and any(o["id"] == graph for s in steps for o in s["outputs"]), "different stored graph or receipt")
        _fields(header, "module path sourceSha256 payloadSha256 isModule imports")
        require((header["module"], header["path"], header["sourceSha256"], header["payloadSha256"])
                == (module, path, sha, digest(payload)) and type(header["isModule"]) is bool
                and type(header["imports"]) is list, "different observed module")
        for name, item in zip(data["imports"], header["imports"], strict=True):
            _fields(item, " ".join(IMPORT))
            require(item["module"] == name and all(type(item[k]) is bool for k in IMPORT[1:]),
                    "wrong ordered import")
        if proof:
            _, receipt, _ = _unwrap(proofs[0])
            imports = [dict(zip(IMPORT, fields_of(i, "lean.elab.Import"), strict=True)) for i in receipt[4]]
            require(header["isModule"] == receipt[3] and header["imports"] == imports, "wrong import flags")
            # Compare each stored declaration with its own catalog row. A
            # module-wide union of assumptions loses which proof used them.
            require(len(receipt[5]) == len(checked), "different checked membership")
            for _, role, (name, _, assumptions, _) in receipt[5]:
                require(name in checked and checked[name]["role"] == role
                        and checked[name]["assumptions"] == assumptions, "different checked assumptions")
            # stored_receipts checked the term coverage and receipt_id matched
            # this catalog's proof. Do not retain every module's archive.
            require(len(fields_of(receipt[6], "lean.proof.KernelTerms")) == 2, "invalid kernel archive")
        decls = {d["name"]: d for d in data["declarations"]}
        roles = _roles(fields[3] if tag else [], graph, steps, ids, get, decls)
        modules[module] = dict(path=path, graph=graph, imports=data["imports"], decls=decls,
                               roles=roles, checked=checked, proof=proof)
    return modules


def _postorder(module, imports, *, indexed_only):
    """Mirror the private importer's ordered DFS. Shared subgraphs are visited once."""
    ordered, active, todo = {}, set(), [(module, False)]
    while todo:
        m, done = todo.pop()
        if m in ordered:
            continue
        if m not in imports:
            require(indexed_only, "missing external import header")
            continue
        if done:
            active.remove(m)
            ordered[m] = len(ordered)
        else:
            require(m not in active, "cyclic private import graph")
            active.add(m)
            todo.append((m, True))
            todo.extend((n, False) for n in reversed(imports[m]))
    return ordered


def _private_scopes(modules, headers, consumers):
    """External adjacency comes only from the separately pinned compiler capture.

    The private projection is separate from the stored dependency graph.
    """
    imports = {m: d["imports"] for m, d in modules.items()}
    require(type(headers) is list, "invalid external import table")
    last = ""
    for h in headers:
        _fields(h, "module imports")
        m = h["module"]
        require(type(m) is str and m > last and m not in imports, "ambiguous external import header")
        imports[m] = _names(h["imports"])
        last = m
    external, scopes = set(), {}
    for m in consumers:
        require(m in modules, "unknown project consumer")
        full = _postorder(m, imports, indexed_only=False)
        external.update(n for n in full if n not in modules)
        scopes[m] = full
    require(len(external) == len(headers), "unreachable external import header")
    return scopes


class _Index:
    def __init__(self, modules, get):
        self.modules = modules
        self.imports = {m: d["imports"] for m, d in modules.items()}
        self.get = get
        self.owners, self.users = defaultdict(set), defaultdict(list)
        self.scopes, self.archives, self.observed = {}, {}, {}
        for m, data in modules.items():
            for name, d in data["decls"].items():
                self.owners[name].add(m)
                for ref in d["uses"]:
                    self.users[ref].append((m, name))
        self.shared = {n for n, owners in self.owners.items() if len(owners) > 1}

    def scope(self, module):
        """Stop at every import absent from the current view."""
        if module not in self.scopes:
            self.scopes[module] = _postorder(module, self.imports, indexed_only=True)
        return self.scopes[module]

    def private_impact(self, root, target, sources, headers, observed):
        """Follow project callers across pinned external import bridges.

        Only module visibility crosses the bridge. External declarations and
        their dependency edges are not present in the authenticated store.
        Preserve the original index, including its unknowns, for RPC checks.
        """
        extra = {h["module"]: h["imports"] for h in headers}
        # Collapse each direct boundary once. Do not retain the whole library
        # closure for every project module. Project-to-project edges, including
        # paths through a second boundary, are traversed by scope() as usual.
        bridges = {}
        missing = set()
        for imports in self.imports.values():
            for name in imports:
                if name in self.modules or name in bridges:
                    continue
                if name not in extra:
                    missing.add(name)
                    continue
                reached = _postorder(name, extra, indexed_only=True)
                bridges[name] = sorted({n for m in reached for n in extra[m] if n in self.modules})
        view = copy(self)
        view.imports = {m: [p for n in imports for p in bridges.get(n, (n,))]
                        for m, imports in self.imports.items()}
        view.scopes = {}
        for m, order in observed.items():
            require(view.scope(m).keys() == order.keys() & self.modules.keys(),
                    "different private project visibility")
        # A single visible owner is inconclusive if another import path
        # stops at a missing header. Propagate that uncertainty to importers.
        boundary = {m for m, imports in self.imports.items() if missing.intersection(imports)}
        incomplete = {m for m in self.modules if boundary and not boundary.isdisjoint(view.scope(m))}
        result = view.diagnostic(root, target, sources)
        for row in result["possibleDeclarations"]:
            if row["module"] in incomplete:
                row["unknown"].append("privateImportScope")
        # A missing header can hide a project import, even if no indexed
        # route reaches the caller. Keep such paths out of confirmed visibility
        # and follow them transitively, including through downstream callers.
        visible = {(r["module"], r["name"]) for r in result["possibleDeclarations"]}
        todo, reached, frontier = sorted(visible), set(visible), set()
        if incomplete:
            for owner, name in todo:
                for caller in self.users[name]:
                    if owner not in view.scope(caller[0]):
                        if caller[0] not in incomplete:
                            continue
                        frontier.add((owner, name, *caller))
                    if caller not in reached:
                        reached.add(caller)
                        todo.append(caller)
        result["unresolvedEdges"] = [
            dict(possibleOwner=m, dependency=n, callerModule=c, caller=d)
            for m, n, c, d in sorted(frontier)]
        result["unresolvedCallers"] = [dict(module=m, name=n) for m, n in sorted(reached - visible)]
        result.update(scope="privateProjectDependencies", observedConsumers=sorted(observed),
                      unobservedConsumers=sorted(self.modules.keys() - observed.keys()),
                      missingImportHeaders=sorted(missing), incompleteScopes=sorted(incomplete),
                      externalBodiesChecked=False)
        return result

    def candidates(self, module, name):
        scope = self.scope(module)
        return sorted(m for m in self.owners[name] if m in scope)

    def declaration(self, m, name):
        data = self.modules[m]
        d = data["decls"][name]
        roles = data["roles"].get(name)
        deps = [dict(name=n, ownerCandidates=self.candidates(m, n), type=n in d["typeUses"],
                     body=None if roles is None else n in roles[0],
                     family=None if roles is None else n in roles[1]) for n in d["uses"]]
        unknown = [] if roles is not None else ["dependencyRoles"]
        if any(len(e["ownerCandidates"]) != 1 for e in deps):
            unknown.append("dependencyOwner")
        return dict(module=m, name=name, kind=KINDS[d["kind"]], unsafe=d["unsafe"],
                    path=data["path"], dependencies=deps, unknown=unknown)

    def diagnostic(self, root, target, sources):
        require(target[0] in self.owners[target[1]], "target is not an indexed binding")
        reached, todo = {target}, [target]
        for m, name in todo:
            for user in self.users[name]:
                if user not in reached and m in self.scope(user[0]):
                    todo.append(user)
                    reached.add(user)
        rows = [self.declaration(m, n) for m, n in sorted(reached, key=lambda x: x[::-1])]
        affected = {m for m, _ in reached}
        bindings = defaultdict(set)
        for m, n in reached:
            if n in self.shared:
                bindings[n].add(m)
        ambiguous = []
        for m in sorted(self.modules):
            # Even an unused collision matters in an affected scope, as does
            # a shadowed reached binding in an otherwise unaffected importer.
            for n in sorted(self.shared if m in affected else bindings):
                owners = self.candidates(m, n)
                if len(owners) > 1 and (m in affected or bindings[n].intersection(owners)):
                    ambiguous.append(dict(scope=m, name=n, ownerCandidates=owners))
        paths = {v["path"] for v in self.modules.values()}
        external = {n for v in self.modules.values() for n in v["imports"] if n not in self.modules}
        return dict(root=root, subtree="", target=dict(module=target[0], name=target[1]),
                    scope="conservativeIndexedDependencies", possibleDeclarations=rows,
                    ambiguousOwners=ambiguous, unindexedImports=sorted(external),
                    unindexedLean=sorted(p for p in sources if p.endswith(".lean") and p not in paths))

    def realization(self, owner, name, row):
        _fields(row, "owner record recordSha256")
        sha = row["recordSha256"]
        require(row["owner"] == owner and type(row["record"]) is str
                and digest(row["record"].encode()) == sha, "different theorem owner or record")
        if (owner, name) in self.observed:
            prior = self.observed[owner, name]
            require(prior[0]["recordSha256"] == sha, "owner changed across consumers")
            return prior
        data = self.modules[owner]
        d = data["decls"][name]
        record = parse(row["record"])
        _fields(record, "typeHash bodyHash terms")
        require(d["kind"] == 2 and not d["unsafe"] and d["bodyHash"] >= 0
                and record["typeHash"] == str(d["typeHash"]) and record["bodyHash"] == str(d["bodyHash"])
                and type(record["terms"]) is list, "different theorem graph identity")
        terms = _terms(record["terms"], single=True)
        symbol = _name(name)
        require(terms.keys() == {symbol}, "different theorem name")
        pair, types, body = terms[symbol]
        require(types == set(map(_name, d["typeUses"])) and types | body == set(map(_name, d["uses"])),
                "different theorem dependencies")
        if name in data["roles"]:
            refs, family = data["roles"][name]
            require(not family and body == set(map(_name, refs)), "different theorem proof edges")
        receipt = None
        declaration = self.declaration(owner, name)
        if name in data["checked"]:
            require(data["checked"][name]["role"] == 0 and data["proof"], "wrong checked theorem role")
            if owner not in self.archives:
                # Reopen the exact matched proof inside the same authenticated
                # transaction. Validate the entire DAG once per selected owner.
                _, fields, _ = _unwrap(_hashed(data["proof"], PROOF, self.get))
                _, archive = fields_of(fields[6], "lean.proof.KernelTerms")
                # Keep splitlines semantics for CR-only and mixed archives.
                lines = archive.splitlines() if b"\r" in archive else BytesIO(archive)
                self.archives[owner] = _terms(map(parse, lines))
            require(self.archives[owner].get(symbol) == pair, "different stored theorem terms")
            receipt = data["proof"]
        else:
            declaration["unknown"].append("checkedMember")
        # Withheld means only that a module receipt omits this declaration.
        # Neither missing case is evidence of a proof with no assumptions.
        status = "checked" if receipt else "withheld" if data["proof"] else "absent"
        result = dict(owner=owner, path=data["path"], graph=data["graph"], checkedMember=receipt,
                      proofStatus=status, moduleReceipt=data["proof"],
                      recordedAssumptions=data["checked"][name]["assumptions"] if receipt else None,
                      recordSha256=sha, dependencies=declaration["dependencies"], unknown=declaration["unknown"])
        self.observed[owner, name] = result, pair[0]
        return result, pair[0]

    def external_references(self, m, rows, scope):
        """Account for every reference absent from the private project scope.

        The store fixes the spelling and the consumer. Only the pinned compiler
        observes external declaration slots, including IR-only index owners.
        A unique compiler observation never becomes a stored proof or removes
        an unknown from the separately reconstructed impact diagnostic.
        """
        refs = {n for d in self.modules[m]["decls"].values() for n in d["uses"]}
        expected = sorted(n for n in refs if not any(o in scope for o in self.owners.get(n, ())))
        require(type(rows) is list and len(rows) == len(expected), "incomplete external reference table")
        external = scope.keys() - self.modules.keys()
        for name, row in zip(expected, rows, strict=True):
            _fields(row, "name ownerCandidates selectedOwner status")
            require(row["name"] == name, "different external reference")
            owners = _names(row["ownerCandidates"])
            selected = row["selectedOwner"]
            require((selected is None or (type(selected) is str and selected in external))
                    and all(o in external for o in owners)
                    and owners == sorted(set(owners), key=scope.__getitem__),
                    "foreign or unordered external owner")
            status = row["status"]
            require((status == "missing" and not owners and selected is None)
                    or (status == "unique" and owners == [selected])
                    or (status == "ambiguous" and len(owners) > 1 and owners[0] == selected)
                    or status == "unresolved", "inconsistent external owner selection")
        return rows

    def consumer(self, m, row, scope):
        _fields(row, "module privateProjectOrder theorems externalReferences")
        require(row["module"] == m and m in self.modules and type(row["theorems"]) is list,
                "wrong consumer")
        order = [owner for owner in scope if owner in self.modules]
        require(row["privateProjectOrder"] == order, "different private project order")
        external = self.external_references(m, row["externalReferences"], scope)
        shared = {}
        for name in sorted(self.shared):
            owners = [o for o in self.owners[name] if o in scope]
            if len(owners) > 1:
                # SharedExport requests allKinds. A mixed collision cannot
                # disappear by omitting its name from the observation.
                require(m not in owners and all(self.modules[o]["decls"][name]["kind"] == 2
                                                for o in owners), "local or non-theorem collision")
                shared[name] = sorted(owners, key=scope.__getitem__)
        joined = []
        for (name, owners), t in zip(shared.items(), row["theorems"], strict=True):
            _fields(t, "name selectedOwner proofOwner selectedRecordSha256 realizations")
            require(t["name"] == name and t["selectedOwner"] == owners[0] and t["proofOwner"] == owners[-1]
                    and type(t["realizations"]) is list, "different theorem selection")
            records = [self.realization(o, name, r)
                       for o, r in zip(owners, t["realizations"], strict=True)]
            require(all(sig == records[0][1] for _, sig in records), "incompatible theorem signatures")
            require(t["selectedRecordSha256"] == records[-1][0]["recordSha256"], "wrong selected proof")
            # Include callers outside the target's reverse closure, too.
            edges = []
            for caller in sorted({n for owner, n in self.users[name] if owner == m}):
                for dep in self.declaration(m, caller)["dependencies"]:
                    if dep.pop("name") == name:
                        edges.append(dict(caller=caller, privateProjectCandidates=sorted(owners), **dep))
            # Selection uses the full observed import order. Caller edges
            # retain the indexed graph's candidates and unknowns.
            realizations = [r for r, _ in records]
            known = {tuple(r["recordedAssumptions"]) for r in realizations if r["proofStatus"] == "checked"}
            complete = all(r["proofStatus"] == "checked" for r in realizations)
            agreement = "different" if len(known) > 1 else "same" if complete else "unknown"
            joined.append(dict(name=name, selectedOwner=owners[0], proofOwner=owners[-1],
                               selectedRecordSha256=realizations[-1]["recordSha256"], realizations=realizations,
                               assumptionAgreement=agreement, edges=edges))
        return dict(module=m, privateProjectOrder=order, theorems=joined, externalReferences=external)


def join_shared_theorems(*, observation, observation_sha256, catalog, catalog_sha256,
                         diagnostic, root, target, consumers, inventory, sources, ids, get):
    """Join pinned bytes to a full-root diagnostic for (module, qualified name).

    The caller authenticates inventory, ids/get and source blobs together.
    Import flags without a receipt come only from the pinned compiler capture.
    Unindexed inputs, ambiguous owners and absent receipts stay explicit.
    """
    require(type(observation) is bytes and digest(observation) == observation_sha256
            and type(catalog) is bytes and digest(catalog) == catalog_sha256
            and catalog_sha256 in inventory["toolHashes"], "different compiler captures")
    require(inventory["root"] == root and inventory["rootContent"] == ids[root]
            and inventory["snapshot"] == snapshot_hash(sorted(ids.items())), "different ingest snapshot")
    require(type(target) is tuple and len(target) == 2 and all(type(x) is str and x for x in target)
            and _names(consumers) and len(set(consumers)) == len(consumers), "invalid requested scope")
    report = parse(observation.decode("utf-8"))
    del observation
    require(type(report) is dict and report.get("schema") == "lean.sharedTheorems.v3",
            "expected a v3 compiler observation with private imports and external references")
    _fields(report, "schema diagnosticOnly compiler toolchain catalogSha256 modules externalImports consumers")
    require(report["diagnosticOnly"] is True
            and report["compiler"] == inventory["leanVersion"]
            and report["toolchain"] == sources["lean-toolchain"].decode().strip()
            and report["catalogSha256"] == catalog_sha256 and type(report["consumers"]) is list,
            "wrong compiler or observation scope")
    modules = _modules(catalog, report["modules"], inventory, sources, ids, get)
    del catalog
    scopes = _private_scopes(modules, report["externalImports"], consumers)
    index = _Index(modules, get)
    expected = index.diagnostic(root, target, sources)
    require(encode(diagnostic) == encode(expected), "different conservative dependency diagnostic")
    results = [index.consumer(m, row, scopes[m])
               for m, row in zip(sorted(consumers), report["consumers"], strict=True)]
    private = index.private_impact(root, target, sources, report["externalImports"], scopes)
    return dict(schema="lean.sharedTheoremJoin.v4", diagnosticOnly=True, root=root,
                snapshot=inventory["snapshot"], target=expected["target"], catalogSha256=catalog_sha256,
                observationSha256=observation_sha256, diagnosticSha256=digest(encode(expected)),
                diagnostic=expected, privateImpact=private, consumers=results)
