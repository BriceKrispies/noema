"""Generate kernel-checked, all-input theorems for selected stored Lean translations.

Run from a clean, trusted checkout after building noemacli. Pass a check-blind-lean
batch, its SQLite store and a new output directory. The universal proofs use no sampled inputs.
Example: python scripts/prove-lean-translations.py batch.json --db project.db --out proofs --allow-build

For unary or binary Nat arithmetic, list traversals, a mapped arithmetic callback, or
signed quotient and remainder calls, add --extraction --snapshot HASH --foundation HASH. These
require a fresh linear store. Check kernel encodings against independently
rehashable bytes, evaluate the quoted closed IR, and prove the result for all
live snapshots with the same checked transitive dependencies. Replay proves
the result or resumable exhaustion at every fuel. The wire theorem requires a
replayed source receipt and table and a successful decoding of the exact
encoded source arguments. Symbolic Nat calls derive preparation and
result validation from the exact table and declaration for every natural.
A bounded run may still refuse. Pinned unary Nat calls use domain "Nat" with scalar
inputs. Proof search covers variables, literals, addition, multiplication,
guarded subtraction, division and remainder, the supported maximum expression
and acyclic calls to same-module unary and binary Nat helpers with their own
checked programs. For Nat → Nat → Nat arithmetic in the same pinned batch,
use domain ["Nat", "Nat"] with ordered pairs as inputs. The admitted fragment
uses variables, natural literals, addition, multiplication, guarded subtraction,
division and remainder. This also proves the
curried live head, both argument decodings and the exact binary symbolic table.
Unpinned Nat proofs are diagnostic only.
Add --unary-nat-head for a pinned batch of call-free Nat to Nat declarations
using variables, natural literals, addition, multiplication, guarded subtraction,
division and remainder. This also proves the extracted arithmetic law and
the live logical relation at every natural input.
It does not certify consumer rewrites, cross-snapshot changes or edit authority.
Scalar extraction checks direct call operands from the extracted IR to the
stored expression and route. By default compiler observations cover references
only. Add --compiler-operands to compare Nat literals and lexical variable
slots at direct helper calls in the original Lean bodies. A declaration with
no such calls passes with an empty list. Compound call arguments refuse.
The check excludes binding values and the surrounding computation.
Separately, the first pinned input for each linked declaration must succeed
through the catalog and match the Lean source by kernel equality. The catalog
table must retain the exact source carriers. List calls require a structural
table with a concrete carrier graph, including on empty lists. The mapped
helper is also checked on all captured natural adders, after its first
application and when reused as a callback on lists of lists.

With --inventory and --inventory-pin, RPC uses a private copy of the checked
store. Reports with captureHistorySha256 also require the original schema,
revision headers and ordered edits. The inventoryReplay section records this
digest and historyScope "capture". Legacy reports bind only the snapshot,
so their replay has historyScope "snapshot-only" and a null history digest.

Add --extraction for a closed, acyclic graph of natural arithmetic functions
or projections from acyclic monomorphic records with Nat, Int, UInt8, Bool
and String leaves, or flat records instantiated at scalar types. Supply
"args" in the record domain in declaration order. The proof checks the
generic stored layout and body before specializing the call. Each referenced
source instance has a shared injective encoding,
checked constructor order and a checked type object.
The pinned frontend runs during elaboration. The kernel checks the source type
and exact lowering of the entire closure to the retrieved objects. Arithmetic
also checks symbolic IR evaluation. Record proofs relate the source projection
directly to execution with the checked field position and constructor encoding.
For a closed record constructor, give an empty domain and a monomorphic
result. Fields can be literals, direct references to scalar literals or
List.nil and Option.none over scalars and nested containers. Describe these
fields recursively, for example {"list":{"option":"Nat"}}.
For fieldwise Boolean equality, supply two identical
flat monomorphic record domains with String, Nat, Int, UInt8 or Bool fields.
The proof also checks that true means equality
of the source records. Proof search handles up to two arguments per entry or
helper. This validates each extracted result, not the metaprogram in general.

Supported proof search is deliberately incomplete. A different expression shape,
stale source, unsupported input carrier or unproved side condition must fail.
The caller trusts the source checkout, Lean toolchain and the RPC readback.
The checked artifact states the actual definitions as JSON values and proves
their decoding, lookup, termination, result and bounded-run soundness.
"""
import argparse
import importlib.util
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True

spec = importlib.util.spec_from_file_location("challenge", Path(__file__).with_name("check-blind-lean.py"))
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
require, digest = base.require, base.digest


def string(s):
    require(type(s) is str and re.fullmatch(r"[a-zA-Z0-9_.'-]+", s), "unsupported object symbol")
    return json.dumps(s)


def quote(v):
    """Quote data only. Lean's own codec reconstructs the syntax and confirms the round trip."""
    if type(v) is str:
        return ".str " + (string(v) if v else '""')
    if type(v) is bool:
        return ".bool " + json.dumps(v)
    if type(v) is int and 0 <= v < 2 ** 256:
        return ".num " + str(v)
    if type(v) is list:
        return ".arr [" + ",".join(map(quote, v)) + "]"
    require(type(v) is dict, "unsupported wire value")
    return ".obj [" + ",".join(f"({string(k)}, {quote(x)})" for k, x in v.items()) + "]"


def references(v):
    if isinstance(v, dict):
        if "ref" in v:
            yield v["ref"][0]
        for child in v.values():
            yield from references(child)
    elif isinstance(v, list):
        for child in v:
            yield from references(child)


def type_references(v):
    if isinstance(v, dict):
        if "adt" in v:
            yield v["adt"][0]
        if "con" in v:
            yield v["con"]["type"]
        for child in v.values():
            yield from type_references(child)
    elif isinstance(v, list):
        for child in v:
            yield from type_references(child)


def record_domain(t):
    domain = t["domain"]
    if type(domain) is dict:
        return domain
    if domain == [] and type(t["result"]) is dict:
        return t["result"]
    if type(domain) is list and any(type(arg) is dict for arg in domain):
        require(len(domain) == 2 and domain[0] == domain[1] and t["result"] == "Bool" and
                "args" not in domain[0] and all(type(f) is str for f in domain[0]["fields"]),
                "expected matching flat record domains for equality")
        return domain[0]
    return None


def linked_task(t, pinned=False):
    return t["domain"] in ("List Nat", "List UInt8", "Int") or (
        pinned and t["domain"] in ("Nat", ["Nat", "Nat"]) and t["result"] == "Nat")


def linked_batch(batch, pinned):
    if not pinned and not any(map(linked_task, batch["tasks"])):
        return False
    require(not any(t["domain"] == ["Nat"] for t in batch["tasks"]),
            'use domain "Nat" and scalar inputs for pinned unary natural extraction')
    if any(t["domain"] == ["Nat", "Nat"] for t in batch["tasks"]):
        require(all(t["domain"] in ("Nat", ["Nat", "Nat"]) for t in batch["tasks"]),
                "separate linked natural and other extraction batches")
    require(all(linked_task(t, pinned) for t in batch["tasks"]),
            "separate linked and legacy extraction batches")
    return True


def check_scalar_table(name, entry, domain, result, content, table):
    # ScalarBody stores the return carrier first. A nonnegative example
    # cannot distinguish the two possible argument carriers.
    expected = ("lean.checked.ScalarBody", 0, [name, entry, [result, domain], content])
    require(result == "Nat" and table == expected, "expected an exact unary scalar table")


def check_application_table(task, entry, content, table):
    """Check the source carriers in the authenticated table, before integer erasure."""
    from inventory_store import fields_of
    prefix = base.eval_prefix(task)
    domain, result = task["domain"], task["result"]
    require(entry == prefix + task["name"], "wrong application entry")
    if domain == ["Nat", "Nat"]:
        require(result == "Nat" and table == ("lean.checked.ScalarBody", 0,
                [task["name"], entry, [result, *domain], content]), "expected an exact binary natural table")
        return
    if domain in ("Nat", "Int"):
        check_scalar_table(task["name"], entry, domain, result, content, table)
        return

    # Structural.replay reports erased machine types. Check both roots and
    # every edge of the concrete carrier graph, even for a call on [].
    owner, key, scope, _ = fields_of(table, "lean.checked.StructuralDefinitionV2")
    _, roots, nodes = fields_of(scope, "lean.checked.StructuralScope")
    require(owner == task["name"] and key == entry and domain in ("List Nat", "List UInt8")
            and result in ("Nat", "List Nat") and type(roots) is list and len(roots) == 2
            and type(nodes) is list, "wrong structural application signature")
    reached = set()

    def check_node(index, carrier):
        require(type(index) is int and 0 <= index < len(nodes), "invalid structural carrier index")
        reached.add(index)
        tag, params, branches = fields_of(nodes[index], "lean.checked.StructuralCarrier")
        if carrier.startswith("List "):
            require(tag == prefix + "List" and type(params) is list and len(params) == 1
                    and base.encode(branches) == base.encode([[], [params[0], index]]),
                    "wrong list carrier or constructor fields")
            check_node(params[0], carrier.split()[1])
        else:
            require(tag == carrier and params == branches == [], "wrong structural scalar carrier")

    check_node(roots[0], result)
    check_node(roots[1], domain)
    require(len(reached) == len(nodes), "detached structural carriers")


def catalog_call(task, report, row, args):
    """Keep a pointwise witness separate from the universal translation proof."""
    receipt, = report["kernelBodies"]
    definition, = receipt["definitions"]
    require(receipt["module"] == task["module"] and receipt["sourceLF"] == base.source_lf(task)
            and definition["name"] == task["name"] and definition["executableAgreement"] is True,
            "missing bound executable receipt")
    prefix = base.eval_prefix(task)
    if task["domain"] in ("Nat", "Int", ["Nat", "Nat"]):
        domains = task["domain"] if type(task["domain"]) is list else [task["domain"]]
        require(row.get("agreement") == "kernelDefEq" and row.get("domains") == domains
                and row.get("returns") == task["result"], "wrong scalar application carrier")
        if len(domains) == 2:
            requested = [base.wire(ty, v, prefix) for ty, v in base.typed_arguments(domains, task["inputs"][0])]
            require(base.encode(args) == base.encode(requested), "different binary natural application operands")
    else:
        def machine_type(ty):
            if ty.startswith("List "):
                return {"adt": [prefix + "List", [base.SCALARS[ty.split()[1]]]]}
            return base.SCALARS[ty]

        require(row.get("agreement") == "structuralKernelDefEq"
                and row.get("domains") == [machine_type(task["domain"])]
                and row.get("returns") == machine_type(task["result"]), "wrong list application carrier")
    binding = row.get("applicationBinding")
    require(type(binding) is dict and set(binding) == {"step", "proof", "table", "entry", "inputs"}
            and binding["entry"] == prefix + task["name"]
            and base.encode(binding["inputs"]) == base.encode(args)
            and re.fullmatch("lean[.]proof[.]checked:[0-9a-f]{64}", binding["proof"])
            and re.fullmatch("lean[.]calls:[0-9a-f]{64}", binding["table"]),
            "missing or different prepared application")
    reply = row["invocation"]
    result = base.unpack(task["result"], reply["result"], prefix)
    base.check_value(task["result"], result)
    expected = dict(args=args, result=base.wire(task["result"], result, prefix))
    require(base.encode(reply) == base.encode(expected), "different invocation arguments or result encoding")
    return dict(binding=binding, result=result)


def executable_links(name, rows, *, ordinary=False):
    require(name in rows, "missing executable proof row")
    tag, _, _, links = rows[name]
    require(links and tag in ((1, 11) if ordinary else (1, 10, 11, 14)),
            "wrong executable declaration role")
    return links


def nat_programs(task, entry, root_table, declarations, rows, members, ids, read, records):
    """Each reachable Nat declaration owns its own complete program in this step.

    Unrelated declarations may share the step. They cannot pad the selected
    program, supply a missing helper, or substitute a differently typed table.
    """
    from inventory_receipts import CALL, _hashed, _program
    from inventory_store import fields_of
    prefix = base.eval_prefix(task)
    require(entry == prefix + task["name"], "wrong application entry")
    graph = {d["name"]: d for d in declarations}
    closures, tables = {}, set()
    for key in nat_dependencies(entry, prefix, records):
        name = key[len(prefix):]
        d = graph.get(name)
        require(d and d["kind"] == 1 and not d["unsafe"] and d["bodyHash"] >= 0,
                "missing safe application declaration")
        direct = set(references(records[key]))
        require(not any(type_references(records[key])) and
                {prefix + n for n in d["uses"] if n in graph} == direct,
                "different local natural dependencies")
        closures[key] = {key}.union(*(closures[child] for child in direct))
        links = executable_links(name, rows, ordinary=True)
        table_key, _ = fields_of(links[0], "lean.proof.ProgramMember")
        require(table_key not in tables and (key != entry or table_key == root_table),
                "different or reused natural agreement table")
        _program(name, links, {table_key}, prefix, members, read)
        table = _hashed(table_key, CALL, read)
        if key == entry:
            check_application_table(task, key, ids[key], table)
        elif records[key]["defn"]["ty"] == {"arrow": ["int", [], {"arrow": ["int", [], "int"]}]}:
            helper = dict(task, name=name, domain=["Nat", "Nat"])
            check_application_table(helper, key, ids[key], table)
        else:
            check_scalar_table(name, key, "Nat", "Nat", ids[key], table)
        linked = {fields_of(item, "lean.proof.ProgramMember")[0] for item in links[1:]}
        require(linked == closures[key], "inexact natural program closure")
        tables.add(table_key)
    return closures[entry] | tables


