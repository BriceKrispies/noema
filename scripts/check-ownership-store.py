"""Record a selected-provider projection on a new copy of an authenticated ingest.

  python -B scripts/check-ownership-store.py record CAPTURE NEW_DIR --repo REPO \
      --report-pin REPORT_SHA --policy-pin POLICY_SHA --graph-pin OWNERSHIP_SHA

Use --subject ABSOLUTE_BIN INSTALLATION_SHA for an independently authorized
host, or --host-sha256 EXE_SHA if the local plugin host differs from the
original ingest. --catalog can point to the original, separately pinned
lean.catalog. Repeat --source PATH to choose reverse queries, or use
--all-sources. Each image must have a selected-provider observation.
Replay takes the same inputs and --receipt-pin RECEIPT_SHA. Both receipt
versions bind the original schema, revision headers and parent edits.
The externally pinned source report binds these from capture when it contains
captureHistorySha256. Legacy reports only bind history from ownership recording.
Schema 3 records --all-sources with ordered batches. Schema 2 retains the
original scalar request and response format, including on legacy replay.

  python -B scripts/check-ownership-store.py compare CAPTURE_A OUT_A CAPTURE_B OUT_B \
      --repo REPO --policy-pin POLICY_SHA --graph-pin OWNERSHIP_SHA \
      --report-pins REPORT_A REPORT_B --capture-ids ID_A ID_B --receipt-pins RECEIPT_A RECEIPT_B

Compare replays each side with the same tool bindings and source selection.
InputPath.v1 receipts are readable in pinned standalone replay only. New
recordings and comparisons require the selected generated build configuration.
Use --producers --all-sources for schema 4. The plugin consumes one original
link observation per image and persists its selected and unresolved section
contributors. The graph alone cannot establish this producer membership.
Use four separate, non-nested directories without path aliases.
Supply separately recorded pins and capture IDs in input order. Only the
capture ID and its dependent report and receipt pins may differ. Agreement
between retained copies establishes neither independent production nor
independent observation. The pair digest covers the summary without itself.

No operation passes a retained database to the executable. Replay validates
the retained receipts offline. The graph, host and policy are external inputs.
This checks persistence and projection of observations, not the observer, role
authority, execution of linked code, or release completeness.
"""
import argparse
from collections import defaultdict
import os
from pathlib import Path
import re
import sqlite3
import subprocess
import sys

import inventory_cc
from inventory_audit import authenticate, encode, git_sources, parse, verified_result
from inventory_compare import ARTIFACTS, LINK_PREFIX, _pinned, link_pins
from inventory_native import _digest
from inventory_ownership import generation
from inventory_store import capture_history, digest, history, require, snapshot_hash, snapshot_view
from inventory_subject import OBSERVER, Subject, _ordinary
from ownership_delta import (AUTHOR, CURRENT, HISTORICAL, MESSAGE, additions, catalog_owners, producer_records, projection,
                             selected_providers, verify_delta)


def file(folder, name):
    path = folder / name
    require(path.is_file() and not path.is_symlink() and path.resolve(strict=True) == path and
            path.stat().st_nlink == 1, "missing or aliased " + name)
    return path


def check_images(images, policy):
    """Bind the original CLI and recorder by name as well as by bytes."""
    system = policy["target"]["system"]
    require(type(system) is str and system, "missing capture platform")
    cli = "noema.exe" if system == "Windows" else "noema"
    recorder = Path(inventory_cc.__file__).resolve(strict=True)
    script = recorder.relative_to(OBSERVER).as_posix()
    seen = set()
    for label, image in images.items():
        selected_providers(label, image)
        name = Path(image["exe"]).name
        require(re.fullmatch(r"[a-zA-Z0-9_][a-zA-Z0-9_.-]*", name) and not name.endswith(".") and
                name.casefold() not in seen and label == LINK_PREFIX + name and image["exe"] == "bin/" + name,
                "unexpected or aliased link image " + label)
        seen.add(name.casefold())
        require(type(image["artifactHashes"]) is dict, "invalid artifact table")
        for row in image["artifactHashes"].values():
            if "nativeCompilation" in row:
                build = row["nativeCompilation"]
                require(build["recorderPath"] == script and
                        build["recorderSha256"] == policy["checker"][recorder.name],
                        "wrong build recorder identity")
    require(LINK_PREFIX + cli in images and images[LINK_PREFIX + cli]["sha256"] == policy["tools"]["executable"],
            "missing original ingest image")


