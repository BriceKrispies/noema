"""WG-7070. The inverse sees native intent, never the golden source spans."""
import hashlib
import json
from pathlib import Path
import runpy
import shutil
import tempfile

shared = runpy.run_path(str(Path(__file__).with_name("check-typescript-native.py")))
ROOT, TS, call, save = (shared[k] for k in ("ROOT", "TS", "call", "save"))
ATTACK = ROOT / "plugins/typescript/adversarial/native"


def reference(original, request):
    chunks = original.decode().splitlines(keepends=True)
    rows = [s.encode("utf-16le") for s in chunks]
    edits = [request, *request.get("also", [])]
    for edit in sorted(edits, key=lambda e: (e["line"], e["column"]), reverse=True):
        i, p = edit["line"] - 1, 2 * (edit["column"] - 1)
        a, b = (edit[k].encode("utf-16le") for k in ("before", "after"))
        if rows[i][p:p+len(a)] != a:
            raise ValueError(("stale reference", edit))
        rows[i] = rows[i][:p] + b + rows[i][p+len(a):]
    return b"".join(rows).decode("utf-16le").encode()


def files(root):
    return {p.relative_to(root).as_posix(): p.read_bytes() for p in root.rglob("*") if p.is_file()}


def invoke(db, cmd, *args, **kw):
    return call(TS, "project", cmd, "--db", db, "--repo", "challenge", *args, **kw)


def grade(tmp, request, refuse, src=ATTACK / "project", rows=None):
    file, symbol = request["file"], request["symbol"]
    key = file + ":" + symbol
    want = shutil.copytree(src, tmp / "golden")
    (want / file).write_bytes(reference((src / file).read_bytes(), request))
    db = tmp / "base.db"
    golden = tmp / "reference.db"
    selector = ("--file", file, "--symbol", symbol)
    invoke(golden, "ingest", "--root", want)
    expected = json.loads(invoke(golden, "native-read", *selector))["definition"]
    invoke(db, "ingest", "--root", src)
    start = json.loads(invoke(db, "native-read", *selector))
    if request.get("caller"):
        if len(start["callers"]) != 1 or not start["callers"][0]["src"].endswith(request["caller"]):
            raise ValueError(("caller attributed to the wrong declaration", start["callers"]))
    if expected == start["definition"]:
        raise ValueError("reference did not change native meaning")
    cases = tmp / "cases.tsv"
    if rows is None:
        rows = [s for s in (ATTACK / "cases.tsv").read_text().splitlines() if s.split("\t")[1] == key]
    if sorted(s.split("\t")[0] for s in rows) != sorted(request["outcomes"]):
        raise ValueError("wrong challenge inputs")
    cases.write_bytes(("\n".join(rows) + "\n").encode())
    changes = {i: pair for i, pair in request["outcomes"].items() if pair[0] != pair[1]}
    plan = save(tmp / "plan.json", dict(target=start["target"], definition=expected, changes=changes))
    args = ["--plan", plan, "--cases", cases]
    rev = start["target"]["base"]
    if request.get("id") == "unscanned-label":
        # An unused answer cannot turn a pure call into host evidence.
        fake = tmp / "fake.tsv"
        fake.write_bytes((rows[0] + "\thost:undef\n" + "\n".join(rows[1:]) + "\n").encode())
        recording = "".join(i + "\t" + pair[0] + "\n" for i, pair in request["outcomes"].items())
        bundle = save(tmp / "fake.json", dict(cases=fake.read_text(), importMap="", baseline=recording))
        spoof = save(tmp / "spoof.json", dict(target=start["target"], definition=expected,
                                                changes=changes, witness=True))
        invoke(db, "native-preview", "--plan", spoof, "--cases", fake, "--regression", bundle,
               refusal="host trace does not match tape")
    if refuse:
        invoke(db, "native-preview", *args, refusal=refuse)
    else:
        preview = json.loads(invoke(db, "native-preview", *args))
        for i, side in enumerate(("before", "after")):
            answers = [request["outcomes"][row.split("\t")[0]][i] for row in rows]
            digest = hashlib.sha256(json.dumps(answers, separators=(",", ":")).encode()).hexdigest()
            if preview["evidence"][side]["outcomes"] != digest:
                raise ValueError(("independent outcomes differ", side))
        if preview["evidence"]["direct"] != len(rows) or len(preview["edits"]) != 1 + len(request.get("also", [])):
            raise ValueError("wrong edit or evidence scope")
    if json.loads(invoke(db, "native-read", *selector)) != start:
        raise ValueError("preview changed the store")
    if not refuse:
        receipt = save(tmp / "preview.json", preview)
        rev = json.loads(invoke(db, "native-apply", *args, "--receipt", receipt))["rev"]
        if json.loads(invoke(db, "native-read", *selector))["definition"] != expected:
            raise ValueError("stored definition differs from reference")
    out = tmp / "checkout"
    invoke(db, "write", "--base", str(rev), "--out", out)
    if files(out) != files(src if refuse else want):
        raise ValueError("checkout differs from independent source golden")
    invoke(db, "verify")


