"""Replay every definition of a standalone natural-arithmetic module.

Use an independently pinned inventory and challenge and a trusted verifier
build. The original store is never opened by the RPC process. The generated
file and objects are evidence for inspection, never input to a later verdict.
This proves direct behavior and reconstruction. Reader dependencies and
whole-file closure remain the responsibility of the full inventory checker.
"""
import argparse
import os
from pathlib import Path
import runpy
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

from formal_replay import HERE, LIB, lean_writer_proofs
from inventory_audit import encode, parse
from inventory_compare import _pinned, authenticated_inventory
from inventory_receipts import GRAPH, stored_receipts
from inventory_store import digest, require
from lean_module_owner import require_complete

TR = runpy.run_path(str(HERE / "prove-lean-translations.py"))
BASE = TR["base"]


def check_kernel(batch, src, lean, compiler, proof, names):
    """Compile the sole owner from its Git bytes, without any subject build products."""
    module = batch["tasks"][0]["module"]
    # The verifier imports are trusted. Do not allow a subject module to
    # replace any part of those libraries, including the compiler itself.
    require(module.split(".")[0].casefold() not in {
        "lean", "init", "std", "lake", "noema", "noemashell", "leanelab"},
        "owner could shadow a verifier import")
    env = {k: v for k, v in os.environ.items() if not k.startswith(("LEAN_", "LAKE_"))}
    with TemporaryDirectory(prefix="lean-module-") as tmp:
        root = Path(tmp).resolve()
        version = BASE.run(root, lean, "--version", env=env).decode().strip()
        require(version.split()[2].rstrip(",") == compiler, "wrong replay compiler")
        path = root.joinpath(*module.split(".")).with_suffix(".lean")
        path.parent.mkdir(parents=True, exist_ok=True)
        require(path.resolve() == path, "indirect module path")
        path.write_bytes(src)
        opts = ("-t0", "-DwarningAsError=true")
        BASE.run(root, lean, *opts, "-R", root, "-o", path.with_suffix(".olean"), path, env=env)
        env["LEAN_PATH"] = str(root)
        expected = sorted(t["name"] for t in batch["tasks"])
        result = BASE.run(root, lean, "-DwarningAsError=true", "--run", HERE / "LeanModuleMembers.lean",
                          data=encode([module, expected]), env=env)
        require(result.strip() == b"true", "different or unsupported private kernel declarations")
        BASE.run(root, lean, *opts, "--stdin", data=BASE.check_owners(batch), env=env)
        env["LEAN_PATH"] += os.pathsep + str(LIB)
        proc = subprocess.run([lean, *opts, "--stdin"], input=proof, capture_output=True,
                              cwd=root, env=env)
        rows = proc.stdout.decode().splitlines()
        if proc.returncode or proc.stderr:
            errors = [s for s in rows if "depends on axioms:" not in s and "does not depend on" not in s]
            raise ValueError("kernel replay failed\n" + "\n".join(errors)[:2000] +
                             proc.stderr.decode("utf8", "replace")[:500])
        require(path.read_bytes() == src, "source changed during verification")
        return version, TR["audit"](rows, names)


