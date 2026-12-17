"""WG-7135. Check the persisted runtime with source and compiler unavailable."""
import hashlib
import io
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
BIN = Path(os.getenv("NOEMA_BIN_DIR", ROOT / ".lake/build/bin")).resolve()
TS = BIN / ("noema-ts.exe" if os.name == "nt" else "noema-ts")
QUERY = BIN / ("noema-query.exe" if os.name == "nt" else "noema-query")
LIB = Path(os.getenv("TSLIB", Path(os.getenv("APPDATA", "")) / "npm/node_modules/typescript/lib")).resolve()
AGREE = ROOT / "plugins/typescript/agreement"


def check(condition, message):
    if not condition:
        raise ValueError(message)


def invoke(db, repo, action, *args, refusal=None):
    env = os.environ.copy()
    flags = ["--db", db, "--repo", repo]
    if action == "runtime":
        # Keep the Lean DLL search path, remove Node, and poison the compiler path.
        env["PATH"] = os.pathsep.join(p for p in env["PATH"].split(os.pathsep)
                                      if p and shutil.which("node", path=p) is None)
        env["TSLIB"] = str(db.parent / "missing-compiler")
        env.pop("NODE_PATH", None)
        check(shutil.which("node", path=env["PATH"]) is None, "Node still on offline PATH")
    else:
        flags.extend(["--tslib", LIB])
    p = subprocess.run([TS, "project", action, *flags, *args], capture_output=True, env=env,
                       cwd=db.parent, timeout=420)
    if refusal is not None:
        check(p.returncode != 0 and refusal in (p.stderr + p.stdout).decode("utf8", "replace"),
              ("expected refusal", refusal, p.returncode, p.stderr[-1000:], p.stdout[-300:]))
    elif p.returncode:
        raise ValueError((repo, action, args[:2], p.returncode, p.stderr[-1500:], p.stdout[-300:]))
    return p.stdout


def runtime(db, repo, *args, **kw):
    return invoke(db, repo, "runtime", *args, **kw)


def status(db, repo):
    report = json.loads(runtime(db, repo, "status"))
    check(report["complete"] is True, (repo, report.get("refusal")))
    rows = report["origins"]
    for field in ("stable", "scoped", "key", "id"):
        check(len({r[field] for r in rows}) == len(rows), ("duplicate origin", field))
    return {row["key"]: row for row in rows}


