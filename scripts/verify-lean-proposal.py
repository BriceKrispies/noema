"""Measure a source-bound Lean proposal with the installed baseline verifier.

Example:
  python scripts/verify-lean-proposal.py --repo . --proposal edit.json \
    --root-module NoemaShell.AuditRoots --root-module LeanElab.Exporter --allow-build

For a typed edit use --db STORE --staged STAGE_RESULT in place of --proposal.
The stored draft and revision are replayed before the writer emits a file.
Successful typed verification also replays a fresh read-only source backup
before export. This observes the draft at that point and grants no lease.
Use --ledger-db NEW.db to keep the private verification store, including all
baseline history and the pending invalidation branch. Otherwise it is discarded.

Run only for a trusted project and reviewed replacement. Lake and Lean elaboration
can execute project code. A separate checkout isolates files, not OS permissions.
No result authorizes a merge or establishes general semantic equivalence.
"""
import argparse
import csv
from contextlib import closing, contextmanager
from hashlib import sha256
import json
import os
from pathlib import Path, PurePosixPath
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import time


EXE = ".exe" if os.name == "nt" else ""
LEVELS = ["bytes", "syntax", "semantics", "meaning"]
FIELDS = ("root", "path", "name", "sourceSha256", "startByte", "endByte",
          "replacement", "candidateSha256", "strategy")
LOSSES = ("lost", "removedDeclarations", "lostProofs", "lostBodies",
          "lostLogicalRoles", "lostCommandCoverage", "lostModules")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, f"duplicate JSON field {key!r}")
        result[key] = value
    return result


def same_json(left, right):
    # Python equality identifies True, 1 and 1.0. The RPC distinguishes them.
    return json.dumps(left, sort_keys=True, allow_nan=False) == json.dumps(
        right, sort_keys=True, allow_nan=False)


def digest(path):
    h = sha256()
    with path.open("rb") as f:
        for part in iter(lambda: f.read(1024 * 1024), b""):
            h.update(part)
    return h.hexdigest()


def run(cwd, *args, env=None):
    process = subprocess.run(args, cwd=cwd, env=env, capture_output=True)
    if process.returncode:
        message = (process.stdout + process.stderr)[-3000:].decode("utf-8", "replace")
        raise ValueError(f"{Path(args[0]).name} exited {process.returncode}: {message}")
    return process.stdout


def git(repo, *args):
    # Never let caller-supplied worktree or index overrides redirect a write.
    env = {k: v for k, v in os.environ.items() if k not in {
        "GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR",
        "GIT_OBJECT_DIRECTORY", "GIT_ALTERNATE_OBJECT_DIRECTORIES"}}
    env.update(GIT_OPTIONAL_LOCKS="0", GIT_NO_REPLACE_OBJECTS="1")
    return run(repo, "git", "-c", "core.autocrlf=false", "-c", "core.hooksPath=" + os.devnull,
               "-c", "commit.gpgSign=false", "-c", "core.fsmonitor=false", *args, env=env)


def assert_clean(repo, commit):
    require(git(repo, "rev-parse", "HEAD").decode().strip() == commit, "HEAD changed")
    state = git(repo, "status", "--porcelain=v1", "-z", "--untracked-files=normal")
    for entry in state.split(b"\0"):
        # Lake creates these in otherwise clean packages without a .gitignore.
        if entry not in (b"", b"?? .lake/", b"?? lake-manifest.json"):
            raise ValueError(f"unexpected worktree change in {repo}: {entry!r}")


def clone(repo, dest, commit):
    dest.mkdir()
    git(dest, "clone", "--quiet", "--no-local", "--no-checkout", "--no-tags", "--", str(repo), ".")
    git(dest, "checkout", "--quiet", "--detach", commit)
    assert_clean(dest, commit)


