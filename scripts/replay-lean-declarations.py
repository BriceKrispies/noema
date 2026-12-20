"""Persist and kernel-replay Lean definitions requested by a refusal report.

Run from a trusted built checkout. Supply a TraversalWorkload report to
--report or a JSON array of compiler names to --names. Use --module for
additional trusted imports. With --verify REV, reopen that exact revision
of --db instead of ingesting. The output directory must be new each time.

This checks native Lean equality under pinned imports. It never removes a
refusal, asserts executable translation or authorizes a replacement.
"""
import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
LIB = ROOT / ".lake/build/lib/lean"
CLI = ROOT / ".lake/build/bin" / ("noema.exe" if os.name == "nt" else "noema")
DRIVER = Path(__file__).with_name("ReplayDeclarations.lean")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def packed(value):
    return json.dumps(value, ensure_ascii=False, separators=(",", ":")).encode()


def load(path):
    return json.loads(path.read_bytes())


def names(xs):
    require(isinstance(xs, list) and xs and all(isinstance(x, str) and x for x in xs)
            and len(set(xs)) == len(xs), "expected distinct, nonempty declaration names")
    return xs


def select(report, capability):
    """Retain the old population, even when the frontend now accepts an entry."""
    roots = names(report["roots"])
    (group,) = [b for b in report["blockers"] if b["capability"] == capability]
    targets = names(group["roots"])
    require(set(targets) <= set(roots), "blocker outside requested population")
    links = {k: set() for k in targets}
    for cause in group["causes"]:
        c = cause["name"]
        for root in names(cause["roots"]):
            links[root].add(c)
    require(all(links.values()), "unexplained blocker")
    # Store direct causes too, even when the provider is in a library.
    for c in names([x["name"] for x in group["causes"]]):
        links.setdefault(c, {c})
    return roots, targets, [[n, sorted(cs)] for n, cs in sorted(links.items())]


def driver(modules):
    for m in modules:
        require(re.fullmatch(r"[A-Za-z_][A-Za-z_0-9]*(?:\.[A-Za-z_][A-Za-z_0-9]*)*", m),
                "expected a trusted Lean module name")
    return "".join(f"import {m}\n" for m in modules).encode() + DRIVER.read_bytes()


def run_lean(out, source, action, pin=""):
    env = dict(os.environ, LEAN_PATH=str(LIB), NOEMA_REPLAY_DIRECTORY=str(out),
               NOEMA_REPLAY_ACTION=action, NOEMA_REPLAY_PIN=pin)
    p = subprocess.run(["lean", "-DwarningAsError=true", "--stdin"], input=source,
                       cwd=ROOT, env=env, capture_output=True)
    log = p.stdout + p.stderr
    (out / (action + ".log")).write_bytes(log)
    require(p.returncode == 0, log.decode("utf8", "replace")[-2000:])


