"""Index compiled Lean sources in a clean Noema checkout, using its Lake configuration.

Run from the project root after building noemadist and the target modules:
    python plugins/lean/ingest_project.py --db PATH [--file TRACKED.lean ...]

One JSON line per source records the Git blob and the committed Noema revision.
The final line counts indexed and missing modules. Lake checks the selected
module build before an index is committed. This command never starts a build.
"""

import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys


def output(argv, root):
    result = subprocess.run(argv, cwd=root, capture_output=True)
    if result.returncode:
        detail = (result.stderr or result.stdout).decode("utf-8", errors="replace").strip()
        raise ValueError(detail or f"{argv[0]} exited with {result.returncode}")
    return result.stdout


def tracked_sources(root, commit):
    entries = output(["git", "ls-tree", "-rz", commit], root)
    result = {}
    for raw in entries.split(b"\0"):
        if not raw:
            continue
        meta, path = raw.split(b"\t", 1)
        path = os.fsdecode(path)
        if path.endswith(".lean") and not path.startswith(("corpus/", "docs/")):
            mode, kind, blob = meta.decode("ascii").split()
            if kind != "blob" or mode not in ("100644", "100755"):
                raise ValueError(f"{path}: unsupported Git entry {mode} {kind}")
            result[path] = blob
    return result


def module_name(root, path):
    # Lake resolves distinct source roots for plugins, tests and executables.
    raw = output(["lake", "--no-build", "-q", "query", path + ":ilean"], root)
    artifact = (root / os.fsdecode(raw).strip()).resolve(strict=True)
    lib = (root / ".lake/build/lib/lean").resolve()
    if artifact.suffix != ".ilean" or not artifact.is_relative_to(lib) or not artifact.with_suffix(".olean").is_file():
        raise ValueError(f"{path}: unexpected Lake artifact {artifact}")
    # Use the compiler's module name, including private package conventions.
    with artifact.open(encoding="utf-8") as stream:
        name = json.load(stream)["module"]
    if not isinstance(name, str) or not name:
        raise ValueError(f"{path}: missing module identity")
    return name


def emit(record):
    print(json.dumps(record, ensure_ascii=True), flush=True)


def rpc(server, ident, method, **params):
    request = {"jsonrpc": "2.0", "id": ident, "method": method, "params": params}
    server.stdin.write(json.dumps(request) + "\n")
    server.stdin.flush()
    line = server.stdout.readline()
    if not line:
        raise RuntimeError(f"ingestion server closed during {method} (exit {server.wait()})")
    response = json.loads(line)
    if response.get("id") != ident:
        raise RuntimeError("unexpected reply from the ingestion server")
    if "error" in response:
        raise ValueError(str(response["error"]))
    return response["result"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--db", required=True, type=Path)
    parser.add_argument("--file", action="append", dest="files", default=[])
    args = parser.parse_args()
    root = Path(os.fsdecode(output(["git", "rev-parse", "--show-toplevel"], Path.cwd())).strip()).resolve()
    commit = output(["git", "rev-parse", "--verify", "HEAD"], root).decode("ascii").strip()
    clean = ["git", "diff", "--quiet", "--no-ext-diff", commit, "--"]
    if subprocess.run(clean, cwd=root).returncode:
        raise ValueError("tracked working files differ from HEAD; use a clean checkout to index a commit")
    sources = tracked_sources(root, commit)
    selected = list(dict.fromkeys(args.files or sources))
    if any(path not in sources for path in selected):
        raise ValueError("each --file must name a tracked Lean file outside the root corpus and docs directories")

    exe = root / ".lake/build/bin" / ("noema-dist.exe" if os.name == "nt" else "noema-dist")
    if not exe.is_file():
        raise ValueError("build noemadist before indexing the project")
    command = ["lake", "--no-build", "env", str(exe), "--db", str(args.db.resolve()), "rpc"]
    count = 0
    written = 0
    with subprocess.Popen(command, cwd=root, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          text=True, encoding="utf-8") as server:
        try:
            for i, path in enumerate(selected, 1):
                record = {"commit": commit, "path": path, "blob": sources[path]}
                try:
                    mod = module_name(root, path)
                    blob = output(["git", "cat-file", "blob", sources[path]], root)
                    result = rpc(server, 2 * i, "lean.ingestModule", module=mod,
                                 sourceSha256=hashlib.sha256(blob).hexdigest())
                    receipt = result["commit"]
                    if receipt.get("committed") is not True:
                        raise ValueError(str(receipt))
                    exact = result["exactHeader"]
                    if exact:
                        source = rpc(server, 2 * i + 1, "lean.writeHeader", module=mod)["source"]
                        if source.encode("utf-8") != blob:
                            raise ValueError(f"{mod}: source reconstructed from the store differs from the Git blob")
                        written += 1
                    record.update(module=mod, revision=receipt["rev"], declarations=result["declarations"],
                                  exactHeader=exact)
                    count += 1
                except RuntimeError as error:
                    record["error"] = str(error)
                    emit(record)
                    raise RuntimeError(f"{path}: {error}") from error
                except (ValueError, OSError, KeyError) as error:
                    record["error"] = str(error)
                emit(record)
        finally:
            server.stdin.close()
    if server.returncode:
        raise ValueError(f"ingestion server exited with {server.returncode}")
    if subprocess.run(clean, cwd=root).returncode:
        raise ValueError("tracked files changed during indexing; discard this run's coverage result")
    emit({"commit": commit, "selected": len(selected), "indexed": count, "exactHeaders": written,
          "missing": len(selected) - count})
    return int(count != len(selected))


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, ValueError, RuntimeError) as error:
        sys.exit(str(error))
