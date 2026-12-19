"""Audit one independently selected Git tree against a fresh full-root ingest.

Use "capture-pair" with the same flags as "capture" and a new external --out
directory to launch two fresh capture commands under one pinned policy.
It retains first/ and second/, the pinned policy and each command's logs.
Each launch binds its own complete file set, including the closed store.
Use a private output parent. The coordinator checks the retained bytes again
after comparison but cannot prevent subsequent writes by another process.
Only a full comparison writes pair.json. Record its receiptSha256 externally.
Keep failed attempts intact and use a new --out for every retry. The coordinator
observes separate launches, without establishing independent observers or release
completeness. Alternatively use "capture" twice with the same externally
pinned policy, then "compare" the reports. The pair summary for "compare"
and "delta" binds the original report pins in before/after order. It covers
separately retained reports. Establishing independent production requires
observing both ingests. Use "replay" with an externally recorded report digest to
reauthenticate a retained database. "delta" compares different cohorts.
Its ownership section binds both graph and report pins. It aligns readers
by path and plugin, images by artifact path, and repeated edges in occurrence
order. Ordinals are zero-based under the indicated before and after origins.
Moves can also change bindings. Direct Git source edits are reported separately
from changes in origin evidence. Neither implies a causal or release claim.
New reports bind the schema, revision headers and ordered edits at capture.
Legacy reports retain snapshot-only scope. Their captureHistorySha256 is
null in command summaries and absent from the original report bytes.
Pass --link-image BASENAME to prepare for each trusted Lake executable to
reconcile with the stored compiler graph. Include the ingest executable. This
pins the image, objects, archives, observers and traces for capture and replay.
For a separate trusted installation pass --subject ABSOLUTE_BIN SHA256 at every
stage. The pin is the digest returned by inventory_subject.installation. A
delta accepts one selection per report, in order. Explicit installations
must be separate from the observer programs, parser and Lean libraries.
The default local checkout is diagnostic and provides no separation evidence.
Neither mode attests to OS access isolation, loaded providers or process ancestry.
Omit roles for diagnostic preparation. Its policy digest is the configuration
pin for a separate authority (inventory_roles.py). Supply that authority's
independently recorded SHA-256 on each operation that uses its roles.
No command accepts a candidate-supplied proof count or formal verdict.
"""
import argparse
from collections import Counter
from contextlib import closing
from pathlib import Path
import os
import platform
import re
import secrets
import shutil
import tempfile
import sqlite3
import subprocess
import sys

from inventory_audit import authenticate, encode, git_sources, parse, verified_result
from inventory_store import capture_history, digest, history, require, snapshot
from inventory_evidence import inventory
from inventory_lean import read_inventory
from inventory_link import observe_link
from inventory_native import enumerate_native, _digest, _llvm
from inventory_compare import ARTIFACTS, LINK_PREFIX, _pinned, bundles, compare, link_pins
from inventory_regions import enumerate_regions
from inventory_ownership import generation
from inventory_roles import check_roles
from inventory_subject import Subject, _ordinary


HERE = Path(__file__).resolve().parent
BINARY = HERE.parent / ".lake/build/bin"
SUFFIX = ".exe" if os.name == "nt" else ""
EXE = BINARY / ("noema" + SUFFIX)
DEFAULT = Subject(BINARY)


def pinned(path, sha):
    data = path.read_bytes()
    require(digest(data) == sha, "pin mismatch for " + path.name)
    return parse(data)


