"""Compare stored impact to a fresh compiler export on a diamond and an inductive cycle."""

import copy
from contextlib import contextmanager
from hashlib import sha256
import json
import re

from inventory_receipts import _data_parts
from inventory_store import Reader, fields_of


FIXTURES = {
    "ImpactBase": "inductive ImpactTree where\n  | leaf\n  | next (child : ImpactTree)\n"
                  "def impactSeed := true\n",
    "ImpactLeft": "import Fixture.ImpactBase\n"
                  "def impactLeft := if impactSeed then ImpactTree.leaf else ImpactTree.next ImpactTree.leaf\n",
    "ImpactRight": "import Fixture.ImpactBase\n"
                   "def impactRight := if impactSeed then ImpactTree.next ImpactTree.leaf else ImpactTree.leaf\n",
    "ImpactJoin": (
        "import Fixture.ImpactLeft\nimport Fixture.ImpactRight\n"
        "def impactJoin (b : Bool) := if b then impactLeft else impactRight\n"
        "theorem impactLaw (b : Bool) : impactJoin b = (if b then impactLeft else impactRight) :=\n"
        "  impactJoin.eq_1 b\n"
        "unsafe def impactUnsafe (b : Bool) : IO ImpactTree := pure (impactJoin b)\n"
    ),
}

# Run in the fixture's existing compiler process. Read the kernel environment
# directly without invoking the Noema exporter, catalog or traversal.
EXPORT = r"""
  let mut rows := #[]
  for owner in [`Fixture.ImpactBase,`Fixture.ImpactLeft,`Fixture.ImpactRight,`Fixture.ImpactJoin] do
    let some i := env.getModuleIdx? owner | throwError "missing impact module"
    let some md := env.header.moduleData[i.toNat]? | throwError "missing compiler table"
    for ci in md.constants do
      let value := ci.value? (allowOpaque := true)
      let kind := match ci with
        | .axiomInfo _ => "axiom"
        | .defnInfo _ => "definition"
        | .thmInfo _ => "theorem"
        | .opaqueInfo _ => "opaque"
        | .quotInfo _ => "quotient"
        | .inductInfo _ => "inductive"
        | .ctorInfo _ => "constructor"
        | .recInfo _ => "recursor"
      let mut body := (value.map (·.getUsedConstants)).getD #[]
      let mut family := #[]
      match ci with
      | .inductInfo d => family := d.ctors.toArray
      | .ctorInfo d => family := #[d.name]
      | .recInfo d =>
        family := d.all.toArray
        for rule in d.rules do body := body ++ rule.rhs.getUsedConstants
      | _ => pure ()
      rows := rows.push (Json.mkObj [
        ("module",toJson owner.toString),("name",toJson ci.name.toString),
        ("kind",toJson kind),("unsafe",toJson ci.isUnsafe),
        ("typeHash",toJson (toString ci.type.hash.toNat)),
        ("bodyHash",toJson (value.map fun v => toString v.hash.toNat)),
        ("type",toJson (ci.type.getUsedConstants.map Name.toString)),
        ("body",toJson (body.map Name.toString)),("family",toJson (family.map Name.toString))])
  IO.FS.writeFile "../impact-compiler.json" (Json.arr rows).compress
"""


