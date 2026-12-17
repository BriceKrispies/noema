"""Prove exact derived record formats from a pinned Lean module and stored fields.

Use the commands and commitment order of check-blind-lean.py. Add --out NEW_DIR
to judge. To check the theorems without a blind review, use
  python scripts/prove-lean-formats.py prove BATCH --db STORE --out NEW_DIR --allow-build

Each task pins name (the .repr method), dictionary, module, path, sha256, id,
spec, domain (a flat record), fields (field names in order), result "Std.Format"
and inputs [[record, precedence], ...]. Fields can be Nat, Int, String, UInt8
or Bool. Answers are arrays of layouts, one per input. The layout of a record
is [[name, indentation, scalar], ...]. It denotes a Std.Format.bracket with
"{ " and " }" around a left fold from Format.nil, separating fields by "," and
Format.line. Each field appends its name, " := " and Format.group (Format.nest
indentation (repr scalar)). This is a lossless recipe for the supported documents,
not a rendered string. A sample checks that recipe against the original instance.

The all-input proof composes exact stored Noema projection calls with a Lean
formatter. It does not claim the dictionary or formatter is a Noema program.
As in prove-lean-translations.py, use trusted sources, toolchain and RPC.
"""
import argparse
from importlib.util import module_from_spec, spec_from_file_location
import json
import os
from pathlib import Path
import re
import subprocess
import sys

sys.dont_write_bytecode = True


def load_script(name):
    spec = spec_from_file_location(name, Path(__file__).with_name(name + ".py"))
    module = module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


tr = load_script("prove-lean-translations")
roles = load_script("check-logical-claims")
base, require, digest = tr.base, tr.require, tr.digest
FIELD = r"[A-Za-z][A-Za-z0-9_']*"


def validate(batch):
    require(set(batch) == {"tasks", "commit", "root"} and type(batch["tasks"]) is list, "invalid batch")
    # Reuse the role checker's Git, module, identifier and source pins for
    # both declarations. Its placeholder is never sent to an evaluator.
    pins = []
    ids = set()
    for i, t in enumerate(batch["tasks"]):
        require(set(t) == {"id", "name", "dictionary", "module", "path", "sha256", "spec",
                           "domain", "result", "inputs", "fields"}, "unexpected format task")
        require(re.fullmatch("[a-z0-9]{1,24}", t["id"]) and t["id"] not in ids, "bad or duplicate id")
        ids.add(t["id"])
        ty = t["domain"]
        base.record_types(ty)
        require(type(ty) is dict and "args" not in ty and all(type(f) is str for f in ty["fields"])
                and t["result"] == "Std.Format" and t["name"] == t["dictionary"] + ".repr",
                "expected a monomorphic record formatter")
        labels = t["fields"]
        require(type(labels) is list and len(labels) == len(ty["fields"]) and
                all(type(f) is str and re.fullmatch(FIELD, f) for f in labels) and
                len(set(labels)) == len(labels), "invalid field names")
        require(type(t["inputs"]) is list and t["inputs"], "no observations")
        for row in t["inputs"]:
            base.typed_arguments([ty, "Nat"], row)
        for k in ("name", "dictionary"):
            pins.append(dict(id=k + str(i), name=t[k], domain="Nat", result="String", inputs=[0],
                             **{key: t[key] for key in ("module", "spec", "path", "sha256")}))
    roles.validate(dict(batch, tasks=pins))


def validate_answers(batch, answers):
    require(type(answers) is dict and set(answers) == {t["id"] for t in batch["tasks"]},
            "wrong answer set")
    for t in batch["tasks"]:
        layouts = answers[t["id"]]
        require(type(layouts) is list and len(layouts) == len(t["inputs"]), "wrong layout count")
        for layout in layouts:
            types = t["domain"]["fields"]
            require(type(layout) is list and len(layout) == len(types), "wrong field count")
            for item, ty in zip(layout, types):
                require(type(item) is list and len(item) == 3 and type(item[0]) is str and
                        re.fullmatch(FIELD, item[0]), "invalid field recipe")
                base.check_value("Nat", item[1])
                base.check_value(ty, item[2])