def observer_tools(lean, subject=DEFAULT):
    """Resolve tools without running them. Git is used before the initial plan."""
    lean = lean.resolve(strict=True)
    tools = subject.host_tools()
    found = shutil.which("lean")
    require(tools["git"] and found and os.environ.get("LEAN_SYSROOT"), "missing Git or Lean observer")
    require(Path(os.environ["LEAN_SYSROOT"]).resolve(strict=True) == lean.parent.parent and
            Path(found).resolve(strict=True) == lean, "mixed Lean installations")
    for name in ("llvm-nm", "llvm-readobj"):
        tools[name] = _llvm(name)
    if subject.pin:
        from formal_replay import LIB, SYNTAX
        from inventory_artifacts import _observer_gcc

        for name in ("llvm-ar", "llvm-objdump"):
            tools[name] = _llvm(name)
        sysroot = lean.parent.parent
        library = sysroot / "lib" / "lean"
        paths = [lean, sysroot, sysroot / "bin", sysroot / "lib", library,
                 *observer_scripts(subject), *(p for p in tools.values() if p)]
        # The linked-image and formal replay callers can use additional
        # observers. Bare inventory capture need not have those builds.
        paths.extend(p for p in (SYNTAX, LIB) if os.path.lexists(p))
        try:
            paths.append(_observer_gcc())
        except ValueError as exc:
            if str(exc) != "missing observer GCC":
                raise
        python = shutil.which("python" if os.name == "nt" else "python3")
        if python:
            paths.append(Path(python))
        subject.separate_observers(paths)
        subject.separate_observers([*(sysroot / "bin").glob("*.dll"), *(sysroot / "lib").glob("*.so*"),
                                    *(sysroot / "lib").glob("*.dylib")])
        subject.check_libraries(library)
        if LIB.is_dir():
            subject.check_libraries(LIB)
    return lean, tools


def observer_scripts(subject):
    files = [Path(__file__), HERE / "InventoryLean.lean", HERE / "InventoryArtifacts.lean", *HERE.glob("inventory_*.py")]
    if subject.pin:
        files.extend((HERE / "formal_replay.py", HERE / "FormalReplay.lean", HERE / "LeanSourceReplay.lean"))
    return files


def select_subject(pair, repo, lean):
    """Reject candidate-controlled observer paths before the first subprocess."""
    subject = Subject.select(pair, repo)
    if subject.pin:
        observer_tools(lean, subject)
    return subject


def bindings(lean, subject=DEFAULT):
    lean, observers = observer_tools(lean, subject)
    sysroot = lean.parent.parent
    library = sysroot / "lib" / "lean"
    imports = list(library.rglob("*.olean")) + list(library.rglob("*.olean.private"))
    imports.extend(library.rglob("*.olean.server"))
    imports.extend(library.rglob("*.ir.sig"))
    imports.extend(library.rglob("*.ir"))
    imports.extend((sysroot / "bin").glob("*.dll"))
    imports.extend((sysroot / "lib").glob("*.so*"))
    imports.extend((sysroot / "lib").glob("*.dylib"))
    require((library / "Lean.olean") in imports, "missing Lean library")
    library_digest = digest(encode({p.relative_to(sysroot).as_posix(): _digest(p) for p in imports}))
    scripts = observer_scripts(subject)
    # Hash search paths rather than exposing potentially private environment values.
    env = {name: digest(encode(os.environ.get(name))) for name in (
        "PATH", "LEAN_SYSROOT", "LEAN_NUM_THREADS", "LEAN_PATH", "LEAN_SRC_PATH",
        "LEAN_PLUGIN_PATH", "LANG", "LC_ALL", "TZ", "PYTHONPATH", "NOEMA_PLUGIN_PATH")}
    return dict(target=dict(system=platform.system(), machine=platform.machine(),
                            release=platform.release(), byteOrder=sys.byteorder,
                            lean=subprocess.check_output([lean, "--version"]).decode().strip()),
                environment=env, observers=dict(leanImports=library_digest, **subject.binding(), **{
                    name: _digest(p) if p else "absent" for name, p in observers.items()}),
                models=dict(snapshot="canonical ordered objects / SQLite 3", evidence="open obligations v1",
                            source="Git blob / path / mode", compiler="Lean catalog + parser",
                            linker="Lake traces + LLVM symbols and COFF imports"),
                checker={p.name: _digest(p) for p in scripts},
                tools=dict(executable=_digest(subject.exe), catalog=_digest(subject.catalog), compiler=_digest(lean)))


def preflight(repo, commit, subject=DEFAULT):
    with tempfile.TemporaryDirectory() as d:
        cmd = [subject.exe, "--db", Path(d) / "plan.db", "ingest", repo, "--rev", commit, "--plan", "--json"]
        with subject.launch() as options:
            plan = parse(subprocess.check_output(cmd, **options))
    require("result" in plan and "error" not in plan, "preflight refused")
    return plan["result"]