def compare(rows, result, target="ImpactTree"):
    # Every fixture declaration has a unique name. The separate Left/Right
    # executable tests exercise collisions and module selection.
    by_name = {r["name"]: r for r in rows}
    assert len(by_name) == len(rows)
    roles = ("type", "body", "family")
    deps = {n: set().union(*(r[k] for k in roles)) for n, r in by_name.items()}
    assert target in by_name
    reached = {target}
    while True:
        more = {n for n, refs in deps.items() if reached & refs} - reached
        if not more:
            break
        reached.update(more)
    if target in ("ImpactTree", "impactSeed"):
        assert {"impactLeft", "impactRight", "impactJoin", "impactJoin.eq_1", "impactLaw", "impactUnsafe"} <= reached
        assert by_name["impactUnsafe"]["unsafe"] is True
    assert "ImpactTree.leaf" in deps["ImpactTree"] and "ImpactTree" in deps["ImpactTree.leaf"]
    assert {"impactLeft", "impactRight"} <= deps["impactJoin"]
    assert "impactSeed" in by_name["impactLeft"]["body"] and "impactSeed" in by_name["impactRight"]["body"]
    assert "impactSeed" not in deps["impactJoin"]
    assert "impactJoin.eq_1" in by_name["impactLaw"]["body"]
    actual = {r["name"]: r for r in result["affectedDeclarations"]}
    assert len(actual) == len(result["affectedDeclarations"]) and set(actual) == reached
    proofs = {(by_name[n]["module"], n) for n in reached if by_name[n]["kind"] == "theorem"}
    assert sorted(proofs) == sorted((r["module"], r["name"]) for r in result["affectedProofs"])
    assert sorted(n for _, n in proofs) == sorted(result["affectedTheorems"])
    for name, row in actual.items():
        ref = by_name[name]
        assert all(row[k] == ref[k] for k in ("module", "kind", "unsafe", "typeHash", "bodyHash"))
        assert row["path"] == ref["module"].replace(".", "/") + ".lean"
        assert re.fullmatch(r"lean\.resolved:[0-9a-f]{64}", row["graph"]) and row["rolesKnown"]
        assert ("checkedMember" in row["unknown"]) == (row["checkedMember"] is None)
        if row["checkedMember"] is not None:
            assert re.fullmatch(r"lean\.proof\.checked:[0-9a-f]{64}", row["checkedMember"])
        if ref["unsafe"]:
            assert row["checkedMember"] is None and row["storedProgram"] is None
            assert "storedProgramAndEffects" in row["unknown"]
        edges = {d["name"]: d for d in row["dependencies"]}
        assert len(edges) == len(row["dependencies"]) and set(edges) == deps[name]
        assert ("dependencyOwner" in row["unknown"]) == any(n not in by_name for n in edges)
        for dep, edge in edges.items():
            assert all(edge[k] is (dep in ref[k]) for k in roles), (name, edge)
            assert edge["module"] == by_name.get(dep, {}).get("module")
            if dep in actual:
                assert edge["graph"] == actual[dep]["graph"]
            elif dep not in by_name:
                assert edge["graph"] is None