def authenticate_call(task, binding, steps, ids, read, records):
    """Check the RPC's selected table and every reached member in the pinned step."""
    from inventory_lean import graph_rows
    from inventory_receipts import CALL, GRAPH, PROOF, SOURCE, _data_hash, _hashed, _program, _unwrap, checked_rows
    from inventory_store import Reader, fields_of
    require(binding["step"] in steps, "application step outside the pinned root")
    plugin, _, path, _, _, _, outputs, _, _ = Reader(read(binding["step"])).value("ingest.Step")
    require(plugin == "elaborator:lean-compiler-syntax" and path == task["path"],
            "wrong application step owner")
    members = {}
    for item in outputs:
        key, cid = fields_of(item, "ingest.Out")
        # Schema declarations can be shared by several producers in a step.
        require(ids[key] == cid, "stale application step output")
        if key.startswith((GRAPH, SOURCE, PROOF, CALL, "lean.eval.")):
            require(key not in members, "duplicate application evidence")
        members[key] = cid
    receipt = SOURCE + task["sha256"] + ":" + path
    require({receipt, binding["proof"], binding["table"]} <= members.keys(), "detached application evidence")
    owner, sha, proof, graph, content = Reader(read(receipt)).value("lean.proof.Source")
    require((owner, sha, proof) == (path, task["sha256"], binding["proof"]) and members.get(graph) == content,
            "different application source receipt")
    # The receipt's hash can be internally consistent while pointing at a
    # graph for another file. Reopen the graph and check its owner and the
    # module digest inside the checked proof, independently of the RPC.
    require({k for k in members if k.startswith((GRAPH, SOURCE, PROOF))} == {graph, receipt, proof},
            "ambiguous application source")
    file, source, version, model = fields_of(_hashed(graph, GRAPH, read), "lean.graph.SourceModule")
    actual = graph_rows(model)
    require((file, source, actual["module"]) == (path, sha, task["module"]), "wrong application graph owner")
    declaration = next((d for d in actual["declarations"] if d["name"] == task["name"]), None)
    require(declaration and declaration["kind"] == 1 and not declaration["unsafe"]
            and declaration["bodyHash"] >= 0, "missing safe application declaration")
    schema, fields, _ = _unwrap(_hashed(proof, PROOF, read))
    require(fields[:3] == [task["module"], version, base.source_lf(task)] and fields[7] == _data_hash(model),
            "different application module or graph")
    rows = checked_rows(schema, fields, actual)
    # Mirror Proof.checkPrograms across the step. An unrelated declaration
    # cannot claim a selected helper's table or leave an orphan agreement.
    tables = {k for k in members if k.startswith(CALL)}
    for _, _, _, links in rows.values():
        if links:
            key, _ = fields_of(links[0], "lean.proof.ProgramMember")
            require(key in tables, "missing or reused agreement table")
            tables.remove(key)
    require(not tables, "agreement without a kernel declaration")
    if task["domain"] in ("Nat", ["Nat", "Nat"]):
        require(task["result"] == "Nat", "wrong natural result")
        programs = nat_programs(task, binding["entry"], binding["table"], actual["declarations"],
                                rows, members, ids, read, records)
        return {key: ids[key] for key in sorted(programs | {binding["step"], proof, graph, receipt})}
    links = executable_links(task["name"], rows)
    _program(task["name"], links, {binding["table"]}, base.eval_prefix(task), members, read)
    table = _hashed(binding["table"], CALL, read)
    require(table[2][1] == binding["entry"], "application table selected a different entry")
    check_application_table(task, binding["entry"], ids[binding["entry"]], table)
    linked = dict(fields_of(item, "lean.proof.ProgramMember") for item in links)
    pending, reached = [binding["entry"]], set()
    while pending:
        key = pending.pop()
        if key in reached:
            continue
        require(key in linked and key in records, "unbound application dependency")
        reached.add(key)
        pending.extend(references(records[key]))
        pending.extend(type_references(records[key]))
    return {key: ids[key] for key in sorted(reached | {binding["step"], proof, graph, receipt, binding["table"]})}


