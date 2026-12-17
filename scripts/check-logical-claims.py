r"""Double-blind checks of stored Lean declaration roles against a clean build.

Use the pins, task fields and reviewer isolation of check-blind-lean.py.
Each task has domain "Nat", inputs [0] and result "String". The zero is a
placeholder. No function is called. An answer is {"id":["role"]} per task.
Prop family roles are inductive, constructor and recursor. Type record roles
are data-inductive, data-constructor, data-recursor and projection. The other
roles are predicate, theorem and definition. A predicate ends directly in Prop
after its forall binders. A theorem includes a theorem-valued projection.
The derived-operation role covers regenerated instances and their checked
helpers. A data projection needs structural or exhaustive agreement. In mixed
modules without data-family tags, a separate check can identify a scalar
record constructor or projection from the linked Inhabited instance, default,
layout and all field programs. It confers no command or module coverage.

  python scripts/check-logical-claims.py questions BATCH
  python scripts/check-logical-claims.py seal BATCH REVIEWER < answers.json
  python scripts/check-logical-claims.py observe BATCH PRODUCER --db STORE
  python scripts/check-logical-claims.py judge BATCH REVIEWER PRODUCER --db STORE \
      --pins BATCH_HASH REVIEWER_HASH PRODUCER_HASH --allow-build

Record the batch hash before either role answers and both sealed hashes before
revealing either answer. Use only trusted source revisions and toolchains.
The judge checks the listed declaration roles, families, types and axiom dependencies.
It establishes no execution, translation equivalence or edit authorization.
"""
import argparse
import importlib.util
import json
from pathlib import Path
import re
import subprocess
import sys

sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("challenge", Path(__file__).with_name("check-blind-lean.py"))
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
require = base.require

FAMILY = {"Inductive": "inductive", "Constructor": "constructor", "Recursor": "recursor"}
DATA = {k: "data-" + role for k, role in FAMILY.items()}
ROLES = {"predicate", "theorem", "definition", "projection", "derived-operation", *FAMILY.values(), *DATA.values()}
AXIOMS = {"propext", "Classical.choice", "Quot.sound"}


def validate(batch):
    base.validate(batch)
    for t in batch["tasks"]:
        require(t["domain"] == "Nat" and t["result"] == "String" and t["inputs"] == [0],
                "role challenges require Nat, [0] and String")


def validate_answers(batch, answers):
    base.validate_answers(batch, answers)
    require(all(rows[0] in ROLES for rows in answers.values()), "unsupported declaration role")


SECTIONS = ("matches", "definitions", "logicalDeclarations", "dataDeclarations")


def checked_receipt(task, report):
    require(report["sources"] == [{k: task[k] for k in ("path", "module", "sha256")}],
            "unexpected source")
    # A mixed module appears in both views of the same receipt.
    receipts = report["proofs"] + report["kernelBodies"]
    require(receipts and len(report["proofs"]) <= 1 and len(report["kernelBodies"]) <= 1 and
            all(base.encode(r) == base.encode(receipts[0]) for r in receipts), "ambiguous kernel receipt")
    receipt = receipts[0]
    require(receipt["module"] == task["module"] and receipt["compiler"] == report["compiler"],
            "unexpected kernel module or compiler")
    return receipt