def check_impact(project, declarations, root):
    rows = json.loads((project.parent / "impact-compiler.json").read_bytes())
    target = dict(root=root, path="Fixture/ImpactBase.lean", impact="ImpactTree", name="ImpactTree")
    result = declarations(target)["result"]
    compare(rows, result)
    # The inductive itself occurs in the join's type. Use a second target
    # whose only route to the join is through its two imported callers.
    seed = dict(target, impact="impactSeed", name="impactSeed")
    filtered = declarations(seed)["result"]
    compare(rows, filtered, "impactSeed")
    method = "lean.inspectDependencies"
    request = dict(root=root, path=seed["path"], name=seed["name"])
    diagnostic = declarations(request, method)["result"]
    assert set(diagnostic) == {"root", "subtree", "scope", "target", "possibleDeclarations",
                               "ambiguousOwners", "unindexedLean", "unindexedImports"}
    assert diagnostic["scope"] == "conservativeIndexedDependencies"
    assert diagnostic["target"] == {"module": "Fixture.ImpactBase", "name": seed["name"]}
    assert diagnostic["root"] == root and diagnostic["subtree"] == "" and not diagnostic["ambiguousOwners"]
    for key in ("unindexedLean", "unindexedImports"):
        assert diagnostic[key] == filtered[key]
    # All bindings here are unique. Compare against the compiler-checked
    # diamond, including generated proofs, without exporting any receipts.
    for row, expected in zip(diagnostic["possibleDeclarations"], filtered["affectedDeclarations"], strict=True):
        assert set(row) == {"module", "name", "kind", "unsafe", "path", "dependencies", "unknown"}
        assert all(row[k] == expected[k] for k in ("module", "name", "kind", "unsafe", "path"))
        assert row["unknown"] == [k for k in expected["unknown"] if k in ("dependencyOwner", "dependencyRoles")]
        for edge, ref in zip(row["dependencies"], expected["dependencies"], strict=True):
            assert edge == {k: ref[k] for k in ("name", "type", "body", "family")} | {
                "ownerCandidates": [ref["module"]] if ref["module"] else []}
    for extra in (dict(arguments=[]), dict(expectedImpactSha256=filtered["impactSha256"]),
                  dict(impact="impactSeed"), dict(module="Fixture.ImpactJoin")):
        assert "error" in declarations(request | extra, method)
    unfiltered = declarations(dict(root=root, impact="impactSeed"))["result"]
    for field in ("affectedDeclarations", "affectedTheorems", "affectedProofs"):
        assert filtered[field] == unfiltered[field], field
    # This proof is called only from another theorem's body.
    equation = "impactJoin.eq_1"
    proof = declarations(dict(root=root, impact=equation, path="Fixture/ImpactJoin.lean"))["result"]
    compare(rows, proof, equation)
    assert {"module": "Fixture.ImpactJoin", "name": "impactLaw"} in proof["affectedProofs"]
    assert "lakefile.lean" in result["unindexedLean"] and "Init" in result["unindexedImports"]
    assert result["wholeTreeTraceChecked"]
    assert "error" in declarations(dict(target, module="Fixture.ImpactJoin"))
    assert "error" in declarations(dict(target, expectedImpactSha256="0" * 64))
    replay = declarations(dict(target, expectedImpactSha256=result["impactSha256"]))["result"]
    assert replay == result
    for case in ("omitted", "changed", "kind", "proof-edge", "unsafe", "effects", "edge"):
        altered = copy.deepcopy(result)
        if case == "omitted":
            for field in ("affectedDeclarations", "affectedProofs"):
                altered[field] = [r for r in altered[field] if r["name"] != "impactJoin.eq_1"]
            altered["affectedTheorems"].remove("impactJoin.eq_1")
        elif case == "changed":
            next(r for r in altered["affectedDeclarations"] if r["name"] == "impactLeft")["bodyHash"] = "-1"
        elif case == "kind":
            next(r for r in altered["affectedDeclarations"] if r["name"] == "ImpactTree.leaf")["kind"] = "definition"
        elif case == "proof-edge":
            law = next(r for r in altered["affectedDeclarations"] if r["name"] == "impactLaw")
            next(d for d in law["dependencies"] if d["name"] == "impactJoin.eq_1")["body"] = False
        elif case == "unsafe":
            next(r for r in altered["affectedDeclarations"] if r["name"] == "impactUnsafe")["unsafe"] = False
        elif case == "effects":
            unsafe = next(r for r in altered["affectedDeclarations"] if r["name"] == "impactUnsafe")
            unsafe["storedProgram"] = {"entryEffects": []}
            unsafe["unknown"].remove("storedProgramAndEffects")
        else:
            law = next(r for r in altered["affectedDeclarations"] if r["name"] == "impactLaw")
            next(d for d in law["dependencies"] if d["name"] == "impactJoin")["type"] = False
        try:
            compare(rows, altered)
        except AssertionError:
            continue
        raise AssertionError(f"accepted {case} compiler impact")


