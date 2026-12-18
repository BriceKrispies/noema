"""Build a bare ingest root from a pinned strict checkout (WG-7198).

No Git process, configuration, working-copy filters, index or source repository.
See docs/design/rendered-root.md for the trusted boundary and its wire format.
"""
import argparse
from contextlib import contextmanager
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import sys
import tempfile
import unicodedata
import zlib


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def digest(raw):
    return hashlib.sha256(raw).hexdigest()


def hex_id(value, length=64):
    return isinstance(value, str) and re.fullmatch("[0-9a-f]{%d}" % length, value)


def pinned(raw, pin):
    require(digest(raw) == pin, "document digest mismatch")

    def unique(pairs):
        doc = dict(pairs)
        require(len(doc) == len(pairs), "duplicate JSON key")
        return doc

    return json.loads(raw.decode("utf-8"), object_pairs_hook=unique)


def fields(row, names):
    require(isinstance(row, dict) and row.keys() == set(names.split()), "wrong document fields")


def components(path):
    require(isinstance(path, str), "expected text path")
    for name in path.split("/"):
        key = unicodedata.normalize("NFC", name).casefold()
        stem = key.partition(".")[0].rstrip(" ")
        # Match checkout's Git administrative-name check even on a host
        # that stores and distinguishes all HFS-ignorable characters.
        hfs_key = re.sub(r"[\u200c-\u200f\u202a-\u202e\u206a-\u206f\ufeff]", "", key)
        require(name and not name.endswith((" ", ".")) and hfs_key != ".git" and key != "git~1"
                and not re.fullmatch(r"con|prn|aux|nul|clock\$|conin\$|conout\$|(?:com|lpt)[0-9¹²³]", stem)
                and not any(ord(c) < 32 or c in '<>:"\\|?*' or unicodedata.category(c) in ("Cn", "Cs")
                            for c in name), "unsafe or unrecognized name " + repr(name))
    return path.split("/")


def layout(entries):
    """Check collisions even between differently spelled intermediate directories."""
    root, spellings = {}, {}
    for path, item in entries:
        node = root
        names = components(path)
        for index, name in enumerate(names):
            # A full fold can expose a new composition with a following mark.
            for folded in (name.casefold(), unicodedata.normalize("NFC", name).casefold()):
                for alias in (folded, unicodedata.normalize("NFC", folded)):
                    key = id(node), alias
                    require(spellings.setdefault(key, name) == name, "path collision at " + path)
            if index + 1 < len(names):
                node = node.setdefault(name, {})
                require(isinstance(node, dict), "file as directory at " + path)
            else:
                require(name not in node, "duplicate or conflicting path " + path)
                node[name] = item
    return root


def git_object(kind, data, save=None):
    raw = f"{kind} {len(data)}\0".encode() + data
    oid = hashlib.sha1(raw).hexdigest()
    if save is not None:
        save(oid, raw)
    return oid


def git_tree(node, save=None):
    # Git orders directories as if a slash followed the last byte of the name.
    records = []
    for name, item in node.items():
        if isinstance(item, dict):
            mode, oid = "040000", git_tree(item, save)
        else:
            mode, oid = item
        key = name.encode() + (b"/" if mode == "040000" else b"")
        records.append((key, mode.lstrip("0").encode() + b" " + name.encode() + b"\0" + bytes.fromhex(oid)))
    return git_object("tree", b"".join(record for _, record in sorted(records)), save)


def included_id(rows):
    """NUL is forbidden in paths. The other fields have fixed widths."""
    return digest(b"".join(f"{p}\0{m}\0{sha}\n".encode() for p, m, sha in sorted(rows)))


def parse_policy(data):
    """The literal, root-relative subset in NoemaShell.Ignore.parse."""
    result = set()
    lines = data.decode("utf-8-sig").split("\n")
    for i, line in enumerate(lines):
        if i + 1 < len(lines):
            line = line.removesuffix("\r")
        require("\r" not in line and "\0" not in line, "invalid .noemaignore character")
        if not line.strip(" \t\v\f") or line.startswith("#"):
            continue
        rule = line.removeprefix("/")
        components(rule.removesuffix("/"))
        require(line == line.strip(" \t\v\f") and not line.startswith("!")
                and not any(c in line for c in "*?[]") and rule.removesuffix("/") != ".noemaignore",
                "invalid .noemaignore rule")
        result.add(rule)
    return sorted(result)


