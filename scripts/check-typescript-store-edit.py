"""Drive the native query and transactional editor against an independently frozen Quarry trial.

Run with Python 3.9+, the built noema-ts and noema-query in NOEMA_BIN_DIR
(default .lake/build/bin), and the pinned compiler's lib directory in TSLIB.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import io
import json
import os
from pathlib import Path
import shutil
import sqlite3
import subprocess
import tempfile
import time
import zipfile


REPO = Path(__file__).resolve().parents[1]
FIXTURE = REPO / "plugins/typescript/adversarial/edit"
# Git objects for corpus/web/src and corpus/web/tsconfig.json in the frozen trial.
SOURCE_TREE = "6df2227d2d3a2b5f5fc34f7ef653a7fdb72eb98c"
CONFIG_BLOB = "e85bb97877a1d90957005c2468021ff0aca4266c"
COMMITMENT = "3d7a9c0f14b82e752cd07113d966015db8b8d500edc441cc30803b0359388b67"
SETTINGS = "src/settings.ts"
OLD = "weekendDays"
NEW = "parseWeekendDays"


def run(*args, refusal=None, env=None, stdin=None):
    result = subprocess.run(args, cwd=REPO, capture_output=True, encoding="utf-8", env=env, input=stdin, timeout=120)
    if refusal is not None:
        if result.returncode == 0 or refusal not in result.stderr:
            raise ValueError(f"Expected refusal {refusal!r} for {args[:5]}, got {result.stderr}")
    elif result.returncode:
        raise ValueError(f"{args[:5]} failed ({result.returncode})\n{result.stderr}\n{result.stdout[-3000:]}")
    return result.stdout


def check_commitment():
    manifest = (FIXTURE / "referee/commitment.sha256").read_bytes()
    if hashlib.sha256(manifest).hexdigest() != COMMITMENT:
        raise ValueError("Trial commitment differs from the frozen SHA-256")
    for line in manifest.decode("ascii").splitlines():
        expected, name = line.split("  ", 1)
        if hashlib.sha256((FIXTURE / name).read_bytes()).hexdigest() != expected:
            raise ValueError(f"Frozen trial file changed: {name}")


def materialize(root):
    packed = subprocess.check_output(["git", "archive", "--format=zip", SOURCE_TREE], cwd=REPO)
    with zipfile.ZipFile(io.BytesIO(packed)) as archive:
        archive.extractall(root / "src")
    config = subprocess.check_output(["git", "cat-file", "blob", CONFIG_BLOB], cwd=REPO)
    (root / "tsconfig.json").write_bytes(config)
    overlay = FIXTURE / "referee/overlay"
    for item in overlay.rglob("*"):
        if item.is_file():
            output = root / item.relative_to(overlay)
            if output.exists():
                raise ValueError(f"Overlay would replace corpus input: {output}")
            output.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(item, output)


def contents(root):
    return {p.relative_to(root).as_posix(): p.read_bytes() for p in root.rglob("*") if p.is_file()}


class NativeProject:
    def __init__(self, tmp, name, binaries, lib):
        suffix = ".exe" if os.name == "nt" else ""
        self.ts = binaries / ("noema-ts" + suffix)
        self.query = binaries / ("noema-query" + suffix)
        self.flags = ["--db", tmp / (name + ".db"), "--repo", name]
        self.lib = lib
        self.plan = tmp / (name + "-plan.json")

    def project(self, command, *args, **kwargs):
        return run(self.ts, "project", command, *self.flags, "--tslib", self.lib, *args, **kwargs)

    def calls(self, symbol, file, *extra, **kwargs):
        return run(self.query, *self.flags, "call-sites", symbol, "--file", file, *extra, **kwargs)

    def edit(self, steps, *args, **kwargs):
        self.plan.write_text(json.dumps(steps), encoding="utf-8")
        return self.project("edit", "--plan", self.plan, *args, **kwargs)

    def snapshot(self):
        # Compare the public revision and every native writer result.
        state = json.loads(run(self.ts, "project-read", *self.flags))
        return state["base"], {row["path"]: row["rendered"] for row in state["files"]}


def regression_queries_and_rollback(tmp, api, config):
    source = tmp / "coordinates"
    shutil.copytree(FIXTURE / "coordinates", source)
    (source / "tsconfig.json").write_bytes(config)
    client_bytes = (source / "src/client.ts").read_bytes().replace(b"\r\n", b"\n").replace(b"\n", b"\r\n")
    (source / "src/client.ts").write_bytes(client_bytes)
    old_base, _ = api.snapshot()
    api.project("ingest", "--root", source)
    baseline = api.snapshot()
    decl, client = "src/library.ts", "src/client.ts"
    source.rename(tmp / "detached-coordinates")
    shown = subprocess.check_output([api.ts, "project", "show", *api.flags, "--file", client], timeout=30)
    if shown != client_bytes:
        raise ValueError("Single-file show changed UTF-8 source bytes or CRLF line endings")
    run(api.ts, "project", "show", *api.flags, "--file", client, "--base", str(old_base),
        refusal="stale project revision")
    rows = json.loads(api.calls("measure", decl, "--also-prefix", "measure"))["calls"]
    # The astral symbol takes two UTF-16 code units before either callee.
    line = '  return ["ðŸ› ", read(1), measureCallback(2)];'
    def position(token):
        return 1 + len(line[:line.index(token)].encode("utf-16-le")) // 2
    expected = [(client, 4, position("read"), "read", "target"),
                (client, 4, position("measureCallback"), "measureCallback", "other")]
    fields = ("file", "line", "column", "callee", "kind")
    actual = [tuple(row[k] for k in fields) for row in rows]
    if sorted(actual) != sorted(expected):
        raise ValueError(f"Wrong aliased or callback call sites: {actual}")
    api.calls("repeated", client, refusal="ambiguous declaration repeated")
    api.calls("absent", client, refusal="no declaration named absent")

    rename = {"op": "rename", "file": decl, "symbol": "measure", "name": "estimate"}
    for symbol, count in [("repeated", 2), ("absent", 0)]:
        api.edit([{**rename, "file": client, "symbol": symbol}], refusal=f"for {symbol}, found {count}")
    failed_checkout = tmp / "failed-checkout"
    missing_expression = {"op": "replace-expression", "file": decl, "symbol": "estimate",
                          "old": "value + 77", "expression": "0"}
    api.edit([rename, missing_expression], "--out", failed_checkout,
             refusal="one matching expression inside estimate, found 0")
    if failed_checkout.exists() or api.snapshot() != baseline:
        raise ValueError("Rejected second edit changed project revision, sources or checkout")
    api.edit([rename], "--base", str(old_base), refusal="stale project revision")
    if api.snapshot() != baseline:
        raise ValueError("Stale plan changed project revision or sources")
    replace = {"op": "replace-expression", "file": decl, "symbol": "measure", "old": "value + 1"}
    api.edit([{**replace, "expression": "missingValue"},
              {**replace, "old": "missingValue", "expression": "value + 2"}],
             "--out", failed_checkout, refusal="project diagnostics")
    if failed_checkout.exists() or api.snapshot() != baseline:
        raise ValueError("A later repair masked an invalid intermediate compiler state")

    # Keep the sources intact but install a valid, incomplete compiler graph.
    # Recomputing and comparing original facts must still precede publication.
    envelope = json.loads(run(api.ts, "project-read", *api.flags))
    envelope["expected"] = {row["path"]: hashlib.sha256(row.pop("rendered").encode()).hexdigest()
                            for row in envelope["files"]}
    envelope["query"] = {"symbols": [], "facts": []}
    sparse = tmp / "incomplete-graph.json"
    sparse.write_text(json.dumps(envelope), encoding="utf-8")
    run(api.ts, "project-commit", *api.flags[:2], sparse, refusal="missing checked runtime export")
    if api.snapshot() != baseline:
        raise ValueError("Missing runtime replaced a checked revision")
    # Exercise the original graph attack with an independently checked export.
    export = """const c=require('./plugins/typescript/project/compiler.cjs');
    const tools=c.toolchain(process.argv[1]);
    const project=c.project(tools,c.readDirectory(process.argv[2]));
    const {text,manifest}=require('./plugins/typescript/export/tsexport.cjs').exportProgram(tools,project);
    process.stdout.write(JSON.stringify({export:text,manifest}));"""
    envelope["runtime"] = json.loads(run("node", "-e", export, api.lib, tmp / "detached-coordinates"))
    sparse.write_text(json.dumps(envelope), encoding="utf-8")
    run(api.ts, "project-commit", *api.flags[:2], sparse, refusal="unauthorizedWrite")
    if api.snapshot() != baseline:
        raise ValueError("Dropping the shared call-site schema changed a sealed revision")
    # Retain the schema but remove every binding, occurrence, symbol and fact.
    # The inventory is internally consistent, so the independent compiler
    # comparison on edit must catch the missing information.
    envelope["query"]["identifierCalls"] = {"version": 1, "bindings": [], "calls": []}
    sparse.write_text(json.dumps(envelope), encoding="utf-8")
    run(api.ts, "project-commit", *api.flags[:2], sparse)
    incomplete = api.snapshot()
    valid_step = {"op": "replace-expression", "file": decl, "symbol": "measure",
                  "old": "value + 1", "expression": "value + 2"}
    api.edit([valid_step], "--out", failed_checkout, refusal="stored project differs from compiler output")
    api.edit([rename], "--out", failed_checkout, refusal="stored project differs from compiler output")
    if failed_checkout.exists() or api.snapshot() != incomplete:
        raise ValueError("Edit published despite original graph mismatch")

    # Even an unreachable, malformed object must fail the store integrity pass.
    with sqlite3.connect(api.flags[1]) as db:
        db.execute("INSERT INTO objects(content_id, kind, bytes) VALUES (?, ?, ?)", ("0" * 64, "value", "zz"))
    api.edit([valid_step], "--out", failed_checkout, refusal="badHex")
    if failed_checkout.exists() or api.snapshot() != incomplete:
        raise ValueError("Edit published despite corrupt store")


def regression_frozen_trial(tmp, api, source):
    start = time.perf_counter()
    api.project("ingest", "--root", source)
    ingested = time.perf_counter()
    pristine = tmp / "detached-quarry"
    source.rename(pristine)
    query_start = time.perf_counter()
    response = json.loads(api.calls(OLD, SETTINGS, "--also-prefix", "weekendDay"))
    queried = time.perf_counter()
    calls = []
    for row in response["calls"]:
        item = {k: row[k] for k in ("file", "line", "column", "callee")}
        item["kind"] = {"target": "target", "other": "decoy"}[row["kind"]]
        calls.append(item)

    steps = [
        {"op": "rename", "file": SETTINGS, "symbol": OLD, "name": NEW},
        {"op": "replace-expression", "file": SETTINGS, "symbol": NEW,
         "old": "Number(s.trim())",
         "expression": "(/^[0-6]$/.test(s.trim()) ? Number(s.trim()) : NaN)"},
    ]
    checkout = tmp / "checkout"
    edit_start = time.perf_counter()
    api.project("edit", "--plan", "-", "--out", checkout, stdin=json.dumps(steps))
    edited = time.perf_counter()
    submitted = tmp / "separate-native-write"
    api.project("write", "--out", submitted)
    if contents(checkout) != contents(submitted):
        raise ValueError("Batch checkout and separate native writer disagree")
    (submitted / "report.json").write_text(json.dumps({"calls": calls}), encoding="utf-8")
    env = {**os.environ, "TRIAL_TS": str(api.lib / "typescript.js")}
    grade = json.loads(run("node", FIXTURE / "referee/grade.cjs", pristine, submitted, env=env))
    if not grade["pass"]:
        raise ValueError(grade)
    print(json.dumps(grade, indent=2))
    print(json.dumps({"wallSeconds": {"ingest": round(ingested - start, 3),
                                      "callSites": round(queried - query_start, 3),
                                      "checkedEditAndWrite": round(edited - edit_start, 3)}}))


def regression_compiler_rename(tmp, api, source):
    def compiler(mode, folder):
        return json.loads(run("node", REPO / "scripts/typescript-rename-golden.cjs",
                              mode, folder, api.lib / "typescript.js"))

    api.project("ingest", "--root", source)
    reference = tmp / "reference"
    source.rename(reference)
    checkout = tmp / "checkout"
    journal = tmp / "edit-journal"
    env = {**os.environ, "NOEMA_RUNS_DIR": str(journal)}
    for inherited in ("NOEMA_RUN_DIR", "NOEMA_JOURNAL"):
        env.pop(inherited, None)
    # The compiler works on the detached reference tree. Noema can only read
    # the store and writes its own checkout, so their executions are independent.
    with ThreadPoolExecutor(max_workers=1) as pool:
        oracle = pool.submit(compiler, "rename", reference)
        receipt = api.edit([{"op": "rename", "file": SETTINGS, "symbol": OLD, "name": NEW}],
                           "--out", checkout, env=env)
        result = oracle.result()
    gold = result["snapshot"]
    if (result["edit"] != {"locations": 7, "changedFiles": 5} or gold["diagnostics"]
            or gold["emitSkipped"] or len(gold["emitted"]) != 34
            or len(gold["calls"]) != 7 or sum(c[-1] == "target" for c in gold["calls"]) != 4):
        raise ValueError(f"Unexpected compiler result on the frozen Quarry fixture: {result}")

    # The real CLI must put the compiler, verifier and launcher in the same run.
    manifest, = journal.glob("*/run.json")
    spans = set()
    for trace in manifest.parent.glob("*.jsonl"):
        # Preserve this deliberately isolated child run for suite-wide analysis.
        if os.environ.get("NOEMA_RUN_DIR") and os.environ.get("NOEMA_JOURNAL") != "off":
            shutil.copyfile(trace, Path(os.environ["NOEMA_RUN_DIR"]) / f"{manifest.parent.name}-{trace.name}")
        records = [json.loads(line) for line in trace.read_bytes().splitlines()]
        ended = {r["id"] for r in records if r.get("k") == "e"}
        spans.update(r["n"] for r in records if r.get("k") == "b" and r["id"] in ended)
    required = {"ts.project.launch-frontend", "ts.project.compile-original", "ts.project.compile-edited",
                "ts.compiler.diagnostics", "ts.compiler.query-facts", "ts.project.await-commit",
                "ts.project.validate-commit", "ts.project.persisted-readback", "ts.project.write-checkout"}
    if required - spans:
        raise ValueError(f"Missing completed edit telemetry spans: {sorted(required - spans)}")
    _, summary = map(json.loads, receipt.splitlines())
    if summary["outputs"] != {"/project/" + path: digest for path, digest in gold["emitted"].items()}:
        raise ValueError("Noema's reported emit hashes differ from TypeScript's reference emit")
    if contents(checkout) != contents(reference):
        raise ValueError("Rename checkout differs from TypeScript's reference source tree")
    # Both functions accept a string. Type checking alone accepts this accidental capture.
    calendar = reference / "src/test-clients/calendar.ts"
    data = calendar.read_bytes()
    old = b"return weekendDays(region)"
    if data.count(old) != 1:
        raise ValueError("Missing shadowed call for the negative control")
    calendar.write_bytes(data.replace(old, b"return parseWeekendDays(region)"))
    # Both compiler inputs are now immutable. The call query reads the store.
    with ThreadPoolExecutor(max_workers=2) as pool:
        actual = pool.submit(compiler, "snapshot", checkout)
        control = pool.submit(compiler, "snapshot", reference)
        calls = json.loads(api.calls(NEW, SETTINGS, "--also-prefix", "weekendDay"))["calls"]
        wrong = control.result()
        if actual.result() != gold:
            raise ValueError("Post-rename compiler roots, diagnostics, bindings or emitted bytes differ")
    fields = ["file", "line", "column", "callee", "kind"]
    if sorted([r[k] for k in fields] for r in calls) != sorted(gold["calls"]):
        raise ValueError("Stored post-rename calls differ from the TypeScript checker")

    if wrong["diagnostics"] or wrong["emitSkipped"] or wrong["calls"] == gold["calls"] or wrong["emitted"] == gold["emitted"]:
        raise ValueError("Compiler reference failed to distinguish a type-correct wrong binding")
    print("Compiler rename matches all source bytes, emitted files and stored call sites; wrong-binding control detected.")


def regression_checked_batch(tmp, ts):
    """Empty exports still take their normal transactions. Metadata never authorizes skipping a check."""
    export = tmp / "empty.tsx1"
    export.write_bytes(b"TSX1\nEND\n")
    manifest = tmp / "programs.tsv"
    manifest.write_bytes("".join(f"{name}\t{export}\t\n" for name in ("one", "two")).encode())
    single, batch = tmp / "single.db", tmp / "batch.db"
    for _ in range(2):
        run(ts, "query-l2", "--db", single, "--export", export)
    facts = tmp / "facts"
    args = [ts, "query-batch", "--db", batch, "--list", manifest, "--out", facts]
    run(*args)

    def dump(path):
        db = sqlite3.connect(path)
        try:
            return list(db.iterdump())
        finally:
            db.close()

    expected = dump(single)
    if dump(batch) != expected:
        raise ValueError("Batched empty programs changed the stored transactions")
    stamp = export.stat()
    export.write_bytes(b"BAD!\nEND\n")
    os.utime(export, ns=(stamp.st_atime_ns, stamp.st_mtime_ns))
    marker = facts / "one.done"
    sec, ns = divmod(stamp.st_mtime_ns, 10**9)
    marker.write_bytes(f"\t{stamp.st_size}\t{sec}.{ns}".encode())
    run(*args, refusal="not a TSX1 export")
    if marker.exists() or dump(batch) != expected:
        raise ValueError("Invalid export published a completion or changed the store")

    # The compiler's checked document can remain unchanged even as a source
    # it describes is replaced by another file of exactly the same length.
    live = tmp / "live.ts"
    live.write_bytes(b"export const x = 1;\n")
    data = live.read_bytes()
    name = live.name.encode("utf-16-be").hex()
    digest = hashlib.sha256(data).hexdigest()
    export.write_bytes(f"TSX1\nFILE 1 {name} {digest} {len(data)}\nEND\n".encode())
    manifest.write_bytes(f"l2-1\t{export}\t\n".encode())
    live.write_bytes(data.replace(b"1", b"2"))
    run(ts, "checked-batch", tmp, facts, "--db", batch, "--list", manifest, "--out", facts,
        refusal="compiler source mismatch")
    if any((facts / n).exists() for n in ("l2-1.done", "l2-1.tsv", "04-both-1.status", "up-1.tsv")) or dump(batch) != expected:
        raise ValueError("Published stale source facts or changed the store")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--compiler-golden", action="store_true", help="Run the regular-suite compiler rename comparison")
    args = parser.parse_args()
    check_commitment()
    binaries = Path(os.environ.get("NOEMA_BIN_DIR", REPO / ".lake/build/bin")).resolve()
    lib = Path(os.environ.get("TSLIB", Path(os.environ.get("APPDATA", "")) / "npm/node_modules/typescript/lib")).resolve()
    with tempfile.TemporaryDirectory(prefix="noema-store-edit-") as temp:
        tmp = Path(temp)
        source = tmp / "quarry"
        materialize(source)
        if args.compiler_golden:
            project = NativeProject(tmp, "quarry", binaries, lib)
            regression_checked_batch(tmp, project.ts)
            regression_compiler_rename(tmp, project, source)
            return
        regression_queries_and_rollback(tmp, NativeProject(tmp, "coordinates", binaries, lib),
                                        (source / "tsconfig.json").read_bytes())
        regression_frozen_trial(tmp, NativeProject(tmp, "quarry", binaries, lib), source)
    print("Verified UTF-16 call sites, ambiguous and missing selectors, failed-batch rollback and stale revision refusal.")


if __name__ == "__main__":
    main()
