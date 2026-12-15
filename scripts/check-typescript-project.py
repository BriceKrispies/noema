"""Check the Quarry web project against git, tsc and a contained Node reference."""
import hashlib
import io
import json
import os
from pathlib import Path
import re
import runpy
import subprocess
import struct
import tempfile
import zipfile


def run(*args, ok=True):
    proc = subprocess.run(args, capture_output=True, timeout=490)
    if (proc.returncode == 0) != ok:
        raise ValueError((args[:3], proc.returncode, (proc.stderr + proc.stdout)[-2000:]))
    return proc.stdout.decode("utf-8")


def digest(data):
    return hashlib.sha256(data).hexdigest()


def main():
    repo = Path(__file__).resolve().parents[1]
    binary = Path(os.environ.get("NOEMA_BIN_DIR", repo / ".lake/build/bin"))
    prefix = binary / ("noema-ts.exe" if os.name == "nt" else "noema-ts")
    query = binary / ("noema-query.exe" if os.name == "nt" else "noema-query")
    lib = Path(os.environ.get("TSLIB", Path(os.environ.get("APPDATA", "")) / "npm/node_modules/typescript/lib"))
    pins = json.loads((repo / "plugins/typescript/pins.json").read_text())["typescript"]["files"]
    if digest((lib / "tsc.js").read_bytes()) != pins["lib/tsc.js"]:
        raise ValueError("reference compiler differs from its reviewed pin")
    packed = subprocess.check_output(["git", "-C", repo, "archive", "--format=zip", "HEAD", "corpus/web"])
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        with zipfile.ZipFile(io.BytesIO(packed)) as archive:
            archive.extractall(tmp)
        original = tmp / "corpus/web"
        db = tmp / "project.db"
        cmd = [prefix, "project"]
        def use(action, *extra, ok=True):
            flags = ["--repo", "quarry-web", "--db", db, "--tslib", lib]
            return run(*cmd, action, *flags, *extra, ok=ok)

        def compile_project(root, out):
            run("node", lib / "tsc.js", "-p", root / "tsconfig.json", "--outDir", out)
            return {p.relative_to(out).as_posix(): p.read_bytes() for p in out.rglob("*") if p.is_file()}

        def scalar(id_suffix):
            shell = binary / ("noema.exe" if os.name == "nt" else "noema")
            def rpc(method, args):
                return json.loads(run(shell, "--db", db, "call", method, json.dumps(args)))["result"]
            objects = rpc("object.list", {"prefix": "ts.project.constant:quarry-web:src/fees/flags.ts",
                                          "limit": 100})["objects"]
            oid, = [row["id"] for row in objects if row["id"].endswith(id_suffix)]
            result = rpc("expr.eval", {"expr": {"ref": [oid, []]}})["result"]
            if result["outcome"] != "value":
                raise ValueError(result)
            return struct.unpack(">d", result["value"]["f64bits"].to_bytes(8, "big"))[0]

        cases = tmp / "enum-cases.tsv"
        cases.write_text("".join(f"case-{v}\tsrc/fees/flags.ts:toolClassName\tnum:{struct.pack('>d',v).hex()}\n"
                                 for v in (3,7)), encoding="ascii")

        def machine(expected, include_corpus=False):
            inputs = cases
            if include_corpus:
                agreement = repo / "plugins/typescript/agreement"
                inputs = tmp / "project-cases.tsv"
                inputs.write_bytes((agreement / "web.cases.tsv").read_bytes().rstrip(b"\r\n") + b"\n" + cases.read_bytes())
            rows = [json.loads(s) for s in use("observe", "--cases", inputs).splitlines()]
            if include_corpus:
                golden = [line.split("\t", 1) for line in (agreement / "web.node.tsv").read_text(encoding="utf8").splitlines()]
                observed = [[r["id"], r["outcome"]] for r in rows[:-2]]
                if observed != golden:
                    differences = [(a[0], b[0]) for a, b in zip(observed, golden) if a != b]
                    raise ValueError(("stored corpus differs from recorded Node", len(observed), len(golden), differences[:12]))
                print(f"Stored corpus matched all {len(golden)} recorded Node cases.", flush=True)
                rows = rows[-2:]
            want = ["str:" + s.encode("utf-16-be").hex() for s in expected]
            if [row["outcome"] for row in rows] != want or [row["id"] for row in rows] != ["case-3", "case-7"]:
                raise ValueError(("lowered function disagrees with Node", rows, expected))

        result = json.loads(use("ingest", "--root", original).splitlines()[-1])
        # Everything below runs against a new store populated from native
        # clauses. The old database never supplies a source file to the writer.
        restore = runpy.run_path(str(repo / "plugins/typescript/adversarial/semantic/restore.py"))["restore_project"]
        restored = tmp / "restored.db"
        report = restore(binary, db, restored, tmp / "clauses")
        db = restored
        print("Restored Quarry from native clauses.", report.splitlines()[0], flush=True)
        original_js = compile_project(original, tmp / "initial-js")
        emitted = {"/project/dist/" + name: digest(data) for name, data in original_js.items()}
        if emitted != result["outputs"]:
            raise ValueError("compiler output hashes from ingestion differ from standalone tsc")
        baseline = tmp / "baseline"
        use("write", "--out", baseline)
        files = {p.relative_to(baseline) for p in baseline.rglob("*") if p.is_file()}
        roots = run("node", lib / "tsc.js", "--listFilesOnly", "-p", original / "tsconfig.json").splitlines()
        expected = {Path(p).relative_to(original) for p in roots if Path(p).is_relative_to(original)}
        expected.add(Path("tsconfig.json"))
        if expected != files or result["files"] != len(expected):
            raise ValueError(("compiler and store file sets differ", expected ^ files))
        listing = run(query, "--db", db, "--repo", "quarry-web", "file-census").splitlines()
        source_forms = {Path(row[0]): row[1] for row in (line.split("\t") for line in listing) if len(row) >= 2}
        if source_forms != {p: "plugin-source" for p in expected}:
            raise ValueError(("query census differs from the stored project inputs", source_forms))
        literal_hits = run(query, "--db", db, "--repo", "quarry-web", "literals", "60", "15")
        if "allSlots" not in literal_hits or "src/availability.ts" not in literal_hits:
            raise ValueError(("missing numeric literals in the loop body", literal_hits))
        bodies = run(query, "--db", db, "--repo", "quarry-web", "datalog", "-e",
                     'methods(F,H) :- construct(F,"FunctionDeclaration","src/availability.ts",_,_), body(F,H). ? methods(F,H).')
        fingerprints = [line.split("\t")[-1] for line in bodies.splitlines() if "\t" in line]
        if len(fingerprints) != 3 or len(set(fingerprints)) != 3:
            raise ValueError(("distinct function bodies need distinct token hashes", bodies))
        for p in files:
            if (original / p).read_bytes() != (baseline / p).read_bytes():
                raise ValueError(f"writer differs from git: {p}")
        if compile_project(baseline, tmp / "baseline-js") != original_js:
            raise ValueError("tsc emitted different bytes from the reconstructed project")
        use("verify")
        print(f"{len(files)} exact project inputs, {len(original_js)} identical compiler outputs.", flush=True)
        def check_census(name, census):
            def counts(prefix):
                row, = [s for s in census if s.startswith(prefix + " ")]
                return {k: int(v) for k, v in re.findall(r"([\w-]+)=(\d+)", row)}
            program, evidence, nodes = [counts(k) for k in ("CENSUS", "EVIDENCE", "NODES")]
            if (sum(nodes.values()) != program["nodes"] or sum(evidence.values()) != program["constructs"]
                    or program["translated"] + program["refused"] != program["functions"]):
                raise ValueError(("inconsistent language coverage", program, evidence, nodes))
            if evidence["refused"] or nodes["refused"] or any(s.startswith(("REFUSED ", "UNTYPED ")) for s in census):
                raise ValueError((name, "must lower without refusals", evidence, nodes))
            return program, evidence, nodes

        program, evidence, nodes = check_census("Quarry", use("census").splitlines())
        print("Stored runtime coverage:", json.dumps({"program": program, "evidence": evidence, "nodes": nodes}), flush=True)
        if scalar("Weekend") != 1 or scalar("Plasma") != 3:
            raise ValueError("reference machine did not reproduce original enum values")
        machine(["Plasma", "class 7"], include_corpus=True)
        # Exercise the same path through the store on adversarial inputs. The
        # independent Node recordings include request order and callback identity.
        for name in ("effect-order", "promise-constructor", "promise-resolve",
                     "async-callbacks", "call-references"):
            fixture = repo / "plugins/typescript/fixtures" / name
            args = ["--repo", name, "--db", tmp / f"{name}.db", "--tslib", lib]
            run(*cmd, "ingest", *args, "--root", fixture)
            _, coverage, _ = check_census(name, run(*cmd, "census", *args).splitlines())
            if name in ("async-callbacks", "call-references") and coverage["host-relative"]:
                raise ValueError((name, "challenge must run independently of the host", coverage))
            observations = run(*cmd, "observe", *args, "--cases", fixture / "cases.tsv")
            actual = [[r["id"], r["outcome"]] for r in map(json.loads, observations.splitlines())]
            expected = [line.split("\t", 1) for line in (fixture / "node.tsv").read_text(encoding="utf8").splitlines()]
            # Two deliberate thenable probes fall outside native Promise support.
            # Their Node answers stay intact. Only that precise refusal is accepted.
            negatives = {"t05", "t24"} if name == "promise-resolve" else set()
            if not negatives.issubset({key for key, _ in expected}):
                raise ValueError((name, "missing thenable probe"))
            expected = [[key, "fail:js.refused.promise-thenable" if key in negatives else value]
                        for key, value in expected]
            if not expected or actual != expected:
                raise ValueError((name, "stored execution differs from Node", len(actual), len(expected),
                                  [(a, b) for a, b in zip(actual, expected) if a != b][:3]))
            print(f"{name} matched {len(expected) - len(negatives)} Node cases and {len(negatives)} expected refusals.", flush=True)
        callers = run(query, "--db", db, "callers", "allSlots")
        if "slotGrid" not in callers:
            raise ValueError(("missing direct caller", callers))
        shorthand = run(query, "--db", db, "datalog", "-e",
                        'uses(D) :- fact("reads",_,D,_,"src/pages/index-page.ts",_), '
                        'contains(D,"minutesViaWorker/Parameter"), ends_with(D,":startsAt"). ? uses(D).')
        if ":startsAt" not in shorthand:
            raise ValueError(("missing lexical read in the worker request shorthand", shorthand))
        # From this point every edit and write uses the database by itself.
        original.rename(tmp / "detached-input")
        flags_path = "src/fees/flags.ts"
        use("set-constant", "--file", flags_path, "--symbol", "FeeFlag.Weekend", "--value", "8")
        use("set-constant", "--file", flags_path, "--symbol", "ToolClassId.Plasma", "--value", "7")
        use("verify")
        if scalar("Weekend") != 8 or scalar("Plasma") != 7:
            raise ValueError("reference machine did not reproduce edited enum values")
        machine(["class 3", "Plasma"])
        edited = tmp / "edited"
        use("write", "--out", edited)
        for f in files:
            before = (baseline / f).read_bytes()
            expected_bytes = before
            if f.as_posix() == flags_path:
                expected_bytes = before.replace(b"Weekend = 1", b"Weekend = 8").replace(b"Plasma = 3", b"Plasma = 7")
            if (edited / f).read_bytes() != expected_bytes:
                raise ValueError(f"edit changed unrelated source: {f}")
        edited_js = compile_project(edited, tmp / "edited-js")
        dependent = "pages/index-page.js"
        if original_js[dependent] == edited_js[dependent] or b"8 /* FeeFlag.Weekend */" not in edited_js[dependent]:
            raise ValueError("reference compiler did not propagate the changed flag to callers")
        observe = """const vm=require('node:vm'),fs=require('node:fs');(async()=>{
          const m=new vm.SourceTextModule(fs.readFileSync(process.argv[1],'utf8'),{
            context:vm.createContext(Object.create(null),{codeGeneration:{strings:false,wasm:false}})});
          await m.link(()=>{throw Error('unexpected module dependency')}); await m.evaluate({timeout:1000});
          console.log(JSON.stringify([m.namespace.toolClassName(3),m.namespace.toolClassName(7)]));})();"""
        for build, expect in [("baseline-js", ["Plasma", "class 7"]), ("edited-js", ["class 3", "Plasma"])]:
            if json.loads(run("node", "--experimental-vm-modules", "-e", observe, tmp / build / "fees/flags.js")) != expect:
                raise ValueError("runtime results differed for the selected enum edit")
        decl_path = Path("src/availability.ts")
        use_path = Path("src/pages/tool-page.ts")
        lines = (edited / decl_path).read_text(encoding="utf8").splitlines()
        location, = [f"{i}:{line.index('slotGrid')+1}" for i, line in enumerate(lines, 1)
                     if "export function slotGrid(" in line]
        use("rename", "--file", decl_path.as_posix(), "--at", location, "--name", "availabilityGrid")
        use("verify")
        renamed = tmp / "renamed"
        use("write", "--out", renamed)
        for f in files:
            before = (edited / f).read_bytes()
            exact = before.replace(b"slotGrid", b"availabilityGrid") if f in (decl_path, use_path) else before
            if (renamed / f).read_bytes() != exact:
                raise ValueError(f"cross-module rename changed unrelated source in {f}")
        new_callers = run(query, "--db", db, "callers", "allSlots")
        if "availabilityGrid" not in new_callers or ":slotGrid " in new_callers:
            raise ValueError(("query returned stale graph after rename", new_callers))
        old = "ToolClassId[id]"
        new = "ToolClassId[id + 1]"
        lines = (renamed / flags_path).read_text(encoding="utf8").splitlines()
        at, = [f"{i}:{line.index(old)+1}" for i, line in enumerate(lines, 1) if old in line]
        expression = ["--file", flags_path, "--at", at]
        use("replace-expression", *expression, "--old", old, "--expression", new)
        shifted = tmp / "shifted"
        use("write", "--out", shifted)
        for f in files:
            before = (renamed / f).read_bytes()
            exact = before.replace(old.encode(), new.encode()) if f.as_posix() == flags_path else before
            if (shifted / f).read_bytes() != exact:
                raise ValueError(f"expression edit changed unrelated source in {f}")
        compile_project(shifted, tmp / "shifted-js")
        shifted_values = json.loads(run("node", "--experimental-vm-modules", "-e", observe, tmp / "shifted-js/fees/flags.js"))
        if shifted_values != ["class 3", "class 7"]:
            raise ValueError(("standalone Node produced unexpected edited results", shifted_values))
        machine(shifted_values)
        def read():
            return json.loads(run(prefix, "project-read", "--db", db, "--repo", "quarry-web"))
        prior = read()
        use("set-constant", "--file", flags_path, "--symbol", "FeeFlag.Weekend", "--value", '"eight"', ok=False)
        use("set-constant", "--file", flags_path, "--symbol", "FeeFlag.Weekend", "--value", "2", "--base", "0", ok=False)
        use("replace-expression", *expression, "--old", new, "--expression", "false", ok=False)
        use("replace-expression", *expression, "--old", new, "--expression", '"first"; return "second"', ok=False)
        if prior != read():
            raise ValueError("rejected edit changed the database")
        challenge = repo / "plugins/typescript/adversarial/query/r2/project"
        blind_db = tmp / "mapped.db"
        run(prefix, "project", "ingest", "--root", challenge, "--repo", "mapped", "--db", blind_db, "--tslib", lib)
        program = ('props(V) :- construct(S,"TypeAliasDeclaration","src/summary.ts",_,_), '
                   'ends_with(S,":Gauge"), fact("checker-property",S,V,_,_,_). ? props(V) order by V.')
        names = run(query, "--db", blind_db, "datalog", "-e", program).splitlines()
        if [line for line in names if line and not line.startswith(("###","("))] != ["baseline", "peak"]:
            raise ValueError(("named properties of the instantiated mapped type differ from the checker", names))
        cases.write_text("probe\tsrc/summary.ts:printPacket\t"
                         "rec:{006b0069006e0064=str:0063006f0075006e0074,0075006e006900740073=num:4010000000000000}\n",
                         encoding="ascii")
        actual = json.loads(run(prefix, "project", "observe", "--repo", "mapped", "--db", blind_db,
                                "--tslib", lib, "--cases", cases))
        if actual["outcome"] == "stuck:unknown definition":
            if not actual.get("refusal", "").startswith("js.refused.") or not actual.get("location"):
                raise ValueError(("missing lowering diagnostic for an uncallable stored definition", actual))
        duel = challenge.parents[1] / "duel"
        run("node", duel / "oracle.cjs", lib)
        expected = json.loads((duel / "key.json").read_bytes())
        duel_db = tmp / "duel.db"
        run(prefix, "project", "ingest", "--root", duel / "project", "--repo", "trial", "--db", duel_db, "--tslib", lib)

        def values(program):
            rows = run(query, "--db", duel_db, "--repo", "trial", "datalog", "-e", program).splitlines()
            return [line for line in rows if line and not line.startswith(("###", "("))]

        fields = values('props(P) :- construct(V,"VariableDeclaration","counter.ts",_,_), ends_with(V,":columns"), '
                        'fact("type-declaration",V,D,_,_,_), fact("checker-property",D,P,_,_,_). ? props(P) order by P.')
        if fields != expected["Q06"]:
            raise ValueError(("declared properties differ from checker", fields))
        sigs = values('s(N,T,L) :- fact_span("signature-count",S,N,_,_,"counter.ts",L,C,EL,EC), '
                      'fact_span("signature-return-type",S,T,_,_,"counter.ts",L,C,EL,EC), '
                      'fact_span("signature",S,D,_,_,"counter.ts",L,C,EL,EC), contains(D,":seal"). ? s(N,T,L) order by L.')
        signatures = [line.split("\t") for line in sigs]
        if [(int(n), json.loads(t)) for n, t, _ in signatures] != [(expected["Q09"], t) for t in expected["Q07"]]:
            raise ValueError(("public overload counts and selected returns differ from checker", sigs))
        targets = values('targets(Site,Decl) :- fact("calls",_,D,_,"counter.ts",Site), '
                         'construct(D,"FunctionDeclaration","ledger.ts",Decl,_), contains(D,":seal"). '
                         '? targets(Site,Decl) order by Site.')
        if targets != ["28\t9", "29\t9"]:
            raise ValueError(("overloaded calls must reach the implementation", targets))
        calls = [("Q05", "dialReading", 3), ("Q10", "finish", 4), ("west", "routeWest", -2), ("east", "routeEast", -2)]
        cases.write_text("".join(f"{i}\tcounter.ts:{f}\tnum:{struct.pack('>d', x).hex()}\n" for i, f, x in calls),
                         encoding="ascii")
        observed = run(prefix, "project", "observe", "--repo", "trial", "--db", duel_db, "--tslib", lib, "--cases", cases)
        rows = [json.loads(line) for line in observed.splitlines()]
        outcomes = [expected["Q05"], expected["Q10"], *map(int, expected["Q12"])]
        if [(r["id"], r["outcome"]) for r in rows] != [
                (case[0], "num:" + struct.pack(">d", value).hex()) for case, value in zip(calls, outcomes)]:
            raise ValueError(("stored dispatch differs from fresh Node", rows))
        holdout = duel.with_name("holdout")
        run("node", holdout / "oracle.cjs", lib)
        expected_index = json.loads((holdout / "key.json").read_bytes())["Q03"]
        run(prefix, "project", "ingest", "--root", holdout / "project", "--repo", "holdout", "--db", duel_db, "--tslib", lib)
        index = run(query, "--db", duel_db, "--repo", "holdout", "datalog", "-e",
                    'result(T) :- construct(V,"VariableDeclaration","forms.ts",_,_), ends_with(V,":packet"), '
                    'fact("type-declaration",V,D,_,_,_), fact("index-signature",D,I,_,_,_), '
                    'fact("index-key-type",I,"string",_,_,_), fact("index-value-type",I,T,_,_,_). ? result(T).')
        if [v for v in index.splitlines() if v and not v.startswith(("###", "("))] != [expected_index]:
            raise ValueError(("index signature value differs from the pinned checker", index))
        print(f"{len(files)} exact compiler inputs, {len(original_js)} identical compiler outputs. "
              "Caller lookup, two scalar edits, a cross-file rename, a function expression edit, dependent emission, "
              "six independently observed runtime outcomes, and rollback passed.")


if __name__ == "__main__":
    main()