def projections(batch):
    fields = []
    for i, t in enumerate(batch["tasks"]):
        for j, (label, ty) in enumerate(zip(t["fields"], t["domain"]["fields"])):
            fields.append(dict(id=f"r{i}f{j}", name=t["domain"]["record"] + "." + label,
                               result=ty, inputs=[x for x, _ in t["inputs"]],
                               **{k: t[k] for k in ("module", "path", "sha256", "domain")}))
    return dict(batch, tasks=fields)


def declaration(t, key, report, normalized):
    claim = roles.stored_claim(dict(t, name=t[key]), report)
    receipt = (report["proofs"] + report["kernelBodies"])[0]
    require(claim["role"] == "derived-operation" and receipt["sourceLF"] == normalized
            and not report["checkedDefinitions"],
            "missing regenerated declaration or different source")
    graph, = report["matches"]
    for k in ("typeHash", "bodyHash"):
        require(type(graph[k]) is str and re.fullmatch("[0-9]{1,20}", graph[k]), "bad declaration hash")
    uses = graph["uses"]
    require(type(uses) is list and all(type(n) is str for n in uses) and len(set(uses)) == len(uses),
            "ambiguous references")
    if key == "dictionary":
        require(t["name"] in uses, "dictionary does not reference method")
    else:
        prefix = t["domain"]["record"] + "."
        require({n.removeprefix(prefix) for n in uses if n.startswith(prefix)} == set(t["fields"]),
                "formatter does not use exactly the selected fields")
    return dict(claim, typeHash=graph["typeHash"], bodyHash=graph["bodyHash"], uses=uses)


def projection_claim(field, report, normalized):
    """Mixed modules may only attest a definition with executable agreement.
    The clean build independently checks the projection body and its position
    via extract_field% and record_fields%, including repeated scalar carriers.
    Never infer a projection role from a qualified name or an executable tag.
    """
    claim = roles.stored_claim(field, report)
    receipt = (report["proofs"] + report["kernelBodies"])[0]
    record = field["domain"]["record"]
    require((claim["role"] == "projection" and claim["family"] == record) or
            (claim["role"] == "definition" and receipt["commandsCovered"] is False),
            "unexpected field declaration role")
    row, = receipt["definitions"]
    require(row["executableAgreement"] is True and receipt["sourceLF"] == normalized,
            "field lacks executable agreement for this source")
    program = base.checked_row(field, report)
    prefix = "lean.eval." + normalized + "."
    require(program["agreement"] in ("structuralKernelDefEq", "exhaustiveKernelDefEq") and
            program["domains"] == [{"adt": [prefix + record, []]}] and
            program["returns"] == base.SCALARS[field["result"]], "wrong field agreement")
    return dict(claim, agreement=program["agreement"], id=program["id"])