def digest(path):
    h = sha256()
    with path.open("rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def environment(imports, source):
    # Bind the complete import order including private and executable
    # companions. Omit absolute paths so identical builds can be relocated.
    manifest = []
    for name, path in imports:
        base = Path(path)
        files = {"olean": digest(base)}
        for ext in (".olean.private", ".olean.server", ".ir", ".ir.sig"):
            other = base.with_suffix(ext)
            if other.exists():
                files[ext[1:]] = digest(other)
        manifest.append([name, files])
    return dict(driver=sha256(source).hexdigest(), compiler=digest(Path(shutil.which("lean"))),
                toolchain=digest(ROOT / "lean-toolchain"), imports=manifest)


def rpc(db, requests):
    lines = b"".join(packed(dict(jsonrpc="2.0", id=i, method=method, params=params)) + b"\n"
                     for i, (method, params) in enumerate(requests))
    result = subprocess.run([CLI, "--db", db, "rpc"], input=lines, cwd=ROOT, capture_output=True)
    require(result.returncode == 0, result.stderr.decode("utf8", "replace")[-1000:])
    replies = [json.loads(line) for line in result.stdout.splitlines()]
    require(len(replies) == len(requests), "missing or extra store replies")
    for i, row in enumerate(replies):
        require(row.get("id") == i and "result" in row and "error" not in row,
                str(row.get("error", "wrong request id"))[:800])
    return [row["result"] for row in replies]


def store(db, schema, rows, revision):
    objects = schema + [[k, {"value": {"ty": {"adt": [schema[-1][0], []]}, "hex": h}}] for k, h in rows]
    keys = names([k for k, _ in objects])
    if revision is None:
        base = rpc(db, [("rev.get", {})])[0]["rev"]
        txn = dict(base=base, message="Store native Lean declaration records",
                   ops=[{"put": pair} for pair in objects])
        response, = rpc(db, [("txn.commit", txn)])
        require(response["committed"], "store refused declaration records")
        revision = response["rev"]
    # A new process is essential. Verify persisted schema and values, never a
    # live in-memory snapshot of the proposal.
    replies = rpc(db, [("object.get", dict(id=k, rev=revision)) for k in keys])
    readback = []
    for i, ((key, expected), item) in enumerate(zip(objects, replies)):
        require(item["id"] == key and item["rev"] == revision, "wrong readback identity")
        actual = item["object"]
        require(actual == expected, f"stale or modified readback {key}")
        if i >= len(schema):
            readback.append([key, actual["value"]["hex"]])
    return revision, readback


def main(args):
    out, db = args.out.resolve(), args.db.resolve()
    require(args.verify is None or db.is_file(), "verification requires an existing store")
    if args.report:
        roots, targets, requests = select(load(args.report), args.blocker)
    else:
        roots = targets = names(load(args.names))
        requests = [[n, [n]] for n in roots]
    source = driver(args.module)
    out.mkdir(parents=True)
    (out / "roots.json").write_bytes(packed(roots))
    (out / "requests.json").write_bytes(packed(requests))
    run_lean(out, source, "inventory")
    imports = load(out / "imports.json")
    manifest = environment(imports, source)
    (out / "environment.json").write_bytes(packed(manifest))
    pin = digest(out / "environment.json")
    print(f"Capturing {len(requests)} definitions under {len(imports)} imports", flush=True)
    run_lean(out, source, "capture", pin)
    rows = load(out / "export.json")
    require(len(rows) == len(requests), "capture omitted declarations")
    revision, readback = store(db, load(out / "schema.json"), rows, args.verify)
    (out / "readback.json").write_bytes(packed(readback))
    print(f"Checking {len(readback)} retrieved definitions at revision {revision}", flush=True)
    run_lean(out, source, "replay", pin)
    require(environment(imports, source) == manifest, "compiled environment changed during replay")
    checks = load(out / "checks.json")
    require([r["root"] for r in checks] == [n for n, _ in requests] and
            [r["key"] for r in checks] == [k for k, _ in rows], "unbound kernel replay")
    verified = {c["root"] for c in checks if "axioms" in c and "refused" not in c}
    refused = [c for c in checks if c["root"] not in verified]
    accepted = set(load(out / "extraction.json")["acceptedRoots"])
    stats = dict(revision=revision, pin=pin, requested=len(roots), extracted=len(accepted),
                 targets=len(targets), nativeEqual=len(verified.intersection(targets)),
                 extractedTargets=len(accepted.intersection(targets)), records=len(rows),
                 refused=refused, readback=digest(out / "readback.json"))
    (out / "report.json").write_bytes(packed(stats))
    print(json.dumps(stats)[:1200])
    require(not refused, "kernel refused declarations, see checks.json")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--report", type=Path)
    group.add_argument("--names", type=Path)
    parser.add_argument("--blocker", default="unsupported type (sort)")
    parser.add_argument("--module", action="append", default=[])
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--db", type=Path, required=True)
    parser.add_argument("--verify", type=int, metavar="REV")
    parser.add_argument("--allow-build", required=True, action="store_true",
                        help="allow Lean to load trusted compiled modules")
    main(parser.parse_args())
