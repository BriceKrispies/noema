"""WG-7069. Native edit acceptance, independent source golden and negative controls."""
import io
import json
import runpy
import os
from pathlib import Path
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
BIN = Path(os.getenv("NOEMA_BIN_DIR", ROOT / ".lake/build/bin"))
TS = BIN / ("noema-ts.exe" if os.name == "nt" else "noema-ts")
LANG = BIN / ("noema-lang.exe" if os.name == "nt" else "noema-lang")
QUERY = BIN / ("noema-query.exe" if os.name == "nt" else "noema-query")
AGREE = ROOT / "plugins/typescript/agreement"


def call(*args, refusal=None):
    result = subprocess.run(args, capture_output=True, timeout=240)
    err = result.stderr.decode("utf8", "replace")
    if refusal is not None:
        if result.returncode == 0 or refusal not in err:
            raise ValueError(("wrong refusal", refusal, err[-1600:]))
    elif result.returncode:
        raise ValueError((args[1:3], err[-1800:], result.stdout[-400:]))
    return result.stdout


def save(file, data):
    file.write_text(json.dumps(data), encoding="utf8")
    return file


def restore(db, dest, tmp):
    full, defaults, delta, after = (tmp / (x + ".noema") for x in ("full", "defaults", "delta", "after"))
    call(LANG, "roundtrip", "--db", db, "--out", full)
    call(LANG, "print", "--db", dest, "--out", defaults)
    protected = set(defaults.read_bytes().splitlines(keepends=True))
    with delta.open("wb") as out:
        for line in full.read_bytes().splitlines(keepends=True):
            if line in protected:
                protected.remove(line)
            else:
                out.write(line)
    if protected:
        raise ValueError("different store defaults")
    call(LANG, "commit", "--db", dest, "--in", delta, "--author", "native-test")
    call(LANG, "print", "--db", dest, "--out", after)
    if full.read_bytes() != after.read_bytes():
        raise ValueError("native text transfer changed project objects")


def adversarial(tmp):
    root = tmp / "project"
    (root / "src").mkdir(parents=True)
    save(root / "tsconfig.json", {"compilerOptions": {
        "target": "ES2022", "module": "ES2022", "rootDir": ".", "outDir": "dist",
        "strict": True, "skipLibCheck": True, "types": []}})
    # Both modules export f. Stripping src/ selects a type-correct decoy.
    (root / "x.ts").write_bytes(b'export function f(a:string,b:string):string {return b;}\n')
    source = ('\ufeff// \U0001f50e repeated binding\r\n'
              'export function f(a:string,b:string):string {\r\n'
              '  if (a === b) return b;\r\n'
              '  return /* keep */ a; // tail\r\n}\r\n').encode()
    (root / "src/x.ts").write_bytes(source)
    db = tmp / "store.db"

    def use(cmd, *args, **kw):
        return call(TS, "project", cmd, "--db", db, "--repo", "fixture", *args, **kw)

    def read():
        return json.loads(use("native-read", "--file", "src/x.ts", "--symbol", "f"))

    use("ingest", "--root", root)
    start = read()
    body = start["definition"]
    if "X1" not in body or "X3" not in body:
        raise ValueError(body)
    change = "X3".join(body.rsplit("X1", 1))
    cases = tmp / "calls.tsv"
    text = "d\tsrc/x.ts:f\tstr:0061\tstr:0062\ne\tsrc/x.ts:f\tstr:0062\tstr:0062\n"
    cases.write_bytes(text.encode())
    plan = tmp / "plan.json"
    args = ["--plan", plan, "--cases", cases]
    receipt = tmp / "preview.json"
    delta = {"d": ["str:0061", "str:0062"]}

    def request(definition, changes=delta):
        save(plan, dict(target=start["target"], definition=definition, changes=changes))

    request(body.replace("X1", "Renamed"), {})
    same = json.loads(use("native-preview", *args))
    save(receipt, same)
    if same["changed"] or json.loads(use("native-apply", *args, "--receipt", receipt))["rev"] != start["target"]["base"]:
        raise ValueError("alpha rename acquired a new revision")
    request(change + "\nmodule stray.\n")
    use("native-preview", *args, refusal="native.input")
    request(body.replace("js.lib.seq), X1", "js.lib.seq), X3"))
    use("native-preview", *args, refusal="changed condition")
    request(change)
    cases.write_bytes(text.replace("e\t", "d\t").encode())
    use("native-preview", *args, refusal="duplicate")
    cases.write_bytes(text.encode())
    request(change, {"d": ["str:0061", "str:0063"]})
    use("native-preview", *args, refusal="incorrect declared change")
    request(change)
    view = json.loads(use("native-preview", *args))
    save(receipt, {**view, "receipt": "wrong"})
    use("native-apply", *args, "--receipt", receipt, refusal="preview receipt")
    if read() != start:
        raise ValueError("a refused request mutated the store")
    save(receipt, view)
    use("native-apply", *args, "--receipt", receipt)
    if use("show", "--file", "src/x.ts") != source.replace(b"keep */ a;", b"keep */ b;"):
        raise ValueError("BOM, CRLF, astral offset or trivia mismatch")
    print("Passed decoy module, binding, no-op, refusal, receipt and byte preservation checks.")