def source_bundle(args, folder, repo, catalog, copy_to, *, inputs=CURRENT):
    report = _pinned(file(folder, "report.json"), args.report_pin)
    policy = report["policy"]
    require(report["policySha256"] == args.policy_pin and report["ownership"]["sha256"] == args.graph_pin,
            "external policy or graph pin mismatch")
    require(str(repo) == policy["repositoryPath"] and repo.name == policy["repo"] and
            sorted(policy["exclusions"]) == ["corpus/", "docs/", "projects/"], "different source scope")
    tree, files, sources, skipped = git_sources(repo, policy["commit"], policy["exclusions"])
    require(tree == policy["tree"] and skipped == policy["excludedCounts"] and
            len(files) == policy["files"], "wrong Git tree or coverage")
    rpc = verified_result(parse(file(folder, "response.json").read_bytes()))
    require(digest(encode(rpc)) == report["reportSha256"] and rpc["snapshot"] == report["snapshot"]
            and encode(rpc["revision"]) == b"2", "wrong source inventory")
    links = {k: v for k, v in policy["observers"].items() if k.startswith(LINK_PREFIX)}
    require(links, "capture has no link observations")
    raw = file(folder, "link-images.json").read_bytes()
    images = parse(raw)
    require(type(images) is dict and raw == encode(images) and link_pins(images) == links, "unbound link evidence")
    check_images(images, policy)
    base = file(folder, "store.db")
    captured = capture_history(report)
    with snapshot_view(base, 2, report["snapshot"], policy["foundation"],
                       copy_to=copy_to, history_pin=captured) as (ids, get, sql):
        history_pin = captured or digest(encode(history(sql, 2)))
        authenticate(rpc, repo=repo.name, commit=policy["commit"], tree=tree, files=files,
                     sources=sources, exclusions=policy["exclusions"], tool_hashes=policy["toolHashes"],
                     ids=ids, get=get)
        expected = catalog_owners(catalog, policy, sources, rpc, images, get)
    params = {}
    if policy["sourceRoles"] is not None or args.role_pin is not None:
        require(policy["sourceRoles"] is not None and args.role_pin is not None,
                "supply a separate role authority pin exactly for classified captures")
        params["role_pin"] = args.role_pin
    regenerated, summary = generation(policy, rpc, images, expected, historical_inputs=inputs == HISTORICAL, **params)
    require(digest(regenerated) == args.graph_pin and file(folder, "ownership.json").read_bytes() == regenerated
            and encode(summary) == encode(report["ownership"]), "ownership replay mismatch")
    image_pins, value, answers = projection(report, rpc, parse(regenerated), images, expected, schema=inputs)
    request = dict(graph=regenerated.decode(), graphSha256=args.graph_pin, policySha256=args.policy_pin,
                   baseSnapshot=report["snapshot"], commit=policy["commit"], toolHashes=policy["toolHashes"],
                   images=image_pins)
    objects, records = {}, []
    if getattr(args, "producers", False):
        request["producers"], objects, records = producer_records(images, value, schema=inputs)
        value = [*value, [row[2] for row in records]]
    return base, ids, request, value, answers, history_pin, captured, report, objects, records


def invoke(subject, host, database, calls):
    request = b"".join(encode(dict(jsonrpc="2.0", id=1, method=method, params=params)) + b"\n"
                       for method, params in calls)
    require(_digest(subject.exe) == host, "changed bridge executable")
    with subject.launch() as options:
        proc = subprocess.run([subject.exe, "--db", database, "rpc"], input=request,
                              capture_output=True, **options)
    require(proc.returncode == 0, "plugin process failed: " + proc.stderr[-512:].decode(errors="replace"))
    require(_digest(subject.exe) == host, "bridge executable changed during operation")
    lines = proc.stdout.splitlines()
    require(len(lines) == len(calls), "missing or surplus RPC replies")
    replies = []
    for line in lines:
        envelope = parse(line)
        require("error" not in envelope, "ownership refused: " + str(envelope.get("error"))[:512])
        replies.append(verified_result(envelope))
    return replies


MAX_SOURCES = 256
MAX_SOURCE_BYTES = 1 << 20


def source_batches(sources):
    batch, size = [], 0
    for path in sources:
        length = len(path.encode())
        require(0 < length <= MAX_SOURCE_BYTES, "invalid batch source length")
        if len(batch) == MAX_SOURCES or size + length > MAX_SOURCE_BYTES:
            yield batch
            batch, size = [], 0
        batch.append(path)
        size += length
    if batch:
        yield batch