def plan(boundary, pin, selection):
    policy = pinned(boundary, pin)
    fields(policy, "repo tree scope selectionSha256 includedSha256 exclusions frontier")
    doc = pinned(selection, policy["selectionSha256"])
    fields(doc, "snapshot root rootContent toolHashes entries")
    repo, tree, hashes = policy["repo"], policy["tree"], doc["toolHashes"]
    require(len(components(repo)) == 1 and hex_id(tree, 40) and policy["scope"] in ("census", "release"),
            "expected a named whole-repository predecessor and explicit scope")
    require(isinstance(hashes, list) and hashes and hex_id(hashes[0])
            and all(hex_id(h) or h == "absent" for h in hashes), "invalid tool identities")
    tool = hashes[0] if len(hashes) == 1 else digest("\n".join(hashes).encode())
    require(doc["root"] == f"ingest.root:{repo}:{tree}:{tool}"
            and hex_id(doc["snapshot"]) and hex_id(doc["rootContent"]), "wrong generation identity")
    rules = policy["exclusions"]
    # Restore the anchor before parsing. In the normalized list a leading
    # '#' or '!' is part of a literal name, even on the first line.
    require(isinstance(rules, list) and all(isinstance(r, str) and "\n" not in r for r in rules)
            and rules == parse_policy("\n".join("/" + r for r in rules).encode()),
            "expected normalized exclusion rules")
    require(isinstance(doc["entries"], list) and doc["entries"] and isinstance(policy["frontier"], list),
            "missing selection or frontier")
    paths, included, full = {}, [], []
    for row in doc["entries"]:
        fields(row, "path mode gitBlob sha256 writer step")
        path, mode, oid = row["path"], row["mode"], row["gitBlob"]
        components(path)
        require(not path.startswith(".noemaignore/") and mode in ("100644", "100755")
                and hex_id(oid, 40) and hex_id(row["sha256"]),
                "wrong file identity at " + path)
        writer, step = row["writer"], row["step"]
        require(isinstance(writer, str) and writer and "\0" not in writer, "invalid writer")
        if step is None:
            require(writer.startswith("independent:") and writer != "independent:", "missing writer step")
        else:
            identity = digest("\0".join((writer, tool, path, mode, oid)).encode())
            require(isinstance(step, str) and re.fullmatch(f"ingest.step:{identity}:[0-9a-f]{{64}}", step),
                    "wrong writer step at " + path)
        require(path not in rules and not any(r.endswith("/") and path.startswith(r) for r in rules),
                "selected path excluded by policy: " + path)
        paths[path] = row
        included.append((path, mode, row["sha256"]))
        full.append((path, (mode, oid)))
    rendered = layout(full)
    require(included_id(included) == policy["includedSha256"], "included identity mismatch")
    require(not rules or ".noemaignore" in paths, "missing .noemaignore")
    excluded, omitted = [], []
    for row in policy["frontier"]:
        fields(row, "path mode oid")
        path, mode, oid = row["path"], row["mode"], row["oid"]
        components(path)
        require(path.split("/")[0] != ".noemaignore" and mode in ("040000", "100644", "100755", "120000", "160000")
                and hex_id(oid, 40), "invalid frontier entry")
        require(not any(r.endswith("/") and path.startswith(r) for r in rules),
                "frontier must stop at excluded directory")
        if path + ("/" if mode == "040000" else "") in rules:
            excluded.append(path)
        else:
            require(policy["scope"] == "release", "unexplained census omission: " + path)
            omitted.append(path)
        full.append((path, (mode, oid)))
    require(git_tree(layout(full)) == tree, "selection and frontier do not reconstruct predecessor tree")
    fresh = git_tree(rendered)
    require((tree == fresh) == (not policy["frontier"]), "ambiguous tree identity")
    report = dict(boundarySha256=pin, selectionSha256=policy["selectionSha256"], repo=repo,
                  predecessorRoot=doc["root"], predecessorTree=tree, scope=policy["scope"],
                  includedSha256=policy["includedSha256"], projectedTree=fresh, sameGitTree=fresh == tree,
                  files=len(paths), exclusions=rules, excluded=sorted(excluded), omitted=sorted(omitted))
    return report, rendered, paths


def present(path):
    try:
        path.lstat()
        return True
    except FileNotFoundError:
        return False


def isolated(directory):
    require(directory.anchor == "/" and ".." not in directory.parts, "use an absolute local path")
    for part in [*reversed(directory.parents), directory]:
        require(stat.S_ISDIR(part.lstat().st_mode), "linked or invalid directory: " + str(part))
        require(not present(part / ".git") and not (present(part / "HEAD") and present(part / "objects")),
                "existing or enclosing repository: " + str(part))


@contextmanager
def open_dir(name, owner=None):
    fd = os.open(name, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW, dir_fd=owner)
    try:
        yield fd
    finally:
        os.close(fd)


def ingest_files(fd, node, paths, rules, save, prefix=""):
    require(set(os.listdir(fd)) == node.keys(), "missing, renamed or extra entry under " + (prefix or "/"))
    for name, item in node.items():
        path = prefix + name
        if isinstance(item, dict):
            with open_dir(name, fd) as child:
                yield from ingest_files(child, item, paths, rules, save, path + "/")
            continue
        mode, oid = item
        require(stat.S_ISREG(os.stat(name, dir_fd=fd, follow_symlinks=False).st_mode),
                "expected regular file: " + path)
        handle = os.open(name, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, dir_fd=fd)
        with os.fdopen(handle, "rb") as stream:
            info = os.fstat(handle)
            require(stat.S_ISREG(info.st_mode) and info.st_nlink == 1, "linked file: " + path)
            require(info.st_mode == int(mode, 8), "wrong Unix mode: " + path)
            data = stream.read()
        sha = digest(data)
        require(sha == paths[path]["sha256"], "changed bytes: " + path)
        if path == ".noemaignore":
            require(parse_policy(data) == rules, "rendered exclusion policy mismatch")
        require(git_object("blob", data, save) == oid, "changed Git blob: " + path)
        yield path, mode, sha