def retrieve(batch, db, catalog_calls=None):
    exe = base.REPO / ".lake/build/bin" / ("noema" + base.EXE)
    with subprocess.Popen([exe, "--db", db.resolve(strict=True), "rpc"], cwd=base.REPO,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        serial = 0

        def rpc(method, **params):
            nonlocal serial
            serial += 1
            req = dict(jsonrpc="2.0", id=serial, method=method, params=params)
            proc.stdin.write(json.dumps(req).encode() + b"\n")
            proc.stdin.flush()
            reply = base.parse(proc.stdout.readline())
            require(reply.get("id") == serial and "error" not in reply, f"{method} refused")
            return reply["result"]

        try:
            records = {}
            revision = None
            for task in batch["tasks"]:
                query = base.query_binding(task)
                if catalog_calls is not None:
                    prefix = base.eval_prefix(task)
                    query["arguments"] = [base.wire(ty, value, prefix) for ty, value in
                                          base.typed_arguments(task["domain"], task["inputs"][0])]
                    query["applicationBinding"] = True
                report = rpc("lean.sourceDeclarations", root=batch["root"], path=task["path"], **query)
                require(report["sources"] == [{k: task[k] for k in ("path", "module", "sha256")}],
                        "different compiler source")
                row = base.checked_row(task, report)
                if catalog_calls is not None:
                    catalog_calls[task["id"]] = catalog_call(task, report, row, query["arguments"])
                key = row["id"]
                pending = [(key, "defn")]
                domain = record_domain(task)
                if domain is not None:
                    prefix = base.eval_prefix(task)
                    pending.extend((prefix + ty["record"], "type") for ty in base.record_types(domain))
                while pending:
                    oid, kind = pending.pop()
                    if oid in records:
                        require(set(records[oid]) == {kind}, "conflicting dependency kind")
                        continue
                    record = rpc("object.get", id=oid)
                    if revision is None:
                        revision = record["rev"]
                    require(record["rev"] == revision and record["id"] == oid and record["kind"] == kind,
                            "mixed revisions or invalid reference")
                    obj = record["object"]
                    require(set(obj) == {kind}, "unexpected stored object")
                    records[oid] = obj
                    pending.extend((ref, "defn") for ref in references(obj))
                    if task["domain"] == [] or linked_task(task):
                        pending.extend((ref, "type") for ref in type_references(obj))
            return records, revision
        finally:
            proc.stdin.close()
            require(proc.wait() == 0, "RPC failed")


def term(e):
    """Suggest proof terms from the actual tree. Each conclusion is checked by the kernel."""
    if "var" in e:
        return "(ev_var rfl)"
    if "lit" in e:
        return "ev_lit"
    if "app" in e:
        return "ih"
    if "if" in e:
        _, b, a = e["if"]
        return f"(ev_nat_max {term(a)} {term(b)})"
    if "let" in e:
        a, nested = e["let"]
        b, branch = nested["let"]
        op = branch["if"][2]["prim"][0]
        rule = {"int.sub": "ev_nat_sub", "int.div": "ev_nat_div", "int.mod": "ev_nat_mod"}[op]
        return f"({rule} {term(a)} {term(b)})"
    op, args = e["prim"]
    if op == {"iToInt": "u8"}:
        return f"(ev_u8_nat {term(args[0])})"
    rule = {"int.add": "ev_nat_add", "int.mul": "ev_nat_mul"}[op]
    return f"({rule} {term(args[0])} {term(args[1])})"


def ir_term(e):
    """Proof suggestions only. The goal is the original named IR, before lowering."""
    if "var" in e:
        return "(.var rfl)"
    if "lit" in e:
        return ".nat"
    if "app" in e:
        return "ih"
    if "if" in e:
        _, b, a = e["if"]
        return f"(Eval.max {ir_term(a)} {ir_term(b)})"
    op, args = e["prim"]
    if op == {"iToInt": "u8"}:
        return f"(.byteNat {ir_term(args[0])})"
    rule = {"int.add": "add", "int.mul": "mul"}[op]
    return f"(.{rule} {ir_term(args[0])} {ir_term(args[1])})"


def linked_nat_step(e, calls, depth=0, *, binary=False):
    """Suggest both derivations. Each call instantiates the callee at its own operand."""
    from linked_obligations import guarded_nat
    if type(e) is dict and len(e) == 1:
        if "var" in e:
            slots = {depth: "y", depth + 2: "x"} if binary else {depth: "x"}
            require(type(e["var"]) is int and e["var"] in slots,
                    "wrong binary natural parameter" if binary else "wrong unary natural parameter")
            return slots[e["var"]], "(.var rfl)", "(ev_var rfl)"
        if "lit" in e and type(e["lit"]) is dict and set(e["lit"]) == {"int"}:
            return str(int_constant(e)), ".nat", "ev_lit"
        if "app" in e:
            fn, operands = e, []
            while type(fn) is dict and set(fn) == {"app"}:
                fn, arg = fn["app"]
                operands.insert(0, arg)
            require(type(fn) is dict and set(fn) == {"ref"}, "expected a direct natural helper")
            target, params = fn["ref"]
            require(params == [] and target in calls, "unknown or polymorphic natural helper")
            i, src, arity = calls[target]
            require(len(operands) == arity, "wrong natural helper arity")
            proofs = [linked_nat_step(arg, calls, depth, binary=binary) for arg in operands]
            xs = " ".join(x for x, _, _ in proofs)
            hs = ".nil"
            for _, h, _ in reversed(proofs):
                hs = f"(.cons {h} {hs})"
            ev = " ".join(p for _, _, p in proofs)
            return (f"({src} {xs})", f"(.call {hs} (helperSource{i} {xs}))",
                    f"(c{i}.app {xs} {ev})")
        if "prim" in e and type(e["prim"]) is list and len(e["prim"]) == 2:
            op, args = e["prim"]
            if op in ("int.add", "int.mul") and type(args) is list and len(args) == 2:
                x, a, ha = linked_nat_step(args[0], calls, depth, binary=binary)
                y, b, hb = linked_nat_step(args[1], calls, depth, binary=binary)
                sym = "+" if op == "int.add" else "*"
                return (f"({x} {sym} {y})", f"(.{op[4:]} {a} {b})",
                        f"(ev_nat_{op[4:]} (x := {x}) (y := {y}) {ha} {hb})")
        if (guarded := guarded_nat(e)) is not None:
            op, lhs, rhs = guarded
            symbol = {"sub": "-", "div": "/", "mod": "%"}[op]
            x, a, ha = linked_nat_step(lhs, calls, depth, binary=binary)
            y, b, hb = linked_nat_step(rhs, calls, depth + 1, binary=binary)
            return (f"({x} {symbol} {y})", f"(.nat{op.title()} {a} {b})",
                    f"(ev_nat_{op} (x := {x}) (y := {y}) {ha} {hb})")
        if "if" in e and type(e["if"]) is list and len(e["if"]) == 3:
            cond, b, a = e["if"]
            # Python equality treats a Boolean index as 0 or 1. Check the
            # entire duplicated guard before deriving it from the arms.
            expected = {"prim": ["int.le", [a, b]]}
            if json.dumps(cond, sort_keys=True) == json.dumps(expected, sort_keys=True):
                x, hx, ex = linked_nat_step(a, calls, depth, binary=binary)
                y, hy, ey = linked_nat_step(b, calls, depth, binary=binary)
                return f"(max {x} {y})", f"(Eval.max {hx} {hy})", f"(ev_nat_max {ex} {ey})"
    raise ValueError("unsupported pinned natural expression (expected variable, literal, call or supported arithmetic)")


def linked_nat_program(entry, prefix, records, *, binary=False):
    """Keep root slot zero, prove callees before callers, and share a lemma per helper."""
    order = nat_dependencies(entry, prefix, records)
    ids = [entry, *sorted(order[:-1])]
    indices = {key: i for i, key in enumerate(ids)}
    calls, steps, helpers = {}, [], []
    for key in order:
        name = key[len(prefix):]
        src = "_root_." + name
        i = indices[key]
        decl = records[key]["defn"]
        arrow = {"arrow": ["int", [], "int"]}
        two = decl["ty"] == {"arrow": ["int", [], arrow]}
        require(decl["params"] == 0 and (two or decl["ty"] == arrow)
                and (key != entry or two == binary), "wrong natural declaration arity")
        body = decl["body"]["fn"]["body"]
        if two:
            body = body["fn"]["body"]
        _, ir, ev = linked_nat_step(body, calls, binary=two)
        xs, vs = ("x y", ".nat x, .nat y") if two else ("x", ".nat x")
        kind = "BinaryCall" if two else "UnaryCall"
        arity = 2 if two else 1
        proof = f"""by
  unfold {src}
  refine .func rfl rfl rfl ?_
  exact {ir}"""
        if key == entry:
            root_proof = proof
        else:
            helpers.append((i, f"""theorem helperSource{i} ({xs} : Nat) :
    Call extracted {string(name)} [{vs}] (.nat ({src} {xs})) := {proof}"""))
        steps.append(f"""  have c{i} : {kind} P key{i} {'natValue ' * (arity + 1)}{src} := by
    refine {kind}.of_body h{i} rfl ?_
    intro {xs}
    unfold {src}
    exact {ev}""")
        calls[key] = i, src, arity
    steps.append("  exact c0.run x y" if binary else "  exact c0.run x")
    return ids, "\n".join(steps), helpers, root_proof


def int_constant(e):
    value = e["lit"]["int"]
    require(type(value) is int and 0 <= value < 2 ** 256, "expected a natural literal")
    return value


def callback_term(e):
    if "var" in e:
        return "x"
    if "lit" in e:
        return str(int_constant(e))
    op, (x, y) = e["prim"]
    sym = {"int.mul": "*", "int.add": "+"}[op]
    return f"({callback_term(x)} {sym} {callback_term(y)})"


def linked_evidence(t, records, ids, args, out, variable, binders, body, canonical, nat_proofs=None):
    """Reconstruct the expected propositions. No theorem or domain comes from a producer."""
    prefix = base.eval_prefix(t)
    src, name = "_root_." + t["name"], string(t["name"])
    dom = t["domain"]
    extract = f"_root_.Expected_{t['id']}.extracted" if canonical is not None else f"extract_closure% {src}"
    lines = [f"def extracted : List IngestDecl := {extract}"]
    checks = []
    objects = [(oid, f"(key{i}, SemObject.defn decl{i})") for i, oid in enumerate(ids)]
    values = [(oid, f"(.defn decl{i})") for i, oid in enumerate(ids)]
    if dom in ("Nat", ["Nat", "Nat"]):
        extra = "[]"
        roots = "by simp [LiveLink.argRoots, LiveLink.valueRoots, natValue]"
        inp = "natValue"
        datum = ".nat x, .nat y" if dom == ["Nat", "Nat"] else ".nat x"
        source = f"Call extracted {name} [{datum}] (.nat ({src} {variable}))"
        helpers, code = nat_proofs
        for i, helper in helpers:
            lines.append(helper)
            checks.append(f"helperSource{i}")
    elif dom == "Int":
        extra = "[]"
        roots = "by simp [LiveLink.argRoots, LiveLink.valueRoots]"
        inp = "(fun x : Int => Value.lit (.int x))"
        source = f"Call extracted {name} [.int x] (.nat ({src} x))"
        m = modulus(body)
        if len(ids) == 2:
            low = ids[1].removeprefix(prefix)
            require(ids[1].startswith(prefix) and re.fullmatch(r"[A-Za-z][A-Za-z0-9_']*(\.[A-Za-z][A-Za-z0-9_']*)*", low),
                    "invalid helper identity")
            helper = dict(name=low, domain="Int", result="Nat")
            lines += [f"theorem helperSignature : {base.source_signature(helper)} := rfl",
                      f"theorem helperSource (x : Int) : Call extracted {string(low)} [.int x] "
                      f"(.nat (_root_.{low} x)) := low_eval (m := {m}) rfl x"]
            checks.extend(["helperSignature", "helperSource"])
            code = f"high_eval (low := {string(low)}) (m := {m}) rfl rfl x"
        else:
            code = f"low_eval (m := {m}) rfl x"
    else:
        tag = prefix + "List"
        ns = "ListLayout_" + t["id"]
        layout, layout_checks = container_layout("List", tag, records[tag], ns)
        lines.append("\n".join(s for s in layout.splitlines() if not s.startswith("#print axioms ")))
        objects.append((tag, f"(tid, SemObject.type {ns}.layout)"))
        values.append((tag, f"(.type {ns}.layout)"))
        checks.extend(x for x in layout_checks)
        elem = dom.split()[1]
        _, enc = encoding(elem, {})
        a, datum = (".nat", "Datum.nat") if elem == "Nat" else (".u8", "Datum.byte")
        inp = f"(listValue tid {enc})"
        extra = "[tid]"
        roots = """by
    simp only [LiveLink.argRoots, List.append_subset]
    exact ⟨LiveLink.listRoots xs (by simp) (fun _ => List.nil_subset _), by simp⟩"""
        source = f"Call extracted {name} [sequence {datum} xs] "
        if t["result"] == "Nat":
            source += f"(.nat ({src} xs))"
            base_case, step = body["case"][1]
            code = f"""by
  refine list_eval (elem := {a}) {datum} {src} rfl ?_ ?_ xs
  · rw [{src}]
    exact {ir_term(base_case)}
  · intro x tail env ih
    rw [{src}]
    exact {ir_term(step)}"""
        else:
            source += f"(sequence Datum.nat ({src} xs))"
            callback = body["app"][0]["app"][1]["fn"]["body"]
            code = f"""by
  unfold {src}
  refine map_lambda_eval (dom := {a}) (cod := .nat) {datum} Datum.nat
    (fun x => {callback_term(callback)}) rfl rfl (by decide) xs ?_
  intro x
  exact {ir_term(callback)}"""
            lines.append("""open Noema.Ingest.LogicalRelation
theorem mapCaptured (P : Program) (hl : P.type? tid = some (listDefinition tid))
    (hm : P.def? key1 = some decl1) (n : Nat) (xs : List Nat) :
    (∃ v, Code.adder.Rel P n v) ∧ ∀ v, Code.adder.Rel P n v →
    (∃ fuel, (Noema.run P fuel (LogicalRelation.config key1 [.int,.int]
      [v, listValue tid natValue xs])).1 = .value (listValue tid natValue (xs.map (Nat.add n)))) ∧
    ∀ fuel w, (Noema.run P fuel (LogicalRelation.config key1 [.int,.int]
      [v, listValue tid natValue xs])).1 = .value w → w = listValue tid natValue (xs.map (Nat.add n)) :=
  map_add_run (P := P) (t := tid) (entry := key1) hl hm n xs""")
            checks.append("mapCaptured")
    if canonical is not None:
        for i, (key, value) in enumerate(values):
            lines.append(f"theorem bytes{i} : Canon.encObject {value} = {list(canonical[key])} := by cbv")
            checks.append(f"bytes{i}")
    config = f"(callConfig key0 {args})"
    entries = ", ".join(row for _, row in sorted(objects))
    ty = string(prefix[:-1])
    result = "natValue" if t["result"] == "Nat" else "(listValue tid natValue)"
    for side, enc in (("input", inp), ("output", result)):
        lift = "apply listValue_injective\n  " if enc.startswith("(listValue") else ""
        lines.append(f"theorem {side}Faithful : Function.Injective {enc} := by\n  "
                     f"{lift}intro x y h\n  cases h\n  rfl")
        checks.append(side + "Faithful")
    rows = "[" + ", ".join(v for _, v in objects) + "]"
    if dom in ("Nat", ["Nat", "Nat"]) and len(ids) > 1:
        # The frontend worklist can visit shared helpers in a different
        # order than the proof DAG. Check its real order and sorted output.
        rows = f"(LiveLink.lowerRows {ty} (Sig.ofDecls extracted) extracted).getD []"
    prove = "rfl"
    if dom == "List UInt8":
        # Split the fixed-width primitive once. Kernel reduction alone cannot
        # compute the frontend's string splitting implementation.
        lines.append("""private theorem u8rewrite (args : List NExpr) : trPrim "UInt8.toNat" args = trUIntPrim .u8 "toNat" args := by
  let n := "UInt8.toNat"
  change (match uintSplit n with
    | some (w, op) => trUIntPrim w op args
    | none => .error s!"unknown primitive '{n}' with {args.length} arguments") = _
  rw [show uintSplit n = some (.u8, "toNat") from by cbv]""")
        prove = """simp only [LiveLink.lowerRows, translate, extracted, List.mapM_cons, List.mapM_nil,
      List.map_cons, List.map_nil, IngestDecl.toObject, IngestTerm.tr,
      IngestTerm.trList, IngestTerm.trAlts, u8rewrite]
    rfl"""
        # Unfold the original quotation as well when supplied by the verifier.
        if canonical is not None:
            prove = prove.replace("extracted,", f"extracted, {extract},")
    ordered = prove.replace("translate, ", "").replace("List.map_cons, List.map_nil, ", "")
    translated = prove.replace("LiveLink.lowerRows, ", "")
    if dom in ("Nat", ["Nat", "Nat"]) and len(ids) > 1:
        # Check the ordered rows, sorted listing and distinct keys separately.
        # The general lemma recovers map equality without rebuilding the tree.
        linking = f"""theorem lowered : translate {ty} extracted = .ok objects := by {translated}
theorem linked : LiveLink.checkLowering {ty} extracted slice slice key0 = true := by
  refine LiveLink.check_of_translation (rows := {rows}) ?_ lowered
    (by decide +kernel) (by decide +kernel) (by decide +kernel)
  {ordered}"""
    else:
        linking = f"""theorem linked : LiveLink.checkLowering {ty} extracted slice slice key0 = true := by
  refine LiveLink.check_of_rows (rows := {rows}) ?_ ?_ (by decide) (by decide) rfl
  · {ordered}
  · {translated}
theorem lowered : translate {ty} extracted = .ok objects := (LiveLink.lowering linked).1"""
    on_slice = (f"stored {variable}" if dom in ("Nat", ["Nat", "Nat"])
                else f"agreement slice.toProgram {' '.join(['(by rfl)'] * len(ids))} {variable}")
    lines.append(f"""theorem source {binders} : {source} := {code}
def objects : List (ObjId × SemObject) := [{entries}]
def slice := Snapshot.ofList objects
{linking}
theorem closed : LiveLink.checkContext slice slice key0 [] {extra} = true := by decide +kernel
theorem liveAgreement (live : Snapshot)
    (h : LiveLink.checkContext slice live key0 [] {extra} = true) {binders} :
    ∃ fuel, (Noema.run live.toProgram fuel {config}).1 = .value ({out}) := by
  have ha : LiveLink.argRoots {args} ⊆ {extra} := {roots}
  obtain ⟨fuel, hv⟩ := {on_slice}
  exact ⟨fuel, by rw [← LiveLink.call_context_eq h ha]; exact hv⟩
theorem total (live : Snapshot)
    (h : LiveLink.checkContext slice live key0 [] {extra} = true) {binders} :
    {source} ∧ translate {ty} extracted = .ok objects ∧
    (∃ fuel, (Noema.run live.toProgram fuel {config}).1 = .value ({out})) ∧
    ∀ n v, (Noema.run live.toProgram n {config}).1 = .value v → v = {out} :=
  ⟨source {variable}, lowered, liveAgreement live h {variable},
    fun _ _ hv => call_unique (liveAgreement live h {variable}) hv⟩""")
    return lines, checks + ["source", "lowered", "linked", "closed", "liveAgreement", "total"]


def modulus(body):
    rem = body["app"][1] if "app" in body else body["let"][0]
    return int_constant(rem["let"][1]["let"][0])


def proof_task(t, records, linked=False, canonical=None):
    ns = "Certificate_" + t["id"]
    src = "_root_." + t["name"]
    prefix = base.eval_prefix(t)
    key = prefix + t["name"]
    obj = records[key]
    tree = obj["defn"]["body"]
    require(type(tree) is dict and type(tree.get("fn")) is dict and "body" in tree["fn"],
            "expected a function body for " + t["name"])
    fn = tree["fn"]
    body = fn["body"]
    ids = [key]
    domain = t["domain"]
    nat_proofs = None
    if domain in ("List Nat", "List UInt8"):
        element = domain.split()[1]
        enc = "natValue" if element == "Nat" else "(fun x : UInt8 => Value.lit (.u8 x))"
        a = ".int" if element == "Nat" else ".u8"
        binders, variables = f"(xs : {domain})", "xs"
        args = f"[listValue tid {enc} xs]"
        if t["result"] == "Nat":
            out = f"natValue ({src} xs)"
            base_case, step = body["case"][1]
            code = f"""  refine list_run (t := tid) (a := {a}) (b := .int) {enc} natValue {src} h0 rfl ?_ ?_ xs
  · intro env
    rw [{src}]
    exact {term(base_case)}
  · intro x tail env ih
    rw [{src}]
    exact {term(step)}"""
        else:
            require(t["result"] == "List Nat", "unsupported output")
            helper, callback = body["app"][0]["app"]
            ids.append(helper["ref"][0])
            out = f"listValue tid natValue ({src} xs)"
            code = f"""  refine unary_run h0 rfl ?_
  unfold {src}
  refine ev_list_map (enc := {enc}) (out := natValue) (xs := xs)
    (a := {a}) (b := .int) (t := tid) h1 rfl ev_fn (ev_var rfl) ?_
  intro x
  exact apv_clo {term(callback['fn']['body'])}"""
    elif linked and domain == "Int" and t["result"] == "Nat":
        binders, variables = "(x : Int)", "x"
        args, out = "[.lit (.int x)]", f"natValue ({src} x)"
        m = modulus(body)
        if "app" in body:
            ids.append(body["app"][0]["ref"][0])
            code = f"  exact high_run (low := key1) (m := {m}) h0 rfl h1 rfl x"
        else:
            code = f"  exact low_run (m := {m}) h0 rfl x"
    elif domain == ["Nat", "Nat"] and t["result"] == "Nat":
        binders, variables = "(x y : Nat)", "x y"
        args, out = "[natValue x, natValue y]", f"natValue ({src} x y)"
        if linked:
            ids, code, helpers, source = linked_nat_program(key, prefix, records, binary=True)
            nat_proofs = helpers, source
        else:
            ev = term(body["fn"]["body"])
            code = f"""  refine binary_run h0 rfl ?_
  unfold {src}
  exact {ev}"""
    elif domain == "Nat" and t["result"] == "Nat":
        binders, variables = "(x : Nat)", "x"
        args, out = "[natValue x]", f"natValue ({src} x)"
        if linked:
            ids, code, helpers, source = linked_nat_program(key, prefix, records)
            nat_proofs = helpers, source
        else:
            code = f"""  refine unary_run h0 rfl ?_
  unfold {src}
  exact {term(body)}"""
    else:
        raise ValueError("unsupported all-input domain")
    require(len(set(ids)) == len(ids), "duplicate role")
    lines = ["namespace " + ns, "def tid : String := " + string(prefix + "List"),
             f"theorem signature : {base.source_signature(t)} := rfl"]
    premises, entries, checks = [], [], ["signature"]
    for i, oid in enumerate(ids):
        require(set(references(records[oid])) <= set(ids), "additional dependency needs a proof")
        lines += [
            f"def key{i} : String := {string(oid)}",
            f"def wire{i} : Json.J := {quote(records[oid])}",
            f"def decl{i} : DefDecl := match Api.decObject wire{i} with | .ok (.defn d) => d | _ => default",
            f"theorem decoded{i} : Api.decObject wire{i} = .ok (.defn decl{i}) := rfl",
            f"theorem encoded{i} : Api.encObject (.defn decl{i}) = wire{i} := rfl"]
        checks.extend([f"decoded{i}", f"encoded{i}"])
        premises.append(f"(h{i} : P.def? key{i} = some decl{i})")
        entries.append(f"(key{i}, SemObject.defn decl{i})")
    hypotheses = " ".join(premises)
    proofs = " ".join("h" + str(i) for i in range(len(ids)))
    config = f"(callConfig key0 {args})"
    if linked:
        lines.append("open Noema.Ingest.RecursiveCalls")
    lookups = ["(by rfl)"] * len(ids)
    if linked and domain in ("Nat", ["Nat", "Nat"]) and len(ids) > 1:
        # Unfolding the balanced tree for each long, common-prefix key can
        # overwhelm elaboration. Prove membership once in the construction list.
        order = sorted(range(len(ids)), key=ids.__getitem__)
        lines += [f"private def members := [{', '.join(entries[i] for i in order)}]",
                  "def actual := (Snapshot.ofList members).toProgram",
                  "private theorem distinct : (members.map Prod.fst).Nodup := by decide +kernel",
                  """private theorem programMember {id : ObjId} {d : DefDecl}
    (h : (id, SemObject.defn d) ∈ members) :
    actual.def? id = some d := by
  have found := get?_of_objects distinct h
  simp only [actual, Snapshot.toProgram, found]"""]
        mem = "(.head _)"
        for i in order:
            lookups[i] = f"(programMember (id := key{i}) (d := decl{i}) {mem})"
            mem = f"(.tail _ {mem})"
    else:
        lines.append(f"def actual := (Snapshot.ofList [{', '.join(entries)}]).toProgram")
    lines += [f"""theorem agreement (P : Program) {hypotheses} {binders} :
    ∃ n, (Noema.run P n {config}).1 = .value ({out}) := by
{code}

theorem stored {binders} :
    ∃ n, (Noema.run actual n {config}).1 = .value ({out}) :=
  agreement actual {' '.join(lookups)} {variables}

theorem bounded (P : Program) {hypotheses} {binders} (v : Value)
    (accepted : LeanElab.BoundedEval.run P {config} = some v) :
    v = {out} := by
  obtain ⟨_, hv⟩ := LeanElab.BoundedEval.run_sound accepted
  exact call_unique (agreement P {proofs} {variables}) hv"""]
    checks += ["agreement", "stored", "bounded"]
    if linked:
        lemmas, names = linked_evidence(t, records, ids, args, out, variables, binders, body, canonical, nat_proofs)
        lines.extend(lemmas)
        checks.extend(names)
    lines.extend("#print axioms " + name for name in checks)
    lines.append("end " + ns)
    return "\n".join(lines), [ns + "." + name for name in checks]


def nat_dependencies(root, prefix, records):
    """Topological order. Helpers always use this root's executable namespace."""
    done, path, order = set(), set(), []

    def visit(key):
        require(key not in path, "cyclic call needs induction")
        if key in done:
            return
        require(key.startswith(prefix) and key in records, "missing or foreign dependency")
        name = key[len(prefix):]
        require(re.fullmatch(r"[A-Za-z][A-Za-z0-9_']*(\.[A-Za-z][A-Za-z0-9_']*)*", name),
                "unsupported dependency name")
        path.add(key)
        for child in references(records[key]):
            visit(child)
        path.remove(key)
        done.add(key)
        order.append(key)
    visit(root)
    return order


def nat_step(e, env, calls):
    """Suggest a value and derivation. The kernel checks the exact body and every lookup."""
    if "var" in e:
        i = e["var"]
        require(type(i) is int and 0 <= i < len(env) and env[i] is not None, "bad variable binding")
        return env[i], "(ev_var rfl)"
    if "lit" in e:
        n = e["lit"]["int"]
        require(type(n) is int and n >= 0, "not a natural literal")
        return str(n), "ev_lit"
    if "app" in e or "ref" in e:
        args = []
        while "app" in e:
            e, arg = e["app"]
            args.insert(0, nat_step(arg, env, calls))
        key, ts = e["ref"]
        require(not ts and key in calls, "unproved callee")
        i, src, arity = calls[key]
        require(len(args) == arity, "wrong callee arity")
        if not arity:
            return src, f"c{i}.ev"
        xs = " ".join(x for x, _ in args)
        proofs = " ".join(p for _, p in args)
        return f"({src} {xs})", f"(c{i}.app {xs} {proofs})"
    if "let" in e:
        first, rest = e["let"]
        x, hx = nat_step(first, env, calls)
        if "let" in rest and "if" in rest["let"][1]:
            second, branch = rest["let"]
            y, hy = nat_step(second, [x, *env], calls)
            op = branch["if"][2]["prim"][0]
            symbol = {"int.sub": "-", "int.div": "/", "int.mod": "%"}[op]
            return f"({x} {symbol} {y})", f"(ev_nat_{op[4:]} (x := {x}) (y := {y}) {hx} {hy})"
        v, hv = nat_step(rest, [x, *env], calls)
        return v, f"(ev_let (x := natValue {x}) {hx} {hv})"
    op, (a, b) = e["prim"]
    symbol = {"int.add": "+", "int.mul": "*"}[op]
    x, hx = nat_step(a, env, calls)
    y, hy = nat_step(b, env, calls)
    return f"({x} {symbol} {y})", f"(ev_nat_{op[4:]} (x := {x}) (y := {y}) {hx} {hy})"


def extraction_task(t, records, *, compiler_operands=False):
    import linked_obligations
    prefix = base.eval_prefix(t)
    keys = nat_dependencies(prefix + t["name"], prefix, records)
    ns = "Certificate_" + t["id"]
    lines = ["namespace " + ns, f'def extracted : List IngestDecl := extract_nat% _root_.{t["name"]}']
    checks, calls, conditions, instances, entries, steps = [], {}, [], [], [], []
    for i, key in enumerate(keys):
        decl = records[key]["defn"]
        body = decl["body"]
        arity = 0
        while "fn" in body:
            arity += 1
            body = body["fn"]["body"]
        require(arity <= 2, "call proof search supports at most two arguments")
        name = key[len(prefix):]
        src = "_root_." + name
        signature = dict(name=name, domain=["Nat"] * arity, result="Nat")
        params = ["x", "y"][:arity]
        if key == keys[-1]:
            require((["Nat"] if t["domain"] == "Nat" else t["domain"]) == signature["domain"]
                    and t["result"] == "Nat", "unexpected entry signature")
        xs = " ".join(params)
        binders = f"({xs} : Nat)" if arity else ""
        vs = ", ".join("natValue " + x for x in params)
        lines += [
            f"def key{i} : String := {string(key)}",
            f"def wire{i} : Json.J := {quote(records[key])}",
            f"def decl{i} : DefDecl := match Api.decObject wire{i} with | .ok (.defn d) => d | _ => default",
            f"theorem decoded{i} : Api.decObject wire{i} = .ok (.defn decl{i}) := rfl",
            f"theorem encoded{i} : Api.encObject (.defn decl{i}) = wire{i} := rfl",
            f"theorem signature{i} : {base.source_signature(signature)} := rfl",
            f"theorem source{i} {binders} : NatEvaluation.eval extracted {len(keys)} {string(name)} "
            f"[{', '.join(params)}] = some ({src} {xs}) := rfl"]
        checks += [f"decoded{i}", f"encoded{i}", f"signature{i}", f"source{i}"]
        conditions.append(f"(h{i} : P.def? key{i} = some decl{i})")
        instances.append(f"h{i}")
        entries.append((key, f"(key{i}, SemObject.defn decl{i})"))
        env = [v for x in reversed(params) for v in (x, None)]
        _, proof = nat_step(body, env, calls)
        if not arity:
            steps.append(f"  have c{i} : NullaryCall P key{i} (natValue {src}) := by\n"
                         f"    apply NullaryCall.of_body h{i}\n    unfold {src}\n    exact {proof}")
        else:
            kind = "UnaryCall" if arity == 1 else "BinaryCall"
            steps.append(f"  have c{i} : {kind} P key{i} {'natValue ' * (arity + 1)}{src} := by\n"
                         f"    refine {kind}.of_body h{i} rfl ?_\n    intro {xs}\n"
                         f"    unfold {src}\n    exact {proof}")
        calls[key] = i, src, arity
    hypotheses = " ".join(conditions)
    cfg = f"(callConfig key{i} [{vs}])"
    out = f"(natValue ({src} {xs}))"
    objects = ", ".join(v for _, v in sorted(entries))
    lines += [f"def objects : List (ObjId × SemObject) := [{objects}]",
              f"theorem lowered : translate {string(prefix[:-1])} extracted = .ok objects := rfl",
              f"def compilerUses : CallOccurrences.Compiler := compiler_uses% _root_.{t['name']}",
              f"def useRows := (CallOccurrences.inventory {string(prefix[:-1])} extracted compilerUses "
              "(Snapshot.ofList objects)).getD []",
              f"theorem orderedUses : Forall2 (CallOccurrences.Corresponds {string(prefix[:-1])} "
              "extracted compilerUses (Snapshot.ofList objects)) extracted useRows := by",
              f"  have ok : CallOccurrences.reconcile {string(prefix[:-1])} extracted compilerUses "
              "(Snapshot.ofList objects) useRows = true := rfl",
              "  exact (CallOccurrences.reconcile_sound (fun _ _ h => h) ok).2.2.2",
              linked_obligations.operand_evidence(prefix, keys, records,
                                                  compiler_root=t["name"] if compiler_operands else None),
              f"theorem agreement (P : Program) {hypotheses} {binders} :",
              f"    ∃ fuel, (Noema.run P fuel {cfg}).1 = .value {out} := by",
              *steps, f"  exact c{i}.run {xs}",
              f"""theorem stored {binders} :
    ∃ fuel, (Noema.run (Snapshot.ofList objects).toProgram fuel {cfg}).1 = .value {out} :=
  agreement _ {' '.join(['(by rfl)'] * len(keys))} {xs}

theorem linked :
    ∃ es, translate {string(prefix[:-1])} extracted = .ok es ∧
      ∀ {xs}, ∃ fuel, (Noema.run (Snapshot.ofList es).toProgram fuel {cfg}).1 = .value {out} :=
  ⟨objects, lowered, stored⟩

theorem bounded (P : Program) {hypotheses} {binders} (v : Value)
    (accepted : LeanElab.BoundedEval.run P {cfg} = some v) :
    v = {out} := by
  obtain ⟨_, hv⟩ := LeanElab.BoundedEval.run_sound accepted
  exact call_unique (agreement P {' '.join(instances)} {xs}) hv"""]
    checks += ["lowered", "orderedUses", "orderedArguments", "agreement", "stored", "linked", "bounded"]
    if compiler_operands:
        checks.append("compilerArguments")
    lines.extend("#print axioms " + name for name in checks)
    lines.append("end " + ns)
    return "\n".join(lines), [ns + "." + name for name in checks]


def container_type(ty):
    (kind, elem), = ty.items()
    require(kind in ("list", "option"), "unsupported container")
    return kind.capitalize(), elem


def containers(ty):
    """Names of generic type objects required by a field, including nested elements."""
    while type(ty) is dict and "record" not in ty:
        name, ty = container_type(ty)
        yield name


def container_layout(name, key, obj, ns):
    """Check both constructors, even when the retrieved program uses only the empty one."""
    if name == "List":
        empty, full = "List.nil", "List.cons"
        fields = ".tvar 0, .adt tid [.tvar 0]"
        pack = "def pack (enc : α → Value) := listValue tid enc"
        faithful = "listValue_injective tid h"
        typed = """by
  induction xs with
  | nil => exact .con (c := emptyCtor) h.root rfl .nil
  | cons x xs ih => exact .con (c := fullCtor) h.root rfl (.cons (he x) (.cons ih .nil))"""
    else:
        empty, full = "Option.none", "Option.some"
        fields = ".tvar 0"
        pack = """def pack (enc : α → Value) : Option α → Value
  | none => .con tid 0 []
  | some x => .con tid 1 [enc x]"""
        faithful = """by
  intro x y
  cases x <;> cases y <;> simp [pack, h.eq_iff]"""
        typed = """by
  cases xs with
  | none => exact .con (c := emptyCtor) h.root rfl .nil
  | some x => exact .con (c := fullCtor) h.root rfl (.cons (he x) .nil)"""
    lines = [f"""namespace {ns}
def tid : String := {string(key)}
def wire : Json.J := {quote(obj)}
def emptyCtor : CtorDecl := ⟨{string(empty)}, []⟩
def fullCtor : CtorDecl := ⟨{string(full)}, [{fields}]⟩
def layout : TypeDecl := ⟨1, [emptyCtor, fullCtor]⟩
structure Links (P : Program) : Prop where
  root : P.type? tid = some layout
theorem decoded : Api.decObject wire = .ok (.type layout) := rfl
theorem encoded : Api.encObject (.type layout) = wire := rfl
variable {{α : Type}}
{pack}
theorem faithful (enc : α → Value) (h : Function.Injective enc) :
    Function.Injective (pack enc) := {faithful}
theorem typed (P : Program) (h : Links P) (a : Ty) (enc : α → Value)
    (he : ∀ x, ValTy P (enc x) a) (xs : {name} α) :
    ValTy P (pack enc xs) (.adt tid [a]) := {typed}"""]
    return finish(ns, lines, ["decoded", "encoded", "faithful", "typed"])


def encoding(ty, layouts):
    if type(ty) is dict:
        if "record" not in ty:
            name, elem = container_type(ty)
            ns = layouts[name]
            a, enc = encoding(elem, layouts)
            return f"(.adt {ns}.tid [{a}])", f"({ns}.pack {enc})"
        ns = layouts[ty["record"]]
        return f"(.adt {ns}.tid [])", f"{ns}.pack"
    if ty == "Nat":
        return ".int", "natValue"
    lit = {"UInt8": "u8", "Int": "int", "Bool": "bool", "String": "str"}[ty]
    return "." + lit, f"(fun n : {ty} => Value.lit (.{lit} n))"


def child_layouts(domain, layouts):
    names = (name for f in domain["fields"] if type(f) is dict
             for name in ([f["record"]] if "record" in f else containers(f)))
    return dict.fromkeys(layouts[name] for name in names)


def field_evidence(ty, layouts):
    """Proofs of injectivity and value typing, composed at the actual element type."""
    if type(ty) is str:
        simp = " [natValue, Int.ofNat_inj]" if ty == "Nat" else ""
        return f"(by intro x y; simp{simp})", "(fun _ => .lit)"
    if "record" in ty:
        ns = layouts[ty["record"]]
        return f"{ns}.faithful", f"{ns}.typed P h.h{ns}"
    name, elem = container_type(ty)
    ns = layouts[name]
    a, enc = encoding(elem, layouts)
    inj, typed = field_evidence(elem, layouts)
    return f"({ns}.faithful {enc} {inj})", f"({ns}.typed P h.h{ns} {a} {enc} {typed})"


def record_layout(domain, key, obj, layouts):
    """Each child already has a checked encoding. Require its actual layout in the same program."""
    record, fields = domain["record"], domain["fields"]
    ns = layouts[record]
    children = child_layouts(domain, layouts)
    links = "".join(f"\n  h{child} : {child}.Links P" for child in children)
    simp = ["pack", "fields"]
    if "Nat" in fields:
        simp.extend(["natValue", "Int.ofNat_inj"])
    simp.extend(dict.fromkeys(field_evidence(f, layouts)[0] + ".eq_iff"
                              for f in fields if type(f) is dict))
    types = ", ".join(encoding(f, layouts)[0] for f in fields)
    enc = ", ".join(f"{encoding(f, layouts)[1]} x.{i+1}" for i, f in enumerate(fields))
    args = " ".join(f"(a{i} : {base.source_type(f)})" for i, f in enumerate(fields))
    xs = " ".join(f"a{i}" for i in range(len(fields)))
    projections = " ".join(f"x.{i+1}" for i in range(len(fields)))
    values = ", ".join(f"{encoding(f, layouts)[1]} a{i}" for i, f in enumerate(fields))
    typed = ".nil"
    for i, field in reversed(list(enumerate(fields))):
        proof = ".lit"
        if type(field) is dict:
            proof = f"({field_evidence(field, layouts)[1]} x.{i+1})"
        typed = f"(.cons {proof} {typed})"
    src = base.source_type(domain)
    constructor = base.constructor(domain)
    sig = " → ".join([*map(base.source_type, fields), src])
    scheme, actual = "types", "[]"
    layout = "def layout : TypeDecl := ⟨0, [⟨ctor, types⟩]⟩"
    checks = []
    if "args" in domain:
        scheme, actual = "scheme", "targs"
        params = ", ".join(encoding(a, layouts)[0] for a in domain["args"])
        layout = f"""def targs : List Ty := [{params}]
def layout : TypeDecl := match Api.decObject wire with | .ok (.type l) => l | _ => default
def scheme : List Ty := (layout.ctors.headD default).fields
theorem genericLayout : layout = ⟨targs.length, [⟨ctor, scheme⟩]⟩ := rfl
theorem substitution : Ty.substList targs scheme = types := rfl"""
        checks.extend(["genericLayout", "substitution"])
    lines = [f"""namespace {ns}
def tid : String := {string(key)}
def ctor : String := {string(record + ".mk")}
def types : List Ty := [{types}]
def wire : Json.J := {quote(obj)}
{layout}
structure Links (P : Program) : Prop where
  root : P.type? tid = some layout{links}
theorem decoded : Api.decObject wire = .ok (.type layout) := rfl
theorem encoded : Api.encObject (.type layout) = wire := rfl
theorem signature : (fun {{α : Type}} (_ : α) => α) ({constructor}) = ({sig}) := rfl
def fields (x : {src}) : List Value := [{enc}]
def pack (x : {src}) : Value := .con tid 0 (fields x)
theorem constructorOrder {args} :
    pack ({constructor} {xs}) = .con tid 0 [{values}] := rfl
theorem faithful : Function.Injective pack := by
  intro x y
  cases x
  cases y
  simp [{", ".join(simp)}]
theorem wellTyped (P : Program) ({"h" if children else "_h"} : Links P) (x : {src}) :
    Forall2 (ValTy P) (fields x) types :=
  {typed}
theorem typed (P : Program) (h : Links P) (x : {src}) : ValTy P (pack x) (.adt tid {actual}) := by
  have hx : pack x = .con tid 0 (fields x) := constructorOrder {projections}
  rw [hx]
  exact .con (c := ⟨ctor, {scheme}⟩) h.root rfl (wellTyped P h x)"""]
    return finish(ns, lines, checks + ["decoded", "encoded", "signature", "constructorOrder", "faithful",
                              "wellTyped", "typed"])


def finish(ns, lines, checks):
    lines.extend("#print axioms " + name for name in checks)
    lines.append("end " + ns)
    return "\n".join(lines), [ns + "." + name for name in checks]


def record_program(t, records, layouts, closure, extraction, lowering="rfl", dependencies=()):
    """Relate the complete extracted declaration and its layouts to the stored snapshot."""
    ns = "Certificate_" + t["id"]
    prefix = base.eval_prefix(t)
    key = prefix + base.entry_name(t)
    obj = records[key]
    record = record_domain(t)["record"]
    entries = [(prefix + r, f"({n}.tid, .type {n}.layout)") for r, n in layouts.items()]
    entries.append((key, "(key, .defn decl)"))
    entries.extend((oid, f"(key{i}, .defn decl{i})") for i, oid in enumerate(dependencies))
    entries.sort()
    objects = ", ".join(v for _, v in entries)
    # Prove each lookup once via the sorted listing. Reducing the dependency
    # index of Snapshot.ofList separately for every field is expensive.
    links = []
    for name, layout in layouts.items():
        if name in ("List", "Option"):
            links.append(f"  have l{layout} : {layout}.Links actual := ⟨typeAt _ _ rfl⟩")
    for ty in closure:
        layout = layouts[ty["record"]]
        children = "".join(", l" + child for child in child_layouts(ty, layouts))
        links.append(f"  have l{layout} : {layout}.Links actual := ⟨typeAt _ _ rfl{children}⟩")
    lookups = "\n".join(links)
    lines = [f"""namespace {ns}
open {layouts[record]}
def key : String := {string(key)}
def defWire : Json.J := {quote(obj)}
def decl : DefDecl := match Api.decObject defWire with | .ok (.defn d) => d | _ => default
theorem defDecoded : Api.decObject defWire = .ok (.defn decl) := rfl
theorem defEncoded : Api.encObject (.defn decl) = defWire := rfl
theorem sourceType : {base.source_signature(t)} := rfl
{extraction}
def objects : List (ObjId × SemObject) := [{objects}]
theorem lowered : translate {string(prefix[:-1])} extracted = .ok objects := {lowering}
def actual := (Snapshot.ofList objects).toProgram
theorem listing : (Snapshot.ofList objects).entries = objects :=
  Snapshot.ofList_entries ((Snapshot.chainB_iff objects.tail {string(entries[0][0])}).mp rfl)
theorem defAt (k : DefId) (d : DefDecl) (h : objects.lookup k = some (.defn d)) :
    actual.def? k = some d := by
  simp only [actual, Snapshot.toProgram, Snapshot.get?_eq_lookup, listing, h]
theorem lookup : Links actual ∧ actual.def? key = some decl := by
  have typeAt (k : TypeId) (d : TypeDecl) (h : objects.lookup k = some (.type d)) :
      actual.type? k = some d := by
    simp only [actual, Snapshot.toProgram, Snapshot.get?_eq_lookup, listing, h]
{lookups}
  exact ⟨l{layouts[record]}, defAt _ _ rfl⟩"""]
    return ns, lines, ["defDecoded", "defEncoded", "sourceType", "lowered", "listing", "defAt", "lookup"]


def field_task(t, records, layouts, closure):
    prefix = base.eval_prefix(t)
    record, fields = t["domain"]["record"], t["domain"]["fields"]
    fn = records[prefix + t["name"]]["defn"]["body"]["fn"]
    scrutinee, (arm,) = fn["body"]["case"]
    require(scrutinee == {"var": 0} and set(arm) == {"var"} and type(arm["var"]) is int and
            0 <= arm["var"] < len(fields), "invalid record field binding")
    i = len(fields) - 1 - arm["var"]
    require(fields[i] == t["result"], "wrong field carrier")
    result, out = encoding(t["result"], layouts)
    src, typ = "_root_." + t["name"], "_root_." + record
    extraction = f"""theorem position : (record_fields% {typ}.mk)[{i}]? = some {string(t["name"])} := rfl
def extracted : List IngestDecl := extract_field% {src}"""
    if base.type_arguments(t):
        extraction = f"""def generic : List String × List IngestDecl := param_field% {src}
theorem position : generic.1[{i}]? = some {string(t["name"])} := rfl
def extracted : List IngestDecl := generic.2"""
    cfg = "(callConfig key [pack x])"
    ns, lines, checks = record_program(t, records, layouts, closure, extraction)
    checks += ["position", "values", "storedValues", "checked", "nested", "stored", "linked", "bounded"]
    if base.type_arguments(t):
        lines.append(instance_proof(t, i, result, out, prefix))
        return finish(ns, lines, checks + ["instanceType", "selected", "execution"])
    lines.append(f"""theorem values (P : Program) (ht : Links P) (x : {typ}) :
    ValTy P (pack x) (.adt tid []) ∧ ValTy P ({out} ({src} x)) {result} :=
  field_typed (i := {i}) (types := types) (ctor := ctor) ht.root rfl rfl (wellTyped P ht x) rfl
theorem storedValues (x : {typ}) :
    ValTy actual (pack x) (.adt tid []) ∧ ValTy actual ({out} ({src} x)) {result} :=
  values actual lookup.1 x
theorem checked (P : Program) (ht : Links P) (hd : P.def? key = some decl) :
    HasType P [] [] decl.body decl.ty ∧ UnaryCall P key pack {out} {src} :=
  field_checked (i := {i}) (types := types) (ctor := ctor) (result := {result})
    fields {out} {src} ht.root hd rfl (fun _ => rfl) (fun _ => rfl)
theorem nested (P : Program) (ht : Links P) (hd : P.def? key = some decl)
    (env : List Value) (arg : Expr) (x : {typ}) (h : Ev P env arg (pack x)) :
    Ev P env (.app (.ref key []) arg) ({out} ({src} x)) :=
  (checked P ht hd).2.app x h
theorem stored (x : {typ}) :
    ∃ fuel, (Noema.run (Snapshot.ofList objects).toProgram fuel {cfg}).1 =
      .value ({out} ({src} x)) :=
  (checked actual lookup.1 lookup.2).2.run x
theorem linked :
    ∃ es, translate {string(prefix[:-1])} extracted = .ok es ∧
      ∀ x : {typ}, ∃ fuel, (Noema.run (Snapshot.ofList es).toProgram fuel {cfg}).1 =
        .value ({out} ({src} x)) :=
  ⟨objects, lowered, stored⟩
theorem bounded (P : Program) (ht : Links P) (hd : P.def? key = some decl)
    (x : {typ}) (v : Value) (accepted : LeanElab.BoundedEval.run P {cfg} = some v) :
    v = {out} ({src} x) := by
  obtain ⟨_, hv⟩ := LeanElab.BoundedEval.run_sound accepted
  exact call_unique ((checked P ht hd).2.run x) hv""")
    return finish(ns, lines, checks)


def instance_proof(t, i, result, out, prefix):
    """Keep the polymorphic declaration in the snapshot. Instantiate at the reference."""
    typ, src = base.source_type(t["domain"]), base.source_function(t)
    y = f"({out} ({src} x))"
    return f"""theorem instanceType :
    decl.params = targs.length ∧ decl.ty.subst targs = .arrow (.adt tid targs) [] {result} ∧
      decl.body.substTy targs = .fn (.adt tid targs) [] {result}
        (.case (.var 0) [.var (types.length - 1 - {i})]) := ⟨rfl, rfl, rfl⟩
theorem selected (x : {typ}) : (fields x)[{i}]? = some {y} := rfl
theorem values (P : Program) (ht : Links P) (x : {typ}) :
    ValTy P (pack x) (.adt tid targs) ∧ ValTy P {y} {result} :=
  ⟨typed P ht x, .lit⟩
theorem storedValues (x : {typ}) :
    ValTy actual (pack x) (.adt tid targs) ∧ ValTy actual {y} {result} :=
  values actual lookup.1 x
theorem checked (P : Program) (ht : Links P) (hd : P.def? key = some decl) :
    HasType P [] [] decl.body decl.ty ∧
    HasType P [] [] (.ref key targs) (.arrow (.adt tid targs) [] {result}) := by
  refine ⟨?_, ?_⟩
  · exact .fn (.case (t := tid) (targs := (List.range decl.params).map Ty.tvar)
      (.var rfl) ht.root (.cons (.var rfl) .nil))
  · rw [← instanceType.2.1]
    exact .ref hd instanceType.1.symm
theorem nested (P : Program) (hd : P.def? key = some decl)
    (env : List Value) (arg : Expr) (x : {typ}) (h : Ev P env arg (pack x)) :
    Ev P env (.app (.ref key targs) arg) {y} := by
  let body : Expr := .case (.var 0) [.var (types.length - 1 - {i})]
  have href : Ev P env (.ref key targs) (.clo [] body) := by
    refine .next (c' := .eval (decl.body.substTy targs) [] []) (by simp [step, hd]) ?_
    rw [instanceType.2.2]
    exact ev_fn
  exact ev_app href h (apv_clo (ev_field (t := tid) (n := types.length)
    (ev_var rfl) rfl (selected x)))
def call (x : {typ}) : Config :=
  .eval (.ref key targs) [] [.appArg [pack x] (.var 0)]
theorem execution (P : Program) (hd : P.def? key = some decl) (x : {typ}) :
    ∃ fuel, (Noema.run P fuel (call x)).1 = .value {y} := by
  have h := nested P hd [pack x] (.var 0) x (ev_var rfl)
  unfold Ev at h
  rw [halts_iff_step] at h
  change Halts P (.eval (.ref key targs) [pack x] [.appArg [pack x] (.var 0)]) _ at h
  apply (halts_iff_run P _ (.value {y})).mp
  rw [halts_iff_step] at h ⊢
  exact h
theorem stored (x : {typ}) :
    ∃ fuel, (Noema.run (Snapshot.ofList objects).toProgram fuel (call x)).1 = .value {y} :=
  execution actual lookup.2 x
theorem linked :
    ∃ es, translate {string(prefix[:-1])} extracted = .ok es ∧
      ∀ x : {typ}, ∃ fuel, (Noema.run (Snapshot.ofList es).toProgram fuel (call x)).1 =
        .value {y} :=
  ⟨objects, lowered, stored⟩
theorem bounded (P : Program) (hd : P.def? key = some decl)
    (x : {typ}) (v : Value) (accepted : LeanElab.BoundedEval.run P (call x) = some v) :
    v = {y} := by
  obtain ⟨fuel, hv⟩ := LeanElab.BoundedEval.run_sound accepted
  exact Res.value.inj ((halts_of_run P fuel _ (.value v) hv).unique
    ((halts_iff_run P _ (.value {y})).mpr (execution P hd x)))"""


def closed_dependencies(prefix, fields, args, records):
    """Each referenced scalar needs one definition and one unambiguous source carrier."""
    deps = {}
    for ty, arg in zip(fields, args):
        if type(ty) is dict:
            name, _ = container_type(ty)
            require(set(arg) == {"con"} and arg["con"]["type"] == prefix + name
                    and arg["con"]["ctor"] == 0 and arg["con"]["args"] == [],
                    "expected an empty List or Option constructor")
            continue
        if set(arg) == {"lit"}:
            continue
        require(set(arg) == {"ref"} and type(arg["ref"]) is list and len(arg["ref"]) == 2
                and arg["ref"][1] == [], "expected a literal or a closed scalar reference")
        key = arg["ref"][0]
        require(type(key) is str and key.startswith(prefix) and key in records and
                re.fullmatch(r"[A-Za-z][A-Za-z0-9_']*(\.[A-Za-z][A-Za-z0-9_']*)*", key[len(prefix):]),
                "missing or foreign scalar dependency")
        decl = records[key]["defn"]
        require(decl["params"] == 0 and decl["ty"] == base.SCALARS[ty] and
                set(decl["body"]) == {"lit"}, "expected a monomorphic scalar literal")
        _, prior = deps.setdefault(key, (len(deps), ty))
        require(prior == ty, "conflicting source types for scalar dependency")
    return deps


def closed_task(t, records, layouts, closure):
    """Recheck a closed constructor, its container layouts and referenced literals."""
    require(len(closure) == 1 and "args" not in t["result"], "expected one monomorphic closed record")
    prefix = base.eval_prefix(t)
    body = records[prefix + t["name"]]["defn"]["body"]
    fields = t["result"]["fields"]
    require(set(body) == {"con"} and len(body["con"]["args"]) == len(fields), "expected constructor fields")
    args = body["con"]["args"]
    deps = closed_dependencies(prefix, fields, args, records)
    typed = evaluated = ".nil"
    for ty, arg in reversed(list(zip(fields, args))):
        ht, ev = ".lit", "ev_lit"
        if type(ty) is dict:
            name, _ = container_type(ty)
            child = layouts[name]
            ht = f"(.con (c := {child}.emptyCtor) ht.h{child}.root rfl rfl .nil)"
            ev = "ev_con0"
        elif "ref" in arg:
            i, _ = deps[arg["ref"][0]]
            ht = f"(.ref (dd := decl{i}) h{i} rfl)"
            ev = f"(scalar{i} P h{i}).2.ev"
        typed = f"(.cons {ht} {typed})"
        evaluated = f"(.cons {ev} {evaluated})"
    extraction = f'def extracted : List IngestDecl := extract_record% _root_.{t["name"]}'
    for key, (i, ty) in deps.items():
        name = key[len(prefix):]
        sig = base.source_signature(dict(name=name, domain=[], result=ty))
        _, encode = encoding(ty, layouts)
        extraction += f"""
def key{i} : String := {string(key)}
def wire{i} : Json.J := {quote(records[key])}
def decl{i} : DefDecl := match Api.decObject wire{i} with | .ok (.defn d) => d | _ => default
theorem decoded{i} : Api.decObject wire{i} = .ok (.defn decl{i}) := rfl
theorem encoded{i} : Api.encObject (.defn decl{i}) = wire{i} := rfl
theorem signature{i} : {sig} := rfl
theorem lowered{i} : translate {string(prefix[:-1])} (extract_record% _root_.{name}) =
    .ok [(key{i}, .defn decl{i})] := rfl
theorem scalar{i} (P : Program) (h : P.def? key{i} = some decl{i}) :
    HasType P [] [] decl{i}.body decl{i}.ty ∧
    NullaryCall P key{i} ({encode} (@_root_.{name})) :=
  ⟨.lit, NullaryCall.of_body h ev_lit⟩"""
    ns, lines, checks = record_program(t, records, layouts, closure, extraction, dependencies=deps)
    hypotheses = actual = supplied = ""
    for i in range(len(deps)):
        lines.append(f"theorem lookup{i} : actual.def? key{i} = some decl{i} := defAt _ _ rfl")
        checks.extend(f"{name}{i}" for name in ("decoded", "encoded", "signature", "lowered", "scalar", "lookup"))
        hypotheses += f" (h{i} : P.def? key{i} = some decl{i})"
        actual += f" lookup{i}"
        supplied += f" h{i}"
    y = f"(pack ({base.source_function(t)}))"
    lines.append(f"""theorem storedValue : ValTy actual {y} (.adt tid []) := typed actual lookup.1 _
theorem checked (P : Program) (ht : Links P) (hd : P.def? key = some decl){hypotheses} :
    HasType P [] [] decl.body decl.ty ∧ HasType P [] [] (.ref key []) (.adt tid []) :=
  ⟨.con (c := ⟨ctor, types⟩) ht.root rfl rfl {typed}, .ref (dd := decl) hd rfl⟩
theorem nested (P : Program) (hd : P.def? key = some decl){hypotheses} (env : List Value) :
    Ev P env (.ref key []) {y} :=
  ev_ref hd (ev_con {evaluated})
theorem stored :
    ∃ fuel, (Noema.run actual fuel (callConfig key [])).1 = .value {y} :=
  (halts_iff_run _ _ _).mp (nested actual lookup.2{actual} [])
theorem linked :
    ∃ es, translate {string(prefix[:-1])} extracted = .ok es ∧
      ∃ fuel, (Noema.run (Snapshot.ofList es).toProgram fuel (callConfig key [])).1 = .value {y} :=
  ⟨objects, lowered, stored⟩
theorem bounded (P : Program) (hd : P.def? key = some decl){hypotheses} (v : Value)
    (accepted : LeanElab.BoundedEval.run P (callConfig key []) = some v) :
    v = {y} := by
  obtain ⟨fuel, hv⟩ := LeanElab.BoundedEval.run_sound accepted
  exact Res.value.inj ((halts_of_run P fuel _ (.value v) hv).unique (nested P hd{supplied} []))""")
    return finish(ns, lines, checks + ["storedValue", "checked", "nested", "stored", "linked", "bounded"])


def equality_task(t, records, layouts, closure):
    """Check both case binders, every short-circuit guard and the final comparison."""
    domain = record_domain(t)
    fields = domain["fields"]
    src, typ = base.source_function(t), base.source_type(domain)
    if "observation" in t:
        name = domain["record"]
        args = ", ".join(map(string, fields))
        extraction = f"""theorem dictionaryType :
    (fun {{α : Type}} (_ : α) => α) (@_root_.{t['name']}) = DecidableEq {typ} := rfl
theorem decisionMethod : (@_root_.{t['name']}) = (@_root_.{t['name']}.decEq) := rfl
def candidate := LeanElab.Decision.declarations {string(base.entry_name(t))}
    {string(name)} {string(name + '.mk')} [{args}]
def extracted : List IngestDecl := candidate.getD []
theorem generated : candidate = some extracted := rfl
def decision : {typ} → {typ} → Bool := {src}"""
        src = "decision"
    else:
        extraction = f'def extracted : List IngestDecl := extract_record% _root_.{t["name"]}'
    lowering = "rfl"
    if "UInt8" in fields:
        # The fixed-width dispatcher uses well-founded String.splitOn.
        # Prove the closed split by its equations, leaving both operands symbolic.
        extraction += """
theorem byteEqPrim (xs : List NExpr) : trPrim "UInt8.eq" xs = trUIntPrim .u8 "eq" xs := by
  have split : uintSplit "UInt8.eq" = some (.u8, "eq") := by cbv
  have branch (fallback : Except String NExpr) :
      (match uintSplit "UInt8.eq" with
       | some (w, op) => trUIntPrim w op xs
       | none => fallback) = trUIntPrim .u8 "eq" xs := by rw [split]
  exact branch _"""
        lowering = """by
  simp only [translate, extracted, List.map_cons, List.map_nil, IngestDecl.toObject,
    IngestTerm.tr, IngestTerm.trAlts, IngestTerm.trList, byteEqPrim]
  rfl"""
    ns, lines, checks = record_program(t, records, layouts, closure, extraction, lowering)
    if "UInt8" in fields:
        checks.append("byteEqPrim")
    ops = {"String": ".strEq", "Nat": ".intEq", "Int": ".intEq",
           "Bool": ".boolEq", "UInt8": "(.iCmp .eq .u8)"}
    require(all(f in ops for f in fields), "unsupported record equality carrier")
    for ty in dict.fromkeys(fields):
        _, encode = encoding(ty, layouts)
        conversion = ""
        if ty != "Bool":
            lhs, rhs, simp = "x", "y", ""
            if ty == "Nat":
                lhs, rhs, simp = "Int.ofNat x", "Int.ofNat y", " [Int.ofNat_inj]"
            if ty == "UInt8":
                lhs, rhs = "Int.ofNat x.toNat", "Int.ofNat y.toNat"
                simp = " [Int.ofNat_inj, UInt8.toNat_inj]"
            conversion = f"""  rw [show (x == y) = decide ({lhs} = {rhs}) by apply Bool.eq_iff_iff.mpr; simp{simp}]
"""
        lines.append(f"""theorem compare{ty} {{P : Program}} {{env : List Value}} {{a b : Expr}} (x y : {ty})
    (ha : Ev P env a ({encode} x)) (hb : Ev P env b ({encode} y)) :
    Ev P env (.prim {ops[ty]} [a, b]) (.lit (.bool (x == y))) := by
{conversion}  exact ev_prim2 ha hb rfl""")
        checks.append("compare" + ty)
    lines.append("""theorem shortCircuit {P : Program} {env : List Value} {a b : Expr} {x y : Bool}
    (ha : Ev P env a (.lit (.bool x))) (hb : Ev P env b (.lit (.bool y))) :
    Ev P env (.ite a b (.lit (.bool false))) (.lit (.bool (x && y))) := by
  refine ev_ite ha ?_
  cases x
  · exact ev_lit
  · exact hb
theorem destructure {P : Program} {env : List Value} {s arm : Expr} {fs : List Value} {v : Value}
    (hs : Ev P env s (.con tid 0 fs)) (h : Ev P (fs.reverse ++ env) arm v) :
    Ev P env (.case s [arm]) v :=
  ev_case hs rfl h""")
    # Each case prepends a reversed constructor vector. The right-hand
    # argument therefore occupies indices 0 .. n-1 and the left n .. 2n-1.
    n = len(fields)
    body = source = typing = execution = None
    for i, ty in reversed(list(enumerate(fields, 1))):
        test = f"(.prim {ops[ty]} [.var {2*n-i}, .var {n-i}])"
        pair = f"(x.{i} == y.{i})"
        typed = f"(.prim (p := {ops[ty]}) (.cons (.var rfl) (.cons (.var rfl) .nil)))"
        step = f"(compare{ty} x.{i} y.{i} (ev_var rfl) (ev_var rfl))"
        if body is None:
            body, source, typing, execution = test, pair, typed, step
        else:
            body = f"(.ite {test} {body} (.lit (.bool false)))"
            source = f"({pair} && {source})"
            typing = f"(.ite {typed} {typing} .lit)"
            execution = f"(shortCircuit {step} {execution})"
    for var in [n, 2]:
        body = f"(.case (.var {var}) [{body}])"
        typing = f"(.case (t := tid) (targs := []) (.var rfl) ht.root (.cons {typing} .nil))"
    value = f"(.lit (.bool ({src} x y)))"
    cfg = "(callConfig key [pack x, pack y])"
    computation = "  cases x\n  cases y\n  rfl"
    if "observation" in t:
        checks.extend(["dictionaryType", "decisionMethod", "generated"])
        computation = """  unfold decision
  apply Bool.eq_iff_iff.mpr
  rw [decide_eq_true_eq]
  cases x
  cases y
  simp"""
    lines.append(f"""def body : Expr := {body}
theorem shape : decl = ⟨0, .arrow (.adt tid []) [] (.arrow (.adt tid []) [] .bool),
    .fn (.adt tid []) [] (.arrow (.adt tid []) [] .bool) (.fn (.adt tid []) [] .bool body)⟩ := rfl
theorem equation (x y : {typ}) : {src} x y = {source} := by
{computation}
theorem correct (x y : {typ}) : {src} x y = true ↔ x = y := by
  cases x
  cases y
  simp [equation]
theorem values (P : Program) (ht : Links P) (x y : {typ}) :
    ValTy P (pack x) (.adt tid []) ∧ ValTy P (pack y) (.adt tid []) ∧ ValTy P {value} .bool :=
  ⟨typed P ht x, typed P ht y, .lit⟩
theorem storedValues (x y : {typ}) :
    ValTy actual (pack x) (.adt tid []) ∧ ValTy actual (pack y) (.adt tid []) ∧
      ValTy actual {value} .bool :=
  values actual lookup.1 x y
theorem checked (P : Program) (ht : Links P) (hd : P.def? key = some decl) :
    HasType P [] [] decl.body decl.ty ∧
    BinaryCall P key pack pack (fun b => .lit (.bool b)) ({src}) := by
  constructor
  · rw [shape]
    exact .fn (.fn {typing})
  · refine BinaryCall.of_body (a := .adt tid []) (b := .adt tid []) (c := .bool)
      (body := body) hd rfl ?_
    intro x y
    rw [equation]
    exact destructure (fs := fields x) (ev_var rfl)
      (destructure (fs := fields y) (ev_var rfl) {execution})
theorem nested (P : Program) (ht : Links P) (hd : P.def? key = some decl)
    (env : List Value) (a b : Expr) (x y : {typ})
    (ha : Ev P env a (pack x)) (hb : Ev P env b (pack y)) :
    Ev P env (.app (.app (.ref key []) a) b) {value} :=
  (checked P ht hd).2.app x y ha hb
theorem stored (x y : {typ}) :
    ∃ fuel, (Noema.run (Snapshot.ofList objects).toProgram fuel {cfg}).1 = .value {value} :=
  (checked actual lookup.1 lookup.2).2.run x y
theorem linked :
    ∃ es, translate {string(base.eval_prefix(t)[:-1])} extracted = .ok es ∧
      ∀ x y : {typ}, ∃ fuel, (Noema.run (Snapshot.ofList es).toProgram fuel {cfg}).1 = .value {value} :=
  ⟨objects, lowered, stored⟩
theorem bounded (P : Program) (ht : Links P) (hd : P.def? key = some decl)
    (x y : {typ}) (v : Value) (accepted : LeanElab.BoundedEval.run P {cfg} = some v) :
    v = {value} := by
  obtain ⟨_, hv⟩ := LeanElab.BoundedEval.run_sound accepted
  exact call_unique ((checked P ht hd).2.run x y) hv""")
    if "dictionary" in t:
        observed = f"@BEq.beq {typ} (@_root_.{t['dictionary']})"
        lines.append(f"""theorem dictionaryProjection : {base.projection_equation(t)} := rfl
theorem dictionaryStored (x y : {typ}) :
    ∃ fuel, (Noema.run (Snapshot.ofList objects).toProgram fuel {cfg}).1 =
      .value (.lit (.bool ({observed} x y))) := by
  rw [dictionaryProjection]
  exact stored x y
theorem dictionaryCorrect (x y : {typ}) : {observed} x y = true ↔ x = y := by
  rw [dictionaryProjection]
  exact correct x y""")
        checks.extend(["dictionaryProjection", "dictionaryStored", "dictionaryCorrect"])
    return finish(ns, lines, checks + ["shortCircuit", "destructure", "shape", "equation", "correct",
                                      "values", "storedValues", "checked", "nested", "stored", "linked", "bounded"])


def has_records(batch):
    return any(record_domain(t) is not None for t in batch["tasks"])


def render_linked(batch, records, canonical, *, compiler_operands=False, unary_nat_head=False, signed_nat=False):
    """Trusted command renderer. The external producer supplies data only.

    No proof source, command, identifier list or tactic text from the producer
    is accepted. The search templates use only fixed rules, checked symbols
    and bounded integer literals. The independently reconstructed targets
    still have to typecheck even if a suggested proof is wrong.
    """
    import linked_obligations
    linked_batch(batch, True)
    prologue, replay, required = linked_obligations.emit(
        batch, records, canonical, compiler_operands=compiler_operands, unary_nat_head=unary_nat_head,
        signed_nat=signed_nat)
    require(required and replay and prologue, "missing independent replay")
    modules = {t["module"] for t in batch["tasks"]} | {
        "LeanElab.Application", "LeanElab.BoundedEval", "LeanElab.ExtractClosure", "LeanElab.ExtractNat",
        "Noema.Api.Codec", "Noema.Graph.Canon", "Noema.Ingest.CallComposition",
        "Noema.Ingest.CallOccurrences", "Noema.Ingest.CallArguments", "LeanElab.CallOccurrences",
        "Noema.Ingest.Application", "Noema.Ingest.LiveBytes", "Noema.Ingest.LiveLink", "Noema.Ingest.MapSemantics",
        "Noema.Ingest.NatEvaluation", "Noema.Ingest.PrimitiveSemantics",
        "Noema.Ingest.RecursiveCalls", "Noema.Ingest.ScalarCoverage", "Noema.Ingest.Translation"}
    if compiler_operands:
        modules.add("LeanElab.CallOperands")
    if signed_nat:
        modules.add("Noema.Ingest.SignedApplication")
    if unary_nat_head or any(t["domain"] == ["Nat", "Nat"] for t in batch["tasks"]):
        modules.add("Noema.Ingest.ApplicationTransport")
    lines = ["import " + m for m in sorted(modules)]
    lines += ["open Noema Noema.Ingest Noema.Parallel", "set_option autoImplicit false", "set_option Elab.async false",
              "set_option maxRecDepth 4000", "set_option maxHeartbeats 2000000", prologue]
    names = []
    for t in batch["tasks"]:
        source, audits = proof_task(t, records, linked=True, canonical=canonical)
        lines.append(source)
        names.extend(audits)
    lines.append(replay)
    return ("\n".join(lines) + "\n").encode(), names + required


def require_operand_scope(batch, extraction):
    require(extraction and batch["tasks"] and
            all(t["domain"] in ("Nat", ["Nat"], ["Nat", "Nat"]) and t["result"] == "Nat"
                for t in batch["tasks"]), "compiler operands require natural arithmetic extraction")


def generate(batch, records, extraction=False, canonical=None, *, compiler_operands=False, unary_nat_head=False):
    if unary_nat_head:
        require(extraction and canonical is not None, "unary Nat head requires pinned extraction")
    if compiler_operands:
        require_operand_scope(batch, extraction)
    if canonical is not None:
        require(extraction, "expected linked extraction")
        return render_linked(batch, records, canonical, compiler_operands=compiler_operands,
                             unary_nat_head=unary_nat_head)
    extra = {"Noema.Ingest.CallComposition", "Noema.Ingest.NatEvaluation",
             "Noema.Ingest.CallOccurrences", "Noema.Ingest.CallArguments", "LeanElab.CallOccurrences",
             "LeanElab.ExtractNat"} if extraction else set()
    if compiler_operands:
        extra.add("LeanElab.CallOperands")
    if extraction and any(map(linked_task, batch["tasks"])):
        extra.update({"Noema.Ingest.LiveLink", "Noema.Ingest.RecursiveCalls",
                      "LeanElab.ExtractClosure", "Noema.Graph.Canon", "Noema.Ingest.LiveBytes",
                      "Noema.Ingest.ScalarCoverage"})
    if any("observation" in t for t in batch["tasks"]):
        extra.add("LeanElab.DecisionIR")
    if has_records(batch):
        require(extraction, "record proofs require --extraction")
        extra.update({"Noema.Ingest.FieldSemantics", "LeanElab.ExtractField"})
    modules = sorted({t["module"] for t in batch["tasks"]} | extra | {
        "Noema.Api.Codec", "Noema.Ingest.Translation", "Noema.Ingest.MapSemantics",
        "Noema.Ingest.PrimitiveSemantics", "LeanElab.BoundedEval"})
    lines = ["import " + m for m in modules]
    lines += ["open Noema Noema.Ingest Noema.Parallel", "set_option autoImplicit false",
              "set_option maxRecDepth 4000", "set_option maxHeartbeats 2000000"]
    names = []
    if compiler_operands:
        lines.append("#print axioms LeanElab.CallOperands.linked")
        names.append("LeanElab.CallOperands.linked")
    shared = {}
    for t in batch["tasks"]:
        domain = record_domain(t)
        if domain is not None:
            layouts = {}
            closure = base.record_types(domain)
            generic = dict.fromkeys(n for ty in closure for f in ty["fields"] for n in containers(f))
            if generic:
                require(t["domain"] == [] and len(closure) == 1, "containers need one closed record")
            # A single generic declaration serves every element type at this prefix.
            for ty in [*generic, *closure]:
                name = ty if type(ty) is str else ty["record"]
                key = base.eval_prefix(t) + name
                instance = (key, () if type(ty) is str else tuple(ty.get("args", [])))
                if instance not in shared:
                    layouts[name] = "Layout_" + str(len(shared))
                    if type(ty) is str:
                        source, expected = container_layout(name, key, records[key], layouts[name])
                    else:
                        source, expected = record_layout(ty, key, records[key], layouts)
                    shared[instance] = layouts[name], ty
                    lines.append(source)
                    names.extend(expected)
                ns, domain = shared[instance]
                require(domain == ty, "conflicting record layouts")
                layouts[name] = ns
            if t["domain"] == []:
                source, expected = closed_task(t, records, layouts, closure)
            elif type(t["domain"]) is list:
                source, expected = equality_task(t, records, layouts, closure)
            else:
                source, expected = field_task(t, records, layouts, closure)
        elif extraction and linked_task(t):
            source, expected = proof_task(t, records, linked=True, canonical=canonical)
        elif extraction:
            source, expected = extraction_task(t, records, compiler_operands=compiler_operands)
        else:
            source, expected = proof_task(t, records)
        lines.append(source)
        names.extend(expected)
    return ("\n".join(lines) + "\n").encode(), names


# The proof library is the verifier. Compile it against a fresh build of the
# pinned sources. Never copy an olean, a catalog, or a generated proof from
# the candidate into the verifier.
RULES = (
    "Noema/Ingest/CallSemantics.lean",
    "Noema/Ingest/ConstructorSemantics.lean",
    "Noema/Ingest/PrimitiveSemantics.lean",
    "Noema/Ingest/Translation.lean",
    "Noema/Ingest/MapSemantics.lean",
    "plugins/lean/LeanElab/BoundedEval.lean",
)


def audit(rows, names):
    require(names and len(rows) == len(names) and len(set(names)) == len(names), "incomplete axiom report")
    used = set()
    for name, row in zip(names, rows):
        if row == f"'{name}' does not depend on any axioms":
            continue
        m = re.fullmatch(re.escape(f"'{name}' depends on axioms: ") + r"\[([a-zA-Z0-9., ]+)\]", row)
        require(m, "unexpected axiom report: " + row[:200])
        used.update(m[1].split(", "))
    require(used <= {"propext", "Classical.choice", "Quot.sound"}, "unexpected proof assumptions")
    return sorted(used)


def check_import(root, path, out, expected):
    # Never replace a module already used by the reviewed source or one of
    # its imports with a different implementation from the verifier checkout.
    if out.exists():
        original = root / path
        require(original.is_file() and original.resolve() == original
                and digest(original.read_bytes()) == expected, "verifier would shadow a pinned import")
        base.check_origin(out, original)


def render_verification(batch, records, extraction=False, canonical=None, catalog_calls=None, *,
                        compiler_operands=False, unary_nat_head=False, signed_nat=False):
    """Assemble the exact proof and audit list, including any bound catalog equations."""
    if signed_nat:
        require(extraction and canonical is not None and catalog_calls is not None,
                "signed replay requires authenticated extraction and catalog calls")
    if unary_nat_head:
        require(extraction and canonical is not None, "unary Nat head requires pinned extraction")
    if compiler_operands:
        require_operand_scope(batch, extraction)
    if extraction and linked_batch(batch, canonical is not None):
        require(canonical is not None and set(canonical) == set(records), "missing canonical store evidence")
    if canonical is not None:
        require(extraction, "expected linked extraction")
        source, names = render_linked(batch, records, canonical, compiler_operands=compiler_operands,
                                      unary_nat_head=unary_nat_head, signed_nat=signed_nat)
    else:
        source, names = generate(batch, records, extraction, compiler_operands=compiler_operands)
    if compiler_operands:
        namespace = "Expected_" if canonical is not None else "Certificate_"
        require(all(namespace + t["id"] + ".compilerArguments" in names for t in batch["tasks"]),
                "missing compiler operand theorem")
    if unary_nat_head:
        require(all("Expected_" + t["id"] + "." + label in names
                    for t in batch["tasks"] for label in ("unaryMeaning", "unaryHead")),
                "missing unary Nat head theorem")
    if canonical is not None:
        for task in batch["tasks"]:
            if task["domain"] in ("Nat", ["Nat", "Nat"]):
                require("Expected_" + task["id"] + ".natCoverage" in names,
                        "missing source-domain natural coverage theorem")
            if task["domain"] == ["Nat", "Nat"]:
                key = base.eval_prefix(task) + task["name"]
                law = "binaryCalls" if any(references(records[key])) else "binaryMeaning"
                require(all("Expected_" + task["id"] + "." + label in names for label in
                            (law, "binaryHead", "irSignature", "prepared", "invocation", "boundForAll")),
                        "missing binary natural application theorem")
    if catalog_calls is not None:
        require(canonical is not None and set(catalog_calls) == {t["id"] for t in batch["tasks"]},
                "missing catalog invocation")
        for task in batch["tasks"]:
            ident = task["id"]
            argument, result = task["inputs"][0], catalog_calls[ident]["result"]
            operands = base.typed_arguments(task["domain"], argument)
            applied = " ".join(base.source_arg(ty, value) for ty, value in operands)
            base.check_value(task["result"], result)
            name = "catalogCall_" + ident
            source += (f"theorem {name} : _root_.{task['name']} {applied}"
                       f" = {base.source_arg(task['result'], result)} := rfl\n#print axioms {name}\n").encode()
            names.append(name)
    return source, names


def verify(batch, records, extraction=False, canonical=None, catalog_calls=None, *, compiler_operands=False,
           unary_nat_head=False):
    source, names = render_verification(batch, records, extraction, canonical, catalog_calls,
                                        compiler_operands=compiler_operands, unary_nat_head=unary_nat_head)
    return check_source(batch, source, names, extraction, linked=canonical is not None,
                        compiler_operands=compiler_operands, unary_nat_head=unary_nat_head)


def replay_scope(batch, linked):
    # A unary argument may be written as "Nat" or ["Nat"]. The legacy
    # arithmetic extractor also accepts binary functions and calls to helpers.
    if not linked and any(t["domain"] in ("Nat", ["Nat"], ["Nat", "Nat"])
                          and t["result"] == "Nat" for t in batch["tasks"]):
        return dict(diagnosticOnly=True, scope="Diagnostic arithmetic replay without live store, receipt or table pins.")
    return dict(scope="All inputs for the listed stored definitions, concrete source types and encodings. "
                "Each parameterized claim covers only its listed type arguments. "
                "A bounded evaluation may refuse. No claim about other translations.")


def argument_evidence(names, compiler_operands):
    if compiler_operands:
        suffix = ".compilerArguments"
        scope = ("Direct helper calls only. The call list may be empty. "
                 "Ordered Nat literals and lexical variable slots agree across the compiler body, "
                 "extracted IR and stored operands. This check excludes binding values and surrounding computation.")
    else:
        suffix = ".orderedArguments"
        scope = "Extracted IR and stored operands only."
    return {name: scope for name in names if name.endswith(suffix)}


def check_source(batch, source, names, extraction=False, *, linked=False, compiler_operands=False,
                 unary_nat_head=False):
    """Check generated declarations and their complete axiom report in a pinned clean build."""
    modules = {t["module"] for t in batch["tasks"]}
    library = {"Noema.Parallel.BigStep", "Noema.Api.Codec"}
    paths = RULES
    if extraction:
        library.update({"NoemaShell.Ingest", "Noema.Core.Arr"})
        paths += ("Noema/Ingest/CallComposition.lean", "Noema/Ingest/NatEvaluation.lean",
                  "Noema/Ingest/CallOccurrences.lean", "Noema/Ingest/CallArguments.lean",
                  "plugins/lean/LeanElab/CallOccurrences.lean",
                  "plugins/lean/LeanElab/ExtractNat.lean")
    if compiler_operands:
        paths += ("plugins/lean/LeanElab/CallOperands.lean",)
    if extraction and (linked or any(map(linked_task, batch["tasks"]))):
        library.update({"LeanElab.Catalog", "Noema.Incr.Local", "Noema.Graph.SnapshotFacts", "Noema.Graph.Canon",
                        "Noema.Core.Safety", "Noema.Ingest.IR", "Noema.Ingest.FormalCoverage"})
        paths += ("Noema/Ingest/LinkedProgram.lean", "Noema/Ingest/LiveLink.lean",
                  "Noema/Ingest/LiveBytes.lean", "Noema/Ingest/ScalarCoverage.lean",
                  "Noema/Ingest/LogicalRelation.lean", "Noema/Ingest/RecursiveCalls.lean",
                  "Noema/Ingest/Application.lean", "plugins/lean/LeanElab/Finite.lean",
                  "plugins/lean/LeanElab/Proof.lean", "plugins/lean/LeanElab/Catalog.lean",
                  "plugins/lean/LeanElab/Application.lean",
                  "plugins/lean/LeanElab/ExtractClosure.lean")
    if unary_nat_head or (linked and any(t["domain"] == ["Nat", "Nat"] for t in batch["tasks"])):
        require(extraction and linked, "Nat head requires pinned extraction")
        library.update({"Noema.Rewrite.Rel", "Noema.Rewrite.Sim", "Noema.Parallel.Context"})
        paths += ("Noema/Ingest/NatTranslation.lean", "Noema/Ingest/NatFunction.lean",
                  "Noema/Rewrite/Bisim.lean", "Noema/Ingest/ApplicationTransport.lean")
    if has_records(batch):
        library.add("Noema.Core.Safety")
        paths += ("Noema/Ingest/FieldSemantics.lean", "plugins/lean/LeanElab/ExtractField.lean")
    if any("observation" in t for t in batch["tasks"]):
        paths += ("plugins/lean/LeanElab/DecisionIR.lean",)
    rules = {}
    with base.clean_build(batch, sorted(modules | library)) as (root, lean, env, version):
        for path in paths:
            rel = Path(path.removeprefix("plugins/lean/"))
            name = ".".join(rel.with_suffix("").parts)
            require(name not in modules, "target would be shadowed by a verifier module")
            rule = base.REPO / path
            rules[path] = digest(rule.read_bytes())
            out = Path(env["LEAN_PATH"]) / rel.with_suffix(".olean")
            out.parent.mkdir(parents=True, exist_ok=True)
            require(out.resolve() == out, "indirect output path")
            check_import(root, path, out, rules[path])
            if out.exists():
                # Reuse the original import from this clean, pinned build.
                continue
            base.run(root, lean, "-t0", "-DwarningAsError=true", "-R", rule.parents[len(rel.parts)-1],
                     "-o", out, rule, env=env)
            require(digest(rule.read_bytes()) == rules[path], "rule source changed during verification")
        rows = base.run(root, lean, "-t0", "-DwarningAsError=true", "--stdin",
                        env=env, data=source).decode().splitlines()
        axioms = audit(rows, names)
    return source, dict(lean=version, rules=rules, axioms=axioms, theorems=names,
                        argumentEvidence=argument_evidence(names, compiler_operands),
                        extraction=extraction, proofSha256=digest(source), commit=batch["commit"], root=batch["root"],
                        claims=[{k: t[k] for k in ("id", "module", "name", "domain", "result", "sha256", "dictionary", "observation")
                                 if k in t}
                                for t in batch["tasks"]],
                        **replay_scope(batch, linked))


def inventory_targets(batch, path, pin, doc, ids, *, complete_owner=None):
    """Bind replay to a separately pinned, previously verified inventory.

    Never import a caller's success report. A role key is an index into the
    obligation graph, not an executable object identifier. Keep both bindings.
    """
    from hashlib import sha256
    from inventory_evidence import key_of, declaration_id
    from inventory_audit import encode, parse

    selected, declarations = {}, {}
    for t in batch["tasks"]:
        owner, name = t["path"], t["name"]
        key = key_of(owner, "allInputs", "behavior " + name)
        require(key not in selected and name in doc["paths"][owner]["agreements"],
                "duplicate or unbound inventory member")
        selected[key] = t
        declarations[declaration_id(owner, name)] = key

    if complete_owner is not None:
        target, graph_id, members = complete_owner
        expected = {d["name"]: d for d in members}
        require(len(expected) == len(members) == len(selected)
                and all(t["path"] == target for t in selected.values())
                and sorted(expected) == sorted(doc["paths"][target]["agreements"])
                == sorted(t["name"] for t in selected.values()), "different owner inventory")

    graph = sha256()
    found, count = {}, 0
    with path.with_name("obligations.jsonl").open("rb") as f:
        for line in f:
            graph.update(line)
            row = parse(line)
            key = row["key"]
            count += row["kind"] == "allInputs"
            if complete_owner is not None and row["owner"] == target:
                if row["kind"] == "allInputs":
                    require(key in selected, "unclaimed owner behavior")
                if row["kind"] == "source" and row["statement"].startswith("declaration "):
                    require(key in declarations, "unclaimed owner declaration")
                require(row["kind"] != "unsupported", "unsupported module obligation")
            if key in selected or key in declarations:
                require(key not in found and ids[row["objectId"]] == row["content"],
                        "duplicate or stale source binding")
                found[key] = row
    require(graph.hexdigest() == doc["graphSha256"] and count == doc["obligationsByKind"]["allInputs"]
            and found.keys() == selected.keys() | declarations.keys(), "wrong proof inventory")

    bound, natural = [], []
    for key, t in selected.items():
        owner, name = t["path"], t["name"]
        claim = found[key]
        dk = declaration_id(owner, name)
        decl = found[dk]
        entry = base.eval_prefix(t) + name
        if complete_owner is not None:
            require(decl["objectId"] == graph_id and
                    encode(decl["details"]["compiler"]) == encode(expected[name]),
                    "declaration differs from authenticated compiler graph")
        require(claim["kind"] == "allInputs" and claim["statement"] == "behavior " + name
                and claim["owner"] == decl["owner"] == owner and dk in claim["deps"]
                and decl["kind"] == "source" and decl["statement"] == "declaration " + name
                and decl["details"]["compiler"]["name"] == name
                and decl["objectId"] == claim["objectId"] and entry in ids, "wrong role or declaration")
        # Keep source-domain proofs distinct from exhaustiveness over every
        # typed tuple. Erasing Nat to int admits additional negative values.
        if t["domain"] == "Int" and t["result"] == "Nat":
            bound.append(dict(key=key, declaration=dk, owner=owner, name=name,
                              graph=claim["objectId"], graphContent=claim["content"],
                              entry=entry, entryContent=ids[entry], theorem="Expected_" + t["id"] + ".coverage"))
        elif t["domain"] in ("Nat", ["Nat", "Nat"]) and t["result"] == "Nat":
            natural.append(dict(key=key, declaration=dk, owner=owner, name=name,
                                graph=claim["objectId"], graphContent=claim["content"],
                                entry=entry, entryContent=ids[entry], theorem="Expected_" + t["id"] + ".natCoverage"))
    return dict(inventorySha256=pin, graphSha256=doc["graphSha256"], allInputObligations=count,
                bindings=bound, naturalBindings=natural)


def inventory_inputs(args, batch, catalog_calls):
    from inventory_compare import _pinned
    from inventory_store import capture_history, snapshot

    doc = _pinned(args.inventory, args.inventory_pin)
    policy = doc["policy"]
    require(doc["snapshot"] == args.snapshot and policy["foundation"] == args.foundation
            and doc["root"] == batch["root"] and policy["commit"] == batch["commit"],
            "inventory does not match pinned execution")
    history_pin = capture_history(doc)
    with tempfile.TemporaryDirectory() as directory:
        replica = Path(directory) / "verified.db"
        with snapshot(args.db, 2, args.snapshot, args.foundation,
                      copy_to=replica, history_pin=history_pin) as (ids, read):
            targets = inventory_targets(batch, args.inventory, args.inventory_pin, doc, ids)
            records, revision = retrieve(batch, replica, catalog_calls)
            require(type(revision) is int and revision == 2, "wrong inventory RPC revision")
            canonical = authenticate_records(batch, records, catalog_calls, ids, read)
    return records, revision, canonical, dict(targets, captureHistorySha256=history_pin,
                                               historyScope="capture" if history_pin is not None else "snapshot-only")


def authenticate_records(batch, records, catalog_calls, ids, read):
    from inventory_store import Reader

    require(batch["root"] in ids, "missing ingest root in authenticated store")
    steps = set(Reader(read(batch["root"])).value("ingest.Root")[5])
    for task in batch["tasks"]:
        call = catalog_calls[task["id"]]
        call["content"] = authenticate_call(task, call["binding"], steps, ids, read, records)
    return {key: read(key) for key in records}


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("batch", type=Path)
    parser.add_argument("--db", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--inventory", type=Path, help="previously verified formal inventory report.json")
    parser.add_argument("--inventory-pin", help="independently recorded inventory report SHA-256")
    parser.add_argument("--snapshot", help="independent snapshot hash for linked extraction, including unary Nat")
    parser.add_argument("--foundation", help="independent foundation hash for the fresh store")
    parser.add_argument("--extraction", action="store_true",
                        help="prove the pinned frontend's IR, exact lowering and linked execution")
    parser.add_argument("--compiler-operands", action="store_true",
                        help="check direct Nat helper arguments in compiler bodies, allowing an empty call list")
    parser.add_argument("--unary-nat-head", action="store_true",
                        help="derive all-input live heads for pinned call-free unary Nat arithmetic")
    parser.add_argument("--allow-build", action="store_true", required=True,
                        help="authorize building the trusted pinned checkout and verification modules")
    args = parser.parse_args()
    require(not os.path.lexists(args.out) and not args.out.resolve().is_relative_to(base.REPO),
            "choose a new output directory outside the project")
    raw = args.batch.read_bytes()
    batch = base.validate(base.parse(raw))
    if args.compiler_operands:
        require_operand_scope(batch, args.extraction)
    if args.unary_nat_head:
        require(args.extraction and args.snapshot and args.foundation and
                all(t["domain"] == t["result"] == "Nat" for t in batch["tasks"]),
                "unary Nat head requires --extraction, --snapshot, --foundation and Nat to Nat declarations")
    require(bool(args.inventory) == bool(args.inventory_pin), "pin the inventory report independently")
    catalog_calls = None
    if args.extraction and linked_batch(batch, bool(args.snapshot or args.foundation)):
        require(args.snapshot and args.foundation, "pin --snapshot and --foundation for linked extraction")
        catalog_calls = {}
    canonical, targets = None, None
    if args.inventory:
        require(catalog_calls is not None, "inventory requires linked extraction")
        records, revision, canonical, targets = inventory_inputs(args, batch, catalog_calls)
    else:
        require(catalog_calls is not None or not (args.snapshot or args.foundation),
                "snapshot pins require linked extraction")
        records, revision = retrieve(batch, args.db, catalog_calls)
        if catalog_calls is not None:
            from inventory_store import snapshot
            with snapshot(args.db, revision, args.snapshot, args.foundation) as (ids, read):
                canonical = authenticate_records(batch, records, catalog_calls, ids, read)
    source, report = verify(batch, records, args.extraction, canonical, catalog_calls,
                            compiler_operands=args.compiler_operands, unary_nat_head=args.unary_nat_head)
    if canonical is not None:
        report.update(snapshot=args.snapshot, foundation=args.foundation,
                      catalogCalls=[dict(id=t["id"], input=t["inputs"][0], **catalog_calls[t["id"]],
                                         theorem="catalogCall_" + t["id"]) for t in batch["tasks"]],
                      canonical={k: digest(v) for k, v in canonical.items()})
    if targets is not None:
        require(all(row["theorem"] in report["theorems"]
                    for row in targets["bindings"] + targets["naturalBindings"]),
                "missing exhaustive replay")
        report["inventoryReplay"] = dict(**targets, replayedAllInputProofs=len(targets["bindings"]),
                                         replayedNaturalProofs=len(targets["naturalBindings"]),
                                         scope="Natural bindings cover source naturals only. "
                                               "Direct executable proofs only. File closure is not inferred.")
    objects = json.dumps(records, ensure_ascii=True, separators=(",", ":")).encode()
    report.update(batchSha256=digest(raw), objectsSha256=digest(objects), storeRevision=revision, ok=True)
    args.out.mkdir()
    (args.out / "TranslationProofs.lean").write_bytes(source)
    (args.out / "objects.json").write_bytes(objects)
    if canonical is not None:
        (args.out / "canonical.json").write_bytes(base.encode({k: v.hex() for k, v in canonical.items()}))
    (args.out / "report.json").write_bytes(json.dumps(report, indent=2).encode())
    print(json.dumps(report))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, TypeError, KeyError, IndexError, RecursionError) as exc:
        print(json.dumps(dict(ok=False, error=str(exc))))
        sys.exit(1)