def quarry(tmp):
    packed = subprocess.check_output(["git", "-C", ROOT, "archive", "--format=zip", "HEAD", "corpus/web"],
                                     timeout=90)
    with zipfile.ZipFile(io.BytesIO(packed)) as archive:
        archive.extractall(tmp)
    db, repo = tmp / "quarry.db", "web"
    root = tmp / "corpus/web"
    first = json.loads(invoke(db, repo, "ingest", "--root", root).splitlines()[0])["rev"]
    root.rename(tmp / "detached")
    reference = invoke(db, repo, "native-export")
    exported = runtime(db, repo, "export")
    check(reference and exported == reference, "stored program differs from fresh translation")
    origins = status(db, repo)
    check(len(origins) == 160, ("Quarry definition count", len(origins)))
    rows = json.loads(runtime(db, repo, "effects"))
    check(len(rows) == len(origins) and {r["key"] for r in rows} == set(origins), "missing effects")
    pure = "src/widgets/load.ts:resolveWidgetName"
    host = "src/widgets/load.ts:loadWidget"
    view = json.loads(runtime(db, repo, "read", origins[pure]["scoped"]))
    check(view["key"] == pure and "js.lib.includesV" in view["definition"] and
          "js.lib.includesV" in view["directRefs"] and not view["host"] and not view["possibleEffects"],
          "incorrect pure widget definition")
    effect = json.loads(runtime(db, repo, "effects", origins[host]["stable"]))
    paths = effect["requestDependencies"]["paths"]
    check(any(p["request"] == "loadModule" and p["path"][0] == effect["scoped"] for p in paths),
          ("missing dependency path to dynamic import", paths))
    check(effect["key"] == host and effect["host"] and effect["possibleEffects"] == ["js.host"] and
          effect["observed"] is None and any(u["reason"] == "dynamic-dispatch" and u.get("hint") == "import"
                                             for u in effect["unresolved"]),
          "host effect or unresolved dynamic import lost")
    file = origins[pure]["file"]
    links = json.loads(runtime(db, repo, "origins", file))
    check({row["key"] for row in links} == {k for k, o in origins.items() if o["file"] == file},
          "wrong reverse lookup")
    link, = json.loads(runtime(db, repo, "origins", origins[pure]["id"]))
    check(link["key"] == pure and link["symbolStatus"] == "exact" and link["symbol"] and
          link["writer"] == "ts.project.file:web:" + file and link["span"][0] == 8,
          ("incorrect source provenance", link))
    # Join the ordinary Datalog facts across the writer, compiler and runtime.
    rule = ('hostSymbol(S) :- fact("origin", C, S, _, "src/widgets/load.ts", _), '
            'fact("translation", C, _, _, _, _), fact("effect", C, "effect:js.host", _, _, _). '
            '? hostSymbol(S).')
    result = subprocess.check_output([QUERY, "--db", db, "--repo", repo, "datalog", "-e", rule],
                                     timeout=180).decode("utf8").splitlines()
    check(effect["symbol"] in result and link["symbol"] not in result, ("wrong host symbols", result))
    runtime(db, repo, "read", "missing.ts:f", refusal="runtime.unknown-origin")
    lines = runtime(db, repo, "observe", "--cases", AGREE / "web.cases.tsv").splitlines()
    cases = (AGREE / "web.cases.tsv").read_text(encoding="utf8").splitlines()
    recorded = (AGREE / "web.node.tsv").read_text(encoding="utf8").splitlines()
    check(len(lines) == len(cases) == len(recorded) == 1529, "incomplete offline replay")
    for raw, case, golden in zip(lines, cases, recorded):
        cid, key, *_ = case.split("\t")
        gid, expected = golden.split("\t", 1)
        got = json.loads(raw)
        check(got["snapshot"] == view["snapshot"] and got["project"] == repo and
              got["caseDigest"] == hashlib.sha256(case.encode()).hexdigest(), ("unbound observation", cid))
        check(cid == gid == got["id"] and key == got["key"] and expected == got["outcome"],
              ("offline replay mismatch", cid, key))
    # Request evidence for a specific stored definition. Indirect calls
    # through another entry point use the same observer and host tape.
    router = "src/router.ts:loadRoutes"
    selected = [case for case in cases if case.split("\t")[1] in (pure, router)]
    trace_file = tmp / "widget-traces.tsv"
    trace_file.write_bytes(("\n".join(selected) + "\n").encode())
    expected = dict(line.split("\t", 1) for line in recorded)
    for key in (pure, router):
        static = json.loads(runtime(db, repo, "branches", key))
        report = json.loads(runtime(db, repo, "branches", key, "--cases", trace_file))
        check(report["snapshot"] == view["snapshot"] and report["origin"]["key"] == key and
              report["definition"] == origins[key]["id"], "unbound branch report")
        check([b["id"] for b in static["branches"]] == [b["id"] for b in report["branches"]] and
              len(selected) == len(report["cases"]), "lost branch or observation")
        observed = {c["id"]: c for c in report["cases"]}
        for line in selected:
            cid = line.split("\t")[0]
            check(observed[cid]["outcome"] == expected[cid] and
                  observed[cid]["input"]["caseDigest"] == hashlib.sha256(line.encode()).hexdigest(),
                  ("probe changed observed behavior", cid))
        check(any(r["trace"] for r in report["cases"]), ("empty trace", key))
        if key == pure:
            for cid, arms in (("w0139", ["T"]), ("w0124", ["F", "T"]), ("w0122", ["F", "F"])):
                check([e.rsplit("/", 1)[1] for e in observed[cid]["trace"]] == arms,
                      ("unexpected widget path", cid, observed[cid]))
            check(len(report["branches"]) == 4 and
                  all(b["status"] == "witnessed-reachable" for b in report["branches"]), "missing widget arm")
        print(key, len(report["branches"]), "native arms,", len(selected), "traced cases matched Node.")
    print("Quarry offline runtime matched 160 origins, fresh native export and all 1529 Node recordings.")

    # Mutate only the URL passed to fetch. The recorded host still returns the
    # same responses. Both happy paths and thrown HTTP errors should be identical.
    changed = tmp / "detached" / "src/router.ts"
    original = changed.read_bytes()
    check(original.count(b"fetch(url)") == 1, "unexpected router fixture")
    changed.write_bytes(original.replace(b"fetch(url)", b'fetch(url + "?preview")'))
    second = json.loads(invoke(db, repo, "ingest", "--root", tmp / "detached").splitlines()[0])["rev"]
    (tmp / "detached").rename(tmp / "unavailable")
    diff = json.loads(runtime(db, repo, "--base", str(first), "semantic-diff", "--head", str(second),
                              "--cases", AGREE / "web.cases.tsv"))
    check(len(diff["cases"]) == len(cases) and diff["base"]["snapshot"] == view["snapshot"],
          ("wrong comparison scope", diff["summary"]))
    for line, row in zip(cases, diff["cases"]):
        cid, entry, *_ = line.split("\t")
        old, new = row["before"], row["after"]
        log = ";".join(e["request"] for e in old["effects"])
        check(row["id"] == cid and old["result"] + ("\t" + log if log else "") == expected[cid],
              ("comparison disagrees with Node recording", cid))
        if entry == router:
            check(row["hiddenChange"] is True and row["firstEffectDifference"] == 0
                  and old["result"] == new["result"]
                  and new["effects"][0]["request"].endswith("?preview".encode("utf-16-be").hex() + "]"),
                  ("missed changed fetch with identical completion", cid, row))
        elif entry == pure:
            check(row["status"] == "matched", ("unrelated widget behavior changed", cid, row))
    print("Quarry fetch mutation across all recorded cases", diff["summary"])