def original_bytes(repo, commit, p):
    path = p["path"]
    rel = PurePosixPath(path)
    require(rel.as_posix() == path and not rel.is_absolute() and rel.suffix == ".lean"
            and ":" not in path and "\\" not in path and ".." not in rel.parts
            and rel.parts[0].lower() not in {".git", ".lake", "lakefile.lean"},
            "expected a repository-relative Lean module path")
    entry = git(repo, "ls-tree", "-z", commit, "--", ":(literal)" + path)
    mode, sep, filename = entry.partition(b"\t")
    require(sep and filename == path.encode() + b"\0" and
            mode.startswith((b"100644 blob ", b"100755 blob ")), "not a tracked regular file")
    original = git(repo, "cat-file", "blob", mode.split()[-1].decode())
    require(sha256(original).hexdigest() == p["sourceSha256"], "stale source hash")
    return original


def patch_bytes(repo, commit, p):
    original = original_bytes(repo, commit, p)
    a, b = p["startByte"], p["endByte"]
    require(type(a) is int and type(b) is int and 0 <= a < b <= len(original), "invalid byte span")
    old = original[a:b].decode("utf-8")
    require(p.get("original", old) == old, "original byte span differs")
    edited = original[:a] + p["replacement"].encode("utf-8") + original[b:]
    require(edited != original and sha256(edited).hexdigest() == p["candidateSha256"],
            "empty edit or incorrect candidate hash")
    return original, edited


def materialize(repo, commit, dest, path, original, edited):
    clone(repo, dest, commit)
    target = dest / path
    require(target.resolve() == target and target.read_bytes() == original,
            "checkout did not preserve the exact source blob")
    target.write_bytes(edited)
    git(dest, "add", "--", ":(literal)" + path)
    git(dest, "-c", "user.name=Proposal verifier", "-c", "user.email=verifier@example.invalid",
        "commit", "-qm", "Measure proposed Lean source edit")
    revised = git(dest, "rev-parse", "HEAD").decode().strip()
    require(git(dest, "diff-tree", "-r", "--no-commit-id", "--name-status", "-z",
                "--no-renames", commit, revised) == b"M\0" + path.encode() + b"\0",
            "candidate contains unapproved changes")
    require(git(dest, "cat-file", "blob", revised + ":" + path) == edited, "candidate blob changed")
    assert_clean(dest, revised)
    return revised