def challenge():
    oracle = json.loads((ATTACK / "oracle.json").read_bytes())
    failed = []
    for group in ("edits", "refusals"):
        for request in oracle[group]:
            with tempfile.TemporaryDirectory() as d:
                try:
                    grade(Path(d), request, "writer.typescript.lower.unsupported" if group == "refusals" else None)
                    print(group, request["id"], "OK")
                except ValueError as e:
                    failed.append(request["id"])
                    print(request["id"], "FAILED", e)
    if failed:
        raise ValueError(failed)


def review():
    # Reproduce the reviewer's counterexamples in isolation. One fixture's
    # translation failure must not masquerade as another's expected refusal.
    a, b = "str:0041", "str:0042"
    z, one, two = "num:0000000000000000", "num:3ff0000000000000", "num:4000000000000000"

    def check(name, code, changes, probes, refusal=None, caller=None):
        with tempfile.TemporaryDirectory() as d:
            tmp = Path(d)
            src = tmp / "src"
            (src / "src").mkdir(parents=True)
            shutil.copyfile(ATTACK / "project/tsconfig.json", src / "tsconfig.json")
            (src / "src/x.ts").write_bytes((code + "\n").encode())
            edits = []
            for anchor, old, new in changes:
                if code.count(anchor) != 1:
                    raise ValueError(anchor)
                col = code.index(anchor) + anchor.index(old) + 1
                edits.append(dict(line=1, column=col, before=old, after=new))
            rows = [f"{i}\tsrc/x.ts:f\t{args}" for i, (args, _, _) in enumerate(probes)]
            outcomes = {str(i): [before, after] for i, (_, before, after) in enumerate(probes)}
            req = dict(file="src/x.ts", symbol="f", caller=caller, outcomes=outcomes, also=edits[1:], **edits[0])
            grade(tmp, req, refusal, src, rows)
            print("review", name, "OK")

    check("refused decoy", 'function outer(){function f(){return 1} return f()} '
          'export function f(b:boolean,s:string):string {return b ? s.replaceAll("x","old") : "old";} '
          'export function g(){return f(false,"x")}',
          [(': "old"', '"old"', '"$"')], [("bool:0\tstr:0078", "str:006f006c0064", "str:0024"),
                                         ("bool:1\tstr:0078", "str:006f006c0064", "str:006f006c0064")],
          caller="FunctionDeclaration%3Ag")
    check("async array", "export async function f(xs:number[]):Promise<number> {return xs.length ? 1 : 0;}",
          [("? 1", "1", "2")], [("arr:[" + one + "]", one, two), ("arr:[]", z, z)])
    check("two return reads", "export function f(p:string,other:string,q:boolean):string {return q ? p : other;}",
          [("? p", "p", "other"), (": other", "other", "p")],
          [(f"{a}\t{b}\tbool:1", a, b), (f"{a}\t{b}\tbool:0", b, a), (f"{a}\t{a}\tbool:0", a, a)])
    check("public literal drift", 'export function f(b:boolean) {return b ? "A" : "C";}',
          [('"A"', '"A"', '"B"')], [("bool:1", a, b), ("bool:0", "str:0043", "str:0043")],
          "public TypeScript signatures")
    check("noncanonical numeral", "export function f(b:boolean):number {return b ? 0x10 : 0;}",
          [("0x10", "0x10", "2")], [("bool:1", "num:4030000000000000", two), ("bool:0", z, z)],
          "writer.typescript.lower.unsupported")


