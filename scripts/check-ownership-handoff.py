"""Check the handoff from two coordinator launches to two queryable revision-3 copies.

  python -B scripts/check-ownership-handoff.py PAIR_DIR COPY_A COPY_B --repo REPO \
      --pair-pin PAIR_SHA --receipt-pins RECEIPT_A RECEIPT_B

Supply the externally recorded capture-pair receipt digest and two ownership
receipt digests in launch order. Record each copy with --producers --all-sources.
Keep the pair and copies private and quiescent throughout replay. The launch
assertion relies on the trusted coordinator pin. The checked reverse scope is
every observed selected-provider input. Unresolved sections stay explicit.
This grants no independent observation, release or execution credit.
"""
import argparse
import os
from pathlib import Path
import runpy
import sqlite3
import sys

from inventory_audit import encode, parse
from inventory_compare import ARTIFACTS, LINK_PREFIX, _pinned, compare
from inventory_native import _digest
from inventory_store import capture_history, digest, require
from inventory_subject import _ordinary


STORE = runpy.run_path(str(Path(__file__).with_name("check-ownership-store.py")))
CAPTURE = {*ARTIFACTS, "ingest.json", "verify.err", "store.db.ingest.lock", "link-images.json"}
COPY = {"store.db", "receipt.json", "commit.json", "queries.json"}


def document(path, pin):
    _ordinary(path, False)
    raw = path.read_bytes()
    require(digest(raw) == pin, "wrong external pin for " + path.name)
    value = parse(raw)
    require(type(value) is dict and raw == encode(value), "noncanonical " + path.name)
    return value


def check_files(files, folders):
    for folder, names in folders.items():
        _ordinary(folder, True)
        require(set(os.listdir(folder)) == names, "changed handoff file set in " + folder.name)
    for path, pin in files.items():
        _ordinary(path, False)
        require(_digest(path) == pin, "changed handoff artifact " + path.name)


def launch_evidence(root, name, launch, policy, pin, role):
    """Check the recorded invocation as data. Never execute a retained command."""
    command = parse(STORE["file"](root, name + ".argv.json").read_bytes())
    require(type(command) is list and len(command) >= 14 and all(type(x) is str and x for x in command)
            and command[1] == "-B" and Path(command[2]).name == "check-formal-inventory.py"
            and command[3:5] == ["capture", "--out"] and Path(command[5]).name == name
            and command[6:9] == ["--repo", policy["repositoryPath"], "--policy"]
            and Path(command[9]) == Path(command[5]).parent / "policy.json"
            and command[10:13] == ["--pin", pin, "--lean"], "wrong retained launch command")
    options = command[14:]
    if "subjectInstallation" in policy["observers"]:
        require(options[:1] == ["--subject"] and len(options) >= 3
                and digest(encode(str(Path(options[1])))) == policy["observers"]["subjectDirectory"]
                and options[2] == policy["observers"]["subjectInstallation"], "different launch installation")
        options = options[3:]
    require(options == ([] if role is None else ["--role-pin", role]), "different launch options")
    summary = parse(STORE["file"](root, name + ".stdout").read_bytes())
    require(summary["sha256"] == launch["reportSha256"] and summary["historyScope"] == "capture"
            and summary["captureHistorySha256"] == launch["captureHistorySha256"], "different launch result")
    return command[:5] + command[6:]