@contextmanager
def checker(exe, db, env):
    # Stdio avoids both command-line size limits and repeatedly loading the store.
    with subprocess.Popen([exe, "--db", db, "rpc"], cwd=exe.parent, env=env,
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as child:
        serial = 0

        def call(method, **params):
            nonlocal serial
            serial += 1
            request = dict(jsonrpc="2.0", id=serial, method=method, params=params)
            child.stdin.write(json.dumps(request, ensure_ascii=False).encode() + b"\n")
            child.stdin.flush()
            reply = json.loads(child.stdout.readline())
            require(reply.get("id") == serial and "result" in reply,
                    f"{method} refused: {reply.get('error')}")
            return reply["result"]

        try:
            yield call
        finally:
            child.stdin.close()
            require(child.wait() == 0, "verification process failed")


def measure(call, repo, commit, *, inventory=False, fresh=False):
    receipt = call("ingest.run", root=str(repo), rev=commit)
    if fresh:
        require(receipt["stepsRun"] > 0 and receipt["stepsReused"] == 0 and receipt["written"] > 0,
                "candidate ingest reused cached evidence")
    if receipt["written"]:
        require(isinstance(receipt["commit"], dict) and receipt["commit"].get("committed") is True,
                "ingest transaction did not commit")
    status = call("ingest.status", root=str(repo), commit=commit)
    report = call("ingest.verify", root=str(repo), rev=commit, depth="meaning", inventory=inventory)
    if inventory:
        require(report["root"] == receipt["root"] and report["gitCommit"] == commit,
                "verified inventory does not match the ingest")
    tree = receipt["tree"]
    require(receipt["gitCommit"] == commit and report["commit"] == commit and
            tree == status["census"]["tree"] == report["tree"] and
            receipt["repo"] == status["census"]["repo"] == repo.name,
            "ingest does not match the pinned commit")
    require(not report["problems"], f"invalid stored evidence: {report['problems'][:3]}")
    levels = {e["path"]: e["level"] for e in status["entries"]}
    missing = {e["path"] for e in report["belowDepth"] if not e["exactWrite"]}
    require(len(levels) == len(status["entries"]) == report["files"] and
            len(levels) - len(missing) == report["exactWrites"], "inconsistent census")
    summary = dict(root=receipt["root"], gitCommit=commit, tree=tree, levels=report["levels"],
                   exactWrites=report["exactWrites"], exclusions=report["exclusions"])
    return summary, levels, missing


def copy_db(source, dest):
    if source and source.exists():
        with closing(sqlite3.connect(source.resolve().as_uri() + "?mode=ro", uri=True)) as src:
            with closing(sqlite3.connect(dest)) as dst:
                src.backup(dst)


def read_staged(call, draft, submitted):
    rev = call("rev.get", rev=draft["rev"])
    marker = f"noema.isolated.v1/{draft['rev']}/"
    require(rev["message"].startswith(marker), "expected an isolated revision")
    record = json.loads(rev["message"][len(marker):], object_pairs_hook=unique_object)
    require(same_json(record, submitted["change"]) and same_json(record["proposal"], draft["proposal"]),
            "submitted change differs from stored edit")
    proposals = [d for d in call("proposal.list") if d["proposal"] == draft["proposal"]]
    require(len(proposals) == 1 and same_json(proposals[0]["preview"], submitted["preview"]),
            "submitted preview differs from stored edit")
    # The writer also checks the active main and candidate heads, the
    # pending state, empty approvals and the exact stored transaction.
    return dict(parent=call("rev.get"), revision=rev, proposal=proposals[0],
                writer=call("lean.regenerateEdit", **draft))


def check_handoff(source, identity, exe, env, tmp, draft, submitted, expected):
    # A review can revoke this draft without changing either head or digest.
    # Never open the live database with the writable RPC server.
    with tempfile.TemporaryDirectory(dir=tmp) as folder:
        fresh = Path(folder) / "source.db"
        require(os.path.samestat(identity, source.stat()), "source database replaced before handoff")
        copy_db(source, fresh)
        require(fresh.is_file() and os.path.samestat(identity, source.stat()),
                "source database replaced during handoff")
        with checker(exe, fresh, env) as call:
            current = read_staged(call, draft, submitted)
        require(same_json(current, expected), "source edit changed before handoff")
    parent = current["parent"]
    return dict(base=parent["rev"], snapshot=parent["snapshot"], **draft,
                state="pending", promotionAuthorized=False)


def ledger_path(path, repo, db, tmp):
    """Never use an existing database, its aliases or its sidecars as output."""
    parent = path.parent.resolve(strict=True)
    dest = parent / path.name
    require(parent.is_dir() and path.suffix.lower() == ".db" and ":" not in path.name
            and not path.is_reserved() and not dest.is_relative_to(repo)
            and not dest.is_relative_to(tmp) and dest != db.resolve(strict=True)
            and not any(os.path.lexists(str(dest) + tail)
                        for tail in ("", "-wal", "-shm", "-journal", ".ingest.lock")),
            "--ledger-db must be a new .db outside the baseline with no existing sidecars")
    return dest


def retain_ledger(source, dest):
    # Copy only a closed, self-contained SQLite file. Publish by exclusive
    # hard link so a competing creator can never be overwritten or followed.
    require(not any(source.parent.glob(source.name + "-*")), "verification store has live sidecars")
    with tempfile.TemporaryDirectory(dir=dest.parent, prefix=".pending-") as name:
        folder = Path(name)
        if os.name == "nt":
            # Python versions before 3.13 ignore mode 0700 on Windows.
            # Restrict inheritance before any database bytes enter the folder.
            system = Path(os.environ["SystemRoot"]) / "System32"
            account = run(folder, system / "whoami.exe", "/user", "/fo", "csv", "/nh")
            identity = next(csv.reader([account.decode("ascii", "replace").strip()]), [])
            require(len(identity) == 2, "could not read private store owner")
            sid = identity[1]
            require(sid.startswith("S-1-") and all(x.isdigit() for x in sid[2:].split("-")),
                    "could not identify private store owner")
            run(folder, system / "icacls.exe", folder, "/inheritance:r", "/grant:r", f"*{sid}:(OI)(CI)F")
        private = folder / "ledger.db"
        with source.open("rb") as src, os.fdopen(os.open(
                private, os.O_WRONLY | os.O_CREAT | os.O_EXCL | getattr(os, "O_BINARY", 0), 0o600), "wb") as dst:
            shutil.copyfileobj(src, dst)
            dst.flush()
            os.fsync(dst.fileno())
        require(digest(private) == digest(source), "ledger copy differs from replayed store")
        os.link(private, dest)


def record_invalidation(call, pins):
    txn = call("lean.prepareInvalidation", **pins)
    require(set(txn) == {"branch", "base", "ops"} and txn["branch"].startswith("invalidation/")
            and txn["base"] == call("rev.get")["rev"] and len(txn["ops"]) == 1,
            "invalid pending ledger transaction")
    key, obj = txn["ops"][0]["put"]
    require(key.startswith("lean.invalidation:") and set(obj) == {"note"}
            and obj["note"]["target"] == pins["after"], "unexpected ledger operation")
    call("branch.create", name=txn["branch"], rev=txn["base"])
    receipt = call("txn.commit", **txn)
    require(receipt["committed"] is True and receipt["revision"]["parents"] == [txn["base"]]
            and call("rev.get")["rev"] == txn["base"], "ledger changed the candidate head")
    return receipt["rev"]


def target_evidence(call, root, p, module):
    data = call("lean.sourceDeclarations", root=root, path=p["path"], name=p["name"])
    require(len(data["sources"]) == 1 and data["sources"][0]["module"] == module,
            "proposal module missing or ambiguous")
    declarations = data["matches"]
    require(len(declarations) == 1 and declarations[0]["kind"] == "definition" and
            not declarations[0]["unsafe"] and declarations[0]["name"] == p["name"],
            "expected one safe definition at the proposed name")
    rows = [row for row in data["checkedDefinitions"]
            if (row["module"], row["name"]) == (module, p["name"])]
    literals = [row["result"] for row in data.get("kernelLiterals", [])
                if (row["module"], row["name"]) == (module, p["name"])]
    require(len(rows) <= 1 and len(literals) <= 1, "ambiguous target evidence")
    result = dict(executable=bool(rows), sourceSha256=data["sources"][0]["sha256"],
                  typeHash=declarations[0]["typeHash"], bodyHash=declarations[0]["bodyHash"])
    if literals:
        result["kernelLiteral"] = literals[0]
    # Constructor identities include source hashes, so comparing their raw
    # encodings across revisions would report spurious behavior changes.
    if (rows and rows[0]["agreement"] == "exhaustive" and len(rows[0]["calls"]) == 1
            and rows[0]["calls"][0]["args"] == []):
        result["checkedResult"] = rows[0]["calls"][0]["result"]
    return result


def verify(args, tmp):
    repo = args.repo.resolve(strict=True)
    require(Path(git(repo, "rev-parse", "--show-toplevel").decode().strip()).resolve() == repo,
            "--repo must name the root of a Git checkout")
    require(not tmp.is_relative_to(repo), "temporary directory must be outside the baseline")
    ledger = getattr(args, "ledger_db", None)
    if ledger:
        require(args.staged and args.db, "--ledger-db requires --staged and --db")
        ledger = ledger_path(ledger, repo, args.db, tmp)
    if args.out:
        require(not os.path.lexists(args.out) and not args.out.resolve().is_relative_to(repo),
                "--out must be a new directory outside the baseline")
    commit = git(repo, "rev-parse", "--verify", "HEAD").decode().strip()
    assert_clean(repo, commit)
    p = json.loads((args.staged or args.proposal).read_bytes(), object_pairs_hook=unique_object)
    require(isinstance(p, dict), "expected a proposal or JSON-RPC response")
    if "result" in p:
        # Only Api.ok wraps a result. Never let a second draft or an error
        # beside it redirect verification to a different edit.
        require(set(p) == {"jsonrpc", "id", "result"} and p["jsonrpc"] == "2.0"
                and (p["id"] is None or type(p["id"]) in (int, str)),
                "expected an unambiguous JSON-RPC success response")
        p = p["result"]
    if args.staged:
        require(args.db and args.db.is_file() and isinstance(p, dict)
                and set(p) == {"state", "proposal", "rev", "verified", "change", "preview"}
                and p["state"] == "pending" and p["verified"] is False
                and all(type(p.get(k)) is int for k in ("rev", "proposal")), "expected a stored pending edit")
        draft = {k: p[k] for k in ("rev", "proposal")}
    else:
        require(isinstance(p, dict) and all(k in p for k in FIELDS) and
                all(isinstance(p[k], str) for k in FIELDS if k not in ("startByte", "endByte")),
                "incomplete or invalid proposal")
        original, edited = patch_bytes(repo, commit, p)
    source = (args.noema or repo / ".lake/build/bin" / ("noema" + EXE)).resolve(strict=True)
    system = Path(os.environ.get("LEAN_SYSROOT") or
                  run(repo, "lean", "--print-prefix").decode().strip()).resolve(strict=True)
    lake = system / "bin" / ("lake" + EXE)
    env = dict(os.environ, LEAN_SYSROOT=str(system), NOEMA_RUNS_DIR=str(tmp / "runs"))
    env["PATH"] = str(system / "bin") + os.pathsep + env["PATH"]
    for k in ("LEAN_PATH", "LEAN_SRC_PATH", "LAKE_HOME", "LAKE_BUILD_DIR", "LAKE_CONFIG"):
        env.pop(k, None)
    tools = tmp / "trusted"
    tools.mkdir()
    exe = tools / source.name
    worker = tools / ("noema-lean-index" + EXE)
    catalog = tools / "lean.catalog"
    syntax = tools / ("nsyn-export" + EXE)
    for dest in [exe, worker, catalog, syntax]:
        src = source.parent / dest.name
        if dest != syntax or src.exists():
            shutil.copy2(src, dest)
    fixed = [exe, worker, lake, system / "bin" / ("lean" + EXE)]
    if syntax.exists():
        fixed.append(syntax)
    pins = {f.name: digest(f) for f in fixed}
    db = tmp / "verification.db"
    if args.staged:
        source_identity = args.db.stat()
    copy_db(args.db, db)
    if args.staged:
        require(db.is_file() and os.path.samestat(source_identity, args.db.stat()),
                "source database replaced during initial copy")
    with checker(exe, db, env) as call:
        before, old_levels, old_missing = measure(call, repo, commit, inventory=bool(args.staged))
        if args.staged:
            # There is no external splice for a typed edit. Obtain the
            # complete candidate from the authenticated writer and bind
            # it again after the fresh compiler export and ingest.
            submitted = p
            initial = read_staged(call, draft, submitted)
            p = dict(initial["writer"])
            original = original_bytes(repo, commit, p)
            edited = p.pop("source").encode("utf-8")
            require(edited != original and sha256(edited).hexdigest() == p["candidateSha256"],
                    "unexpected writer output")
            p["strategy"] = "typed"
        else:
            request = {key: p[key] for key in ("root", "path", "name", "sourceSha256")}
            if p["strategy"] == "explicit":
                request["replacement"] = p["replacement"]
            preview = call("lean.proposeEdit", **request)
            require(all(preview[k] == p[k] for k in FIELDS) and
                    all(json.dumps(preview[k], sort_keys=True) == json.dumps(p.get(k), sort_keys=True)
                        for k in ("module", "binding", "impact")), "trusted proposal replay differs")
        require(before["root"] == p["root"], "proposal does not belong to this baseline and toolchain")
        sources = call("lean.sourceDeclarations", root=p["root"], name=p["name"])["sources"]
        modules = {s["path"]: s["module"] for s in sources}
        require(p["path"] in modules and set(args.root_module) <= set(modules.values()),
                "source or requested catalog root is not in the installed index")
        module = modules[p["path"]]
        old = target_evidence(call, p["root"], p, module)
    require(old["sourceSha256"] == p["sourceSha256"], "baseline source record mismatch")
    before["catalogSha256"] = digest(catalog)
    db_hash = digest(db)
    candidate = tmp / "candidate" / repo.name
    candidate.parent.mkdir()
    revised = materialize(repo, commit, candidate, p["path"], original, edited)
    require(not (candidate / ".lake").exists(), "candidate must start without build products")
    names = sorted(set(modules.values()))
    require(all(name and not name.startswith("-") and not any(c in name for c in ":@/\\")
                for name in names),
            "unsupported Lake module name")
    run(candidate, lake, "--no-cache", "--rehash", "build",
        *("+" + name + ":olean" for name in names), env=env)
    assert_clean(candidate, revised)
    require((candidate / p["path"]).read_bytes() == edited, "build changed proposed bytes")
    require(digest(db) == db_hash and not any(tmp.glob("verification.db-*")),
            "verification store changed during build")
    require(pins == {f.name: digest(f) for f in fixed}, "checker or compiler changed during build")
    # Never run a worker or noema binary from the new checkout. The baseline
    # worker checks each OLean against its Lake trace and the candidate source.
    indexed = tools / "candidate.catalog"
    require(not os.path.lexists(indexed), "unexpected candidate catalog before indexing")
    run(tools, worker, "--build-catalog", indexed, candidate,
        candidate / ".lake/build/lib/lean", system, *args.root_module, "--modules", *names, env=env)
    indexed.replace(catalog)
    with checker(exe, db, env) as call:
        after, new_levels, new_missing = measure(call, candidate, revised, inventory=bool(args.staged),
                                                fresh=bool(args.staged))
        new = target_evidence(call, after["root"], p, module)
        if args.staged:
            pins_for_edit = dict(draft, after=after["root"])
            ledger_rev = record_invalidation(call, pins_for_edit)
        else:
            delta = call("lean.compareCoverage", before=before["root"], after=after["root"])
    if args.staged:
        # Reopen from disk. No in-memory preview can stand in for persistence.
        with checker(exe, db, env) as call:
            replay = call("lean.replayInvalidation", **pins_for_edit, ledgerRev=ledger_rev)
        relation = replay["relation"]
        delta = relation["coverage"]
        require(replay["ledger"]["state"] == "pending" and replay["ledger"]["promotionAuthorized"] is False
                and replay["ledger"]["rev"] == ledger_rev, "unexpected ledger authority or revision")
    assert_clean(repo, commit)
    assert_clean(candidate, revised)
    after["catalogSha256"] = digest(catalog)
    require(pins == {f.name: digest(f) for f in fixed}, "checker changed during verification")
    require(new["sourceSha256"] == p["candidateSha256"], "candidate source record mismatch")
    require(old["typeHash"] == new["typeHash"], "proposed definition changed its type")
    require(before["tree"] != after["tree"] and before["exclusions"] == after["exclusions"]
            and old_levels.keys() == new_levels.keys(), "changed or stale source scope")
    require(delta["before"] == before["root"] and delta["after"] == after["root"] and
            delta["changedSources"] == [p["path"]], "comparison does not isolate the proposed source")
    changed = [{"path": path, "before": level, "after": new_levels[path]}
               for path, level in old_levels.items() if level != new_levels[path]]
    regressions = [r for r in changed if LEVELS.index(r["after"]) < LEVELS.index(r["before"])]
    lost_writers = sorted(new_missing - old_missing)
    lost = bool(regressions or lost_writers or any(delta[key] for key in LOSSES))
    gained = any((row["path"], row["module"], row["name"]) == (p["path"], module, p["name"])
                 for row in delta["gained"])
    require(gained == (not old["executable"] and new["executable"]), "inconsistent target gain")
    expected = old.get("kernelLiteral", old.get("checkedResult"))
    observed = new.get("checkedResult")
    behavior = "unproved"
    if expected is not None and observed is not None:
        behavior = "matchingClosedResult" if expected == observed else "changedClosedResult"
    if p["strategy"] == "kernelLiteral":
        require("kernelLiteral" in old and observed is not None,
                "no baseline kernel literal or candidate executable result")
    ok = not lost and behavior != "changedClosedResult" and (gained or args.allow_no_gain or bool(args.staged))
    result = dict(before=before, after=after, tools=pins, rootModules=args.root_module,
                  path=p["path"], name=p["name"], strategy=p["strategy"], coverage=delta,
                  levelChanges=changed, lostWriters=lost_writers, regression=lost,
                  baselineTarget=old, candidateTarget=new, behavior=behavior,
                  coverageGain=bool(delta["gained"]), targetGained=gained, accepted=False,
                  verification="coverage only, no general semantic equivalence", ok=ok)
    if args.staged:
        result.update(draft=draft, relation=relation, ledger=replay["ledger"],
                      verification="typed writer and re-ingest correspondence, no promotion or equivalence")
        if ok:
            result["sourceAtHandoff"] = check_handoff(args.db, source_identity, exe, env, tmp,
                                                       draft, submitted, initial)
    if ok and args.out:
        dest = args.out.resolve()
        clone(candidate, dest, revised)
        git(dest, "remote", "set-url", "origin", str(repo))
        require((dest / p["path"]).read_bytes() == edited, "exported candidate differs")
        result["checkout"] = str(dest)
    if ok and ledger:
        require(ledger_path(args.ledger_db, repo, args.db, tmp) == ledger, "ledger directory changed")
        retain_ledger(db, ledger)
        result["ledgerDb"] = str(ledger)
    return result


@contextmanager
def verification_directory():
    """Retain a verification failure even when Windows delays file release."""
    directory = tempfile.TemporaryDirectory(prefix="noema-verify-")
    try:
        yield Path(directory.name).resolve()
    finally:
        failure = sys.exc_info()[1]
        # The RPC process has exited. A recently closed trace or executable
        # may still be held by a filesystem filter. Retry only cleanup of
        # this private directory, never the build, edit, or verdict.
        for delay in (0, 0.05, 0.2, 0.5, 1.0):
            if delay:
                time.sleep(delay)
            try:
                directory.cleanup()
                break
            except OSError as error:
                if getattr(error, "winerror", None) in (5, 32, 33, 267) and delay < 1.0:
                    continue
                if failure is not None:
                    raise ValueError(f"{failure} (verification cleanup also failed: {error})") from failure
                raise


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--repo", type=Path, default=Path.cwd())
    parser.add_argument("--noema", type=Path, help="installed baseline noema beside its worker and catalog")
    parser.add_argument("--db", type=Path, help="optional baseline SQLite store, copied read-only")
    parser.add_argument("--ledger-db", type=Path,
                        help="retain the entire private verification store, including history, in a NEW .db")
    inputs = parser.add_mutually_exclusive_group(required=True)
    inputs.add_argument("--proposal", type=Path, help="lean.proposeEdit result or RPC response")
    inputs.add_argument("--staged", type=Path, help="pending lean.stageEdit result or RPC response, requires --db")
    parser.add_argument("--root-module", action="append", required=True,
                        help="trusted baseline catalog root, repeat in original order")
    parser.add_argument("--allow-build", action="store_true", required=True,
                        help="authorize building this trusted project and proposed source with Lake")
    parser.add_argument("--allow-no-gain", action="store_true",
                        help="also permit diagnostic runs with no target gain and no regressions")
    parser.add_argument("--out", type=Path, help="optionally export the measured commit to a NEW checkout")
    args = parser.parse_args()
    try:
        with verification_directory() as temp:
            result = verify(args, temp)
    except (OSError, ValueError, TypeError, KeyError, csv.Error, sqlite3.Error) as error:
        result = dict(ok=False, accepted=False, error=str(error))
    print(json.dumps(result, ensure_ascii=True))
    return 0 if result["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
