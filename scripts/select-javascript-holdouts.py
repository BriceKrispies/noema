"""Freeze or verify a deterministic, code-free Git holdout sample.

The source directory contains owner/repository and exact commit pairs in
revisions.txt, and one no-checkout clone named after each repository.
No worktree, import, package script, checkout filter or network is used.
"Executable" is an extension class only. Tests and generated or invalid
fixtures stay eligible. Neither declarations nor unselected sources are
silently supplied as runtime providers. Use the full checkout for a link test.
"""

import argparse
from collections import Counter
import hashlib
import heapq
import io
import json
import os
from pathlib import Path, PureWindowsPath
import re
import subprocess

EXTENSIONS = (".js", ".jsx", ".cjs", ".mjs", ".ts", ".tsx", ".cts", ".mts")
DECLARATIONS = (".d.ts", ".d.cts", ".d.mts")
PIN = re.compile(r"([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+) ([0-9a-f]{40}|[0-9a-f]{64})")


def require(ok, why):
    if not ok:
        raise ValueError(why)


def git(repo, *args, data=b""):
    # No inherited repository override, automatic partial-clone fetch or hooks.
    env = {k: v for k, v in os.environ.items() if not k.upper().startswith("GIT_")}
    env.update(GIT_CONFIG_NOSYSTEM="1", GIT_CONFIG_GLOBAL=os.devnull, GIT_TERMINAL_PROMPT="0")
    cmd = ["git", "--no-optional-locks", "--no-replace-objects", "--no-lazy-fetch",
           "-c", "protocol.allow=never", "-c", "core.fsmonitor=false",
           "-c", f"safe.directory={repo.as_posix()}", "-C", str(repo)]
    return subprocess.run(cmd + list(args), env=env, input=data, stdout=subprocess.PIPE, check=True).stdout


def safe_path(text):
    for part in text.split("/"):
        require(part not in {"", ".", ".."} and part.lower() != ".git" and
                not part.endswith((" ", ".")) and not PureWindowsPath(part).is_reserved()
                and not re.search(r'[\\<>:"|?*\x00-\x1f]', part), f"unsafe extraction path: {text!r}")


def read_pins(root):
    pins, folders = {}, set()
    for line in (root / "revisions.txt").read_text(encoding="utf-8-sig").splitlines():
        match = PIN.fullmatch(line)
        require(match, "malformed project or unpinned revision")
        project, sha = match.groups()
        safe_path(project)
        name = project.split("/")[1]
        require(name.casefold() not in folders, f"duplicate checkout: {name}")
        folders.add(name.casefold())
        repo = (root / name).resolve(strict=True)
        require(repo.parent == root and repo.name == name and (repo / ".git").is_dir(),
                f"expected a local non-bare clone for {project}")
        actual = git(repo, "rev-parse", "--verify", "HEAD^{commit}").decode().strip()
        require(actual == sha, f"revision differs: {project} {actual} vs {sha}")
        pins[project] = (repo, sha)
    require(pins, "empty revision lock")
    return pins


def classify(mode, path):
    if mode == b"160000":
        return "submodule"
    if mode == b"120000":
        return "symlink"
    lower = path.lower()
    if lower.endswith(DECLARATIONS):
        return "declaration"
    if lower.endswith(EXTENSIONS):
        return lower[lower.rfind("."):]
    return "other"


def json_bytes(obj):
    return (json.dumps(obj, ensure_ascii=True, sort_keys=True, separators=(",", ":")) + "\n").encode()


def population(project, repo, sha, sample_size, output):
    """Write each tracked non-tree entry, including all excluded paths."""
    tree = git(repo, "ls-tree", "-r", "-l", "-z", "--full-tree", sha)
    require(tree.endswith(b"\0"), f"missing or truncated tree: {project}")
    counts, byte_counts = Counter(), Counter()
    ranks, eligible = [], 0
    for item in tree[:-1].split(b"\0"):
        head, raw = item.split(b"\t", 1)
        mode, kind, oid, size = head.split()
        require((mode, kind) in {(b"100644", b"blob"), (b"100755", b"blob"),
                                 (b"120000", b"blob"), (b"160000", b"commit")} and
                len(oid) == len(sha) and re.fullmatch(b"[a-f0-9]+", oid), "malformed tree entry")
        require((size == b"-" if kind == b"commit" else size.isdigit()), f"missing blob: {raw!r}")
        path = raw.decode("utf-8")
        group = classify(mode, path)
        count = int(size) if size != b"-" else None
        counts[group] += 1
        byte_counts[group] += count or 0
        row = dict(project=project, path=path, mode=mode.decode(), oid=oid.decode(), bytes=count, kind=group)
        if group in EXTENSIONS:
            rank = hashlib.sha256(project.encode() + b"\0" + raw).hexdigest()
            row["rank"] = rank
            eligible += 1
            ranks.append((rank, raw, row))
        output.write(json_bytes(row))
    require(eligible, f"no JS/TS holdout inputs in {project}")
    selected = [row for _, _, row in heapq.nsmallest(sample_size, ranks)]
    stats = dict(commit=sha, tracked=sum(counts.values()), by_kind=counts, bytes_by_kind=byte_counts,
                 excluded=sum(counts.values()) - eligible, eligible=eligible,
                 eligible_unsampled=eligible - len(selected), selected=len(selected),
                 selected_by_kind=Counter(row["kind"] for row in selected),
                 selected_bytes=sum(row["bytes"] for row in selected))
    return stats, selected


