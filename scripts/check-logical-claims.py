r"""Double-blind checks of stored Lean declaration roles against a clean build.

Use the pins, task fields and reviewer isolation of check-blind-lean.py.
Each task has domain "Nat", inputs [0] and result "String". The zero is a
placeholder. No function is called. An answer is {"id":["role"]} per task.
Prop family roles are inductive, constructor and recursor. Type record roles
are data-inductive, data-constructor, data-recursor and projection. The other
roles are predicate, theorem and definition. A predicate ends directly in Prop
after its forall binders. A theorem includes a theorem-valued projection.
The derived-operation role covers regenerated bodies. Independent checking
currently requires the operation itself to be a registered class instance
anchored to the deriving token. Generated subroutines are refused. A data projection must have a
structural or exhaustive agreement for the named source and record.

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


def stored_claim(task, report):
    """Only the checked receipt can supply a role. The graph is a cross-check."""
    require(report["sources"] == [{k: task[k] for k in ("path", "module", "sha256")}],
            "unexpected source")
    # A mixed module appears in both views of the same receipt.
    receipts = report["proofs"] + report["kernelBodies"]
    require(receipts and len(report["proofs"]) <= 1 and len(report["kernelBodies"]) <= 1 and
            all(base.encode(r) == base.encode(receipts[0]) for r in receipts), "ambiguous kernel receipt")
    receipt = receipts[0]
    require(receipt["module"] == task["module"] and receipt["compiler"] == report["compiler"],
            "unexpected kernel module or compiler")
    (section, row), = [(key, row) for key in ("matches", "definitions", "logicalDeclarations", "dataDeclarations")
                       for row in receipt[key]]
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


def observe(batch, db, evidence=None):
    exe = base.REPO / ".lake/build/bin" / ("noema" + base.EXE)
    answers = {}
    with subprocess.Popen([exe, "--db", db.resolve(strict=True), "rpc"], cwd=base.REPO,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        try:
            for serial, t in enumerate(batch["tasks"], 1):
                params = dict(root=batch["root"], path=t["path"], module=t["module"], name=t["name"])
                request = dict(jsonrpc="2.0", id=serial, method="lean.sourceDeclarations", params=params)
                proc.stdin.write(base.encode(request) + b"\n")
                proc.stdin.flush()
                reply = base.parse(proc.stdout.readline())
                require(type(reply) is dict and reply.get("jsonrpc") == "2.0" and
                        type(reply.get("id")) is int and reply["id"] == serial and "error" not in reply,
                        f"declaration query {serial} refused")
                report = reply["result"]
                claim = stored_claim(t, report)
                if claim["role"] in ("projection", "derived-operation"):
                    blob = base.git(base.REPO, "cat-file", "blob", batch["commit"] + ":" + t["path"])
                    receipt = (report["proofs"] + report["kernelBodies"])[0]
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
        laws = []
        for t, row in zip(batch["tasks"], rows):
            if row.pop("pairEliminator"):
                require(row["role"] == "derived-operation", "unexpected matcher")
                laws.append(row["name"] + ".branchLaw")
            row["axioms"] = sorted(row["axioms"])
            require(base.encode(row) == base.encode(evidence[t["id"]]),
                    f"fresh kernel declaration differs for {t['id']}")
        return dict(lean=version, probeSha256=base.digest(source), declarations=len(rows), pairLaws=laws,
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
