"""Coordinator check of portable collision keys and exact on-disk names (WG-7196).

Run python -B scripts/check-checkout-identity.py against the built stack.
Use Git objects so colliding source names never depend on host lookup rules.
"""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unicodedata


EXE = Path(".lake/build/bin", "noema.exe" if os.name == "nt" else "noema").resolve()


def invoke(*args, data=None, refusal=None):
    result = subprocess.run(args, input=data, capture_output=True)
    if refusal is None:
        result.check_returncode()
    elif result.returncode != 1 or refusal not in result.stderr:
        raise AssertionError((args, result.returncode, result.stdout, result.stderr))
    return result.stdout


def short_name(path):
    """Ask the filesystem for the actual 8.3 alias, if it issued one."""
    import ctypes
    from ctypes import wintypes

    get_short = ctypes.WinDLL("kernel32", use_last_error=True).GetShortPathNameW
    get_short.argtypes = [wintypes.LPCWSTR, wintypes.LPWSTR, wintypes.DWORD]
    get_short.restype = wintypes.DWORD
    buf = ctypes.create_unicode_buffer(32768)
    length = get_short(str(path), buf, len(buf))
    if not length:
        raise ctypes.WinError(ctypes.get_last_error())
    assert length < len(buf)
    return Path(buf.value).name