def handoff(args):
    root = STORE["retained_directory"](args.pair)
    pair = document(root / "pair.json", args.pair_pin)
    require(type(pair.get("schema")) is int and pair["schema"] == 2 and
            pair["scope"] == "two coordinator-launched captures and full inventory comparison" and
            pair["independentObservationVerified"] is False and pair["complete"] is False and
            pair["roleAuthority"] == args.role_pin and not os.path.lexists(root / "failure.json"),
            "expected a sealed coordinator pair with the supplied role authority")
    policy = document(root / "policy.json", pair["policySha256"])
    exe = "noema.exe" if policy["target"]["system"] == "Windows" else "noema"
    require(LINK_PREFIX + exe in policy["observers"], "missing ingest executable link observation")
    require((pair["commit"], pair["root"]) == (policy["commit"], policy["root"]),
            "wrong coordinator generation")
    files = {root / "pair.json": args.pair_pin, root / "policy.json": pair["policySha256"]}
    folders = {}
    reports, report_pins, capture_ids, histories, commands, receipts = [], [], [], [], [], []
    pairs = STORE["separate_stores"]([(root / "first", args.first), (root / "second", args.second)])
    for name, (capture, out), launch, receipt_pin in zip(
            ("first", "second"), pairs, pair["launches"], args.receipt_pins, strict=True):
        require(launch["directory"] == name and encode(launch["exitCode"]) == b"0",
                "wrong coordinator launch order or exit")
        seals = launch["artifactSha256"]
        require(type(seals) is dict and seals.keys() == CAPTURE and
                seals["report.json"] == launch["reportSha256"], "incomplete capture seals")
        files.update({capture / key: pin for key, pin in seals.items()})
        for suffix, field in (("argv.json", "command"), ("stdout", "stdout"), ("stderr", "stderr")):
            files[root / f"{name}.{suffix}"] = launch[field + "Sha256"]
        commands.append(launch_evidence(root, name, launch, policy, pair["policySha256"], args.role_pin))
        folders[capture], folders[out] = CAPTURE, COPY
        report = _pinned(capture / "report.json", launch["reportSha256"])
        history = capture_history(report)
        require(history is not None and history == launch["captureHistorySha256"] and
                report["captureId"] == launch["captureId"] and report["policySha256"] == pair["policySha256"],
                "different captured identity, history or policy")
        reports.append(report)
        report_pins.append(launch["reportSha256"])
        capture_ids.append(launch["captureId"])
        histories.append(history)
        receipt = document(out / "receipt.json", receipt_pin)
        require(encode(receipt.get("schema")) == b"4" and receipt["sourceReport"] == report_pins[-1]
                and receipt["baseHistorySha256"] == history, "expected ordered all-source producer receipts")
        receipts.append(receipt)
        files[out / "receipt.json"] = receipt_pin
        files[out / "commit.json"] = receipt["commitReceipt"]
        files[out / "queries.json"] = receipt["queries"]

    require(commands[0] == commands[1], "different coordinator commands")
    expected = compare(*reports, identical=True)
    ordered = dict(scope="separately retained reports", reportPins=report_pins)
    expected.update(pair=dict(ordered, sha256=digest(encode(ordered))), captureHistorySha256=histories)
    require(encode(expected) == encode(pair["comparison"]), "different ordered inventory comparison")
    graph_pin = reports[0]["ownership"]["sha256"]
    parent = reports[0]["snapshot"]
    del reports, report
    check_files(files, folders)
    for _, out in pairs:
        files[out / "store.db"] = _digest(STORE["file"](out, "store.db"))
    # Recompute every forward and reverse answer and the exact additive child
    # of each parent. Neither a sampled selection nor a submitted count is used.
    checked = STORE["compare_stores"](argparse.Namespace(
        action="compare", capture=pairs[0][0], out=pairs[0][1], other_capture=pairs[1][0], other_out=pairs[1][1],
        repo=args.repo, subject=args.subject, catalog=args.catalog, host_sha256=args.host_sha256,
        role_pin=args.role_pin, policy_pin=pair["policySha256"], graph_pin=graph_pin, report_pins=report_pins,
        capture_ids=capture_ids, receipt_pins=args.receipt_pins, source=None, all_sources=True, producers=True))
    require(checked["historyScope"] == "capture" and checked["baseHistorySha256"] == histories[0]
            and checked["baseSnapshot"] == parent and checked["policySha256"] == pair["policySha256"]
            and checked["graphSha256"] == graph_pin,
            "different ownership parent")
    producers = checked["producerRecords"]
    for receipt in receipts:
        images, sources = receipt["images"], receipt["sources"]
        require(images and encode(producers) == encode(receipt["producerRecords"]) and
                any(image == "artifact:bin/" + exe and sha == policy["tools"]["executable"]
                    for _, image, sha in images), "missing ingest executable in query evidence")
        for (origin, image, _), (key, target, _, count, _) in zip(images, producers, strict=True):
            require((origin, image) == (key, target) and type(count) is int and count > 0,
                    "missing selected producer for image")
        require(checked["reverseQueries"] == len(sources) > 0 and sources == sorted(set(sources)),
                "incomplete reverse query scope")
    check_files(files, folders)
    require(not os.path.lexists(root / "failure.json"), "conflicting failure record")
    result = dict(schema=1, scope="all observed selected-provider sources", pairSha256=args.pair_pin,
                  ownership=checked, copySha256=[files[out / "store.db"] for _, out in pairs],
                  complete=False, independentProductionVerified=False, independentObservationVerified=False)
    return dict(result, handoffSha256=digest(encode(result)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("pair", "first", "second"):
        parser.add_argument(name, type=Path)
    parser.add_argument("--repo", type=Path, required=True)
    parser.add_argument("--pair-pin", required=True)
    parser.add_argument("--receipt-pins", nargs=2, required=True)
    parser.add_argument("--role-pin")
    parser.add_argument("--catalog", type=Path)
    parser.add_argument("--host-sha256")
    parser.add_argument("--subject", nargs=2, metavar=("BIN", "SHA256"))
    print(encode(handoff(parser.parse_args())).decode())


if __name__ == "__main__":
    try:
        main()
    except (ValueError, TypeError, KeyError, OSError, IndexError, sqlite3.Error) as exc:
        sys.exit("ownership handoff refused: " + str(exc)[:1000])