def expected_queries(args, value, image_pins, answers, pins, *, schema, records=None):
    require(type(schema) is int and (schema == 2 or schema in (3, 4) and args.all_sources)
            and (schema == 4) == bool(records),
            "unsupported query receipt or source selection")
    targets = [image for _, image, _ in image_pins]
    by_source, by_image = defaultdict(list), defaultdict(list)
    for answer in answers:
        by_source[answer["path"]].append(answer)
        by_image[answer["image"]].append(answer)
    if args.all_sources:
        sources = sorted(by_source)
    elif args.source:
        sources = sorted(args.source)
        require(len(sources) == len(set(sources)) and set(sources) <= by_source.keys(),
                "missing or repeated reverse-query input")
    else:
        # One reverse query per image, preferring inputs with repeated occurrences.
        sources = sorted({max((a["path"] for a in by_image[image]),
                              key=lambda p: (len(by_source[p]), p)) for image in targets})

    def result(rows):
        require(rows, "empty direction")
        return dict(pins, generation=value[6], root=value[4], commit=value[3],
                    scope="observed selected-provider inputs", complete=False, paths=rows,
                    **(dict(producerRecords=records) if records else {}))

    calls, expected = [], []
    for image in targets:
        calls.append(("ownership.sources", dict(pins, image=image)))
        expected.append(result(by_image[image]))
    if schema in (3, 4):
        for batch in source_batches(sources):
            calls.append(("ownership.consumers", dict(pins, sources=batch)))
            expected.append(dict(results=[result(by_source[path]) for path in batch]))
    else:
        for path in sources:
            calls.append(("ownership.consumers", dict(pins, source=path)))
            expected.append(result(by_source[path]))
    return calls, expected, sources


def verify_receipts(out, receipt, receipt_pin):
    # A replacement between reads must not disconnect the checked commit
    # from the final receipt or the reconstructed receipt from the input pin.
    raw = encode(receipt)
    pin = digest(raw)
    require(receipt_pin is None or pin == receipt_pin, "reconstructed receipt pin mismatch")
    require(file(out, "receipt.json").read_bytes() == raw, "different ownership receipt")
    require(digest(file(out, "commit.json").read_bytes()) == receipt["commitReceipt"],
            "changed commit receipt")
    return pin