def stored_claim(task, report):
    """The ordinary path requires an explicit checked receipt row."""
    receipt = checked_receipt(task, report)
    (section, row), = [(key, row) for key in SECTIONS for row in receipt[key]]
    require(row["name"] == task["name"] and type(row["type"]) is str and row["type"],
            "missing or mismatched checked declaration")
    axioms = row["axioms"]
    require(type(axioms) is list and set(axioms) <= AXIOMS and len(set(axioms)) == len(axioms),
            "unexpected axiom dependencies")
    family = ""
    if section == "matches":
        role = "theorem"
        kind = role
    elif section in ("logicalDeclarations", "dataDeclarations"):
        require(row["kind"] in FAMILY, "unknown family member")
        role = (FAMILY if section == "logicalDeclarations" else DATA)[row["kind"]]
        kind = FAMILY[row["kind"]]
        family = row["family"]
        require(type(family) is str and family and receipt["commandsCovered"] is True and
                (row["name"] == family if kind == "inductive" else row["name"].rpartition(".")[0] == family),
                "inconsistent family owner")
        if kind == "recursor":
            require(row["name"] == family + ".rec" or section == "logicalDeclarations" and
                    re.fullmatch(re.escape(family) + r"\.rec_[1-9][0-9]*", row["name"]),
                    "noncanonical family recursor")
    else:
        require(row["proofAuxiliary"] is False and row.get("inlinedMatcher", False) is False and
                row["dataAuxiliary"] is False and type(row["dataProjection"]) is str and
                type(row["logicalPredicate"]) is bool and type(row["executableAgreement"]) is bool,
                "ambiguous definition or unsupported compiler helper")
        kind = "definition"
        family = row["dataProjection"]
        if row.get("derivedOperation", False):
            require(row["derivedOperation"] is True and not family and not row["logicalPredicate"],
                    "invalid regenerated operation")
            role = "derived-operation"
        elif family:
            require(not row["logicalPredicate"] and row["executableAgreement"] and
                    receipt["commandsCovered"] is True and row["name"].rpartition(".")[0] == family,
                    "invalid data projection")
            role = "projection"
        else:
            role = "predicate" if row["logicalPredicate"] else "definition"
    executable = row.get("executableAgreement", False)
    if role not in ("definition", "projection", "derived-operation"):
        require(executable is False, "unexpected executable evidence")
    if executable:
        program, = report["checkedDefinitions"]
        require(program["name"] == task["name"] and program["module"] == task["module"],
                "unexpected executable declaration")
        if role == "derived-operation":
            require(program["id"] == "lean.eval." + receipt["sourceLF"] + "." + row["name"],
                    "wrong derived program origin")
        if role == "projection":
            prefix = "lean.eval." + receipt["sourceLF"] + "."
            require(program["id"] == prefix + row["name"], "projection origin differs")
            if program["agreement"] == "parametricProjection":
                k, fields = program.get("parameters"), program.get("fields")
                require(type(k) is int and 0 < k <= 32 and type(fields) is list and 0 < len(fields) <= 64 and
                        all(type(f) is str and (f in base.SCALARS or f in {f"${j}" for j in range(k)})
                            for f in fields), "invalid generic projection layout")
            else:
                require(program["agreement"] in ("structuralKernelDefEq", "exhaustiveKernelDefEq") and
                        program["domains"] == [{"adt": [prefix + family, []]}],
                        "projection agreement differs from source record")
    else:
        require(report["checkedDefinitions"] == [], "conflicting executable declaration")
    graph, = report["matches"]
    require(graph["module"] == task["module"] and graph["name"] == task["name"] and
            graph["unsafe"] is False and graph["kind"] == kind,
            "declaration graph differs from receipt")
    return dict(name=row["name"], role=role, type=row["type"], axioms=sorted(axioms),
                compiler=receipt["compiler"], **({"family": family} if family else {}))


def mixed_candidate(task, report, receipt):
    """Never reinterpret a tagged family, logical declaration or regenerated helper."""
    if (receipt["commandsCovered"] is not False or type(receipt.get("dataFamilyMembers")) is not int or
            receipt["dataFamilyMembers"] != 0):
        return False
    graph, = report["matches"]
    if graph["kind"] == "constructor":
        return True
    family = task["name"].rpartition(".")[0]
    domain = {"adt": ["lean.eval." + receipt["sourceLF"] + "." + family, []]}
    return (graph["kind"] == "definition" and len(receipt["definitions"]) == 1 and
            family in graph.get("typeUses", []) and graph["uses"] == graph["typeUses"] and
            receipt["definitions"][0]["type"] in {family + " -> " + t for t in base.SCALARS} and
            receipt["definitions"][0]["dataProjection"] == "" and
            receipt["definitions"][0]["derivedOperation"] is False and
            any(p.get("domains") == [domain] and p["agreement"] in
                ("structuralKernelDefEq", "exhaustiveKernelDefEq") for p in report["checkedDefinitions"]))