def link_observations(names, lean, files, sources, subject=DEFAULT):
    """Only explicitly selected executables from the trusted build, never from Git."""
    from inventory_selection import ROOTS
    require(not names or subject.exe.name in names, "linked inventory must include the ingest executable")
    keys = set()
    for name in names:
        require(re.fullmatch(r"[a-zA-Z0-9_][a-zA-Z0-9_.-]*", name) and
                not name.endswith(".") and name.casefold() not in keys, "invalid or duplicate image name")
        keys.add(name.casefold())
    images = {}
    for name in sorted(names):
        path = subject.binary / name
        require(path.resolve(strict=True) == subject.binary.resolve(strict=True) / name and
                path.is_file() and not path.is_symlink(), "untrusted image path")
        require(not any(path.samefile(subject.binary / k[len(LINK_PREFIX):]) for k in images), "aliased images")
        images[LINK_PREFIX + name] = observe_link(path, require_selection=name in ROOTS)
    if images:
        from inventory_artifacts import bind_artifacts, verify_native_sources
        bind_artifacts(subject.binary.parent.resolve(strict=True), images, lean)
        verify_native_sources(images, files, sources, lean, subject=subject)
    return images


def check_selection(policy, subject):
    require({k: v for k, v in policy["observers"].items() if k.startswith("subject")} == subject.binding(),
            "different subject selection")


def anchor(policy, lean, repo, files, sources, subject=DEFAULT, role_pin=None):
    subject.check()
    check_selection(policy, subject)
    check_roles(policy, files, sources, role_pin)
    require(re.fullmatch("[0-9a-f]{64}", policy["foundation"]), "unbound genesis")
    assumptions = policy["assumptions"]
    require(type(assumptions) is list and all(type(a) is str and a.strip() for a in assumptions)
            and len(set(assumptions)) == len(assumptions), "invalid assumptions")
    require(str(repo) == policy["repositoryPath"] and repo.name == policy["repo"], "wrong repository")
    bound = bindings(lean, subject)
    images = link_observations([key[len(LINK_PREFIX):] for key in policy["observers"]
                                if key.startswith(LINK_PREFIX)], lean, files, sources, subject)
    bound["observers"].update(link_pins(images))
    for name, actual in bound.items():
        require(encode(policy[name]) == encode(actual), "different " + name)
    plan = preflight(repo, policy["commit"], subject)
    for name in ("files", "root", "repo", "exclusions", "toolHashes"):
        require(encode(plan[name]) == encode(policy[name]), "different plan " + name)
    require(plan["gitCommit"] == policy["commit"] and not plan["rootStored"] and
            plan["newSources"] == policy["files"] > 0 and plan["reusedSources"] == 0,
            "wrong or nonempty preflight store")
    require(policy["toolHashes"][0] == policy["tools"]["executable"] and
            policy["tools"]["catalog"] in policy["toolHashes"], "unexpected compiler inputs")
    return images


def prepare(args):
    repo = args.repo.resolve(strict=True)
    subject = select_subject(args.subject, repo, args.lean)
    excluded = sorted(args.exclude)
    tree, files, sources, skipped = git_sources(repo, args.rev, excluded)
    roles = pinned(args.source_roles, args.role_pin) if args.source_roles else None
    require((args.source_roles is None) == (args.role_pin is None) and
            (args.source_roles is None or roles is not None), "supply a role authority and independent pin together")
    plan = preflight(repo, args.rev, subject)
    policy = dict(repo=repo.name, repositoryPath=str(repo), commit=args.rev, tree=tree,
                  exclusions=excluded, files=len(files), excludedCounts=skipped,
                  root=plan["root"], toolHashes=plan["toolHashes"], foundation=args.foundation,
                  assumptions=sorted(args.assumption), sourceRoles=roles,
                  runtimeTrace=parse(args.runtime_trace.read_bytes()) if args.runtime_trace else None,
                  **bindings(args.lean, subject))
    require(not args.runtime_trace or policy["runtimeTrace"] is not None, "empty runtime trace")
    policy["observers"].update(link_pins(link_observations(args.link_image, args.lean, files, sources, subject)))
    anchor(policy, args.lean, repo, files, sources, subject, args.role_pin)
    data = encode(policy)
    with args.policy.open("xb") as out:
        out.write(data)
    print(encode(dict(pin=digest(data), root=policy["root"], files=len(files),
                      excludedCounts=skipped, tree=tree)).decode())


