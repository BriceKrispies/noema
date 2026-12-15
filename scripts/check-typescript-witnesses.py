"""WG-7073. Check independent TypeScript edits using typed project observations."""
import argparse
import io
import json
import os
from pathlib import Path
import runpy
import struct
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
SHARED = runpy.run_path(str(ROOT / "scripts/check-typescript-expressions.py"))
invoke, files, config = (SHARED[k] for k in ("invoke", "files", "ATTACK"))
save = SHARED["shared"]["save"]
record = runpy.run_path(str(ROOT / "scripts/check-typescript-coverage.py"))["record"]


def units(text):
    return text.encode("utf-16be").hex()


def tag(x):
    if x is None:
        return "null"
    if isinstance(x, bool):
        return "bool:" + str(int(x))
    if isinstance(x, (int, float)):
        return "num:" + struct.pack(">d", x).hex()
    if isinstance(x, str):
        return "str:" + units(x)
    if isinstance(x, list):
        return "arr:[" + ",".join(map(tag, x)) + "]"
    if isinstance(x, dict):
        return "rec:{" + ",".join(units(k) + "=" + tag(v) for k, v in x.items()) + "}"
    raise TypeError(x)


def check(ok, message):
    if not ok:
        raise ValueError(message)


def answers(batch, inputs):
    check(batch["cases"] == inputs, "probe inputs changed")
    ids = [line.split("\t")[0] for line in inputs.splitlines()]
    rows = [line.split("\t", 1) for line in batch["baseline"].splitlines()]
    check(ids and ids == [k for k, _ in rows] and len(set(ids)) == len(ids), "invalid probe result order")
    return dict(rows)


def direct_cases(tmp, req, index, db, golden, selector, start):
    key = req["key"]
    generated = json.loads(invoke(db, "native-probe", *selector))
    check(generated["target"] == start["target"], "stale probe target")
    auto = answers(generated, generated["cases"])
    manual = {f"request-{index}-{j}": p for j, p in enumerate(req["probes"])}
    batch = generated["cases"] + "".join(
        "\t".join([i, key, *map(tag, p["args"])]) + "\n" for i, p in manual.items())
    cases = tmp / "calls.tsv"
    cases.write_bytes(batch.encode())
    data = [json.loads(invoke(store, "native-probe", *selector, "--cases", cases)) for store in (db, golden)]
    left, right = (answers(d, batch) for d in data)
    check(all(left[i] == v for i, v in auto.items()), "generated observation drift")
    for i, p in manual.items():
        check([left[i], right[i]] == [tag(p["before"]), tag(p["after"])], ("wrong independent answer", i))
    check(any(left[i] != right[i] for i in manual) and any(left[i] == right[i] for i in manual),
          "hand-authored challenge needs a changed input and a control")
    return batch, left, right, len(auto)


