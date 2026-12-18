"""Compare stored impact to a fresh compiler export on a diamond and an inductive cycle."""

import copy
import json


FIXTURES = {
    "ImpactBase": "inductive ImpactTree where\n  | leaf\n  | next (child : ImpactTree)\n",
    "ImpactLeft": "import Fixture.ImpactBase\ndef impactLeft := ImpactTree.leaf\n",
    "ImpactRight": "import Fixture.ImpactBase\ndef impactRight := ImpactTree.next ImpactTree.leaf\n",
    "ImpactJoin": (
        "import Fixture.ImpactLeft\nimport Fixture.ImpactRight\n"
        "def impactJoin (b : Bool) := if b then impactLeft else impactRight\n"
        "theorem impactLaw (b : Bool) : impactJoin b = (if b then impactLeft else impactRight) :=\n"
        "  impactJoin.eq_1 b\n"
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
        ("theorem",toJson (ci matches .thmInfo _)),("unsafe",toJson ci.isUnsafe),
        ("typeHash",toJson (toString ci.type.hash.toNat)),
        ("bodyHash",toJson (value.map fun v => toString v.hash.toNat)),
        ("type",toJson (ci.type.getUsedConstants.map Name.toString)),
        ("body",toJson (body.map Name.toString)),("family",toJson (family.map Name.toString))])
  IO.FS.writeFile "../impact-compiler.json" (Json.arr rows).compress
"""


def compare(rows, result):
    # Every fixture declaration has a unique name. The separate Left/Right
    # executable tests exercise collisions and module selection.
    by_name = {r["name"]: r for r in rows}
    assert len(by_name) == len(rows)
    roles = ("type", "body", "family")
    deps = {n: set().union(*(r[k] for k in roles)) for n, r in by_name.items()}
    reached = {"ImpactTree"}
    while True:
        more = {n for n, refs in deps.items() if reached & refs} - reached
        if not more:
            break
        reached.update(more)
    assert {"impactLeft", "impactRight", "impactJoin", "impactJoin.eq_1", "impactLaw"} <= reached
    assert "ImpactTree.leaf" in deps["ImpactTree"] and "ImpactTree" in deps["ImpactTree.leaf"]
    assert {"impactLeft", "impactRight"} <= deps["impactJoin"]
    actual = {r["name"]: r for r in result["affectedDeclarations"]}
    assert len(actual) == len(result["affectedDeclarations"]) and set(actual) == reached
    proofs = {(by_name[n]["module"], n) for n in reached if by_name[n]["theorem"]}
    assert sorted(proofs) == sorted((r["module"], r["name"]) for r in result["affectedProofs"])
    for name, row in actual.items():
        ref = by_name[name]
        assert all(row[k] == ref[k] for k in ("module", "unsafe", "typeHash", "bodyHash"))
        assert row["path"] == ref["module"].replace(".", "/") + ".lean"
        assert row["graph"].startswith("lean.resolved:") and row["rolesKnown"]
        assert (row["kind"] == "theorem") == ref["theorem"]
        edges = {d["name"]: d for d in row["dependencies"]}
        assert len(edges) == len(row["dependencies"]) and set(edges) == deps[name]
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
    assert "lakefile.lean" in result["unindexedLean"] and "Init" in result["unindexedImports"]
    assert result["wholeTreeTraceChecked"]
    assert "error" in declarations(dict(target, module="Fixture.ImpactJoin"))
    assert "error" in declarations(dict(target, expectedImpactSha256="0" * 64))
    replay = declarations(dict(target, expectedImpactSha256=result["impactSha256"]))["result"]
    assert replay == result
    for case in ("omitted", "changed", "edge"):
        altered = copy.deepcopy(result)
        if case == "omitted":
            for field in ("affectedDeclarations", "affectedProofs"):
                altered[field] = [r for r in altered[field] if r["name"] != "impactJoin.eq_1"]
        elif case == "changed":
            next(r for r in altered["affectedDeclarations"] if r["name"] == "impactLeft")["bodyHash"] = "-1"
        else:
            law = next(r for r in altered["affectedDeclarations"] if r["name"] == "impactLaw")
            next(d for d in law["dependencies"] if d["name"] == "impactJoin")["type"] = False
        try:
            compare(rows, altered)
        except AssertionError:
            continue
        raise AssertionError(f"accepted {case} compiler impact")
