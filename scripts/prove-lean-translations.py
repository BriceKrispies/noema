"""Generate kernel-checked, all-input theorems for selected stored Lean translations.

Run from a clean, trusted checkout after building noemacli. Pass a check-blind-lean
batch, its SQLite store and a new output directory. The proof uses NO sampled inputs.
Example: python scripts/prove-lean-translations.py batch.json --db project.db --out proofs --allow-build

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
        return ".str " + string(v)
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


def retrieve(batch, db):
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
                report = rpc("lean.sourceDeclarations", root=batch["root"], path=task["path"], name=task["name"])
                require(report["sources"] == [{k: task[k] for k in ("path", "module", "sha256")}],
                        "different compiler source")
                row, = report["checkedDefinitions"]
                key = "lean.eval." + task["sha256"] + "." + task["name"]
                require(row["id"] == key and row["module"] == task["module"] and row["name"] == task["name"],
                        "wrong executable binding")
                pending = [key]
                while pending:
                    oid = pending.pop()
                    if oid in records:
                        continue
                    record = rpc("object.get", id=oid)
                    if revision is None:
                        revision = record["rev"]
                    require(record["rev"] == revision and record["id"] == oid and record["kind"] == "defn",
                            "mixed revisions or invalid reference")
                    obj = record["object"]
                    require(set(obj) == {"defn"}, "unexpected stored object")
                    records[oid] = obj
                    pending.extend(references(obj))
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


def proof_task(t, records):
    ns = "Certificate_" + t["id"]
    src = "_root_." + t["name"]
    prefix = "lean.eval." + t["sha256"] + "."
    key = prefix + t["name"]
    obj = records[key]
    fn = obj["defn"]["body"]["fn"]
    body = fn["body"]
    ids = [key]
    domain = t["domain"]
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
    elif domain == ["Nat", "Nat"] and t["result"] == "Nat":
        binders, variables = "(x y : Nat)", "x y"
        args, out = "[natValue x, natValue y]", f"natValue ({src} x y)"
        code = f"""  refine binary_run h0 rfl ?_
  unfold {src}
  exact {term(body['fn']['body'])}"""
    elif domain == "Nat" and t["result"] == "Nat":
        binders, variables = "(x : Nat)", "x"
        args, out = "[natValue x]", f"natValue ({src} x)"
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
    lines += [f"""theorem agreement (P : Program) {hypotheses} {binders} :
    ∃ n, (Noema.run P n {config}).1 = .value ({out}) := by
{code}

def actual := (Snapshot.ofList [{', '.join(entries)}]).toProgram
theorem stored {binders} :
    ∃ n, (Noema.run actual n {config}).1 = .value ({out}) :=
  agreement actual {' '.join(['(by rfl)'] * len(ids))} {variables}

theorem bounded (P : Program) {hypotheses} {binders} (v : Value)
    (accepted : LeanElab.BoundedEval.run P {config} = some v) :
    v = {out} := by
  obtain ⟨_, hv⟩ := LeanElab.BoundedEval.run_sound accepted
  exact call_unique (agreement P {proofs} {variables}) hv"""]
    checks += ["agreement", "stored", "bounded"]
    lines.extend("#print axioms " + name for name in checks)
    lines.append("end " + ns)
    return "\n".join(lines), [ns + "." + name for name in checks]


def generate(batch, records):
    modules = sorted({t["module"] for t in batch["tasks"]} | {
        "Noema.Api.Codec", "Noema.Ingest.Translation", "Noema.Ingest.MapSemantics",
        "Noema.Ingest.PrimitiveSemantics", "LeanElab.BoundedEval"})
    lines = ["import " + m for m in modules]
    lines += ["open Noema Noema.Ingest Noema.Parallel", "set_option autoImplicit false",
              "set_option maxRecDepth 4000", "set_option maxHeartbeats 2000000"]
    names = []
    for t in batch["tasks"]:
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
    require(len(rows) == len(names), "incomplete axiom report")
    used = set()
    for name, row in zip(names, rows):
        if row == f"'{name}' does not depend on any axioms":
            continue
        m = re.fullmatch(re.escape(f"'{name}' depends on axioms: ") + r"\[([a-zA-Z0-9., ]+)\]", row)
        require(m, "unexpected axiom report: " + row[:200])
        used.update(m[1].split(", "))
    require(used <= {"propext", "Classical.choice", "Quot.sound"}, "unexpected proof assumptions")
    return sorted(used)


def verify(batch, records):
    source, names = generate(batch, records)
    modules = {t["module"] for t in batch["tasks"]}
    library = {"Noema.Parallel.BigStep", "Noema.Api.Codec"}
    rules = {}
    with base.clean_build(batch, sorted(modules | library)) as (root, lean, env, version):
        for path in RULES:
            rel = Path(path.removeprefix("plugins/lean/"))
            name = ".".join(rel.with_suffix("").parts)
            require(name not in modules, "target would be shadowed by a verifier module")
            rule = base.REPO / path
            rules[path] = digest(rule.read_bytes())
            out = Path(env["LEAN_PATH"]) / rel.with_suffix(".olean")
            out.parent.mkdir(parents=True, exist_ok=True)
            require(out.resolve() == out, "indirect output path")
            base.run(root, lean, "-t0", "-DwarningAsError=true", "-R", rule.parents[len(rel.parts)-1],
                     "-o", out, rule, env=env)
            require(digest(rule.read_bytes()) == rules[path], "rule source changed during verification")
        rows = base.run(root, lean, "-t0", "-DwarningAsError=true", "--stdin",
                        env=env, data=source).decode().splitlines()
        axioms = audit(rows, names)
    return source, dict(lean=version, rules=rules, axioms=axioms, theorems=names,
                        proofSha256=digest(source), commit=batch["commit"], root=batch["root"],
                        claims=[{k: t[k] for k in ("id", "module", "name", "domain", "result", "sha256")}
                                for t in batch["tasks"]],
                        scope="All inputs for the listed stored definitions and encodings. "
                              "A bounded evaluation may refuse. No claim about other translations.")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("batch", type=Path)
    parser.add_argument("--db", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--allow-build", action="store_true", required=True,
                        help="authorize building the trusted pinned checkout and verification modules")
    args = parser.parse_args()
    require(not os.path.lexists(args.out) and not args.out.resolve().is_relative_to(base.REPO),
            "choose a new output directory outside the project")
    raw = args.batch.read_bytes()
    batch = base.parse(raw)
    base.validate(batch)
    records, revision = retrieve(batch, args.db)
    source, report = verify(batch, records)
    objects = json.dumps(records, ensure_ascii=True, separators=(",", ":")).encode()
    report.update(batchSha256=digest(raw), objectsSha256=digest(objects), storeRevision=revision, ok=True)
    args.out.mkdir()
    (args.out / "TranslationProofs.lean").write_bytes(source)
    (args.out / "objects.json").write_bytes(objects)
    (args.out / "report.json").write_bytes(json.dumps(report, indent=2).encode())
    print(json.dumps(report))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, TypeError, KeyError, IndexError, RecursionError) as exc:
        print(json.dumps(dict(ok=False, error=str(exc))))
        sys.exit(1)