def check_impact_recovery(declarations, rpc, root, original, inventory):
    """Challenge the same pinned reverse query before and after restoring each object."""
    params = dict(root=root, path="Fixture/Seed.lean", impact="Fixture.n", name="Fixture.n",
                  arguments=[], expectedImpactSha256=original["impactSha256"])

    @contextmanager
    def substitute(key, current, replacement):
        def put(obj):
            result = rpc("txn.commit", authorizedChanges=[key], ops=[{"put": [key, obj]}])
            assert result["committed"], result

        put(replacement)
        try:
            yield
        finally:
            put(current)
        assert declarations(params)["result"] == original

    entries = {row["path"]: row for row in inventory}
    key = entries["message.txt"]["source"]
    source = rpc("object.get", id=key)["object"]
    assert bytes.fromhex(source["source"]["hex"]) == b"original\n"
    changed = copy.deepcopy(source)
    # Keep the source key, mode and Git blob label. Even a consistent new
    # SHA-256 cannot make these bytes the input seen by the compiler.
    data = b"modified\n"
    changed["source"].update(hex=data.hex(), sha256=sha256(data).hexdigest())

    with substitute(key, source, changed):
        refused = declarations(params)
        assert "stale compiler input bytes message.txt" in refused["error"]["message"], refused

    # Use the exact proof identity supplied by the filtered reverse query.
    # A damaged term cannot borrow the intact syntax and source fingerprint.
    imported, = (d for d in original["affectedDeclarations"]
                 if (d["module"], d["name"]) == ("Fixture.Evidence", "Fixture.equal"))
    assert imported["kind"] == "theorem" and "checkedMember" not in imported["unknown"]
    key = imported["checkedMember"]
    proof = rpc("object.get", id=key)["object"]
    payload = bytes.fromhex(proof["value"]["hex"])
    assert b'"thm"' in payload and b"Fixture.Evidence" in payload and b"Fixture.equal" in payload
    changed = copy.deepcopy(proof)
    changed["value"]["hex"] = payload.replace(b'"thm"', b'"bad"', 1).hex()
    with substitute(key, proof, changed):
        refused = declarations(params)
        assert "stale compiler output " + key in refused["error"]["message"], refused
        assert "error" in declarations(dict(root=root, path=imported["path"], name=imported["name"],
                                            module=imported["module"], termsFrom=0))

    def decode(obj):
        reader = Reader(bytes.fromhex(obj["value"]["hex"]))
        value = reader.node_value()
        reader.end()
        assert encode(obj, value) == obj
        return value

    def encode(obj, value):
        return {"value": obj["value"] | {"hex": b"".join(_data_parts(value)).hex()}}

    # Query a different module without a prior digest. Refusal must come
    # from the damaged record itself, even on the first impact request.
    target = dict(root=root, path="Fixture/ImpactBase.lean", impact="impactSeed")
    diagnostic = dict(root=root, path=target["path"], name=target["impact"])
    # Keep the root ID, tree, census and every compiler step intact. Changing
    # just the prefix must fail before it can narrow the set of checked reads.
    record = rpc("object.get", id=root)["object"]
    value = decode(record)
    fields = fields_of(value, "ingest.Root")
    assert fields[1] == "" and len(fields[2]) == 40
    fields[1] = "Fixture"
    with substitute(root, record, encode(record, value)):
        for refused in (declarations(target), declarations(diagnostic, "lean.inspectDependencies")):
            assert refused["error"]["message"] == "wrong ingest subtree", refused

    step, = (s for s in entries["Fixture/ImpactJoin.lean"]["steps"]
             if s["plugin"] == "elaborator:lean-compiler-syntax")
    sid = step["id"]
    writer = rpc("object.get", id=sid)["object"]
    value = decode(writer)
    fields = fields_of(value, "ingest.Step")
    assert fields[0] == step["plugin"]
    fields[0] = "elaborator:other-reader"
    with substitute(sid, writer, encode(writer, value)):
        refused = declarations(target)
        assert "invalid ingest step identity " + sid in refused["error"]["message"], refused

    # Omit the actual generated proof from a validly typed, persisted
    # declaration sequence while retaining its consumers and old graph ID.
    graph, = (o["id"] for o in step["outputs"] if o["id"].startswith("lean.resolved:"))
    obj = rpc("object.get", id=graph)["object"]
    value = decode(obj)
    module = fields_of(value, "lean.graph.SourceModule")[3]
    rows = fields_of(module, "lean.graph.Module")[2]
    equation, = (row for row in rows if row[2][0] == "impactJoin.eq_1")
    assert equation[:2] == ("lean.graph.Declaration", 2)
    rows.remove(equation)
    with substitute(graph, obj, encode(obj, value)):
        refused = declarations(target)
        assert "stale compiler output " + graph in refused["error"]["message"], refused
        refused = declarations(diagnostic, "lean.inspectDependencies")
        assert "stale compiler output " + graph in refused["error"]["message"], refused
