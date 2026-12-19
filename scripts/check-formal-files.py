"""Whole-file certificates over the original zero-credit inventory.

Use check-formal-inventory.py prepare to pin the full-root census. Freeze the
independently authored contracts with this script's prepare command, record
its digest externally, then use capture on a new directory and replay with
both external pins. Alternatively, certify --capture DIR --inventory-report-pin
SHA --out NEW_DIR replays a completed zero-credit census before producing
formal.json and formal.jsonl separately. Replay that pair with --capture DIR,
--out NEW_DIR and --report-pin SHA (the formal summary pin). The contracts
and verifier are pinned by --policy and --pin in all three modes.
"""
import argparse
from hashlib import sha256
import os
from pathlib import Path
import runpy
import sqlite3
import subprocess
import sys

from formal_replay import HERE, LIB, SYNTAX
from formal_scoring import score
from inventory_audit import authenticate, encode, git_sources, parse, verified_result
from inventory_compare import ARTIFACTS, LINK_PREFIX, _pinned, _summary
from inventory_native import _digest
from inventory_store import capture_history, digest, require, snapshot
from inventory_subject import _ordinary

CENSUS = runpy.run_path(str(HERE / "check-formal-inventory.py"))


def checker():
    # The same trusted build supplies the plugin interpreters and the theorems.
    # Pin executable Lean artifacts as well as the wrapper and proof rules.
    files = [p for p in LIB.rglob("*") if p.is_file() and
             p.name.endswith((".olean", ".olean.private", ".olean.server", ".ir", ".dll", ".so", ".dylib"))]
    require((LIB / "NlSource/ProgramProof.olean") in files and
            (LIB / "NoemaDist/DataProof.olean") in files, "build both replay modules first")
    return dict(library=digest(encode({p.relative_to(LIB).as_posix(): _digest(p) for p in files})),
                syntax=_digest(SYNTAX), scripts={p.name: _digest(p) for p in
                (Path(__file__), HERE / "formal_scoring.py", HERE / "formal_replay.py",
                 HERE / "FormalReplay.lean", HERE / "LeanSourceReplay.lean")})


def graph(path, doc):
    # collect() just regenerated and compared every byte of this graph.
    rows, h = {}, sha256()
    with path.open("rb") as stream:
        for line in stream:
            h.update(line)
            row = parse(line)
            key = row.pop("key")
            require(key not in rows, "duplicate census row")
            rows[key] = row
    require(h.hexdigest() == doc["graphSha256"] and len(rows) == doc["obligations"],
            "census changed after regeneration")
    return rows


def write_new(path, value):
    data = encode(value)
    with path.open("xb") as out:
        out.write(data)
    return digest(data)


def path_hash(paths):
    require(paths and all(p and "\n" not in p for p in paths), "invalid path cohort")
    return digest(b"".join(p.encode() + b"\n" for p in sorted(paths)))


def inside(path, root):
    # Both directories must exist. Windows volume aliases can survive resolve()
    # and have no lexical prefix in common even when they name the same tree.
    return any(parent.samefile(root) for parent in (path, *path.parents))


def retained(args, base):
    """Keep the original v1 capture read-only and the formal outputs separate."""
    folder = Path(os.path.abspath(args.capture))
    out = Path(os.path.abspath(args.out))
    _ordinary(folder, True)
    require(folder == args.capture.resolve(strict=True) and out == args.out.resolve(),
            "aliased capture or output directory")
    creating = args.mode == "certify"
    if creating:
        require(not os.path.lexists(out), "choose a new formal output directory")
    else:
        _ordinary(out, True)
    roots = [args.repo.resolve(strict=True), HERE.parent]
    if args.subject:
        roots.append(Path(args.subject[0]).resolve(strict=True))
    require(not any(inside(folder, root) for root in roots), "choose an external inventory directory")
    for root in [folder, *roots]:
        require(not inside(out.parent if creating else out, root) and (creating or not inside(root, out)),
                "formal output overlaps retained inputs")
    for name in ARTIFACTS:
        _ordinary(folder / name, False)
    if any(k.startswith(LINK_PREFIX) for k in base["observers"]):
        _ordinary(folder / "link-images.json", False)
    # Even a read-only SQLite connection can create sidecars in WAL mode.
    # Accept only a closed rollback-mode database needing no recovery.
    for suffix in ("-wal", "-shm", "-journal"):
        require(not os.path.lexists(folder / ("store.db" + suffix)), "unsettled inventory database")
    with (folder / "store.db").open("rb") as db:
        header = db.read(20)
    require(header[:16] == b"SQLite format 3\x00" and header[18:] == b"\x01\x01",
            "expected a closed rollback-mode inventory database")
    for name in ("formal.json", "formal.jsonl"):
        require(not os.path.lexists(folder / name), "prior formal output in inventory")
        if not creating:
            _ordinary(out / name, False)
    return folder


def read_formal(args, base, pin):
    """Keep the original combined format and bind separate certificates to their layout."""
    separate = getattr(args, "capture", None) is not None
    folder = retained(args, base) if separate else args.out.resolve()
    summary = CENSUS["pinned"](args.out / "formal.json", pin)
    require(summary.get("inventoryLayout", "combined") == ("separate" if separate else "combined"),
            "wrong formal inventory layout")
    return folder, summary


