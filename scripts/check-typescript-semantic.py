"""Check cumulative queries and edits against independently committed answers.

Run after building noemats, noemaquery and noemalang, with TSLIB set to the
pinned compiler's lib directory. The variant adds a nested property and moves
an unrelated binding read ahead of the comparison without changing behavior.
"""
import hashlib
import json
import os
from pathlib import Path
import runpy
import shutil
import struct
import tempfile

REPO = Path(__file__).resolve().parents[1]
FIXTURE = REPO / "plugins/typescript/adversarial/semantic"
NATIVE = runpy.run_path(str(REPO / "scripts/check-typescript-store-edit.py"))
run = NATIVE["run"]
contents = NATIVE["contents"]
LIB = Path(os.environ.get("TSLIB", Path(os.environ.get("APPDATA", "")) / "npm/node_modules/typescript/lib")).resolve()
BIN = Path(os.environ.get("NOEMA_BIN_DIR", REPO / ".lake/build/bin")).resolve()
INPUTS = [0, 5, 6, 7, 8, 10, 14]


def num(n):
    return "num:" + struct.pack(">d", n).hex()


def decode(text):
    """Decode numbers, strings and nested record results from the observation protocol."""
    def read(i):
        if text.startswith("num:", i):
            return struct.unpack(">d", bytes.fromhex(text[i+4:i+20]))[0], i+20
        if text.startswith("str:", i):
            j = i+4
            while j < len(text) and text[j] not in ",}":
                j += 1
            return bytes.fromhex(text[i+4:j]).decode("utf-16-be"), j
        if not text.startswith("rec:{", i):
            raise ValueError(("unexpected observation", text, i))
        i += 5
        obj = {}
        while text[i] != "}":
            j = text.index("=", i)
            key = bytes.fromhex(text[i:j]).decode("utf-16-be")
            obj[key], i = read(j+1)
            if text[i] == ",":
                i += 1
        return obj, i+1
    value, end = read(0)
    if end != len(text):
        raise ValueError(text)
    return value


class Store:
    def __init__(self, tmp):
        self.api = NATIVE["NativeProject"](tmp, "meter", BIN, LIB)
        self.cases = tmp / "cases.tsv"

    def project(self, *args):
        return self.api.project(*args)

    def query(self, *args):
        return run(self.api.query, *self.api.flags, *args)

    def edit(self, steps):
        return self.api.edit(steps)

    def observe_many(self, calls):
        lines = ["\t".join([str(i), f"{file}:{name}", *map(num, args)])
                 for i, (file, name, args) in enumerate(calls)]
        self.cases.write_bytes(("\n".join(lines) + "\n").encode("ascii"))
        rows = [json.loads(s) for s in self.project("observe", "--cases", self.cases).splitlines()]
        if [r["id"] for r in rows] != [str(i) for i in range(len(lines))]:
            raise ValueError(("missing observation", rows))
        return [decode(r["outcome"]) for r in rows]

    def observe(self, file, name, args):
        return self.observe_many([(file, name, args)])[0]


def check_node(source, dest):
    run("node", LIB / "tsc.js", "-p", source / "tsconfig.json", "--outDir", dest)
    entry, = dest.rglob("index.js")
    (dest / "package.json").write_text('{"type":"module"}', encoding="ascii")
    code = """const {probe}=await import(process.argv[1]);
              console.log(JSON.stringify(JSON.parse(process.argv[2]).map(x=>probe(x))))"""
    return json.loads(run("node", "--input-type=module", "-e", code, entry.as_uri(), json.dumps(INPUTS)))


def grade(case, tmp):
    key = json.loads((FIXTURE / "key.json").read_bytes())[case]
    initial = tmp / "input"
    shutil.copytree(FIXTURE / "project", initial)
    if case == "variant":
        shutil.copyfile(FIXTURE / "invoice.ts.in", initial / "src/invoice.ts")
    solve = runpy.run_path(str(FIXTURE / "stored.py"))["solve"]
    restore = runpy.run_path(str(FIXTURE / "restore.py"))["restore_project"]
    store = Store(tmp)
    store.project("ingest", "--root", initial)
    reference = initial.rename(tmp / "compiler-input")
    for i in range(1, 4):
        out = tmp / f"round{i}"
        expected = key[str(i)]
        answers = solve(store, i)
        # Put the native text boundary after the multi-file change. Rebuild
        # in a fresh database before printing or executing the final revision.
        if i == 3:
            restored = tmp / "restored"
            restored.mkdir()
            restore(BIN, tmp / "meter.db", restored / "meter.db", tmp / "clauses")
            store = Store(restored)
        store.project("verify")
        store.project("write", "--out", out)
        target = tmp / f"compiler{i}"
        compiler = json.loads(run("node", FIXTURE / "compiler.cjs", LIB, reference, target, str(i)))
        reference = target
        gold = {k: expected[k] for k in ("q1", "q2", "q3")}
        if compiler != gold or answers != gold:
            raise ValueError((case, i, "query disagreement", answers, compiler, gold))
        actual = contents(out)
        if actual != contents(target) or {k: hashlib.sha256(v).hexdigest() for k, v in actual.items()} != expected["files"]:
            raise ValueError((case, i, "unexpected project bytes"))
        node = check_node(target, tmp / f"emit{i}")
        observed = store.observe_many([("src/index.ts", "probe", [x]) for x in INPUTS])
        if node != expected["probe"] or observed != node:
            raise ValueError((case, i, "runtime disagreement", observed, node, expected["probe"]))
        print(f"{case} round {i} passed. Three answers, {len(actual)} files and {len(node)} observations.", flush=True)


if __name__ == "__main__":
    for case in ("initial", "variant"):
        with tempfile.TemporaryDirectory(prefix="semantic-rounds-") as temp:
            grade(case, Path(temp))