def verify(cmd, folder, replay, subject=DEFAULT):
    with subject.launch() as options:
        process = subprocess.run(cmd + ["--verify", "--depth", "meaning", "--inventory"],
                                 capture_output=True, **options)
    if not replay:
        (folder / "response.json").write_bytes(process.stdout)
        (folder / "verify.err").write_bytes(process.stderr)
    if not process.stdout.strip():
        raise ValueError("verifier returned no result (exit " + str(process.returncode) + "): " +
                         process.stderr.decode(errors="replace")[-500:])
    response = parse(process.stdout)
    require("result" in response and "error" not in response, "inventory refused: " + str(response.get("error")))
    r = verified_result(response)
    require(type(r["ok"]) is bool and process.returncode == (0 if r["ok"] else 1), "invalid verification exit")
    return r


def capture(repo, commit, folder, subject=DEFAULT):
    folder.mkdir()
    store = folder / "store.db"
    cmd = [subject.exe, "--db", store, "ingest", repo, "--rev", commit, "--json"]
    # The write response is a log only. Get the head directly under SQLite,
    # never from a commit field in a submitted or cached JSON response.
    with (folder / "ingest.json").open("xb") as log, subject.launch() as options:
        subprocess.run(cmd, stdout=log, check=True, **options)
    with closing(sqlite3.connect(store.resolve(strict=True).as_uri() + "?mode=ro", uri=True)) as db:
        db.execute("PRAGMA trusted_schema=OFF")
        db.execute("BEGIN")
        (head,), = db.execute("SELECT snapshot_id FROM revisions WHERE id=2")
        history_pin = digest(encode(history(db.execute, 2)))
    return head, verify(cmd, folder, False, subject), history_pin