def quarry(group="quarry"):
    import io
    import subprocess
    import zipfile

    with tempfile.TemporaryDirectory() as d:
        tmp = Path(d)
        archive = subprocess.check_output(["git", "-C", ROOT, "archive", "--format=zip", "HEAD", "corpus/web"])
        with zipfile.ZipFile(io.BytesIO(archive)) as z:
            z.extractall(tmp)
        src = tmp / "corpus/web"
        db = tmp / "web.db"
        invoke(db, "ingest", "--root", src)
        census = json.loads(invoke(db, "native-census"))
        print("Quarry", census["summary"])
        rows = census["rows"]
        if len({r["key"] for r in rows}) != 160 or len(rows) != 160:
            raise ValueError("unexpected source inventory")
        runtime = invoke(db, "native-export")
        if len(runtime.splitlines()) != census["summary"]["objects"]:
            raise ValueError("incomplete runtime export")
        [closure] = [r["key"] for r in rows if r["file"] == "src/settings.ts" and
                     r["kind"] == "ArrowFunction" and r["counts"].get("number") == 2]
        agreement = ROOT / "plugins/typescript/agreement"
        calls = (agreement / "web.cases.tsv").read_text().splitlines()
        recordings = dict(s.split("\t", 1) for s in (agreement / "web.node.tsv").read_text().splitlines())

        if group == "controls":
            # Both proposals predict a change on every completed observation.
            # A missing control must never become a verified transaction.
            for key, witness in [("src/availability.ts:allSlots", False),
                                 ("src/pages/index-page.ts:minutesViaWorker", True)]:
                selector = ("--file", key.split(":")[0], "--key", key)
                start = json.loads(invoke(db, "native-read", *selector))
                old, new = "f64(4620693217682128896)", "f64(4621256167635550208)"  # 8 to 9
                if start["definition"].count(old) != 1:
                    raise ValueError(("unexpected bound", key))
                selected = [s for s in calls if s.split("\t")[1] == key
                            and not recordings[s.split("\t")[0]].startswith("nohost\t")]
                baseline = {s.split("\t")[0]: recordings[s.split("\t")[0]] for s in selected}
                changes = {}
                for i, observed in baseline.items():
                    if witness:
                        # Change the worker ID length in every recorded host request.
                        predicted = observed.replace("num:4020000000000000]", "num:4022000000000000]")
                    else:
                        # Starting one hour later removes four quarter-hour slots.
                        predicted = "arr:[" + observed.split(",", 4)[4]
                    if predicted == observed:
                        raise ValueError(("expected no unchanged observation", i))
                    changes[i] = [observed, predicted]
                cases = tmp / "controls.tsv"
                cases.write_bytes(("\n".join(selected) + "\n").encode())
                args = ["--cases", cases]
                reason = "need a changed target and an unchanged target control"
                if witness:
                    reason = "each changed project entry requires an unchanged control"
                    bundle = save(tmp / "controls.json", dict(cases=cases.read_text(),
                                  importMap=(src / "index.html").read_text(encoding="utf8"),
                                  baseline="".join(i + "\t" + s + "\n" for i, s in baseline.items())))
                    args.extend(["--regression", bundle])
                plan = save(tmp / "plan.json", dict(target=start["target"], witness=witness, changes=changes,
                                                    definition=start["definition"].replace(old, new)))
                invoke(db, "native-preview", "--plan", plan, *args, refusal=reason)
                if json.loads(invoke(db, "native-read", *selector)) != start or invoke(db, "native-export") != runtime:
                    raise ValueError("rejected edit changed the store")
                invoke(db, "verify")
                runpy.run_path(str(ROOT / "scripts/check-typescript-coverage.py"))["record_no_control"](start, cases, changes)
                print(key, "refused without a control", len(selected), "completed cases")
            return

        def change(file, key, entry, old, new, token, replacement, update, replay=False):
            selector = ("--file", file, "--key", key)
            start = json.loads(invoke(db, "native-read", *selector))
            if not start["checked"] or start["definition"].count(old) != 1:
                raise ValueError(("unexpected native edit", key))
            definition = start["definition"].replace(old, new)
            witness = key != entry or replay
            linked = []
            if key != entry:
                parent = json.loads(invoke(db, "native-read", "--file", file, "--key", entry))["definition"]
                if parent.count(old) != 1:
                    raise ValueError("unexpected inlined equation")
                linked = [dict(key=entry, definition=parent.replace(old, new))]
            selected = [s for s in calls if s.split("\t")[1] == entry]
            baseline = {s.split("\t")[0]: recordings[s.split("\t")[0]] for s in selected}
            expected = {}
            for line in selected:
                i, _, *args = line.split("\t")
                before = baseline[i]
                after = update(before, args)
                if after != before:
                    expected[i] = [before, after]
            cases = tmp / "calls.tsv"
            cases.write_bytes(("\n".join(selected) + "\n").encode())
            args = ["--cases", cases]
            if witness:
                bundle = save(tmp / "regression.json", {
                    "importMap": (src / "index.html").read_text(encoding="utf8"),
                    "baseline": "".join(i + "\t" + s + "\n" for i, s in baseline.items()),
                    "cases": cases.read_text(), "supplemental": ""})
                args.extend(["--regression", bundle])
            before = tmp / ("base-" + entry.split(":")[-1])
            invoke(db, "write", "--base", str(start["target"]["base"]), "--out", before)
            original = files(before)
            if original[file].count(token) != 1:
                raise ValueError("stale Quarry source anchor")
            for reverse in (False, True):
                current = json.loads(invoke(db, "native-read", *selector)) if reverse else start
                want = start["definition"] if reverse else definition
                outcomes = {i: pair[::-1] for i, pair in expected.items()} if reverse else expected
                data = dict(target=current["target"], definition=want, changes=outcomes, witness=witness)
                if linked:
                    if not reverse:
                        invoke(db, "native-preview", "--plan", save(tmp / "incomplete.json", data), *args,
                               refusal="no exact inverse")
                    data["related"] = [dict(key=entry, definition=parent)] if reverse else linked
                plan = save(tmp / "plan.json", data)
                preview = json.loads(invoke(db, "native-preview", "--plan", plan, *args))
                if preview["evidence"]["mode"] != ("witness" if witness else "direct"):
                    raise ValueError("wrong evidence class")
                if not replay and (preview["evidence"]["directEntries"] != [entry] or
                                   preview["evidence"]["direct"] != len(selected)):
                    raise ValueError("missing independent direct calls")
                if replay and (preview["evidence"]["direct"] or not preview["evidence"]["witnesses"]):
                    raise ValueError("missing independent recorded replay")
                receipt = save(tmp / "preview.json", preview)
                result = json.loads(invoke(db, "native-apply", "--plan", plan, *args, "--receipt", receipt))
                if not reverse:
                    forward = result
                out = tmp / ("write-" + str(result["rev"]))
                invoke(db, "write", "--base", str(result["rev"]), "--out", out)
                golden = original if reverse else {**original, file: original[file].replace(token, replacement)}
                if files(out) != golden or json.loads(invoke(db, "native-read", *selector))["definition"] != want:
                    raise ValueError(("Quarry writer or native mismatch", key, reverse))
                print("Quarry", key, "reverse" if reverse else "forward", len(expected), "changes", len(selected), "cases")
            invoke(db, "verify")
            if invoke(db, "native-export") != runtime:
                raise ValueError("reverse did not recover the native runtime")
            record = runpy.run_path(str(ROOT / "scripts/check-typescript-coverage.py"))["record"]
            record(forward, result, cases, expected)

        def text_change(key, a, b, token, replacement):
            prefix = "str:" + a.encode("utf-16be").hex()
            target = "str:" + b.encode("utf-16be").hex()
            change(key.split(":")[0], key, key, '"' + a.encode("utf-16le").hex() + '"',
                   '"' + b.encode("utf-16le").hex() + '"', token, replacement,
                   lambda s, _: target + s[len(prefix):] if s.startswith(prefix) else s)

        def exclude_saturday(s, _):
            if not s.startswith("set:[") or not s.endswith("]"):
                raise ValueError("unexpected weekend outcome")
            return "set:[" + ",".join(x for x in s[5:-1].split(",") if x != "num:4018000000000000") + "]"

        if group == "outputs":
            # A CSV day list becomes one invalid number under the new separator.
            # Single-number inputs still take the same path.
            key = "src/settings.ts:weekendDays"
            change("src/settings.ts", key, key, '"2c00"', '"3b00"', b'.split(",")', b'.split(";")',
                   lambda s, args: "set:[]" if "," in bytes.fromhex(args[0][4:]).decode("utf-16be") else s)
            key = "src/refusals.ts:refusalMessage"
            change("src/refusals.ts", key, key, '"2000280063006f00640065002000"', '"20002800720075006c0065002000"',
                   b"} (code ${", b"} (rule ${", lambda s, _: s.replace(" (code ".encode("utf-16be").hex(),
                                                                 " (rule ".encode("utf-16be").hex()))
            return
        if group == "replays":
            for key, old, new in [("src/pages/admin-page.ts:failure", "Service answered HTTP ", "Service returned HTTP "),
                                  ("src/router.ts:loadRoutes", "routes ", "paths ")]:
                def expected(s, _):
                    result, sep, trace = s.partition("\t")
                    return result.replace(old.encode("utf-16be").hex(), new.encode("utf-16be").hex(), 1) + sep + trace

                change(key.split(":")[0], key, key, '"' + old.encode("utf-16le").hex() + '"',
                       '"' + new.encode("utf-16le").hex() + '"', b'`' + old.encode(), b'`' + new.encode(),
                       expected, replay=True)
            return
        change("src/settings.ts", closure, "src/settings.ts:weekendDays", "f64(4618441417868443648)",
               "f64(4617315517961601024)", b"n <= 6", b"n <= 5", exclude_saturday)
        text_change("src/fees/flags.ts:toolClassName", "class ", "group ", b'`class $', b'`group $')
        text_change("src/format.ts:Format.cents", "-", "\u2212", b'? "-" : ""', '? "\u2212" : ""'.encode())


if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    groups = {"challenge": challenge, "review": review, "quarry": quarry,
              "outputs": lambda: quarry("outputs"), "replays": lambda: quarry("replays"),
              "controls": lambda: quarry("controls")}
    parser.add_argument("group", choices=groups, default="challenge", nargs="?")
    groups[parser.parse_args().group]()
