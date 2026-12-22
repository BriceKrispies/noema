"""Compare stored impact to a fresh compiler export on a diamond and an inductive cycle."""

import copy
from contextlib import closing, contextmanager
from hashlib import sha256
import json
import re
import sqlite3
import subprocess

from inventory_audit import authenticate, git_sources
from check_lean_axioms import AXIOM_FIXTURES, AXIOM_PROBE, check_axiom_receipts
from inventory_receipts import _data_parts
from inventory_store import Reader, digest, encode, fields_of, require, snapshot

SHARED_CONSUMERS = ["Fixture.SharedJoin", "Fixture.SharedLeft", "Fixture.SharedReverse"]


def check_native_headers(raw, pin, native):
    """The join and reverse fixtures have the same external closure."""
    require(digest(raw) == pin, "wrong header capture")
    doc = json.loads(raw)
    project = {"Fixture.SharedBase", "Fixture.SharedLeft", "Fixture.SharedRight",
               "Fixture.Untrusted", "Fixture.SharedJoin"}
    order = [h["module"] for h in native if h["module"] in project]
    join, = (c for c in doc["consumers"] if c["module"] == "Fixture.SharedJoin")
    require(set(order) == project and order == join["privateProjectOrder"], "wrong native project order")
    external = sorted((h for h in native if h["module"] not in project), key=lambda h: h["module"])
    require(external and doc["externalImports"] == external, "different native external imports")