def declarations(batch, db):
    exe = base.REPO / ".lake/build/bin" / ("noema" + base.EXE)
    with subprocess.Popen([exe, "--db", db.resolve(strict=True), "rpc"], cwd=base.REPO,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as proc:
        evidence = {}
        try:
            serial = 0

            def read(t, name):
                nonlocal serial
                serial += 1
                params = dict(root=batch["root"], path=t["path"], module=t["module"], name=name)
                request = dict(jsonrpc="2.0", id=serial, method="lean.sourceDeclarations", params=params)
                proc.stdin.write(base.encode(request) + b"\n")
                proc.stdin.flush()
                reply = base.parse(proc.stdout.readline())
                require(reply.get("jsonrpc") == "2.0" and type(reply.get("id")) is int and
                        reply["id"] == serial and "error" not in reply, "declaration query refused")
                return reply["result"]

            for t in batch["tasks"]:
                blob = base.git(base.REPO, "cat-file", "blob", batch["commit"] + ":" + t["path"])
                normalized = digest(blob.replace(b"\r\n", b"\n"))
                for key in ("dictionary", "name"):
                    evidence[t["id"], key] = declaration(t, key, read(t, t[key]), normalized)
                evidence[t["id"], "fields"] = [
                    projection_claim(f, read(t, f["name"]), normalized)
                    for f in projections(dict(tasks=[t]))["tasks"]]
        finally:
            proc.stdin.close()
            require(proc.wait() == 0, "declaration query failed")
    return evidence


def layouts(batch, records, results):
    answers = {}
    for i, t in enumerate(batch["tasks"]):
        prefix = "lean.eval." + t["sha256"] + "." + t["domain"]["record"] + "."
        rows = [[] for _ in t["inputs"]]
        for j, label in enumerate(t["fields"]):
            fn = records[prefix + label]["defn"]["body"]["fn"]
            scrutinee, (arm,) = fn["body"]["case"]
            require(scrutinee == {"var": 0} and set(arm) == {"var"} and type(arm["var"]) is int
                    and arm["var"] == len(t["fields"]) - j - 1, "wrong field position")
            for row, scalar in zip(rows, results[f"r{i}f{j}"], strict=True):
                row.append([label, len(label) + len(" := "), scalar])
        answers[t["id"]] = rows
    validate_answers(batch, answers)
    return answers


def observe(batch, db):
    evidence = declarations(batch, db)
    fields = projections(batch)
    records, revision = tr.retrieve(fields, db)
    answers = layouts(batch, records, base.observe(fields, db))
    return answers, records, revision, evidence


def document(types, recipe):
    """Construct a Format with the explicit standard scalar instances."""
    body = "Std.Format.nil"
    for j, (ty, (label, indent, value)) in enumerate(zip(types, recipe, strict=True)):
        if j:
            body += ' ++ Std.Format.text "," ++ Std.Format.line'
        instance = "Int.instRepr" if ty == "Int" else "instRepr" + ty
        body += f'\n      ++ Std.Format.text {tr.string(label)} ++ Std.Format.text " := "'
        body += (f"\n      ++ Std.Format.group (Std.Format.nest {indent} "
                 f"(@_root_.repr {ty} _root_.{instance} {value}))")
    return 'Std.Format.bracket "{ " (' + body + ') " }"'


def source_checks(t, evidence):
    """Graph hashes cross-check the pinned compiler record. Equality below
    is checked against the actual declarations, never inferred from a hash."""
    module = tr.string(t["module"])
    owner = tr.string(t["domain"]["record"])
    dictionary, method = (tr.string(t[k]) for k in ("dictionary", "name"))
    lines = [f"""open Lean in
run_meta do
  let env ← getEnv
  let some mid := env.getModuleIdx? {module}.toName | throwError "missing module"
  let carrier := {owner}.toName
  let dict := {dictionary}.toName
  let method := {method}.toName
  let some (.defnInfo d) := env.find? dict | throwError "missing Repr dictionary"
  unless (← Meta.isInstance dict) && d.type == mkApp (mkConst ``Repr [.zero]) (mkConst carrier) &&
      d.value == mkApp2 (mkConst ``Repr.mk [.zero]) (mkConst carrier) (mkConst method) do
    throwError "wrong Repr constructor or method"
  for n in [carrier, carrier ++ `mk, dict, method] ++
      (getStructureFields env carrier).toList.map (carrier ++ ·) do
    unless env.getModuleIdxFor? n == some mid do throwError "wrong formatter dependency owner"
  let some ranges ← findDeclarationRangesCore? dict | throwError "missing deriving anchor"
  let source ← IO.FS.readFile {base.source_arg("String", t["path"])}
  let map := FileMap.ofString source
  let span := ranges.selectionRange
  unless String.Pos.Raw.extract source (map.ofPosition span.pos) (map.ofPosition span.endPos) == "Repr" do
    throwError "not a Repr deriving token" """]
    for key, var in (("dictionary", "dict"), ("name", "method")):
        claim = evidence[t["id"], key]
        axioms = ", ".join(tr.string(x) for x in claim["axioms"])
        lines.append(f"""  let some (.defnInfo c) := env.find? {var} | throwError "missing formatter"
  unless c.levelParams.isEmpty && c.safety == .safe &&
      c.type.hash.toNat == {claim["typeHash"]} && c.value.hash.toNat == {claim["bodyHash"]} &&
      toString c.type == {base.source_arg("String", claim["type"])} &&
      Lean.versionString == {base.source_arg("String", claim["compiler"])} &&
      ((← collectAxioms {var}).map (·.toString)).qsort (· < ·) == #[{axioms}] do
    throwError "formatter differs from checked compiler record" """)
    return "\n".join(lines)


def format_task(t, i, layout, answers, evidence):
    ns = "Format_" + t["id"]
    domain = t["domain"]
    typ = base.source_type(domain)
    types = domain["fields"]
    method, dictionary = ("@_root_." + t[k] for k in ("name", "dictionary"))
    observed = f"@_root_.Repr.reprPrec {typ} ({dictionary})"
    labels = t["fields"]
    variables = [f"v{j}" for j in range(len(types))]
    binders = " ".join(f"({v} : {ty})" for v, ty in zip(variables, types))
    recipe = [(f, len(f) + 4, v) for f, v in zip(labels, variables)]
    formatted = document(types, recipe)
    args = " ".join(f"x.{j+1}" for j in range(len(types)))
    ordered = ", ".join(tr.string(domain["record"] + "." + label) for label in labels)
    lines = [f"""namespace {ns}
{source_checks(t, evidence)}
theorem methodType : (fun {{α : Type}} (_ : α) => α) ({method}) = ({typ} → Nat → Std.Format) := rfl
theorem dictionaryProjection : {observed} = {method} := rfl
theorem positions : (record_fields% {typ}.mk) = [{ordered}] := rfl
def assemble {binders} : Std.Format := {formatted}
theorem source (x : {typ}) (p : Nat) : {method} x p = assemble {args} := rfl
theorem exactFormat (x : {typ}) (p : Nat) : {observed} x p = assemble {args} := rfl"""]
    checks = ["methodType", "dictionaryProjection", "positions", "source", "exactFormat"]
    reads, patterns, rewrites = [], [], []
    for j, (ty, label) in enumerate(zip(types, labels)):
        cert = f"Certificate_r{i}f{j}"
        name = f"read{j}"
        encoded = tr.encoding(ty, {})[1]
        lines.append(f"""def {name} (x : {typ}) : Outcome :=
  (Noema.run {cert}.actual 10 (callConfig {cert}.key [{layout}.pack x])).1
theorem result{j} (x : {typ}) : {name} x = .value ({encoded} (_root_.{domain["record"]}.{label} x)) := by
  unfold {name} callConfig
  rw [Noema.run]
  simp only [step, {cert}.lookup.2]
  rfl""")
        reads.append(name + " x")
        tag = base.SCALARS[ty]
        pat = f"(.ofNat v{j})" if ty == "Nat" else f"v{j}"
        patterns.append(f".value (.lit (.{tag} {pat}))")
        checks.append(f"result{j}")
        rewrites.append(f"result{j}")
    lines.append(f"""def observe (x : {typ}) : Option Std.Format :=
  match {", ".join(reads)} with
  | {", ".join(patterns)} => some (assemble {" ".join(variables)})
  | {", ".join("_" for _ in types)} => none
theorem agreement (x : {typ}) (p : Nat) : observe x = some ({observed} x p) := by
  unfold observe
  rw [{", ".join(rewrites)}]
  rfl""")
    checks.append("agreement")
    for k, ((record, p), recipe) in enumerate(zip(t["inputs"], answers[t["id"]], strict=True)):
        values = [(name, indent, base.source_arg(ty, value))
                  for ty, (name, indent, value) in zip(types, recipe, strict=True)]
        point = document(types, values)
        lines.append(f"""theorem sample{k} : {observed} {base.source_arg(domain, record)} {p} =
    {point} := rfl""")
        checks.append(f"sample{k}")
    return tr.finish(ns, lines, checks)


def generate(batch, records, answers, evidence):
    validate_answers(batch, answers)
    source, names = tr.generate(projections(batch), records, True)
    layouts = {}
    for i, t in enumerate(batch["tasks"]):
        key = (t["sha256"], t["domain"]["record"])
        layout = layouts.setdefault(key, "Layout_" + str(len(layouts)))
        proof, labels = format_task(t, i, layout, answers, evidence)
        source += (proof + "\n").encode()
        names.extend(labels)
    return source, names


def reveal(path, role, batch, pin, batch_hash):
    raw = path.read_bytes()
    require(digest(raw) == pin, "answer commitment changed")
    record = base.parse(raw)
    require(set(record) == {"role", "salt", "answers", "batch"} and record["role"] == role
            and record["batch"] == batch_hash and re.fullmatch("[0-9a-f]{64}", record["salt"]),
            "invalid commitment")
    validate_answers(batch, record["answers"])
    return record["answers"]


def verify(args, batch, batch_hash):
    require(not os.path.lexists(args.out) and not args.out.resolve().is_relative_to(base.REPO),
            "choose a new proof directory outside the repository")
    review = None
    if args.mode == "judge":
        require(args.pins[0] == batch_hash, "batch commitment changed")
        review = reveal(args.reviewer, "reviewer", batch, args.pins[1], batch_hash)
        sealed = reveal(args.producer, "producer", batch, args.pins[2], batch_hash)
    answers, records, revision, evidence = observe(batch, args.db)
    differences = []
    if review is not None:
        require(base.encode(answers) == base.encode(sealed), "live replay changed")
        differences = [dict(id=k, case=i) for k in review for i, v in enumerate(review[k])
                       if base.encode(v) != base.encode(answers[k][i])]
    source, names = generate(batch, records, answers, evidence)
    _, report = tr.check_source(batch, source, names, True)
    # Preserve the codec's original object order. A canonicalized sort can
    # change the JSON values whose round trips the kernel just checked.
    objects = json.dumps(records, ensure_ascii=True, separators=(",", ":")).encode()
    declarations = {t["id"]: {k: evidence[t["id"], k] for k in ("name", "dictionary", "fields")}
                    for t in batch["tasks"]}
    for claim, task in zip(report["claims"], batch["tasks"], strict=True):
        claim["fields"] = task["fields"]
    report.update(ok=not differences, batchSha256=batch_hash, storeRevision=revision,
                  objectsSha256=digest(objects), declarations=declarations,
                  projectionPrograms=[t["name"] for t in projections(batch)["tasks"]],
                  scope="All input records and precedences. Exact Std.Format equality for the source "
                        "method, dictionary and a Lean formatter using stored Noema projections. "
                        "No stored formatter or dictionary execution is claimed.",
                  samples=sum(map(len, answers.values())), reviewAttempted=review is not None,
                  differences=differences, pins=getattr(args, "pins", None))
    args.out.mkdir()
    (args.out / "FormatProofs.lean").write_bytes(source)
    (args.out / "objects.json").write_bytes(objects)
    (args.out / "report.json").write_text(json.dumps(report, indent=2), encoding="utf8")
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    modes = parser.add_subparsers(dest="mode", required=True)
    for mode in ("questions", "observe", "seal", "judge", "prove"):
        cmd = modes.add_parser(mode)
        cmd.add_argument("batch", type=Path)
        if mode in ("observe", "seal"):
            cmd.add_argument("out", type=Path)
        if mode in ("observe", "judge", "prove"):
            cmd.add_argument("--db", type=Path, required=True)
        if mode == "judge":
            cmd.add_argument("reviewer", type=Path)
            cmd.add_argument("producer", type=Path)
            cmd.add_argument("--pins", nargs=3, required=True)
        if mode in ("judge", "prove"):
            cmd.add_argument("--allow-build", action="store_true", required=True)
            cmd.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    raw = args.batch.read_bytes()
    batch = base.parse(raw)
    validate(batch)
    if args.mode == "questions":
        print(base.encode([{k: t[k] for k in ("id", "spec", "inputs")} for t in batch["tasks"]]).decode())
    elif args.mode == "seal":
        answers = base.parse(sys.stdin.buffer.read())
        validate_answers(batch, answers)
        base.seal(args.out, "reviewer", digest(raw), answers)
    elif args.mode == "observe":
        base.seal(args.out, "producer", digest(raw), observe(batch, args.db)[0])
    else:
        report = verify(args, batch, digest(raw))
        print(json.dumps(report))
        return 0 if report["ok"] else 1
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ValueError, KeyError, OSError, TypeError, IndexError, RecursionError) as exc:
        print(json.dumps(dict(ok=False, error=str(exc))))
        sys.exit(1)