def check(work):
    root = work / "source"
    root.mkdir()
    git = ["git", "-C", root, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
           "-c", "commit.gpgsign=false", "-c", "core.ignorecase=false", "-c", "core.precomposeunicode=false"]
    invoke(*git, "init", "-q")
    # Each pair must fail on its own. Check the expected relationship with
    # Python's Unicode implementation, independently of the checkout tables.
    pairs = [
        ("leaf/café.txt", "leaf/cafe\u0301.txt"),
        ("mixed/CAFE\u0301/a.txt", "mixed/café/b.txt"),
        ("parent/café.txt", "parent/cafe\u0301.txt/child.txt"),
        ("marks/D\u0307\u0323.txt", "marks/\u1e0c\u0307.txt"),
        ("hangul/각.txt", "hangul/\u1100\u1161\u11a8.txt"),
        ("raw/ß\u0301.txt", "raw/ss\u0301.txt"),
        ("postleaf/ß\u0301.txt", "postleaf/sś.txt"),
        ("postdir/ß\u0301/a.txt", "postdir/sś/b.txt"),
        ("postparent/ß\u0301.txt", "postparent/sś.txt/child.txt"),
        ("cross/ss\u0301.txt", "cross/ß\u0341.txt"),
    ]
    for x, y in pairs:
        a, b = x.split("/")[1], y.split("/")[1]
        raw = a.casefold() == b.casefold()
        nfc = unicodedata.normalize("NFC", a).casefold() == unicodedata.normalize("NFC", b).casefold()
        if x.startswith("post"):
            left = {a.casefold(), unicodedata.normalize("NFC", a).casefold()}
            right = {b.casefold(), unicodedata.normalize("NFC", b).casefold()}
            assert left.isdisjoint(right)
            assert unicodedata.normalize("NFC", a.casefold()) == unicodedata.normalize("NFC", b.casefold())
        elif x.startswith("cross/"):
            assert not raw and not nfc and a.casefold() == unicodedata.normalize("NFC", b).casefold()
        else:
            assert raw != nfc and raw == x.startswith("raw/")
    good = ["a/same.txt", "b/same.txt", "a/é.txt", "b/e\u0301.txt", "a/😀/same.txt", "a/.g\u200citkeep.txt",
            "a/ß\u0301.txt", "b/sś.txt"]
    # Exercise each endpoint in isolation. Keep a mixed case containing
    # several ignored scalars. All leaves have the same registered writer.
    reserved = [".g\u200cit/file.txt", "nested/.git\u200f/file.txt",
                "\u202a.git/file.txt", "nested/.G\u202eIT/file.txt",
                "src/.\u206agit/file.txt", "src/.gi\u206ft/file.txt",
                "nested/\ufeff.GiT\u202c/file.txt", "src/.git\ufeff/file.txt"]
    sources = {p: (p + "\n").encode() for p in good + reserved + [p for pair in pairs for p in pair]}
    tree = {}
    for path, raw in sources.items():
        *dirs, leaf = path.split("/")
        node = tree
        for d in dirs:
            node = node.setdefault(d, {})
        node[leaf] = invoke(*git, "hash-object", "-w", "--stdin", data=raw).strip()

    def write_tree(node):
        records = []
        for name, entry in node.items():
            record = b"040000 tree " + write_tree(entry) if isinstance(entry, dict) else b"100644 blob " + entry
            records.append(record + b"\t" + name.encode() + b"\0")
        return invoke(*git, "mktree", "-z", data=b"".join(records)).strip()

    commit = invoke(*git, "commit-tree", write_tree(tree).decode(), "-m", "Path fixture")
    invoke(*git, "update-ref", "HEAD", commit.decode().strip())
    cmd = [EXE, "--db", work / "store.db"]
    key = json.loads(invoke(*cmd, "ingest", root))["tree"]
    inv = json.loads(invoke(*cmd, "ingest", root, "--verify", "--inventory"))
    rows = {}
    for row in inv["entries"]:
        assert row["exactWrite"] and row["sha256"] == hashlib.sha256(sources[row["path"]]).hexdigest()
        entry = {k: row[k] for k in ("path", "mode", "gitBlob", "sha256", "writer")}
        entry["step"] = next((s["id"] for s in row["steps"] if s["plugin"] == row["writer"]), None)
        rows[row["path"]] = entry
    assert rows.keys() == sources.keys()

    def selection(paths, hashes=None):
        data = {k: inv[k] for k in ("snapshot", "root", "rootContent", "toolHashes")}
        if hashes is not None:
            data["toolHashes"] = hashes
        data["entries"] = [rows[p] for p in paths]
        raw = json.dumps(data, ensure_ascii=False).encode()
        manifest = work / "selection.json"
        manifest.write_bytes(raw)
        return ["--selection", manifest, "--selection-sha256", hashlib.sha256(raw).hexdigest()]

    target = work / "output"
    checkout = [*cmd, "checkout", key, target]
    invoke(*checkout, refusal=b"path collision")
    assert not target.exists()
    for pair in pairs:
        invoke(*checkout, *selection(pair), refusal=b"path collision")
        assert not target.exists() and not list(work.glob(".noema-*"))
    invoke(*checkout, *selection(pairs[-1][::-1]), refusal=b"path collision")

    def refuse_empty(directory, args, reason):
        # Reopen by path after refusal. Comparing two live Path objects
        # would miss replacement of the original by a new empty directory.
        before = directory.lstat()
        assert before.st_ino != 0, "directory identity unavailable"
        assert not os.listdir(directory)
        invoke(*cmd, "checkout", key, directory, *args, refusal=reason)
        after = directory.lstat()
        assert os.path.samestat(before, after) and before.st_mtime_ns == after.st_mtime_ns
        assert not os.listdir(directory) and not list(work.glob(".noema-*"))

    # Each HFS alias is dangerous on its own, without a second spelling.
    # Include a valid writer first and exercise the destination check too.
    vacant_output = work / "vacant-output"
    vacant_output.mkdir()
    for path in reserved:
        args = selection([good[0], path])
        invoke(*checkout, *args, refusal=b"unsafe checkout path")
        assert not target.exists() and not list(work.glob(".noema-*"))
        refuse_empty(vacant_output, args, b"unsafe checkout path")
    reserved_output = work / ".g\u200cit"
    args = selection(good[:2])
    invoke(*cmd, "checkout", key, reserved_output, *args, refusal=b"destination")
    assert not reserved_output.exists() and not list(work.glob(".noema-*"))
    reserved_output.mkdir()
    refuse_empty(reserved_output, args, b"destination")
    reserved_output.rmdir()

    # Worker digests are delimited by newlines in the tool identity. An
    # embedded delimiter must fail validation before comparing that identity.
    merged = "a" * 64 + "\n" + "b" * 64
    invoke(*checkout, *selection(good[:2], [inv["toolHashes"][0], merged]), refusal=b"invalid tool digest")
    assert not target.exists() and not list(work.glob(".noema-*"))

    if os.name == "posix":
        # Only the absent destination can be normalized in this selection.
        dest = work / "café"
        dest.mkdir()
        preserved = dest.name in os.listdir(work)
        dest.rmdir()
        args = [*cmd, "checkout", key, dest, *selection(good[:2])]
        if preserved:
            invoke(*args)
            assert dest.name in os.listdir(work)
        else:
            invoke(*args, refusal=b"destination basename")
            assert not dest.exists() and not list(work.glob(".noema-*"))

    vacant = work / "Vacant"
    vacant.mkdir()
    alias = work / "vacant"
    if alias.exists():
        invoke(*cmd, "checkout", key, alias, *selection(good[:2]), refusal=b"destination")
        assert not list(vacant.iterdir()) and "Vacant" in os.listdir(work)

    # Exercise an intermediate ancestor with an exactly spelled child.
    # Read the real spelling back even on Unicode-normalizing mounts.
    parents = work / "parents"
    parents.mkdir()
    (parents / "Long café parent").mkdir()
    parent, = parents.iterdir()
    nested = parent / "Child"
    nested.mkdir()
    empty = nested / "vacant"
    empty.mkdir()
    aliases = {parent.name.lower(), unicodedata.normalize("NFC", parent.name),
               unicodedata.normalize("NFD", parent.name)}
    if os.name == "nt":
        aliases.add(short_name(parent))
    for spelling in sorted(aliases - {parent.name}):
        other = parents / spelling
        if other.exists():
            assert other.samefile(parent)
            for leaf in ("new", "vacant"):
                invoke(*cmd, "checkout", key, other / "Child" / leaf, *selection(good[:2]),
                       refusal=b"destination")
                assert os.listdir(nested) == ["vacant"] and not os.listdir(empty)
    # An exact native path through the same ancestors must still work.
    invoke(*cmd, "checkout", key, empty, *selection(good[:2]))
    assert {p.relative_to(empty).as_posix(): p.read_bytes() for p in empty.rglob("*") if p.is_file()} == {
        p: sources[p] for p in good[:2]}

    # A filesystem which rewrites names must cause a refusal. On a host
    # which stores them exactly, verify every spelling via enumeration.
    for p in good:
        file = vacant / p
        file.parent.mkdir(parents=True, exist_ok=True)
        file.write_bytes(sources[p])

    def observed(base):
        return {p.relative_to(base).as_posix(): None if p.is_dir() else p.read_bytes()
                for p in base.rglob("*")}

    expected = {p: sources[p] for p in good}
    expected.update({"a": None, "b": None, "a/😀": None})
    if observed(vacant) == expected:
        invoke(*checkout, *selection(good))
        assert observed(target) == expected
    else:
        invoke(*checkout, *selection(good), refusal=b"staged directory entries")
        assert not target.exists()
    assert not list(work.glob(".noema-*"))


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        check(Path(tmp).resolve())
    print("PASS: checkout collision keys, destination identity and exact stored names")