def check_observation(project, db, inventory, diagnostic, observation, pin, catalog):
    """Compare a real export to both stored branches before any fixture mutation."""
    from check_lean_binary import retrieve_binary
    from shared_theorem_join import join_shared_theorems
    commit = subprocess.check_output(["git", "-C", project, "rev-parse", "HEAD"]).decode().strip()
    tree, files, sources, _ = git_sources(project, commit, [])
    with closing(sqlite3.connect(db.resolve().as_uri() + "?mode=ro", uri=True)) as conn:
        (foundation,), = conn.execute("SELECT snapshot_id FROM revisions WHERE id=1")
    raw, wire = observation.read_bytes(), catalog.read_bytes()
    native = json.loads((project.parent / "impact-imports.json").read_bytes())
    check_native_headers(raw, pin, native)
    # A repeated edge preserves the entire DFS order and every selected
    # theorem. Only the separately exported native headers can detect it
    # once the modified observation has been given a fresh digest.
    altered = json.loads(raw)
    header = next(h for h in altered["externalImports"] if h["imports"])
    header["imports"].append(header["imports"][-1])
    forged = encode(altered)
    try:
        check_native_headers(forged, digest(forged), native)
    except ValueError as exc:
        assert str(exc) == "different native external imports", exc
    else:
        raise AssertionError("accepted a repeated external import")
    assert digest(wire) in inventory["toolHashes"]
    check_binary = retrieve_binary(project, commit, inventory["root"], sources, db)
    with snapshot(db, 2, inventory["snapshot"], foundation) as (ids, get):
        context = dict(repo=project.name, commit=commit, tree=tree, files=files,
                       sources=sources, exclusions=[], tool_hashes=inventory["toolHashes"], ids=ids, get=get)
        authenticate(inventory, **context)
        for forged, reason in [
            ({k: v for k, v in inventory.items() if k != "submodules"}, "unexpected report fields"),
            (dict(inventory, submodules=[{"path": "untracked"}]), "different inventory submodules"),
        ]:
            try:
                authenticate(forged, **context)
            except ValueError as exc:
                assert str(exc) == reason, exc
            else:
                raise AssertionError("accepted unauthenticated submodule inventory")
        check_binary(ids, get)
        params = dict(observation=raw, observation_sha256=pin, catalog=wire, catalog_sha256=digest(wire),
                      diagnostic=diagnostic, root=inventory["root"], target=("Fixture.SharedBase", "sharedFlip"),
                      consumers=SHARED_CONSUMERS, inventory=inventory, sources=sources, ids=ids, get=get)
        result = join_shared_theorems(**params)
        assert result["diagnostic"] == diagnostic and result["diagnosticOnly"] is True
        assert result["schema"] == "lean.sharedTheoremJoin.v4"
        private = result["privateImpact"]
        assert private["observedConsumers"] == SHARED_CONSUMERS and not private["externalBodiesChecked"]
        assert private["ambiguousOwners"] == diagnostic["ambiguousOwners"]
        for project, indexed in zip(private["possibleDeclarations"], diagnostic["possibleDeclarations"], strict=True):
            extra = ["privateImportScope"] if indexed["module"] in private["incompleteScopes"] else []
            assert project == dict(indexed, unknown=indexed["unknown"] + extra)
        join, isolated, reverse = result["consumers"]
        # Check an actual reference to the imported foundation. Its compiler
        # owner has no local receipt and must not change the indexed result.
        for consumer in (join, isolated, reverse):
            assert any(r["status"] == "unique" and r["ownerCandidates"] == [r["selectedOwner"]]
                       for r in consumer["externalReferences"]), consumer["module"]
        assert [r["module"] for r in result["consumers"]] == SHARED_CONSUMERS and not isolated["theorems"]
        records = {t["name"]: t for t in join["theorems"]}
        backwards = {t["name"]: t for t in reverse["theorems"]}
        assert records.keys() == backwards.keys()
        for name, row in backwards.items():
            assert row["realizations"] == records[name]["realizations"][::-1]
            assert row["selectedOwner"] == "Fixture.SharedRight" and row["proofOwner"] == "Fixture.SharedLeft"
        for table in (records, backwards):
            witness = table["sharedWitness"]
            assert witness["assumptionAgreement"] == "different"
            assert {r["owner"]: r["recordedAssumptions"] for r in witness["realizations"]} == {
                "Fixture.SharedLeft": [], "Fixture.SharedRight": ["Classical.choice"]}
            assert all(r["proofStatus"] == "checked" and r["checkedMember"] == r["moduleReceipt"]
                       for r in witness["realizations"])
            denied = table["sharedDenied"]
            assert denied["assumptionAgreement"] == "unknown"
            by_owner = {r["owner"]: r for r in denied["realizations"]}
            assert by_owner["Fixture.SharedLeft"]["recordedAssumptions"] == []
            withheld = by_owner["Fixture.SharedRight"]
            assert withheld["proofStatus"] == "withheld" and withheld["recordedAssumptions"] is None
            assert withheld["checkedMember"] is None and withheld["moduleReceipt"]
        for name, caller in [("sharedFlip.eq_1", "sharedJoinLaw"), ("sharedWitness", "sharedJoinWitness")]:
            row = records[name]
            first, last = row["realizations"]
            assert first["owner"] == row["selectedOwner"] == "Fixture.SharedLeft"
            assert last["owner"] == row["proofOwner"] == "Fixture.SharedRight"
            assert last["recordSha256"] == row["selectedRecordSha256"]
            assert first["graph"] != last["graph"]
            if name == "sharedWitness":
                assert first["recordSha256"] != last["recordSha256"]
            edge, = (e for e in row["edges"] if e["caller"] == caller)
            assert edge["body"] is True and edge["type"] is False and edge["family"] is False
        for case in ("stale", "omitted", "owner", "role", "selection", "proof", "header", "order",
                     "isolated", "external", "project"):
            changed = {}
            if case == "stale":
                changed["observation_sha256"] = "0" * 64
            elif case == "role":
                changed["diagnostic"] = copy.deepcopy(diagnostic)
                law, = (d for d in changed["diagnostic"]["possibleDeclarations"] if d["name"] == "sharedJoinLaw")
                edge, = (e for e in law["dependencies"] if e["name"] == "sharedFlip.eq_1")
                edge["body"] = False
            else:
                doc = json.loads(raw)
                rows = doc["consumers"][0]["theorems"]
                witness, = (r for r in rows if r["name"] == "sharedWitness")
                if case == "header":
                    doc["externalImports"].pop()
                elif case == "order":
                    doc["consumers"][0]["privateProjectOrder"].reverse()
                elif case == "external":
                    doc["consumers"][0]["externalReferences"].pop()
                elif case == "project":
                    c = doc["consumers"][0]
                    c["externalReferences"][0].update(status="unique", ownerCandidates=[c["module"]],
                                                      selectedOwner=c["module"])
                elif case == "isolated":
                    # No collision or theorem row can reveal this missing dependency.
                    left, = (c for c in doc["consumers"] if c["module"] == "Fixture.SharedLeft")
                    left["privateProjectOrder"].remove("Fixture.SharedBase")
                elif case == "omitted":
                    rows.remove(witness)
                elif case == "owner":
                    witness["realizations"].reverse()
                elif case == "selection":
                    witness["proofOwner"] = witness["selectedOwner"]
                    witness["selectedRecordSha256"] = witness["realizations"][0]["recordSha256"]
                else:
                    first, last = witness["realizations"]
                    first.update(record=last["record"], recordSha256=last["recordSha256"])
                # Exercise consistency even with a fresh outer digest.
                altered = encode(doc)
                changed.update(observation=altered, observation_sha256=digest(altered))
            try:
                join_shared_theorems(**(params | changed))
            except ValueError:
                continue
            raise AssertionError("accepted changed observation: " + case)