def exercise(tmp, src, req, index):
    tmp.mkdir()
    db, golden = tmp / "base.db", tmp / "reference.db"
    key = req["key"]
    file, symbol = key.split(":")
    selector = ("--file", file, "--symbol", symbol)
    print("Testing", key, req["intent"], flush=True)

    def view(store):
        return json.loads(invoke(store, "native-read", *selector))

    def checkout(store, rev, label):
        directory = tmp / label
        invoke(store, "write", "--base", str(rev), "--out", directory)
        return files(directory)

    invoke(db, "ingest", "--root", src)
    start = view(db)
    original = checkout(db, start["target"]["base"], "original")
    initial = invoke(db, "native-export")
    # Only the independent reference store sees the TypeScript replacement.
    path = src / file
    old, new = req["before"].encode(), req["after"].encode()
    check(path.read_bytes() == original[file] and original[file].count(old) == 1, "stale source anchor")
    expected = {**original, file: original[file].replace(old, new)}
    try:
        path.write_bytes(expected[file])
        invoke(golden, "ingest", "--root", src)
    finally:
        path.write_bytes(original[file])
    goal = view(golden)
    check(checkout(golden, goal["target"]["base"], "reference") == expected, "wrong reference checkout")
    desired = invoke(golden, "native-export")
    check(initial != desired and start["definition"] != goal["definition"], "no native change")

    replay = "host" in req
    if replay:
        batch, left, right = req["host"]
        generated = 0
    else:
        batch, left, right, generated = direct_cases(tmp, req, index, db, golden, selector, start)
    baseline = "".join(i + "\t" + v + "\n" for i, v in left.items())
    cases = tmp / "calls.tsv"
    cases.write_bytes(batch.encode())
    options = ()
    if replay:
        bundle = save(tmp / "host.json", dict(cases=batch, baseline=baseline, supplemental="",
                      importMap=(src / "index.html").read_text(encoding="utf8")))
        options = ("--regression", bundle)
    expected_changes = {i: [v, right[i]] for i, v in left.items() if v != right[i]}
    current = start
    for reverse in (False, True):
        target = start if reverse else goal
        changes = {i: pair[::-1] for i, pair in expected_changes.items()} if reverse else expected_changes
        plan = save(tmp / "plan.json", dict(target=current["target"], definition=target["definition"],
                                            changes=changes, witness=replay))
        args = ("--plan", plan, "--cases", cases, *options)
        preview = json.loads(invoke(db, "native-preview", *args))
        if replay:
            evidence = preview["evidence"]
            check(evidence["hostReplay"] == len(left) and not evidence["boundaryStops"]
                  and evidence["mode"] == "witness", "incomplete host execution")
        else:
            check(preview["evidence"]["typed"] == list(left), "untyped observation")
        receipt = save(tmp / "receipt.json", preview)
        result = json.loads(invoke(db, "native-apply", *args, "--receipt", receipt))
        if not reverse:
            forward = result
        actual = checkout(db, result["rev"], "reverse" if reverse else "forward")
        check(actual == (original if reverse else expected), "different project bytes")
        check(invoke(db, "native-export") == (initial if reverse else desired), "different native runtime")
        invoke(db, "verify")
        current = view(db)
        check(current["definition"] == target["definition"], "different persisted definition")
    record(forward, result, cases, expected_changes)
    print(key, generated, "generated,", len(left)-generated, "independent,", len(expected_changes), "changed and reversed")
    return batch, baseline


def host_request(kind):
    """Author exact inputs, outcomes and host traces independently of the native execution."""
    batch, left, right = [], {}, {}

    def handle(name):
        return "hostfn:" + units(name)

    def case(args, tape, result, changed, trace, changed_trace=None):
        i = f"boundary-{kind}-{len(batch)}"
        batch.append("\t".join([i, key, *args, "host:" + "|".join(tape)]) + "\n")
        left[i] = result + "\t" + trace
        right[i] = changed + "\t" + (changed_trace or trace)

    if kind == "dom":
        key = "src/dom.ts:byId"
        old, new = "missing element #", "missing required element #"
        intent = "Improve the missing element diagnostic and preserve successful lookup."
        doc, lookup, el = map(handle, ("page", "lookup", "element"))
        for name, found in [("sidebar", False), ("header", True), ("", False)]:
            trace = (f"[global,{tag('document')}];[get,{doc},{tag('getElementById')}];"
                     f"[apply,{lookup},{doc},{tag(name)}]")
            err = "throw:" + units("Error") + ":"
            case([tag(name)], [doc, lookup, el if found else "null"], el if found else err + units(old + name),
                 el if found else err + units(new + name), trace)
    elif kind == "errors":
        key = "src/pages/index-page.ts:failureText"
        old, new = "Request failed: ", "Request error: "
        intent = "Change generic failures and preserve the distinct API error path."
        # The same page prelude runs before calling the worker entry.
        # Reuse only its four recorded module-initialization interactions.
        agreement = ROOT / "plugins/typescript/agreement"
        def worker(name):
            return next(line.split("\t")[-1] for line in (agreement / name).read_text().splitlines()
                        if line.startswith("w1525\t"))
        tape = worker("web.cases.tsv").removeprefix("host:").split("|")[:4]
        trace = ";".join(worker("web.node.tsv").split(";")[:4])
        for value, text in [("boom", "boom"), ("", ""), (5, "5"), (False, "false"), (None, "null")]:
            case([tag(value)], tape, tag(old + text), tag(new + text), trace)
        cls = "new:" + units("src/api.ts:ApiFailure")
        status = tag("The server answered HTTP 500.")
        case([f"{cls}({tag(500)},null)"], tape, status, status, trace)
    else:
        key = "src/api.ts:sendJson"
        old = '"content-type": "application/json"'
        new = '"content-type": "application/json; charset=utf-8"'
        intent = "Specify UTF-8 on JSON requests and leave bodyless requests unchanged."
        # A rejected fetch still observes the complete request sent to the host.
        failure = units("TypeError") + ":" + units("Failed to fetch")
        for body in (None, {"name": "é"}, False):
            url, method = tag("/submit"), tag("POST")
            args = [method, url] + ([] if body is None else [tag(body)])

            def request(content):
                headers = tag({} if body is None else {"content-type": content})
                payload = "undef" if body is None else tag(json.dumps(body, separators=(",", ":"), ensure_ascii=False))
                options = ("rec:{" + units("method") + "=" + method + "," + units("headers") + "=" + headers
                           + "," + units("body") + "=" + payload + "}")
                return f"[apply,{handle('fetch')},undef,{url},{options}]"

            case(args, ["rej:err:" + failure], "throw:" + failure, "throw:" + failure,
                 request("application/json"), request("application/json; charset=utf-8"))
    return dict(key=key, before=old, after=new, intent=intent, host=("".join(batch), left, right))


