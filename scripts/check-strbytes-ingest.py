"""Verify normal repository ingestion of the StrBytes module and its refusal boundary."""
import json
import os
from pathlib import Path
import subprocess
import tempfile

PATH = "Noema/Lib/StrBytes.lean"
MODULE = "Noema.Lib.StrBytes"


def run(args, *, cwd=None, expected=0):
    result = subprocess.run(args, cwd=cwd, capture_output=True)
    if result.returncode != expected:
        raise RuntimeError(f"{args}: exit {result.returncode}\n{(result.stdout + result.stderr)[-2000:]!r}")
    return result.stdout


def main():
    root = Path.cwd()
    original = run(["git", "show", f"HEAD:{PATH}"])
    exe = root / ".lake/build/bin" / ("noema.exe" if os.name == "nt" else "noema")
    with tempfile.TemporaryDirectory() as tmp:
        tree = Path(tmp) / "source"
        file = tree / PATH
        file.parent.mkdir(parents=True)
        file.write_bytes(original)
        for name in ("lean-toolchain", "Noema/Core/Num.lean", "Noema/Core/StrBytes.lean", "Noema/Core/Syntax.lean"):
            dependency = tree / name
            dependency.parent.mkdir(parents=True, exist_ok=True)
            dependency.write_bytes(run(["git", "show", f"HEAD:{name}"]))
        git = ["git", "-c", "core.autocrlf=false", "-c", "user.name=Fixture",
               "-c", "user.email=fixture@example.invalid", "-c", "commit.gpgsign=false"]
        run(git + ["init", "-q"], cwd=tree)
        def commit():
            run(git + ["add", "."], cwd=tree)
            run(git + ["commit", "-qm", "Input module"], cwd=tree)
            return run(git + ["rev-parse", "HEAD"], cwd=tree).decode().strip()
        original_rev = commit()
        base = [exe, "--db", Path(tmp) / "evidence.db"]
        def ingest(*args, expected=0):
            return json.loads(run([*base, "ingest", tree, "--path", "Noema/Lib", "--json", *args], expected=expected))["result"]
        def rpc(method, **params):
            return json.loads(run([*base, "call", method, json.dumps(params)]))["result"]

        ingest()
        report = ingest("--verify", "--depth", "meaning")
        if not report["ok"] or report["levels"]["meaning"] != 1 or report["exactWrites"] != 1:
            raise ValueError(report)
        dest = Path(tmp) / "reconstructed"
        run([*base, "checkout", original_rev, dest, "--root", tree, "--path", "Noema/Lib", "--writers-only"])
        if (dest / file.name).read_bytes() != original:
            raise ValueError("stored model did not reproduce Git source")
        names = {d["name"] for d in rpc("lean.declarations", module=MODULE)}
        if "Noema.Lib.strSlice_of_ok" not in names or "Noema.Lib.strOfBytes" not in names:
            raise ValueError("missing checked theorem or function")
        if ingest()["written"] != 0:
            raise ValueError("unchanged re-ingestion wrote new objects")
        changed = original.replace(b"String.fromUTF8Lossy b", b'"changed"')
        if changed == original:
            raise ValueError("mutation did not change source")
        file.write_bytes(changed)
        commit()
        ingest()
        bad = ingest("--verify", "--depth", "meaning", expected=1)
        if bad["ok"] or bad["exactWrites"] or bad["belowDepth"][0]["path"] != PATH:
            raise ValueError("changed source retained stale evidence")
        file.write_bytes(original)
        dependency = tree / "Noema/Core/StrBytes.lean"
        dependency.write_bytes(dependency.read_bytes().replace(b".ok (s.getUTF8Byte", b".error (s.getUTF8Byte"))
        commit()
        ingest()
        bad = ingest("--verify", "--depth", "meaning", expected=1)
        if bad["ok"] or "Noema/Core/StrBytes.lean" not in bad["belowDepth"][0]["reason"]:
            raise ValueError("changed imported module retained stale evidence")
        print(f"{PATH}: {len(original)} exact Git bytes, {len(names)} indexed declarations, {report['levels']}", flush=True)

        dependency.write_bytes(run(["git", "show", "HEAD:Noema/Core/StrBytes.lean"]))
        order = "Noema/Lib/Str.lean"
        order_bytes = run(["git", "show", f"HEAD:{order}"])
        (tree / order).write_bytes(order_bytes)
        revision = commit()
        ingest()
        together = ingest("--verify", "--depth", "meaning")
        if together["levels"]["meaning"] != 2 or together["exactWrites"] != 2:
            raise ValueError(together)
        checkout = Path(tmp) / "two-modules"
        run([*base, "checkout", revision, checkout, "--root", tree, "--path", "Noema/Lib", "--writers-only"])
        if (checkout / "Str.lean").read_bytes() != order_bytes or (checkout / file.name).read_bytes() != original:
            raise ValueError("combined checkout changed a module")
        print(f"{order}: {len(order_bytes)} exact Git bytes; both module writers verified", flush=True)


if __name__ == "__main__":
    main()