FIXTURES = {
    **AXIOM_FIXTURES,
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
    # Realize the same imported equation independently in two compiled
    # modules. Other shared theorems differ in both their proof terms and
    # their assumptions. One uses a permitted axiom and one a denied axiom.
    "SharedBase": "def sharedFlip (b : Bool) := if b then false else true\n",
    "SharedLeft": (
        "import Fixture.SharedBase\n"
        "theorem sharedLeftLaw (b : Bool) : sharedFlip b = (if b then false else true) :=\n"
        "  sharedFlip.eq_1 b\n"
        "theorem sharedWitness : True := True.intro\n"
        "theorem sharedDenied : True := True.intro\n"
    ),
    "SharedRight": (
        "import Fixture.SharedBase\nimport Fixture.Untrusted\n"
        "theorem sharedRightLaw (b : Bool) : sharedFlip b = (if b then false else true) :=\n"
        "  sharedFlip.eq_1 b\n"
        "theorem rightWitness : True := Classical.choice (show Nonempty True from ⟨True.intro⟩)\n"
        "theorem sharedWitness : True := rightWitness\n"
        "theorem sharedDenied : True := untrusted.elim\n"
        "theorem rightOnly : True := sharedDenied\n"
    ),
    "SharedJoin": (
        "import Fixture.SharedLeft\nimport Fixture.SharedRight\n"
        "theorem sharedJoinLaw (b : Bool) : sharedFlip b = (if b then false else true) :=\n"
        "  sharedFlip.eq_1 b\n"
        "theorem sharedJoinWitness : True := sharedWitness\n"
        "theorem sharedJoinDenied : True := sharedDenied\n"
    ),
    "SharedReverse": (
        "import Fixture.SharedRight\nimport Fixture.SharedLeft\n"
        "theorem sharedReverseWitness : True := sharedWitness\n"
        "theorem sharedReverseAllowed : True := sharedDenied\n"
        "theorem viaRight : True := rightOnly\n"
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

# Take the expected records from the probe's ordinary compiler imports.
# Resolve the consumer separately through the same private loader as the
# catalog. No observer results are written to the catalog or graph.
SHARED_THEOREMS = r"""
run_meta do
  let env ← getEnv
  let consumer := `Fixture.SharedJoin
  let left := `Fixture.SharedLeft
  let right := `Fixture.SharedRight
  -- Restrict the probe's native import table to the join's dependencies.
  -- Walk backwards so each importer precedes all its imported modules.
  let mut needed : Std.HashSet Name := {consumer}
  let mut headers := #[]
  for (mn, md) in (env.header.moduleNames.zip env.header.moduleData).reverse do
    unless needed.contains mn do continue
    for i in md.imports do needed := needed.insert i.module
    headers := headers.push (Json.mkObj [("module", toJson mn.toString),
      ("imports", toJson (md.imports.map fun i => i.module.toString))])
  unless headers.size == needed.size do throwError "incomplete native import table"
  IO.FS.writeFile "../impact-imports.json" (Json.arr headers.reverse).compress
  let equation := `sharedFlip.eq_1
  let witness := `sharedWitness
  let theoremTable (owner : Name) : CoreM (Std.HashMap Name TheoremVal) := do
    let some i := env.getModuleIdx? owner | throwError "missing fixture {owner}"
    let some md := env.header.moduleData[i.toNat]? | throwError "missing table for {owner}"
    let mut records : Std.HashMap Name TheoremVal := {}
    for ci in md.constants do
      let .thmInfo t := ci | continue
      if records.contains t.name then throwError "duplicate theorem {t.name} in {owner}"
      records := records.insert t.name t
    return records
  -- Only the sibling branches can share declarations in this diamond.
  -- Include every common theorem, even additional compiler-generated names.
  let leftTable ← theoremTable left
  let rightTable ← theoremTable right
  let mut expected : LeanElab.SharedTheorems.Candidates := {}
  for (n,a) in leftTable do
    let some b := rightTable[n]? | continue
    if n == witness && a.value.equal b.value then throwError "indistinguishable proof fixture"
    expected := expected.insert n (Std.HashMap.ofList [(left,.thmInfo a),(right,.thmInfo b)])
  let joinTable ← theoremTable consumer
  let some law := joinTable[`sharedJoinLaw]? | throwError "missing join law"
  unless law.value.getUsedConstants.contains equation do throwError "join did not use the equation"
  let pool ← LeanElab.ImportPool.load #[{module := consumer}]
  -- Count actual private environment finalizations. Left sees just its
  -- own realization and Right is outside the request. All names in the
  -- join must share the one environment that the observer examines.
  let loaded ← IO.mkRef (#[] : Array Environment)
  let counted := {pool with environment := fun roots => do
    let scope ← pool.environment roots
    loaded.modify (·.push scope)
    return scope}
  let batch ← counted.observeSharedTheorems {`Fixture.SharedBase,`Fixture.Untrusted,left,right,consumer}
    {left,consumer}
  let #[scope] ← loaded.get | throwError "expected one environment for the entire batch"
  let reverse ← pool.environment #[{module := right},{module := left}]
  let checkAxioms (e : Environment) (names expected : Array Name) : CoreM Unit := do
    let index ← LeanElab.Proof.axiomIndex e names
    for n in names do
      unless (LeanElab.Proof.axiomDependencies e n).toOption == some expected &&
          index.find? n == some expected do
        throwError "wrong assumptions for selected proof {n}"
  checkAxioms scope #[witness,`sharedJoinWitness] #[``Classical.choice]
  checkAxioms scope #[`sharedDenied,`sharedJoinDenied] #[`untrusted]
  checkAxioms reverse #[witness,`sharedDenied] #[]
  let some isolated := batch[left]? | throwError "lost unaffected consumer"
  unless scope.header.imports == #[{module := consumer}] && batch.size == 2 && isolated.isEmpty do
    throwError "crossed the requested consumer scope"
  let some observations := batch[consumer]? | throwError "missing shared consumer"
  unless observations.size == expected.size do throwError "wrong number of shared theorems"
  let observe := LeanElab.SharedTheorems.observe
  if let .error why := observe scope consumer expected then
    throwError "refused independent theorem records: {why}"
  for (n,owners) in expected do
    let some obs := observations[n]? | throwError "missing observation for {n}"
    let some idx := scope.getModuleIdxFor? n | throwError "no module index for {n}"
    let some (.thmInfo selected) := scope.find? n (skipRealize := true)
      | throwError "no selected proof of {n}"
    let #[(first,a),(last,b)] := obs.realizations | throwError "lost owners of {n}"
    unless obs.consumer == consumer && obs.declaration == n && first == left && last == right &&
        obs.selectedOwner == first && some first == scope.header.moduleNames[idx.toNat]? &&
        obs.proofOwner == last && selected.value.equal b.value && selected.type.equal b.type &&
        selected == obs.selectedProof && selected.type.equal obs.selectedProof.type &&
        selected.value.equal obs.selectedProof.value do
      throwError "wrong module index or selected proof for {n}"
    for (owner,t) in [(first,a),(last,b)] do
      let some (.thmInfo original) := owners[owner]? | throwError "unexpected owner {owner} for {n}"
      unless original == t && original.type.equal t.type && original.value.equal t.value do
        throwError "changed {owner} record for {n}"
  let some pair := expected[equation]? | throwError "missing equation control inputs"
  if (observe scope consumer (expected.insert equation (pair.erase right))).toOption.isSome then
    throwError "accepted omitted equation owner"
  let some proofs := expected[witness]? | throwError "missing witness control inputs"
  let some other := rightTable[witness]? | throwError "missing right witness"
  let changed := expected.insert witness (proofs.insert left (.thmInfo other))
  if (observe scope consumer changed).toOption.isSome then throwError "ignored changed nonselected proof"
  if (observe env consumer expected).toOption.isSome then throwError "accepted unrelated import roots"
""" + AXIOM_PROBE


def compare(rows, result, target="ImpactTree"):
    # The Impact modules have unique names. The separate Shared and
    # Left/Right fixtures exercise collisions and module selection.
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


def check_shared_impact(declarations, root):
    # The union of all imports can only choose one proof. Each receipt
    # must follow its own import order through both transitive references.
    def assumptions(module):
        params = dict(root=root, path=f"Fixture/{module}.lean", module=f"Fixture.{module}")
        proof, = declarations(params)["result"]["proofs"]
        return {row["name"]: row["axioms"] for row in proof["matches"]}

    forward = assumptions("SharedJoin")
    assert forward["sharedJoinWitness"] == ["Classical.choice"], forward
    assert "sharedJoinDenied" not in forward, forward
    reverse = assumptions("SharedReverse")
    assert reverse["sharedReverseWitness"] == reverse["sharedReverseAllowed"] == [], reverse
    assert "viaRight" not in reverse, reverse
    check_axiom_receipts(assumptions)

    # Starting at the definition reaches both compiled realizations. A
    # query pinned to either equation alone would only reach that sibling.
    request = dict(root=root, path="Fixture/SharedBase.lean", name="sharedFlip")
    report = declarations(request, "lean.inspectDependencies")["result"]
    assert report["scope"] == "conservativeIndexedDependencies"
    assert report["target"] == {"module": "Fixture.SharedBase", "name": "sharedFlip"}
    assert set(report) == {"root", "subtree", "scope", "target", "possibleDeclarations",
                           "ambiguousOwners", "unindexedLean", "unindexedImports"}
    rows = {(r["module"], r["name"]): r for r in report["possibleDeclarations"]}
    assert len(rows) == len(report["possibleDeclarations"])
    for row in rows.values():
        # A possible theorem has no receipt, executable agreement or edit pin.
        assert set(row) == {"module", "name", "kind", "unsafe", "path", "dependencies", "unknown"}
    equation = "sharedFlip.eq_1"
    owners = ["Fixture.SharedLeft", "Fixture.SharedRight"]
    join = "Fixture.SharedJoin"
    for owner, law in zip(owners, ["sharedLeftLaw", "sharedRightLaw"], strict=True):
        proof = rows[owner, equation]
        assert proof["kind"] == "theorem" and proof["path"] == owner.replace(".", "/") + ".lean"
        local, = (e for e in rows[owner, law]["dependencies"] if e["name"] == equation)
        assert local["ownerCandidates"] == [owner] and local["body"] is True
    caller = rows[join, "sharedJoinLaw"]
    edge, = (e for e in caller["dependencies"] if e["name"] == equation)
    assert edge == dict(name=equation, ownerCandidates=owners, type=False, body=True, family=False)
    assert "dependencyOwner" in caller["unknown"]
    # The other shared proof is visible but unused by this particular law.
    for name in (equation, "sharedWitness"):
        conflict, = (c for c in report["ambiguousOwners"] if c["scope"] == join and c["name"] == name)
        assert conflict == dict(scope=join, name=name, ownerCandidates=owners)
    # Observing a real compiler selection must never authorize strict impact.
    refused = declarations(dict(root=root, path="Fixture/SharedLeft.lean", impact=equation))
    assert "multiple visible definitions of sharedFlip.eq_1" in refused["error"]["message"], refused


def check_impact(project, declarations, root):
    check_shared_impact(declarations, root)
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