def verify(args):
    raw = args.batch.read_bytes()
    require(digest(raw) == args.batch_pin, "wrong challenge")
    batch = BASE.validate(parse(raw))
    doc = _pinned(args.inventory, args.inventory_pin)
    require(doc["root"] == batch["root"] and doc["policy"]["commit"] == batch["commit"],
            "wrong inventory subject")
    lean = Path(shutil.which("lean")).resolve(strict=True)
    require(lean.parent.parent == Path(os.environ["LEAN_SYSROOT"]).resolve(strict=True),
            "unbound Lean installation")
    calls = {}
    with TemporaryDirectory(prefix="lean-replica-") as tmp:
        db = Path(tmp) / "private.db"
        with authenticated_inventory(args.inventory.parent, doc, args.roles_pin, copy_to=db) as ctx:
            rpc, sources, ids, get = ctx
            path = require_complete(batch, rpc, sources, ids, get, lean)
            src = sources[path]
            require(sources["lean-toolchain"].decode().strip() == "leanprover/lean4:v" + rpc["leanVersion"],
                    "different pinned toolchain")
            entries = {e["path"]: e for e in rpc["entries"]}
            writer = lean_writer_proofs(entries, sources, rpc, ids, get, {path})[path]
            records, revision = TR["retrieve"](batch, db, calls)
            require(type(revision) is int and revision == 2, "wrong RPC revision")
            canonical = TR["authenticate_records"](batch, records, calls, ids, get)
            graph, = {k for call in calls.values() for k in call["content"] if k.startswith(GRAPH)}
            _, actual, *_ = stored_receipts(path, entries[path]["steps"], ids, get, rpc["leanVersion"], sources)
            targets = TR["inventory_targets"](batch, args.inventory, args.inventory_pin, doc, ids,
                                               complete_owner=(path, graph, actual["declarations"]))
    proof, names = TR["render_verification"](batch, records, True, canonical, calls, signed_nat=True)
    labels = ("irSignature", "source", "lowered", "authenticated", "execution", "allFuel",
              "prepared", "invocation", "boundForAll", "orderedUses", "orderedArguments",
              "natCoverage", "signedIR0", "signedMachine", "signedAgreement")
    for t in batch["tasks"]:
        require(all("Expected_" + t["id"] + "." + s in names for s in labels)
                and "catalogCall_" + t["id"] in names, "missing proof for " + t["name"])
    natural = targets["naturalBindings"]
    require(not targets["bindings"] and len(natural) == len(batch["tasks"]) and
            all(b["theorem"] == "Expected_" + t["id"] + ".natCoverage" and b["name"] == t["name"]
                for b, t in zip(natural, batch["tasks"], strict=True)),
            "incomplete proof bindings")
    version, axioms = check_kernel(batch, src, lean, rpc["leanVersion"], proof, names)
    bindings = [dict(b, theorem="Expected_" + t["id"] + ".signedAgreement")
                for b, t in zip(natural, batch["tasks"], strict=True)]
    targets.update(bindings=bindings, replayedAllInputProofs=len(bindings))
    report = dict(path=path, commit=batch["commit"], root=batch["root"], snapshot=doc["snapshot"],
                  batchSha256=args.batch_pin, sourceSha256=digest(src), inventoryReplay=targets,
                  writer=writer, lean=version, axioms=axioms, theorems=names, catalogCalls=calls,
                  proofSha256=digest(proof), canonical={k: digest(v) for k, v in canonical.items()},
                  scope="Every Nat definition and its signed machine extension. Direct proofs only.")
    args.out.mkdir()
    (args.out / "TranslationProofs.lean").write_bytes(proof)
    (args.out / "canonical.json").write_bytes(encode({k: v.hex() for k, v in canonical.items()}))
    (args.out / "report.json").write_bytes(encode(report))
    return dict(path=path, definitions=len(bindings), reportSha256=digest(encode(report)),
                proofSha256=digest(proof), scope=report["scope"])


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("batch", type=Path)
    p.add_argument("--batch-pin", required=True)
    p.add_argument("--inventory", type=Path, required=True)
    p.add_argument("--inventory-pin", required=True)
    p.add_argument("--roles-pin")
    p.add_argument("--out", type=Path, required=True)
    p.add_argument("--allow-build", action="store_true", required=True,
                   help="allow compilation of the trusted pinned Lean source")
    args = p.parse_args()
    require(not os.path.lexists(args.out) and not args.out.resolve().is_relative_to(BASE.REPO)
            and not args.out.resolve().is_relative_to(args.inventory.resolve().parent),
            "choose a new external evidence directory")
    print(encode(verify(args)).decode())


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, TypeError, KeyError, IndexError, RecursionError) as exc:
        print(str(exc), file=sys.stderr)
        sys.exit(1)