def fixtures(tmp):
    subprocess.run(["node", config / "typed-calls.cjs"], check=True, timeout=90)
    src, db = tmp / "project", tmp / "test.db"
    src.mkdir()
    save(src / "tsconfig.json", {"compilerOptions": {
        "target": "ES2022", "module": "ES2022", "strict": True, "skipLibCheck": True,
        "types": [], "outDir": "dist"}})
    (src / "a.ts").write_bytes(b"export function f(x: boolean): number { return x ? 1 : 0; }\n")
    invoke(db, "ingest", "--root", src)
    selector = ("--file", "a.ts", "--symbol", "f")
    start = json.loads(invoke(db, "native-read", *selector))
    generated = json.loads(invoke(db, "native-probe", *selector))
    check(set(answers(generated, generated["cases"]).values()) == {tag(0), tag(1)}, "incomplete boolean domain")
    cases = tmp / "bad.tsv"
    for suffix in ["", "\tbool:0\tbool:1", "\tstr:0061", "\tundef"]:
        cases.write_bytes(("d\ta.ts:f\tbool:1\ne\ta.ts:f" + suffix + "\n").encode())
        invoke(db, "native-probe", *selector, "--cases", cases, refusal="invalid typed input e")
    old, new = "f64(4607182418800017408)", "f64(4611686018427387904)"
    check(start["definition"].count(old) == 1, "unexpected numeric representation")
    plan = save(tmp / "plan.json", dict(target=start["target"], definition=start["definition"].replace(old, new),
                                       changes={"d": [tag(1), tag(2)]}))
    invoke(db, "native-preview", "--plan", plan, "--cases", cases, refusal="need typed changed and unchanged")
    check(start == json.loads(invoke(db, "native-read", *selector)), "refusal changed store")
    print("Typed boolean calls passed. Missing, extra, mistyped and undefined inputs refused.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--out", type=Path, help="fresh directory for cases, pinned Node answers and receipts")
    mode.add_argument("--fixtures", action="store_true")
    parser.add_argument("--host", choices=("dom", "errors", "fetch"), help="exercise a recorded boundary")
    args = parser.parse_args()
    if args.host and args.fixtures:
        parser.error("--host requires --out")
    with tempfile.TemporaryDirectory() as d:
        tmp = Path(d)
        if args.fixtures:
            fixtures(tmp)
            return
        check(not args.out.exists(), "expected a fresh output directory")
        archive = subprocess.check_output(["git", "-C", ROOT, "archive", "--format=zip", "HEAD", "corpus/web"])
        with zipfile.ZipFile(io.BytesIO(archive)) as z:
            z.extractall(tmp)
        evidence = tmp / "evidence.jsonl"
        os.environ["NOEMA_TS_EVIDENCE"] = str(evidence)
        requests = ([host_request(args.host)] if args.host else json.loads((config / "requests.json").read_bytes()))
        records = [exercise(tmp / str(i), tmp / "corpus/web", request, i) for i, request in enumerate(requests)]
        args.out.mkdir()
        for j, name in enumerate(("cases.tsv", "node.tsv")):
            (args.out / name).write_bytes("".join(r[j] for r in records).encode())
        (args.out / "evidence.jsonl").write_bytes(evidence.read_bytes())


if __name__ == "__main__":
    main()