def isolation(tmp):
    db = tmp / "isolated.db"
    root = tmp / "app"
    root.mkdir()
    (root / "tsconfig.json").write_text(json.dumps({"compilerOptions": {
        "target": "ES2022", "module": "ES2022", "rootDir": ".", "outDir": "dist",
        "strict": True, "types": [], "skipLibCheck": True}}), encoding="utf8")
    source = root / "a.ts"
    key = "a.ts:probe"
    cases = tmp / "probe.tsv"
    cases.write_bytes(b"one\ta.ts:probe\n")

    def ingest(name, value, before=""):
        text = (before + f"export function probe(): number {{ return {value}; }}\n"
                "export function keep(xs: number[]) { return xs.map(x => x + 1); }\n")
        source.write_bytes(text.encode())
        receipt = invoke(db, name, "ingest", "--root", root)
        return str(json.loads(receipt.splitlines()[0])["rev"])

    def expect(name, n, *flags):
        answer = json.loads(runtime(db, name, *flags, "observe", "--cases", cases))
        check(answer["outcome"] == "num:" + struct.pack(">d", n).hex(), (name, n, answer))

    first = ingest("left", 1)
    before = status(db, "left")
    check(any(r["kind"] == "ArrowFunction" for r in before.values()), "missing lifted closure")
    ingest("right", 2)
    other = status(db, "right")
    check({o["scoped"] for o in before.values()}.isdisjoint(o["scoped"] for o in other.values()),
          "runtime namespace collision")
    expect("left", 1)
    expect("right", 2)
    invalid = tmp / "invalid.tsv"
    invalid.write_bytes(b"one\ta.ts:probe\ntwo\ta.ts:absent\n")
    data = runtime(db, "left", "observe", "--cases", invalid, refusal="runtime.unknown-entry")
    check(not data, "invalid batch leaked partial observations")
    runtime(db, "right", "read", before[key]["scoped"], refusal="runtime.unknown-origin")
    edit = ("--file", "a.ts", "--symbol", "probe", "--old", "1", "--expression", "3")
    invoke(db, "left", "replace-expression", *edit, "--base", first, refusal="stale")
    expect("left", 1)
    receipt = json.loads(invoke(db, "left", "replace-expression", *edit).splitlines()[0])
    check(0 < receipt["reusedEffectSummaries"] < len(before), ("invalid reuse count", receipt))
    # verify reconstructs every runtime object and summary without a cache.
    invoke(db, "left", "verify")
    expect("left", 3)
    expect("right", 2)
    expect("left", 1, "--base", first)

    def compare(old, new, path=cases, **kwargs):
        raw = runtime(db, "left", "--base", old, "semantic-diff", "--head", new, "--cases", path, **kwargs)
        if not raw:
            return None
        report = json.loads(raw)
        check(str(report["base"]["revision"]) == old and str(report["head"]["revision"]) == new,
              ("revision pair", report))
        return report["cases"]

    edited = str(receipt["rev"])
    changed, = compare(first, edited)
    check(changed["resultChanged"] is True and changed["effectsChanged"] is False,
          ("missed stored return edit", changed))
    compare(first, edited, invalid, refusal="runtime.unknown-entry")
    relocated = ingest("left", 3, "// moved \U0001f50e\r\n\r\nexport function added() { return 0; }\r\n")
    same, = compare(edited, relocated)
    check(same["status"] == "matched", ("source movement changed behavior", same))
    moved = status(db, "left")
    check("a.ts:added" in moved and moved[key]["start"] > before[key]["start"], "insertion not observed")
    unchanged = {(r["kind"], r["stable"], r["scoped"]) for r in before.values()}
    check(unchanged <= {(r["kind"], r["stable"], r["scoped"]) for r in moved.values()},
          "insertion changed unaffected runtime identities")
    ingest("left", 3)
    runtime(db, "left", "read", moved["a.ts:added"]["scoped"], refusal="runtime.unknown-origin")
    check(set(status(db, "left")) == set(before), "deleted definition survived")
    expect("right", 2)
    clock = ingest("left", "clocked()", "function clocked() { Date.now(); return 3; }\n")
    cases.write_bytes(b"answered\ta.ts:probe\thost:num:0000000000000000\nunanswered\ta.ts:probe\n")
    answered, pending = compare(edited, clock)
    check(answered["hiddenChange"] is True and answered["firstEffectDifference"] == 0
          and answered["after"]["effects"][0]["request"] == "[clock]"
          and pending["resultChanged"] is None and pending["effectsChanged"] is True,
          ("same return with extra clock read", answered, pending))
    blocked = compare(clock, clock)[1]
    check(blocked["status"] == "inconclusive", ("missing tape certified", blocked))
    print("Project isolation, revision replay, semantic changes, stable identities and deletion passed.")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as work:
        isolation(Path(work))
        quarry(Path(work))