def blobs(repo, selected):
    data = b"".join(row["oid"].encode() + b"\n" for row in selected)
    stream = io.BytesIO(git(repo, "cat-file", "--batch", data=data))
    for row in selected:
        size, oid = row["bytes"], row["oid"]
        require(stream.readline() == f"{oid} blob {size}\n".encode(), f"unavailable blob: {oid}")
        raw = stream.read(size)
        require(len(raw) == size and stream.read(1) == b"\n", f"truncated blob: {oid}")
        actual = hashlib.new("sha1" if len(oid) == 40 else "sha256",
                             f"blob {size}\0".encode() + raw).hexdigest()
        require(oid == actual, f"blob identity mismatch: {oid}")
        yield raw
    require(not stream.read(1), "unexpected cat-file response")


def collect(root, out, number, expected, verify):
    pins = read_pins(root)
    require(not expected or set(pins) == set(expected), "unexpected or missing projects")
    require(number > 0, "sample size must be positive")
    require(out != root and not out.is_relative_to(root), "output must be outside source root")
    if not verify:
        out.mkdir(parents=True, exist_ok=False)
    expected_paths = set()

    def record(rel, data):
        safe_path(rel)
        require(rel.casefold() not in expected_paths, f"output path collision: {rel}")
        expected_paths.add(rel.casefold())
        dest = out / rel
        if verify:
            require(dest.resolve(strict=True) == dest and dest.read_bytes() == data, f"modified: {rel}")
        else:
            dest.parent.mkdir(parents=True, exist_ok=True)
            with dest.open("xb") as target:
                target.write(data)

    projects, sample = {}, []
    for project, (repo, sha) in sorted(pins.items()):
        listing = io.BytesIO()
        summary, selected = population(project, repo, sha, number, listing)
        table = f"population/{project}.jsonl"
        record(table, listing.getvalue())
        summary.update(population_file=table, population_sha256=hashlib.sha256(listing.getbuffer()).hexdigest())
        projects[project] = summary
        for i, (row, raw) in enumerate(zip(selected, blobs(repo, selected), strict=True), 1):
            target = f"selected/{project}/{row['path']}"
            record(target, raw)
            sample.append(dict(row, commit=sha, position=i, file=target, sha256=hashlib.sha256(raw).hexdigest()))
        print(project, sha, summary["tracked"], summary["eligible"], len(selected), summary["selected_bytes"])
    require(read_pins(root) == pins, "projects changed during collection")
    manifest = dict(version=1, per_project=number, extensions=EXTENSIONS, declarations=DECLARATIONS,
                    rank="ascending SHA256(UTF8(owner/repo) + NUL + raw git path), then raw git path",
                    policy="Regular blobs only. Case-insensitive suffixes. No size, content or path filters.",
                    scope="Selection only. Imports unresolved. No execution, compilation or runtime providers.",
                    projects=projects, samples=sample)
    record("manifest.json", (json.dumps(manifest, sort_keys=True, indent=2) + "\n").encode())
    observed = [p.relative_to(out).as_posix().casefold() for p in out.rglob("*") if not p.is_dir()]
    require(len(observed) == len(expected_paths) and set(observed) == expected_paths, "extra or missing files")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sources", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--per-project", type=int, default=64)
    parser.add_argument("--expect", nargs="+", help="exact set of project slugs")
    parser.add_argument("--verify", action="store_true", help="recompute all evidence and compare without writing")
    args = parser.parse_args()
    collect(args.sources.resolve(strict=True), args.out.resolve(), args.per_project, args.expect, args.verify)