def run(args):
    produced = getattr(args, "producers", False)
    require(not produced or args.all_sources, "producer records require --all-sources")
    repo = args.repo.resolve(strict=True)
    if args.action == "compare":
        # Use the exact paths checked together by separate_stores.
        capture, out = args.capture, args.out
    else:
        capture, out = args.capture.resolve(strict=True), args.out.resolve()
    subject = Subject.select(args.subject, repo)
    host = _digest(subject.exe)
    catalog = args.catalog or subject.catalog
    for root in (capture, repo, OBSERVER, subject.binary.resolve(strict=True)):
        require(not out.is_relative_to(root) and not root.is_relative_to(out), "output overlaps retained inputs")
    recording = args.action == "record"
    inputs = CURRENT
    require(recording == (args.receipt_pin is None), "replay and compare require a separate receipt pin")
    if recording:
        schema = 4 if produced else 3 if args.all_sources else 2
        out.mkdir()
    else:
        raw = file(out, "receipt.json").read_bytes()
        require(digest(raw) == args.receipt_pin, "retained receipt pin mismatch")
        retained = parse(raw)
        require(type(retained) is dict and type(retained.get("schema")) is int and
                retained["schema"] in ((4,) if produced else (2, 3)), "different ownership receipt schema")
        schema = retained["schema"]
        # An externally pinned old receipt can replay its exact narrower
        # projection. Never retry a failed current check with fewer inputs.
        require(type(retained.get("additions")) is dict, "missing ownership type bindings")
        if HISTORICAL.path in retained["additions"]:
            require(args.action == "replay" and CURRENT.path not in retained["additions"],
                    "historical ownership inputs require standalone replay")
            inputs = HISTORICAL
    database = out / "store.db"
    base, ids, params, value, answers, history_pin, captured, report, producers, records = source_bundle(
        args, capture, repo, catalog, database if recording else None, inputs=inputs)
    if args.action == "compare":
        require(report["captureId"] == args.capture_id, "wrong retained capture ID")
        require(_digest(file(capture, "obligations.jsonl")) == report["graphSha256"],
                "different retained obligation graph")
        report_content = digest(encode({k: v for k, v in report.items() if k != "captureId"}))
    del report
    if not recording:
        require(retained.get("baseHistorySha256") == history_pin, "retained parent history changed")
    if args.host_sha256 or not args.subject:
        require(host == (args.host_sha256 or params["toolHashes"][0]),
                "local plugin host differs from ingest, supply --host-sha256 or --subject")
    extra = additions(value, producers, schema=inputs)
    require(ids.keys().isdisjoint(extra), "would replace existing store entries")
    sid = snapshot_hash(sorted((ids | extra).items()))
    key = "ownership.generation:" + args.graph_pin
    pins = dict(graphSha256=args.graph_pin, policySha256=args.policy_pin, baseSnapshot=params["baseSnapshot"],
                generationContent=extra[key], snapshot=sid)
    calls, expected, sources = expected_queries(args, value, params["images"], answers, pins,
                                               schema=schema, records=records)
    if recording:
        require(not base.samefile(database), "copy aliases retained store")
        result, = invoke(subject, host, database, [("ownership.record", params)])
        commit_bytes = encode(result)
        with (out / "commit.json").open("xb") as stream:
            stream.write(commit_bytes)
    else:
        commit_bytes = file(out, "commit.json").read_bytes()
        result = parse(commit_bytes)
    require(verify_delta(base, database, ids, value, history_pin, producers, schema=inputs) == sid,
            "wrong stored snapshot")
    require(set(result) == {"generationObject", "generationContent", "complete", "baseSnapshot", "commit"}
            and result["generationObject"] == key and result["generationContent"] == extra[key]
            and result["complete"] is False and result["baseSnapshot"] == value[2], "wrong write response")
    commit = result["commit"]
    revision = dict(rev=3, parents=[2], snapshot=sid, author=AUTHOR, message=MESSAGE,
                    time=3, verification=[], objects=len(ids) + len(extra))
    require(type(commit) is dict and set(commit) == {"committed", "rev", "revision", "next"}
            and commit.get("committed") is True and encode(commit["rev"]) == b"3" and
            commit["next"] == ["rev.diff", "project.markdown", "query.rdeps"] and
            encode(commit["revision"]) == encode(revision), "commit receipt differs from verified delta")
    if recording:
        # Separate process. The plugin must resolve the just-committed rows from SQLite.
        observed = encode(invoke(subject, host, database, calls))
        require(verify_delta(base, database, ids, value, history_pin, producers, schema=inputs) == sid,
                "query mutated the copy")
    else:
        observed = file(out, "queries.json").read_bytes()
    require(observed == encode(expected), "wrong query answers")
    if recording:
        with (out / "queries.json").open("xb") as stream:
            stream.write(observed)
        require(file(out, "queries.json").read_bytes() == observed, "wrong persisted query answers")
    receipt = dict(schema=schema, complete=False, scope="observed selected-provider inputs", **pins,
                   baseHistorySha256=history_pin,
                   generation=value[6], commit=value[3], root=value[4], sourceReport=args.report_pin,
                   roleAuthority=args.role_pin, host=host, installation=subject.pin or None,
                   additions=extra, commitReceipt=digest(commit_bytes),
                   queries=digest(observed), requests=digest(encode(calls)), sources=sources,
                   images=params["images"], paths=len(answers), reverseQueries=len(sources))
    if produced:
        receipt["producerRecords"] = records
    if recording:
        with (out / "receipt.json").open("xb") as stream:
            stream.write(encode(receipt))
    checked_pin = verify_receipts(out, receipt, args.receipt_pin)
    scope = "capture" if captured else "ownership-record-only"
    if args.action == "compare":
        # Both snapshots were rehashed over their exact memberships. verify_delta
        # also checked all stored objects, the revision headers and ordered edits.
        # The receipt commits to each regenerated query and answer. The regenerated
        # record request includes graph bytes already authenticated by graphSha256.
        return dict(reportContentSha256=report_content, historyScope=scope,
                    recordInputs={k: v for k, v in params.items() if k not in ("graph", "producers")},
                    receipt={k: v for k, v in receipt.items() if k != "sourceReport"})
    return dict(receiptSha256=checked_pin, snapshot=sid, images=len(params["images"]), historyScope=scope,
                inputSchema=inputs.path,
                paths=len(answers), reverseQueries=len(sources), complete=False)


def retained_directory(requested):
    # POSIX resolves symlinks before '..', while abspath collapses '..'
    # lexically. On Windows, path equality alone can fold distinct names.
    physical = requested.resolve(strict=True)
    absolute = Path(os.path.abspath(requested))
    require(physical == absolute and requested.samefile(physical) and absolute.samefile(physical),
            "aliased retained directory")
    _ordinary(absolute, True)
    return physical