def mixed_claim(task, report, module, get):
    """Reconstruct one record from its checked executable closure, never from a graph tag alone."""
    receipt = checked_receipt(task, report)
    full = checked_receipt(task, module)
    require(mixed_candidate(task, report, receipt) and type(full["dataFamilyMembers"]) is int and
            full["dataFamilyMembers"] == 0 and not full["dataDeclarations"] and
            full["commandsCovered"] is False and full["sourceLF"] == receipt["sourceLF"] and
            full["compiler"] == receipt["compiler"], "inconsistent mixed module")
    name = task["name"]
    family = name.rpartition(".")[0]
    prefix = "lean.eval." + full["sourceLF"] + "."
    tid = prefix + family
    domain = {"adt": [tid, []]}
    ctor = family + ".mk"

    def select(rows, n):
        return [r for r in rows if r["name"] == n]

    for group, complete, keys in ((receipt, full, SECTIONS),
                                  (report, module, ("matches", "checkedDefinitions"))):
        for key in keys:
            require(base.encode(group[key]) == base.encode(select(complete[key], name)),
                    "mixed module differs from filtered declaration")

    def graph(n, kind):
        row, = select(module["matches"], n)
        require(row["module"] == task["module"] and row["kind"] == kind and row["unsafe"] is False,
                "invalid record graph member")
        return row

    def definition(n, derived):
        row, = select(full["definitions"], n)
        program, = select(module["checkedDefinitions"], n)
        require(not any(select(full[k], n) for k in SECTIONS if k != "definitions") and
                row["derivedOperation"] is derived and row["executableAgreement"] is True and
                row["dataProjection"] == "" and row["axioms"] == [] and
                all(row[k] is False for k in ("dataAuxiliary", "proofAuxiliary", "logicalPredicate",
                                              "inlinedMatcher")) and program["module"] == task["module"] and
                program["id"] == prefix + n, "invalid linked record definition")
        return row["type"], program, get(prefix + n, "defn")

    def exact(actual, expected):
        require(base.encode(actual) == base.encode(expected), "inconsistent record object or agreement")

    for n in (family, ctor):
        require(not any(select(full[k], n) for k in SECTIONS) and
                not select(module["checkedDefinitions"], n), "unexpected mixed family receipt")
    owner, constructor = graph(family, "inductive"), graph(ctor, "constructor")
    require(owner["uses"] == [ctor] and family in constructor["typeUses"] and
            owner["bodyHash"] is None and constructor["bodyHash"] is None, "unlinked constructor")
    layout = get(tid, "type")
    item, = layout["ctors"]
    fields = item["fields"]
    require(type(fields) is list and 0 < len(fields) <= 64 and
            all(f in base.SCALARS.values() for f in fields), "expected a scalar record")
    exact(layout, dict(arity=0, ctors=[dict(name=ctor, fields=fields)]))

    # Recover source carriers and order from checked projections. In particular,
    # a kernel int alone cannot distinguish a source Nat from a source Int.
    positions = {}
    for program in module["checkedDefinitions"]:
        n = program["name"]
        if n.rpartition(".")[0] != family or program.get("domains") != [domain]:
            continue
        signature, checked, decl = definition(n, False)
        carrier = signature.removeprefix(family + " -> ")
        require(signature == family + " -> " + carrier and carrier in base.SCALARS and
                checked["agreement"] in ("structuralKernelDefEq", "exhaustiveKernelDefEq"),
                "unverified record field")
        result = base.SCALARS[carrier]
        arm, = decl["body"]["fn"]["body"]["case"][1]
        slot = arm["var"]
        require(type(slot) is int and 0 <= slot < len(fields), "invalid field offset")
        index = len(fields) - 1 - slot
        require(index not in positions and fields[index] == result == checked["returns"],
                "ambiguous or inconsistent field")
        fn = dict(dom=domain, eff=[], cod=result, body={"case": [{"var": 0}, [{"var": slot}]]})
        exact(decl, dict(params=0, ty={"arrow": [domain, [], result]}, body={"fn": fn}))
        positions[index] = (n, carrier)
    require(len(positions) == len(fields), "incomplete linked field set")
    names, carriers = zip(*(positions[i] for i in range(len(fields))))
    require(name == ctor or name in names, "unmatched record declaration")

    # Discover the dictionary from its checked type, then follow its stored
    # reference. A declaration name ending in '.default' proves nothing.
    inhabited = prefix + "Inhabited"
    inst_ty = {"adt": [inhabited, [domain]]}
    inst, = [p["name"] for p in module["checkedDefinitions"] if p.get("returns") == inst_ty]
    signature, checked, dictionary = definition(inst, True)
    require(signature == "Inhabited.{1} " + family and checked["agreement"] == "closedKernelDefEq",
            "missing regenerated Inhabited instance")
    exact(get(inhabited, "type"), dict(arity=1, ctors=[dict(name="Inhabited.mk", fields=[{"tvar": 0}])]))
    ref, = dictionary["body"]["con"]["args"]
    method = ref["ref"][0].removeprefix(prefix)
    exact(dictionary, dict(params=0, ty=inst_ty, body={"con": dict(type=inhabited, targs=[domain],
          ctor=0, args=[{"ref": [prefix + method, []]}])}))
    sig, closed, decl = definition(method, True)
    require(sig == family and closed["agreement"] == "closedKernelDefEq" and closed["returns"] == domain,
            "missing checked default")
    defaults = {"str": "", "bool": False, "int": 0, "u8": 0}
    values = [{f: defaults[f]} for f in fields]
    exact(decl, dict(params=0, ty=domain, body={"con": dict(type=tid, targs=[], ctor=0,
                                                          args=[{"lit": v} for v in values])}))
    value = {"con": dict(type=tid, ctor=0, args=values)}
    exact(closed["calls"], [dict(args=[], result=value)])
    exact(checked["calls"], [dict(args=[], result={"con": dict(type=inhabited, ctor=0, args=[value])})])
    links = [owner, constructor, *(graph(n, "definition") for n in (*names, inst, method))]
    require(method in links[-2]["uses"] and ctor in links[-1]["uses"], "unlinked derived operation")
    signature = (" -> ".join([*carriers, family]) if name == ctor else
                 family + " -> " + carriers[names.index(name)])
    return dict(name=name, family=family, type=signature, compiler=receipt["compiler"], axioms=[],
                role="data-constructor" if name == ctor else "projection",
                linkedRecord=dict(graph=links, fieldTypes=list(carriers)))