def collect(args, policy, *, return_inventory=False):
    folder = args.out.resolve()
    repo = args.repo.resolve(strict=True)
    subject = select_subject(args.subject, repo, args.lean)
    check_selection(policy, subject)
    require(repo.name == policy["repo"] and (repo / ".git").exists(), "wrong repository")
    require(not folder.is_relative_to(repo) and not folder.is_relative_to(HERE.parent),
            "choose an external evidence directory")
    commit = policy["commit"]
    tree, files, sources, skipped = git_sources(repo, commit, policy["exclusions"])
    require(tree == policy["tree"] and len(files) == policy["files"] and
            skipped == policy["excludedCounts"], "different Git cohort")
    images = anchor(policy, args.lean, repo, files, sources, subject, args.role_pin)
    if args.mode == "capture":
        head, report, history_pin = capture(repo, commit, folder, subject)
        previous = None
    else:
        previous = pinned(folder / "report.json", args.report_pin)
        head = previous["snapshot"]
        history_pin = capture_history(previous)
        require(previous["policySha256"] == args.pin, "wrong replay policy")
        with tempfile.TemporaryDirectory() as directory:
            replica = Path(directory) / "verified.db"
            with snapshot(folder / "store.db", 2, head, policy["foundation"],
                          copy_to=replica, history_pin=history_pin):
                report = verify([subject.exe, "--db", replica, "ingest", repo, "--rev", commit, "--json"],
                                folder, True, subject)
    response = parse((folder / "response.json").read_bytes())
    require(encode(verified_result(response)) == encode(report), "forged verification response")
    require("error" not in response and report["snapshot"] == head and report["revision"] == 2,
            "unexpected response head")
    require(report["toolHashes"] == policy["toolHashes"] and report["root"] == policy["root"],
            "unbound compiler inputs")
    if images:
        observed = folder / "link-images.json"
        if previous:
            require(not observed.is_symlink() and observed.read_bytes() == encode(images),
                    "link evidence changed since capture")
        else:
            with observed.open("xb") as out:
                out.write(encode(images))
    expected = read_inventory(sources, subject.catalog, policy["tools"]["catalog"], args.lean)
    if images:
        from inventory_artifacts import verify_embedded_inputs
        verify_embedded_inputs(images, expected, files, sources, args.lean)
    with snapshot(folder / "store.db", 2, head, policy["foundation"], history_pin=history_pin) as (ids, get):
        by_path = authenticate(report, repo=repo.name, commit=commit, tree=tree, files=files,
                               sources=sources, exclusions=policy["exclusions"],
                               tool_hashes=policy["toolHashes"], ids=ids, get=get)
        native = enumerate_native(sources, subject.exe)
        regions = enumerate_regions(sources, by_path, ids, get)
        items, summary = inventory(report, sources, expected, native, regions, ids, get,
                                   policy["assumptions"], images)
    graph, ownership = generation(policy, report, images, expected, args.role_pin)
    graph_path = folder / "ownership.json"
    if previous:
        require(not graph_path.is_symlink() and graph_path.read_bytes() == graph,
                "ownership graph changed since capture")
    else:
        with graph_path.open("xb") as out:
            out.write(graph)
    del graph
    anchor(policy, args.lean, repo, files, sources, subject, args.role_pin)
    # Reference the full input and proof graph by content, independently of
    # the order in which a reader or a worker returned its entries.
    obligations = folder / "obligations.jsonl"
    import hashlib
    h = hashlib.sha256()
    with obligations.open("rb" if previous else "xb") as f:
        for key in sorted(items):
            line = encode(dict(key=key, **items[key])) + b"\n"
            h.update(line)
            if previous:
                require(f.readline() == line, "obligation replay differs")
            else:
                f.write(line)
        if previous:
            require(not f.read(1), "unexpected trailing obligations")
    counts = Counter(v["owner"] for v in items.values() if v.get("openReason"))
    members = summary.pop("members")
    paths = {row["path"]: dict(blob=row["gitBlob"], mode=row["mode"], level=row["level"],
                                exactWrite=row["exactWrite"], open=counts[row["path"]],
                                **members.get(row["path"], dict(sourceProofs=[], agreements=[], allInputProofs=[])))
             for row in report["entries"]}
    result = dict(captureId=previous["captureId"] if previous else secrets.token_hex(32),
                  policy=policy, policySha256=args.pin, snapshot=head, root=report["root"], ownership=ownership,
                  toolHashes=report["toolHashes"], files=len(files), levels=report["levels"],
                  exactWrites=report["exactWrites"], pluginMeaning=report["ok"],
                  reportSha256=digest(encode(report)), graphSha256=h.hexdigest(), paths=paths,
                  importsSha256=digest(encode({p: v["imports"] for p, v in expected.items()})), **summary)
    if history_pin is not None:
        result["captureHistorySha256"] = history_pin
    data = encode(result)
    if previous:
        require(data == encode(previous), "pinned report changed")
        if return_inventory:
            return expected
    else:
        (folder / "report.json").write_bytes(data)
    return dict(sha256=digest(data), captureHistorySha256=history_pin,
                historyScope="capture" if history_pin else "snapshot-only", **{k: result[k] for k in (
        "files", "levels", "exactWrites", "evidence", "obligations", "formallyClosed",
        "replayedAllInputProofs", "ownership")})


def reproduce(args):
    # Hashes and the two reports may agree on a fabricated graph. Reconstruct
    # both graphs from the pinned readers before releasing a comparison.
    role_pins = [None if pin == "-" else pin for pin in (args.role_pins or ["-", "-"])]
    subjects = args.subject or [None, None]
    if len(subjects) == 1:
        subjects = subjects * 2
    require(len(subjects) == 2, "supply one subject per report")
    # Either installation could supply the shared observer for the other
    # report. Check both before replaying even the first one.
    for pair in subjects:
        if pair:
            select_subject(pair, args.repo, args.lean)

    def replay(i, path, doc, role_pin):
        options = argparse.Namespace(mode="replay", subject=subjects[i], repo=args.repo, lean=args.lean,
                                     out=path.parent, pin=doc["policySha256"], report_pin=args.pins[i],
                                     role_pin=role_pin)
        return collect(options, doc["policy"], return_inventory=True)

    return bundles(args.before, args.after, args.pins, args.mode == "compare", role_pins, replay=replay)