def collect(args):
    config = CENSUS["pinned"](args.policy, args.pin)
    require(set(config) == {"version", "inventory", "claims", "checker", "requiredSha256"} and
            config["version"] == 2 and path_hash(config["claims"]) == config["requiredSha256"] and
            encode(checker()) == encode(config["checker"]), "different formal verifier")
    base = config["inventory"]
    require(sorted(base["assumptions"]) == ["Classical.choice", "Quot.sound", "propext"],
            "unexpected trust base")
    out = args.out.resolve()
    separate = getattr(args, "capture", None) is not None
    require(args.mode in ("capture", "certify", "replay") and
            (args.mode == "replay" or separate == (args.mode == "certify")), "invalid capture mode")
    replay = args.mode == "replay"
    if replay:
        folder, old = read_formal(args, base, args.report_pin)
        require(old["policySha256"] == args.pin, "different proof policy")
        inventory_pin = old["inventorySha256"]
    elif separate:
        folder = retained(args, base)
        inventory_pin = args.inventory_report_pin
    else:
        folder = out
        inventory_pin = None
    # v1's own replay independently re-executes strict verification on a private
    # copy, checks Git, the toolchain and every live object and regenerates roles.
    opts = argparse.Namespace(mode="capture" if args.mode == "capture" else "replay",
                              repo=args.repo, lean=args.lean, out=folder,
                              subject=args.subject, role_pin=args.role_pin,
                              pin=digest(encode(base)), report_pin=inventory_pin)
    pin = CENSUS["collect"](opts, base)["sha256"]
    require(opts.mode == "capture" or pin == inventory_pin, "different replayed inventory")
    doc = _pinned(folder / "report.json", pin)
    require(encode(doc["policy"]) == encode(base), "different inventory policy")
    rpc = verified_result(parse((folder / "response.json").read_bytes()))
    require(digest(encode(rpc)) == doc["reportSha256"] and rpc["snapshot"] == doc["snapshot"]
            and encode(rpc["revision"]) == b"2", "different authenticated report")
    if separate:
        _summary(doc, rpc)
    tree, files, sources, skipped = git_sources(args.repo.resolve(), base["commit"], base["exclusions"])
    require(tree == base["tree"] and len(files) == base["files"] and skipped == base["excludedCounts"],
            "different inventory scope")
    with snapshot(folder / "store.db", 2, doc["snapshot"], base["foundation"],
                  history_pin=capture_history(doc)) as (ids, get):
        authenticate(rpc, repo=base["repo"], commit=base["commit"], tree=tree, files=files,
                     sources=sources, exclusions=base["exclusions"], tool_hashes=base["toolHashes"],
                     ids=ids, get=get)
        items = graph(folder / "obligations.jsonl", doc)
        if args.mode == "certify":
            out.mkdir()
        result = score(rpc, sources, items, ids, get, out / "formal.jsonl",
                       replay=replay, claims=config["claims"])
    require(encode(checker()) == encode(config["checker"]), "proof checker changed during replay")
    missing = sorted(config["claims"].keys() - set(result["closedPaths"]))
    result.update(requiredSha256=config["requiredSha256"], missingClaims=missing,
                  pathsSha256=path_hash(files), leanFiles=sum(p.endswith(".lean") for p in files))
    result.update(inventorySha256=pin, policySha256=args.pin, root=rpc["root"], commit=base["commit"],
                  assumptions=base["assumptions"], exactWrites=doc["exactWrites"], levels=doc["levels"])
    if separate:
        result["inventoryLayout"] = "separate"
    if replay:
        require(encode(result) == encode(old), "different proof summary")
        summary_pin = args.report_pin
    else:
        summary_pin = write_new(out / "formal.json", result)
    return dict(sha256=summary_pin, **{k: v for k, v in result.items() if k != "blockers"})


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_subparsers(dest="mode", required=True)
    prep = modes.add_parser("prepare")
    for arg in ("inventory", "claims", "policy"):
        prep.add_argument("--" + arg, type=Path, required=True)
    prep.add_argument("--inventory-pin", required=True)
    prep.add_argument("--required-sha256", required=True, help="independent UTF-8 sorted LF path digest")
    for op in ("capture", "certify", "replay"):
        sub = modes.add_parser(op)
        for name in ("repo", "lean", "policy", "out"):
            sub.add_argument("--" + name, type=Path, required=True)
        sub.add_argument("--pin", required=True)
        sub.add_argument("--subject", nargs=2, metavar=("BIN", "SHA256"))
        sub.add_argument("--role-pin", help="independent role authority SHA-256 for a classified inventory")
        if op != "capture":
            sub.add_argument("--capture", type=Path, required=op == "certify",
                             help="separate retained zero-credit inventory directory")
        if op == "certify":
            sub.add_argument("--inventory-report-pin", required=True,
                             help="independently recorded SHA-256 of the original v1 report.json")
        if op == "replay":
            sub.add_argument("--report-pin", required=True)
    args = parser.parse_args()
    if args.mode == "prepare":
        base = CENSUS["pinned"](args.inventory, args.inventory_pin)
        claims = parse(args.claims.read_bytes())
        require(type(claims) is dict and claims, "empty proof request")
        require(path_hash(claims) == args.required_sha256, "different requested path set")
        policy = dict(version=2, inventory=base, claims=claims, checker=checker(),
                      requiredSha256=args.required_sha256)
        result = dict(pin=write_new(args.policy, policy), root=base["root"], requested=sorted(claims))
    else:
        result = collect(args)
    print(encode(result).decode())
    if result.get("missingClaims"):
        sys.exit("formal replay refused: required files remain open")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, TypeError, KeyError, OSError, IndexError, sqlite3.Error, subprocess.SubprocessError) as exc:
        sys.exit("formal replay refused: " + str(exc)[:1600])