def observe(batch, db, evidence=None):
    exe = base.REPO / ".lake/build/bin" / ("noema" + base.EXE)
    answers = {}
    with subprocess.Popen([exe, "--db", db.resolve(strict=True), "rpc"], cwd=base.REPO,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        serial, revision = 0, None
        modules, objects = {}, {}

        def rpc(method, **params):
            nonlocal serial
            serial += 1
            request = dict(jsonrpc="2.0", id=serial, method=method, params=params)
            proc.stdin.write(base.encode(request) + b"\n")
            proc.stdin.flush()
            reply = base.parse(proc.stdout.readline())
            require(type(reply) is dict and reply.get("jsonrpc") == "2.0" and
                    type(reply.get("id")) is int and reply["id"] == serial and "error" not in reply,
                    f"declaration query {serial} refused")
            return reply["result"]

        def get(key, kind):
            nonlocal revision
            if key not in objects:
                objects[key] = rpc("object.get", id=key)
            row = objects[key]
            if revision is None:
                revision = row["rev"]
            require(type(row["rev"]) is int and row["rev"] == revision and row["id"] == key and
                    row["kind"] == kind and set(row["object"]) == {kind}, "inconsistent record object read")
            return row["object"][kind]

        try:
            for t in batch["tasks"]:
                params = dict(root=batch["root"], path=t["path"], module=t["module"])
                report = rpc("lean.sourceDeclarations", **params, name=t["name"])
                receipt = checked_receipt(t, report)
                if mixed_candidate(t, report, receipt):
                    if t["path"] not in modules:
                        modules[t["path"]] = rpc("lean.sourceDeclarations", **params)
                    claim = mixed_claim(t, report, modules[t["path"]], get)
                else:
                    claim = stored_claim(t, report)
                if "linkedRecord" in claim or claim["role"] in ("projection", "derived-operation"):
                    blob = base.git(base.REPO, "cat-file", "blob", batch["commit"] + ":" + t["path"])
                    require(base.digest(blob.replace(b"\r\n", b"\n")) == receipt["sourceLF"],
                            "declaration source digest differs from Git")
                answers[t["id"]] = [claim["role"]]
                if evidence is not None:
                    evidence[t["id"]] = claim
        finally:
            proc.stdin.close()
            require(proc.wait() == 0, "query process failed")
    validate_answers(batch, answers)
    return answers


# This probe receives identifiers alone. The source type, reported role,
# reviewer text and stored axioms never enter the Lean input.
PROBE = r"""
open Lean
-- Recompute every graph fact used by the linked-record path. The stored
-- hashes are indexing aids and never establish family membership alone.
private def recordGraph (env : Environment) (modName : String) (n : Name) : MetaM Json := do
  let some ci := env.find? n | throwError "missing record member"
  unless env.getModuleIdxFor? n == env.getModuleIdx? modName.toName &&
      !ci.isUnsafe && !ci.isPartial && (← collectAxioms n).isEmpty do
    throwError "invalid record member"
  let kind ← match ci with
    | .inductInfo _ => pure "inductive"
    | .ctorInfo _ => pure "constructor"
    | .defnInfo _ => pure "definition"
    | _ => throwError "unsupported record member"
  let span := (declRangeExt.find? (level := .exported) env n <|>
    declRangeExt.find? (level := .server) env n).map fun r =>
      [r.range.pos.line, r.range.pos.column, r.range.endPos.line, r.range.endPos.column]
  let names := fun (s : NameSet) => (s.toList.toArray.qsort Name.quickLt).map (·.toString)
  return Json.mkObj [("module", toJson modName), ("name", toJson n.toString),
    ("kind", toJson kind), ("unsafe", toJson ci.isUnsafe), ("range", toJson span),
    ("typeHash", toJson (toString ci.type.hash)),
    ("bodyHash", toJson ((ci.value? (allowOpaque := true)).map fun v => toString v.hash)),
    ("typeUses", toJson (names ci.type.getUsedConstantsAsSet)),
    ("uses", toJson (names ci.getUsedConstantsAsSet))]

private def recordLinks (modName sourcePath : String) (r : Name) : MetaM Json := do
  let env ← getEnv
  let some info := getStructureInfo? env r | throwError "missing record"
  let some (.ctorInfo c) := env.find? (r ++ `mk) | throwError "missing record constructor"
  unless c.induct == r && c.numParams == 0 && c.numFields == info.fieldNames.size &&
      c.numFields > 0 && c.numFields ≤ 64 do throwError "expected a monomorphic record"
  let mut members := #[r, c.name]
  let mut fieldTypes := #[]
  let mut ty := c.type
  for i in [:c.numFields] do
    let .forallE field (.const t []) rest .default := ty | throwError "expected a scalar field"
    let some p := info.getProjFn? i | throwError "missing field"
    let some (.defnInfo d) := env.find? p | throwError "missing field definition"
    unless [``Nat, ``Int, ``UInt8, ``Bool, ``String].contains t && p == r ++ field &&
        d.type == mkForall `self .default (mkConst r) (mkConst t) &&
        d.value == mkLambda `self .default (mkConst r) (.proj r i (.bvar 0)) do
      throwError "invalid source projection"
    members := members.push p
    fieldTypes := fieldTypes.push t.toString
    ty := rest
  unless ty == mkConst r do throwError "wrong constructor result"
  let target := mkApp (mkConst ``Inhabited [.succ .zero]) (mkConst r)
  let .const inst [] ← Meta.synthInstance target | throwError "missing direct instance"
  let some (.defnInfo op) := env.find? inst | throwError "missing instance declaration"
  let .app _ (.const method []) := op.value | throwError "missing instance method"
  let some (.defnInfo fn) := env.find? method | throwError "missing default"
  unless (← Meta.isInstance inst) && op.type == target &&
      op.value == mkApp2 (mkConst ``Inhabited.mk [.succ .zero]) (mkConst r) (mkConst method) &&
      fn.type == mkConst r && fn.value.isAppOfArity c.name c.numFields do
    throwError "wrong derived constructor"
  let some ranges ← findDeclarationRangesCore? inst | throwError "missing instance range"
  let text ← IO.FS.readFile sourcePath
  let map := FileMap.ofString text
  let span := ranges.selectionRange
  unless String.Pos.Raw.extract text (map.ofPosition span.pos) (map.ofPosition span.endPos) ==
      "Inhabited" do throwError "wrong deriving token"
  let graph ← ((members.push inst).push method).mapM (recordGraph env modName)
  return Json.mkObj [("graph", toJson graph), ("fieldTypes", toJson fieldTypes)]

-- Construct a universal equation, including the original motive universe.
-- Constructor fields are independent variables, never sampled values.
private def checkPairEliminator (d : DefinitionVal) (record : Name) : MetaM Unit := do
  let env ← getEnv
  let some (.inductInfo ind) := env.find? record | throwError "missing matcher domain"
  let [ctor] := ind.ctors | throwError "expected a single constructor"
  let some (.ctorInfo c) := env.find? ctor | throwError "missing constructor"
  let [u] := d.levelParams | throwError "unexpected motive universe"
  unless ind.numParams == 0 && ind.numIndices == 0 && ind.levelParams.isEmpty &&
      c.numFields > 0 && c.numFields ≤ 64 do throwError "unsupported matcher domain"
  Meta.forallTelescope d.type fun xs _ => do
    unless xs.size == 4 || xs.size == 5 do throwError "unexpected helper arity"
    let r := mkConst record
    let motive ← Meta.inferType xs[0]!
    unless motive.getForallArity == 2 && motive.bindingDomain! == r &&
        motive.bindingBody!.bindingDomain! == r && motive.getForallBody == .sort (.param u) &&
        (← Meta.inferType xs[1]!) == r && (← Meta.inferType xs[2]!) == r do
      throwError "expected a binary dependent eliminator"
    Meta.forallTelescope (← Meta.inferType xs[3]!) fun fs _ => do
      unless fs.size == 2 * c.numFields do throwError "unexpected constructor branch"
      let a := mkAppN (mkConst ctor) (fs.extract 0 c.numFields)
      let b := mkAppN (mkConst ctor) (fs.extract c.numFields fs.size)
      let args := (xs.set! 1 a).set! 2 b
      let lhs := mkAppN (mkConst d.name [.param u]) args
      let rhs := mkAppN xs[3]! fs
      let vars := #[xs[0]!] ++ xs.extract 3 xs.size ++ fs
      let type ← Meta.mkForallFVars vars (← Meta.mkEq lhs rhs)
      let value ← Meta.mkLambdaFVars vars (← Meta.mkEqRefl rhs)
      let name := d.name ++ `branchLaw
      addDecl (.thmDecl { name, type, value, levelParams := [u] })
      unless (← collectAxioms name).isEmpty do throwError "matcher equation depends on axioms"

run_meta do
  let env ← getEnv
  for (modName, declName, sourcePath) in TARGETS do
    let n := declName.toName
    let some owner := env.getModuleIdx? modName.toName | throwError "missing module"
    let some ci := env.find? n | throwError "missing declaration"
    unless env.getModuleIdxFor? n == some owner && !ci.isUnsafe && !ci.isPartial do
      throwError "invalid declaration owner or safety"
    let checkFamily : Name → CoreM Bool := fun i => do
      let some (.inductInfo first) := env.find? i | throwError "missing family"
      let data := first.type.getForallBody.isType0
      unless first.all.contains i && first.all.eraseDups == first.all do
        throwError "invalid family group"
      let mut minors := 0
      for family in first.all do
        let some (.inductInfo d) := env.find? family | throwError "missing inductive"
        unless !d.isUnsafe && d.numNested == first.numNested && env.getModuleIdxFor? family == some owner &&
            d.all == first.all && d.numParams == first.numParams && !d.ctors.isEmpty do
          throwError "unsupported family group"
        if data then
          let some info := getStructureInfo? env family | throwError "expected a data record"
          unless d.all == [family] && d.levelParams.isEmpty && !d.isRec && d.numIndices == 0 &&
              d.ctors.length == 1 && info.structName == family && info.parentInfo.isEmpty do
            throwError "unsupported data record"
        else unless d.type.getForallBody.isProp do throwError "expected a logical relation"
        minors := minors + d.ctors.length
      let root := first.all.headD i
      let mut extras := #[]
      for j in [:first.numNested] do
        let aux := (mkRecName root).appendIndexAfter (j + 1)
        let some (.recInfo r) := env.find? aux | throwError "missing nested recursor"
        let .forallE _ major _ _ := r.type.getForallBodyMaxDepth r.getMajorIdx
          | throwError "missing nested major premise"
        let some head := major.getAppFn.constName? | throwError "missing nested container"
        let some (.inductInfo container) := env.find? head | throwError "not an inductive container"
        unless !data && !r.isUnsafe && !container.isUnsafe && env.getModuleIdxFor? aux == some owner &&
            r.all == first.all && r.numParams == first.numParams && r.numIndices == container.numIndices &&
            r.numMotives == first.all.length + first.numNested && (r.rules.map (·.ctor)) == container.ctors do
          throwError "inconsistent nested recursor"
        for rule in r.rules, idx in [:r.rules.length] do
          let some (.ctorInfo c) := env.find? rule.ctor | throwError "missing nested rule constructor"
          unless c.induct == head && c.cidx == idx && !c.isUnsafe && c.numFields == rule.nfields do
            throwError "invalid nested recursor rule"
        extras := extras.push r
        minors := minors + r.rules.length
      unless extras.all (·.numMinors == minors) do throwError "wrong nested minor count"
      for family in first.all do
        let some (.inductInfo d) := env.find? family | throwError "missing inductive"
        let recName := mkRecName family
        let some (.recInfo r) := env.find? recName | throwError "missing recursor"
        let .forallE _ major _ _ := r.type.getForallBodyMaxDepth r.getMajorIdx
          | throwError "missing major premise"
        unless env.getModuleIdxFor? recName == some owner && !r.isUnsafe && r.all == d.all &&
            r.numParams == d.numParams && r.numIndices == d.numIndices && major.isAppOf family &&
            r.numMotives == d.all.length + d.numNested && r.numMinors == minors && r.rules.length == d.ctors.length do
          throwError "inconsistent recursor"
        for ctor in d.ctors, idx in [:d.ctors.length] do
          let some rule := r.rules.find? (·.ctor == ctor) | throwError "missing recursor rule"
          let some (.ctorInfo c) := env.find? ctor | throwError "missing constructor"
          unless env.getModuleIdxFor? ctor == some owner && !c.isUnsafe && c.induct == family &&
              c.cidx == idx && c.numParams == d.numParams && c.levelParams == d.levelParams &&
              c.numFields == rule.nfields && c.type.getForallBody.isAppOf family do
            throwError "inconsistent constructor"
          if data then
            let some info := getStructureInfo? env family | throwError "missing structure metadata"
            unless c.numFields == info.fieldNames.size do throwError "inconsistent field count"
            for field in info.fieldNames, j in [:c.numFields] do
              let p := family ++ field
              let some pi := env.getProjectionFnInfo? p | throwError "missing projection"
              let some (.defnInfo f) := env.find? p | throwError "unsupported data field"
              unless env.getModuleIdxFor? p == some owner && f.safety == .safe &&
                  pi.ctorName == ctor && !pi.fromClass && pi.numParams == d.numParams &&
                  pi.i == j && info.getProjFn? j == some p &&
                  f.value.getLambdaBody == .proj family j (.bvar 0) do
                throwError "inconsistent data field"
      return data
    let (role, family) ← match ci with
      | .thmInfo _ => pure ("theorem", "")
      | .defnInfo d => do
        if let some pi := env.getProjectionFnInfo? n then
          let some (.ctorInfo c) := env.find? pi.ctorName | throwError "missing projection constructor"
          let some info := getStructureInfo? env c.induct | throwError "missing projection owner"
          unless (← checkFamily c.induct) && c.numParams == pi.numParams && info.getProjFn? pi.i == some n do
            throwError "unsupported data projection"
          pure ("projection", c.induct.toString)
        else if (← Meta.isInstance n) || Meta.isMatcherCore env n ||
            (← Meta.isInstance n.getPrefix) then
          let matcher := Meta.isMatcherCore env n
          let method := if matcher then n.getPrefix else n
          let inst := if ← Meta.isInstance n then n else method.getPrefix
          let some (.defnInfo op) := env.find? inst | throwError "missing instance"
          let some (.defnInfo fn) := env.find? method | throwError "missing method"
          unless (← Meta.isInstance inst) && op.safety == .safe && fn.safety == .safe &&
              env.getModuleIdxFor? inst == some owner && env.getModuleIdxFor? method == some owner &&
              (inst == n || op.value.getUsedConstants.contains method) &&
              (!matcher || fn.value.getUsedConstants.contains n) do
            throwError "missing deriving dependency"
          let .app (.const cls _) arg := op.type.getForallBody | throwError "unsupported instance"
          let some record := arg.getAppFn.constName? | throwError "missing record"
          let some ranges ← findDeclarationRangesCore? inst | throwError "missing instance range"
          let source ← IO.FS.readFile sourcePath
          let map := FileMap.ofString source
          let span := ranges.selectionRange
          let token := String.Pos.Raw.extract source (map.ofPosition span.pos) (map.ofPosition span.endPos)
          unless [``BEq,``DecidableEq,``Repr,``Inhabited].contains cls && token == cls.toString &&
              (← checkFamily record) do throwError "unsupported deriving clause"
          if matcher then
            unless [``BEq,``DecidableEq].contains cls && arg == mkConst record do
              throwError "unexpected matcher source"
            checkPairEliminator d record
          pure ("derived-operation", "")
        else
          unless d.safety == .safe && (← findDeclarationRangesCore? n).isSome &&
              !isAuxRecursor env n && !isNoConfusion env n &&
              !Meta.isMatcherCore env n && !isSparseCasesOn env n do
            throwError "unsupported definition helper"
          pure ((if d.type.getForallBody.isProp then "predicate" else "definition"), "")
      | .inductInfo _ => do
        pure ((if ← checkFamily n then "data-inductive" else "inductive"), n.toString)
      | .ctorInfo c => do
        let some (.inductInfo d) := env.find? c.induct | throwError "missing constructor owner"
        unless d.ctors[c.cidx]? == some n do throwError "unregistered constructor"
        pure ((if ← checkFamily c.induct then "data-constructor" else "constructor"), c.induct.toString)
      | .recInfo _ => do
        let i := n.getPrefix
        let some (.inductInfo d) := env.find? i | throwError "missing recursor owner"
        unless n == mkRecName i || (d.all.head? == some i && (List.range d.numNested).any
          (fun j => n == (mkRecName i).appendIndexAfter (j+1))) do throwError "unexpected recursor"
        pure ((if ← checkFamily i then "data-recursor" else "recursor"), i.toString)
      | _ => throwError "unsupported declaration"
    let axioms ← collectAxioms n
    unless axioms.all (fun a => [``propext, ``Classical.choice, ``Quot.sound].contains a) do
      throwError "unapproved axiom"
    let extra := if family.isEmpty then [] else [("family", toJson family)]
    -- Tagged records may have no executable instance. On the separate path
    -- an absent witness always fails exact comparison with the stored links.
    let extra ← if role == "data-constructor" || role == "projection" then do
        try
          pure (("linkedRecord", ← recordLinks modName sourcePath family.toName) :: extra)
        catch _ => pure extra
      else pure extra
    let extra := ("pairEliminator", toJson (Meta.isMatcherCore env n)) :: extra
    IO.println (Json.mkObj (extra ++ [("name", toJson n.toString), ("role", toJson role),
      ("type", toJson (toString ci.type)), ("axioms", toJson (axioms.map (·.toString))),
      ("compiler", toJson Lean.versionString)])).compress
"""


def probe(batch):
    pairs = [(t["module"], t["name"]) for t in batch["tasks"]]
    for pair in pairs:
        for name in pair:
            require(re.fullmatch(r"[A-Za-z][A-Za-z0-9_']*(\.[A-Za-z][A-Za-z0-9_']*)*", name),
                    "unsupported Lean identifier")
    imports = ["import Lean", *("import " + m for m in sorted({m for m, _ in pairs}))]
    rows = []
    for (m, n), t in zip(pairs, batch["tasks"]):
        suffix = m.replace(".", "/") + ".lean"
        path = t.get("path", suffix)
        require(re.fullmatch(r"(?:[A-Za-z0-9_'\-]+/)*" + re.escape(suffix), path), "unsupported source path")
        rows.append(f'("{m}", "{n}", "{path}")')
    targets = "[" + ", ".join(rows) + "]"
    return ("\n".join(imports) + PROBE.replace("TARGETS", targets)).encode()


def kernel(batch, evidence):
    source = probe(batch)
    modules = sorted({t["module"] for t in batch["tasks"]})
    # clean_build validates the Git blobs, module origins and pinned Lean,
    # recompiles the selected sources and runs check_owners before yielding.
    with base.clean_build(batch, modules) as (root, lean, env, version):
        raw = base.run(root, lean, "-t0", "-DwarningAsError=true", "--stdin", env=env, data=source)
        rows = [base.parse(line) for line in raw.splitlines()]
        require(len(rows) == len(batch["tasks"]), "unexpected kernel answer count")
        laws, linked = [], {}
        for t, row in zip(batch["tasks"], rows):
            if row.pop("pairEliminator"):
                require(row["role"] == "derived-operation", "unexpected matcher")
                laws.append(row["name"] + ".branchLaw")
            row["axioms"] = sorted(row["axioms"])
            if "linkedRecord" in evidence[t["id"]]:
                linked[t["id"]] = dict(family=row.get("family"), source="stored-record-and-derived-instance",
                                       commandsCovered=False)
            else:
                row.pop("linkedRecord", None)
            require(base.encode(row) == base.encode(evidence[t["id"]]),
                    f"fresh kernel declaration differs for {t['id']}")
        return dict(lean=version, probeSha256=base.digest(source), declarations=len(rows), pairLaws=laws,
                    linkedRecords=linked,
                    axioms=sorted({a for row in rows for a in row["axioms"]}))


def judge(batch, data, pins, db):
    require([base.digest(b) for b in data] == pins, "batch or sealed answer commitment changed")
    review = base.reveal(data[1], "reviewer", batch, pins[0])
    claimed = base.reveal(data[2], "producer", batch, pins[0])
    for answers in (review, claimed):
        validate_answers(batch, answers)
    evidence = {}
    require(observe(batch, db, evidence) == claimed, "live replay changed")
    differences = [key for key in review if review[key] != claimed[key]]
    checked = kernel(batch, evidence)
    return dict(ok=not differences, differences=differences, pins=pins, commit=batch["commit"],
                root=batch["root"], scope="listed kernel declarations only", **checked)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    modes = p.add_subparsers(dest="mode", required=True)
    for mode in ("questions", "seal", "observe", "judge"):
        cmd = modes.add_parser(mode)
        cmd.add_argument("batch", type=Path)
        if mode in ("seal", "observe"):
            cmd.add_argument("out", type=Path)
        if mode in ("observe", "judge"):
            cmd.add_argument("--db", type=Path, required=True)
        if mode == "judge":
            cmd.add_argument("reviewer", type=Path)
            cmd.add_argument("producer", type=Path)
            cmd.add_argument("--pins", nargs=3, required=True)
            cmd.add_argument("--allow-build", action="store_true", required=True,
                             help="authorize a clean build of the trusted pinned revision")
    args = p.parse_args()
    raw = args.batch.read_bytes()
    batch = base.parse(raw)
    validate(batch)
    if args.mode == "questions":
        print(base.encode([{k: t[k] for k in ("id", "spec", "inputs")} for t in batch["tasks"]]).decode())
    elif args.mode == "seal":
        answers = base.parse(sys.stdin.buffer.read())
        validate_answers(batch, answers)
        base.seal(args.out, "reviewer", base.digest(raw), answers)
    elif args.mode == "observe":
        base.seal(args.out, "producer", base.digest(raw), observe(batch, args.db))
    else:
        report = judge(batch, [raw, args.reviewer.read_bytes(), args.producer.read_bytes()], args.pins, args.db)
        print(json.dumps(report))
        return 0 if report["ok"] else 1
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, TypeError, KeyError, IndexError, RecursionError) as exc:
        print(json.dumps(dict(ok=False, error=str(exc))))
        sys.exit(1)