def quarry(tmp):
    archive = subprocess.check_output(["git", "-C", ROOT, "archive", "--format=zip", "HEAD", "corpus/web"])
    with zipfile.ZipFile(io.BytesIO(archive)) as z:
        z.extractall(tmp)
    root = tmp / "corpus/web"
    cases = AGREE / "web.cases.tsv"
    rows = [line.split("\t") for line in cases.read_text().splitlines()]
    tape = rows[1525][-1]
    stops = [[i + ".complete", k, a, "|".join(tape.split("|")[:4])] for i, k, a in rows[1516:1525]]
    stops.append(["w1528.complete", *rows[1528][1:-1], tape])
    bundle = save(tmp / "regression.json", {
        "importMap": (root / "index.html").read_text(encoding="utf8"),
        "baseline": (AGREE / "web.node.tsv").read_text(encoding="utf8"),
        "cases": cases.read_text(encoding="utf8"),
        "supplemental": "".join("\t".join(r) + "\n" for r in stops),
    })
    file, symbol = "src/widgets/load.ts", "resolveWidgetName"
    db = tmp / "project.db"

    def use(cmd, *args, **kw):
        return call(TS, "project", cmd, "--db", db, "--repo", "web", *args, **kw)

    def read():
        return json.loads(use("native-read", "--file", file, "--symbol", symbol))

    def check_reference(site, name):
        expr = (f'origin(D) :- fact_span("references",S,D,_,_,"{file}",'
                f'{site["line"]},{site["column"]},EL,EC). ? origin(D).')
        rows = call(QUERY, "--db", db, "--repo", "web", "datalog", "-e", expr).decode().splitlines()
        values = [line for line in rows if line and not line.startswith(("###", "("))]
        if len(values) != 1 or not values[0].endswith(":" + name):
            raise ValueError(("unexpected stored binding", rows))

    def project_files(out, rev):
        use("write", "--base", str(rev), "--out", out)
        return {p.relative_to(out).as_posix(): p.read_bytes() for p in out.rglob("*") if p.is_file()}

    use("ingest", "--root", root)
    original = read()
    before = project_files(tmp / "before", original["target"]["base"])
    if len(before) != 32 or any((root / k).read_bytes() != v for k, v in before.items()):
        raise ValueError("unexpected original Quarry checkout")
    print("Quarry native view", original["target"]["content"], original["sites"])
    if len([r for r in original["reads"] if r["name"] == "name"]) != 3 or not original["callers"]:
        raise ValueError("missing repeated reads or call evidence")
    definition = original["definition"]
    changed = definition.replace("X3, X1) -> X1", "X3, X1) -> X5")
    if changed == definition:
        raise ValueError("expected editable native equation")
    changes = {"w0124": ["laser-panel", "basic-card"], "w0126": ["laser-panel", "heavy-gauge"],
               "w0127": ["heavy-gauge", "basic-card"], "w0145": ["a", "d"]}
    expected = {i: ["str:" + s.encode("utf-16be").hex() for s in pair] for i, pair in changes.items()}
    args = ["--cases", cases, "--regression", bundle]
    plan = save(tmp / "plan.json", dict(target=original["target"], definition=changed, changes=expected))
    receipt = tmp / "receipt.json"
    preview = json.loads(use("native-preview", "--plan", plan, *args))
    print("Quarry checked preview", preview["site"], str(preview["evidence"])[:350])
    if preview["objects"] != 802 or preview["site"]["path"] != "FT" or read() != original:
        raise ValueError("preview changed the store or checked the wrong program")
    check_reference(preview["site"], "name")
    if preview["evidence"]["cases"] != 1529 or preview["evidence"]["supplemental"] != 10:
        raise ValueError("missing behavioral checks")
    save(receipt, preview)
    commit = json.loads(use("native-apply", "--plan", plan, *args, "--receipt", receipt))
    after = project_files(tmp / "after", commit["rev"])
    check_reference(preview["site"], "defaultName")
    golden = {**before, file: before[file].replace(b"? name : defaultName;", b"? defaultName : defaultName;")}
    if after != golden or golden == before:
        raise ValueError("unexpected source diff")
    use("verify")
    use("native-apply", "--plan", plan, *args, "--receipt", receipt, refusal="stale")
    dest = tmp / "restored.db"
    restore(db, dest, tmp)
    db = dest
    edited = read()
    if edited["definition"] != changed:
        raise ValueError("native intent lost after restore")
    persisted = json.loads(use("runtime", "read", file + ":" + symbol))
    if persisted["definition"] != changed or persisted["snapshot"] != edited["target"]["snapshot"]:
        raise ValueError("restored runtime does not contain the checked edit")
    reverse = save(tmp / "reverse.json", dict(target=edited["target"], definition=definition,
                                              changes={i: pair[::-1] for i, pair in expected.items()}))
    save(receipt, json.loads(use("native-preview", "--plan", reverse, *args)))
    undo = json.loads(use("native-apply", "--plan", reverse, *args, "--receipt", receipt))
    check_reference(preview["site"], "name")
    if project_files(tmp / "undo", undo["rev"]) != before or read()["definition"] != definition:
        raise ValueError("inverse did not restore the originals")
    record = runpy.run_path(str(ROOT / "scripts/check-typescript-coverage.py"))["record"]
    record(commit, undo, cases, expected, json.loads(bundle.read_bytes())["supplemental"])
    print("Quarry passed native edit, exact checkout, canonical restore and reverse across 32 files.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        adversarial(Path(tmp))
    with tempfile.TemporaryDirectory() as tmp:
        quarry(Path(tmp))