def capture_pair(args):
    """Coordinate fresh capture processes, never adopt a supplied pair of reports."""
    root = args.out.resolve()
    require(not os.path.lexists(args.out) and root == Path(os.path.abspath(args.out)),
            "choose a new, unaliased pair directory")
    repo = args.repo.resolve(strict=True)
    protected = [repo, HERE.parent]
    subject = select_subject(args.subject, repo, args.lean)
    if subject.pin:
        protected.append(subject.binary)
    require(not any(parent.samefile(p) for parent in root.parents for p in protected),
            "choose an external pair directory")
    root.mkdir()
    retained = {}

    def remember(path, directory=False):
        _ordinary(path, directory)
        retained[path] = (path.lstat(), directory)

    def unchanged(*, final=False):
        for path, (original, directory) in retained.items():
            _ordinary(path, directory)
            now = path.lstat()
            require(os.path.samestat(original, now), "replaced paired capture input " + path.name)
            if final and not directory:
                # Catch ordinary writes to an earlier file during the final hash pass.
                require((now.st_size, now.st_mtime_ns) == (original.st_size, original.st_mtime_ns),
                        "changed paired capture evidence " + path.name)

    def seal(folder, names, *, initial=False):
        # A database digest alone cannot cover committed WAL pages. Require
        # a closed, self-contained capture and refuse any unexpected sidecar.
        require(set(os.listdir(folder)) == names, "unexpected paired capture file set in " + folder.name)
        hashes = {}
        for name in sorted(names):
            path = folder / name
            if initial:
                remember(path)
            else:
                _ordinary(path, False)
            hashes[name] = _digest(path)
        return hashes

    def save(name, value):
        data = encode(value)
        with (root / name).open("xb") as stream:
            stream.write(data)
        return digest(data)

    stage, launches = "policy", []
    try:
        remember(root, True)
        policy = pinned(args.policy, args.pin)
        check_selection(policy, subject)
        require(digest(encode(policy)) == args.pin, "noncanonical paired policy")
        # Shell.withIngestLock leaves its regular lock file after releasing the OS lock.
        artifacts = set(ARTIFACTS) | {"ingest.json", "verify.err", "store.db.ingest.lock"}
        if any(k.startswith(LINK_PREFIX) for k in policy["observers"]):
            artifacts.add("link-images.json")
        save("policy.json", policy)
        frozen = root / "policy.json"
        remember(frozen)
        common = ["--repo", str(repo), "--policy", str(frozen), "--pin", args.pin, "--lean", str(args.lean)]
        if args.subject:
            common.extend(["--subject", *args.subject])
        if args.role_pin is not None:
            common.extend(["--role-pin", args.role_pin])
        for name in ("first", "second"):
            stage = name
            folder = root / name
            unchanged()
            require(not os.path.lexists(folder), "capture directory already exists")
            cmd = [sys.executable, "-B", str(Path(__file__).resolve()), "capture", "--out", str(folder), *common]
            command_pin = save(name + ".argv.json", cmd)
            remember(root / (name + ".argv.json"))
            stdout, stderr = root / (name + ".stdout"), root / (name + ".stderr")
            with stdout.open("xb") as out, stderr.open("xb") as err:
                process = subprocess.run(cmd, stdout=out, stderr=err)
            require(process.returncode == 0, f"{name} capture exited {process.returncode}")
            remember(stdout)
            remember(stderr)
            remember(folder, True)
            hashes = seal(folder, artifacts, initial=True)
            raw = stdout.read_bytes()
            summary = parse(raw)
            doc = _pinned(folder / "report.json", summary["sha256"])
            history_pin = capture_history(doc)
            require(hashes["report.json"] == summary["sha256"] and doc["policySha256"] == args.pin
                    and history_pin is not None
                    and summary["historyScope"] == "capture" and summary["captureHistorySha256"] == history_pin,
                    "different capture policy or history")
            launches.append(dict(directory=name, exitCode=process.returncode, commandSha256=command_pin,
                                 stdoutSha256=digest(raw), stderrSha256=_digest(stderr), captureId=doc["captureId"],
                                 reportSha256=summary["sha256"], captureHistorySha256=history_pin,
                                 artifactSha256=hashes))
            del doc

        stage = "compare"
        unchanged()
        pins = [row["reportSha256"] for row in launches]
        comparison = reproduce(argparse.Namespace(
            mode="compare", repo=repo, lean=args.lean, pins=pins,
            before=root / "first/report.json", after=root / "second/report.json",
            subject=[args.subject] if args.subject else None, role_pins=[args.role_pin] * 2))
        require(comparison["identical"] is True and comparison["pair"]["reportPins"] == pins
                and comparison["captureHistorySha256"] == [row["captureHistorySha256"] for row in launches],
                "comparison does not bind both launches")
        unchanged()
        require(_digest(frozen) == args.pin, "changed paired policy")
        for row in launches:
            require(seal(root / row["directory"], artifacts) == row["artifactSha256"]
                    and _digest(root / (row["directory"] + ".argv.json")) == row["commandSha256"]
                    and _digest(root / (row["directory"] + ".stdout")) == row["stdoutSha256"]
                    and _digest(root / (row["directory"] + ".stderr")) == row["stderrSha256"],
                    "changed paired capture evidence")
        unchanged(final=True)
        for row in launches:
            require(set(os.listdir(root / row["directory"])) == artifacts,
                    "unexpected paired capture file set in " + row["directory"])
        receipt = dict(schema=2, scope="two coordinator-launched captures and full inventory comparison",
                       policySha256=args.pin, commit=policy["commit"], root=policy["root"],
                       roleAuthority=args.role_pin, launches=launches, comparison=comparison,
                       independentObservationVerified=False, complete=False)
        return dict(receiptSha256=save("pair.json", receipt), **receipt)
    except BaseException as error:
        # Never delete a partial capture, relabel it as success or retry in place.
        save("failure.json", dict(stage=stage, policySha256=args.pin, launches=launches,
                                  error=type(error).__name__, detail=str(error)[:1000]))
        raise


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_subparsers(dest="mode", required=True)
    setup = modes.add_parser("prepare")
    for arg in ("repo", "policy", "lean"):
        setup.add_argument("--" + arg, type=Path, required=True)
    setup.add_argument("--subject", nargs=2, metavar=("BIN", "SHA256"))
    setup.add_argument("--rev", required=True, help="full Git commit ID")
    setup.add_argument("--source-roles", type=Path, help="canonical role authority JSON, see inventory_roles.py")
    setup.add_argument("--role-pin", help="independently authorized SHA-256 of --source-roles")
    setup.add_argument("--runtime-trace", type=Path,
                       help="pin an independent observation of this root, with ordered process events and their SHA-256")
    setup.add_argument("--link-image", action="append", default=[], metavar="BASENAME",
                       help="require linked Lean module evidence for this installed Lake image (repeatable)")
    setup.add_argument("--foundation", required=True, help="independently pinned revision 1 snapshot SHA256")
    setup.add_argument("--exclude", action="append", default=[], help="pinned root directory with trailing slash")
    setup.add_argument("--assumption", action="append", default=[], help="explicitly permitted external assumption")
    for mode in ("capture", "capture-pair", "replay"):
        cmd = modes.add_parser(mode)
        for arg in ("repo", "out", "policy", "lean"):
            cmd.add_argument("--" + arg, type=Path, required=True)
        cmd.add_argument("--subject", nargs=2, metavar=("BIN", "SHA256"))
        cmd.add_argument("--pin", required=True, help="externally recorded SHA256 of policy JSON")
        cmd.add_argument("--role-pin", help="independent role authority SHA-256, required for classified captures")
        if mode == "replay":
            cmd.add_argument("--report-pin", required=True)
    for mode in ("compare", "delta"):
        cmd = modes.add_parser(mode)
        cmd.add_argument("before", type=Path)
        cmd.add_argument("after", type=Path)
        cmd.add_argument("--subject", action="append", nargs=2, metavar=("BIN", "SHA256"))
        cmd.add_argument("--pins", nargs=2, required=True)
        cmd.add_argument("--role-pins", nargs=2, help="independent role pins in report order, '-' for diagnostic")
        cmd.add_argument("--lean", type=Path, required=True)
        cmd.add_argument("--repo", type=Path, required=True)
    args = parser.parse_args()
    if args.mode == "prepare":
        prepare(args)
    elif args.mode == "capture-pair":
        print(encode(capture_pair(args)).decode())
    elif args.mode in ("compare", "delta"):
        print(encode(reproduce(args)).decode())
    else:
        print(encode(collect(args, pinned(args.policy, args.pin))).decode())


if __name__ == "__main__":
    try:
        main()
    except (ValueError, TypeError, KeyError, OSError, IndexError, sqlite3.Error, subprocess.SubprocessError) as exc:
        sys.exit("inventory refused: " + str(exc)[:1000])