def separate_stores(pairs):
    """Check every retained file and return disjoint directories in replay order."""
    pairs = [(retained_directory(capture), retained_directory(out)) for capture, out in pairs]
    directories, ancestors, files = [], [], []
    for capture, out in pairs:
        for folder, names in ((capture, (*ARTIFACTS, "link-images.json")),
                              (out, ("store.db", "receipt.json", "queries.json", "commit.json"))):
            require(not any(folder.samefile(p) for p in directories), "reused retained directory")
            # Compare physical parents as well as roots. Windows drive and
            # extended-length prefixes can spell the same tree differently.
            require(not any(folder.samefile(p) for p in ancestors) and
                    not any(parent.samefile(p) for parent in folder.parents for p in directories),
                    "nested retained directories")
            directories.append(folder)
            ancestors.extend(folder.parents)
            sidecars = (name for name in ("store.db-wal", "store.db-shm", "store.db-journal")
                        if os.path.lexists(folder / name))
            for name in (*names, *sidecars):
                path = file(folder, name)
                require(not any(path.samefile(p) for p in files), "shared retained file " + name)
                files.append(path)
    return pairs


def compare_stores(args):
    pairs = [(args.capture, args.out), (args.other_capture, args.other_out)]
    for pins in (args.report_pins, args.capture_ids, args.receipt_pins):
        require(len(pins) == 2 and all(re.fullmatch("[0-9a-f]{64}", p) for p in pins)
                and pins[0] != pins[1], "expected distinct report pins, capture IDs and receipt pins")
    pairs = separate_stores(pairs)
    checked, inputs = [], []
    for i, (capture, out) in enumerate(pairs):
        side = argparse.Namespace(**vars(args))
        side.action, side.capture, side.out = "compare", capture, out
        side.report_pin, side.capture_id = args.report_pins[i], args.capture_ids[i]
        side.receipt_pin = args.receipt_pins[i]
        checked.append(run(side))
        inputs.append(dict(reportPin=side.report_pin, captureId=side.capture_id, receiptPin=side.receipt_pin))
    require(encode(checked[0]) == encode(checked[1]), "different retained ownership evidence")
    receipt = checked[0]["receipt"]
    result = dict(scope="separately retained selected-provider stores", inputs=inputs, complete=False,
                  independentProductionVerified=False, independentObservationVerified=False,
                  historyScope=checked[0]["historyScope"], evidenceSha256=digest(encode(checked[0])),
                  **{k: receipt[k] for k in ("baseHistorySha256", "baseSnapshot", "snapshot", "generation",
                                             "policySha256", "graphSha256", "requests", "queries", "paths",
                                             "reverseQueries", "host", "installation")})
    if getattr(args, "producers", False):
        result["producerRecords"] = receipt["producerRecords"]
    return dict(result, pairSha256=digest(encode(result)))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("action", choices=("record", "replay", "compare"))
    parser.add_argument("capture", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("other_capture", type=Path, nargs="?")
    parser.add_argument("other_out", type=Path, nargs="?")
    parser.add_argument("--repo", type=Path, required=True)
    for name in ("policy-pin", "graph-pin"):
        parser.add_argument("--" + name, required=True)
    for name in ("report-pins", "capture-ids", "receipt-pins"):
        parser.add_argument("--" + name, nargs=2)
    parser.add_argument("--report-pin")
    parser.add_argument("--receipt-pin")
    parser.add_argument("--role-pin")
    parser.add_argument("--catalog", type=Path)
    parser.add_argument("--host-sha256")
    parser.add_argument("--producers", action="store_true",
                        help="require per-image producer records and all-source queries (schema 4)")
    parser.add_argument("--subject", nargs=2, metavar=("BIN", "SHA256"))
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--source", action="append")
    group.add_argument("--all-sources", action="store_true")
    args = parser.parse_args()
    pair = (args.other_capture, args.other_out, args.report_pins, args.capture_ids, args.receipt_pins)
    if args.action == "compare":
        if not all(pair) or args.report_pin is not None or args.receipt_pin is not None:
            parser.error("compare requires two directory pairs, --report-pins, --capture-ids and --receipt-pins")
        result = compare_stores(args)
    else:
        if any(pair) or not args.report_pin:
            parser.error("record and replay require one capture and --report-pin")
        result = run(args)
    print(encode(result).decode())


if __name__ == "__main__":
    try:
        main()
    except (ValueError, TypeError, KeyError, OSError, IndexError, sqlite3.Error, subprocess.SubprocessError) as exc:
        sys.exit("ownership store refused: " + str(exc)[:1000])