def populate(stage, rendered, report, node, paths):
    objects = stage / "objects"
    objects.mkdir()
    (stage / "refs").mkdir()
    expected = set()

    def save(oid, raw):
        folder = objects / oid[:2]
        target = folder / oid[2:]
        if oid not in expected:
            folder.mkdir(exist_ok=True)
            with target.open("xb") as stream:
                stream.write(zlib.compress(raw))
            expected.add(oid)
        # Shared blobs must be equal byte-for-byte, including on a SHA-1 hit.
        require(zlib.decompress(target.read_bytes()) == raw, "loose object mismatch: " + oid)

    with open_dir(rendered) as fd:
        observed = included_id(ingest_files(fd, node, paths, report["exclusions"], save))
    require(observed == report["includedSha256"], "observed included identity mismatch")
    tree = git_tree(node, save)
    require(tree == report["projectedTree"], "constructed tree mismatch")
    author = "Noema <root@example.invalid> 946684800 +0000"
    body = f"tree {tree}\nauthor {author}\ncommitter {author}\n\nRendered inputs\n".encode()
    commit = git_object("commit", body, save)
    head = (commit + "\n").encode()
    (stage / "HEAD").write_bytes(head)
    require(set(os.listdir(stage)) == {"HEAD", "refs", "objects"} and (stage / "HEAD").read_bytes() == head
            and not os.listdir(stage / "refs"), "unexpected Git metadata")
    require(set(os.listdir(objects)) == {oid[:2] for oid in expected}
            and {p.name + name for p in objects.iterdir() for name in os.listdir(p)} == expected,
            "unexpected Git object files")
    return dict(report, commit=commit, tree=tree, observedIncludedSha256=observed, modesCertified=True)


def build(boundary, pin, selection, rendered, destination):
    report, node, paths = plan(boundary, pin, selection)
    require(os.name == "posix" and hasattr(os, "O_DIRECTORY") and hasattr(os, "O_NOFOLLOW")
            and os.open in os.supports_dir_fd and os.listdir in os.supports_fd,
            "cannot certify Unix modes and no-follow traversal on this host")
    for key in ("GIT_ALTERNATE_OBJECT_DIRECTORIES", "GIT_OBJECT_DIRECTORY", "GIT_DIR", "GIT_COMMON_DIR",
                "GIT_WORK_TREE", "GIT_INDEX_FILE"):
        require(key not in os.environ, "inherited Git setting: " + key)
    require(destination.name == report["repo"], "destination must preserve the repository name")
    isolated(rendered)
    isolated(destination.parent)
    require(not any(rendered.samefile(d) for d in destination.parents) and not present(destination),
            "destination must be absent and outside the render")
    stage = Path(tempfile.mkdtemp(prefix=".noema-root-", dir=destination.parent))
    try:
        # Ingest takes its repository name from the root basename. Check
        # for filesystems that rewrite it before publishing anything.
        probe = stage / destination.name
        probe.mkdir()
        require(os.listdir(stage) == [destination.name], "filesystem rewrites the repository name")
        probe.rmdir()
        result = populate(stage, rendered, report, node, paths)
        require(not present(destination), "destination already exists")
        stage.rename(destination)
        return result
    finally:
        if stage.exists():
            shutil.rmtree(stage)


def read_document(path):
    require(".." not in path.parts, "document path traverses a parent")
    for parent in reversed(path.absolute().parents):
        info = parent.lstat()
        require(stat.S_ISDIR(info.st_mode) and not getattr(info, "st_file_attributes", 0) & 1024,
                "linked document directory")
    info = path.lstat()
    require(stat.S_ISREG(info.st_mode) and info.st_nlink == 1 and not getattr(info, "st_file_attributes", 0) & 1024,
            "expected an unlinked document")
    return path.read_bytes()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_subparsers(dest="action", required=True)
    for action in ("plan", "build"):
        command = modes.add_parser(action)
        command.add_argument("boundary", type=Path)
        command.add_argument("boundary_sha256")
        command.add_argument("selection", type=Path)
        if action == "build":
            command.add_argument("rendered", type=Path)
            command.add_argument("destination", type=Path)
    args = parser.parse_args()
    inputs = read_document(args.boundary), args.boundary_sha256, read_document(args.selection)
    if args.action == "plan":
        result = dict(plan(*inputs)[0], modesCertified=False)
    else:
        result = build(*inputs, args.rendered, args.destination)
    print(json.dumps(result, sort_keys=True))


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, RecursionError, zlib.error) as exc:
        sys.exit("rendered root refused: " + str(exc))
