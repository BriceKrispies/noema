"""Coordinator controls for checkout publication and pinned projections (WG-7196).

Run python -B scripts/check-checkout.py after building noemacli. All Git
objects, stores and output directories live in a fresh temporary directory.
"""
import hashlib
import json
import os
from pathlib import Path
import stat
import subprocess
import tempfile


EXE = Path(".lake/build/bin", "noema.exe" if os.name == "nt" else "noema").resolve()


def run(*args, rc=0, data=None):
    result = subprocess.run(args, capture_output=True, input=data)
    if result.returncode != rc:
        raise RuntimeError((args[:6], result.returncode, result.stdout[:500], result.stderr[-500:]))
    return result.stdout


def digest(raw):
    return hashlib.sha256(raw).hexdigest()


def assert_tree(dest, expected, executable=()):
    found = {}
    dirs = set()
    for target in dest.rglob("*"):
        rel = target.relative_to(dest).as_posix()
        info = target.lstat()
        assert not target.is_symlink() and not (getattr(info, "st_file_attributes", 0) & 1024)
        if stat.S_ISDIR(info.st_mode):
            dirs.add(rel)
            continue
        assert stat.S_ISREG(info.st_mode) and info.st_nlink == 1
        if os.name != "nt":
            assert stat.S_IMODE(info.st_mode) == (0o755 if rel in executable else 0o644)
        found[rel] = digest(target.read_bytes())
    assert found == {name: digest(data) for name, data in expected.items()}, found
    assert dirs == {p.as_posix() for name in expected for p in Path(name).parents if p != Path(".")}


def check_windows_rollback(tmp):
    driver = tmp / "checkout-driver.exe"
    source = Path(__file__).resolve().parents[1] / "NoemaTests/c/checkout_driver.c"
    run("gcc", "-O2", "-Wall", "-Wextra", "-Werror", source, "-o", driver)
    for case in ("denied", "competing", "occupied", "late", "retirement"):
        work = tmp / case
        work.mkdir()
        dest, stage, saved = (work / name for name in ("dest", "stage", "stage.previous"))
        dest.mkdir()
        stage.mkdir()
        (stage / "new.txt").write_bytes(b"complete")
        old, ready = dest.lstat(), stage.lstat()
        assert old.st_ino and ready.st_ino
        if case == "occupied":
            saved.mkdir()
            occupied = saved.lstat()
        subprocess.run([driver, case], cwd=work, check=True)
        # Inspect both identities before the outer publisher would clean up
        # a refused stage. A new empty placeholder is not a restoration.
        original = saved if case in ("competing", "retirement") else dest
        published = dest if case == "retirement" else stage
        assert os.path.samestat(old, original.lstat())
        if case == "late":
            assert os.listdir(original) == ["late"] and not os.listdir(original / "late")
        else:
            assert not os.listdir(original)
        assert os.path.samestat(ready, published.lstat())
        assert_tree(published, {"new.txt": b"complete"})
        if case == "occupied":
            assert os.path.samestat(occupied, saved.lstat()) and not os.listdir(saved)
        if case == "competing":
            assert not os.path.samestat(old, dest.lstat()) and not os.listdir(dest)
        names = {"dest", published.name, original.name}
        if case == "occupied":
            names.add(saved.name)
        assert set(os.listdir(work)) == names


def check(tmp):
    if os.name == "nt":
        check_windows_rollback(tmp)
    root = tmp / "source"
    root.mkdir()
    git = ["git", "-C", root, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
           "-c", "commit.gpgsign=false", "-c", "core.ignorecase=false", "-c", "core.protectNTFS=false"]
    run(*git, "init", "-q")
    cmd = [EXE, "--db", tmp / "checkout.db"]
    bad = tmp / "rejected"
    # Use a Git tree, including names/modes the host cannot create on disk.
    def tree(items):
        records = []
        for name, value in items.items():
            if isinstance(value, dict):
                mode, kind, oid = "040000", "tree", tree(value)
            else:
                mode, raw = value
                kind = "blob"
                oid = run(*git, "hash-object", "-w", "--stdin", data=raw).decode().strip()
            records.append(f"{mode} {kind} {oid}\t{name}\0".encode())
        return run(*git, "mktree", "-z", data=b"".join(records)).decode().strip()

    def ingest(items):
        oid = run(*git, "commit-tree", tree(items), "-m", "Checkout fixture").decode().strip()
        run(*git, "update-ref", "HEAD", oid)
        return json.loads(run(*cmd, "ingest", root))["tree"]

    def reject(key, *flags, dest=bad, rc=1):
        old = set(tmp.glob(".noema-*"))
        run(*cmd, "checkout", key, dest, *flags, rc=rc)
        assert old == set(tmp.glob(".noema-*"))
        assert not bad.exists()

    x = ("100644", b"first\r\n")
    y = ("100644", "second\nπ".encode())
    regular = {"a.txt": x, "src": {"b.txt": y}}
    expected = {"a.txt": x[1], "src/b.txt": y[1]}
    key = ingest(regular)
    empty = tmp / "whole"
    empty.mkdir()
    checkout = json.loads(run(*cmd, "checkout", key, empty, "--writers-only"))
    assert checkout["modesCertified"] == (os.name != "nt")
    assert_tree(empty, expected)
    assert not any(tmp.glob(".noema-*"))
    reject(key, dest=empty)
    assert_tree(empty, expected)
    sub = json.loads(run(*cmd, "ingest", root, "--path", "src"))["tree"]
    run(*cmd, "checkout", sub, tmp / "sub")
    assert_tree(tmp / "sub", {"b.txt": y[1]})
    # An exact parent key must not become ambiguous with its subtree.
    run(*cmd, "checkout", key, tmp / "again")
    assert_tree(tmp / "again", expected)
    reject(key, "--writers-only", "--writers-only", rc=2)
    reject(key, "--root", root, "--root", root, rc=2)
    params = json.dumps(dict(commit=key, dir=str(bad)))[:-1] + ',"writersOnly":false,"writersOnly":true}'
    reply = json.loads(run(*cmd, "call", "checkout.print", params))
    assert "duplicate" in reply["error"]["message"] and not bad.exists()

    # Use raw stdio envelopes. A JSON dictionary would discard duplicate keys.
    request = dict(jsonrpc="2.0", id=1, method="checkout.print", params=dict(commit=key, dir=str(bad)))
    prefix = json.dumps(request)[:-1]
    duplicates = ['"params":{}', r'"p\u0061rams":{}', '"method":"noema.describe"', '"id":2',
                  '"jsonrpc":"2.0"', '"extra":0,"extra":1']
    lines = [prefix + "," + field + "}" for field in duplicates]
    # The next valid request must still publish the intended tree.
    via_rpc = tmp / "via-rpc"
    lines.append(json.dumps(dict(request, id=3, params=dict(commit=key, dir=str(via_rpc)))))
    replies = run(*cmd, "rpc", data=("\n".join(lines) + "\n").encode()).splitlines()
    assert len(replies) == len(lines)
    for raw in replies[:-1]:
        response = json.loads(raw)
        assert response["id"] is None and response["error"]["code"] == -32600
        assert "duplicate" in response["error"]["message"]
    success = json.loads(replies[-1])
    assert success["id"] == 3 and success["result"]["tree"] == key and not bad.exists()
    assert_tree(via_rpc, expected)

    outside = tmp / "outside"
    outside.mkdir()
    link = tmp / "redirect"
    if os.name == "nt":
        # Directory junctions need no symlink privilege.
        run("cmd.exe", "/d", "/c", "mklink", "/J", link, outside)
        reject(key, "--certify-modes")
    else:
        link.symlink_to(outside, target_is_directory=True)
    try:
        reject(key, dest=link)
        reject(key, dest=link / "escape")
        assert list(outside.iterdir()) == []
    finally:
        link.rmdir() if os.name == "nt" else link.unlink()

    executable = ingest({"a.txt": x, "src": {"b.txt": ("100755", y[1])}})
    if os.name == "nt":
        reject(executable)
    else:
        run(*cmd, "checkout", executable, tmp / "modes", "--certify-modes")
        assert_tree(tmp / "modes", expected, {"src/b.txt"})

    for extra in [{"A.TXT": y}, {"A.txt": {"child.txt": y}},
                  {"SRC": {"other.txt": x}}, {"Straße": {"a.txt": x}, "STRASSE": {"b.txt": y}},
                  {"NuL.txt": x}, {"COM¹.txt": x}, {"bad.": {"a.txt": x}},
                  {"z.txt": ("120000", b"../outside")}, {"z" * 260 + ".txt": x}]:
        reject(ingest({**regular, **extra}))

    key = ingest({**regular, "z.bin": ("100644", b"\xff\x00")})
    reject(key)
    inventory = json.loads(run(*cmd, "ingest", root, "--verify", "--inventory"))
    selected = {k: inventory[k] for k in ("snapshot", "root", "rootContent", "toolHashes")}
    entries = []
    for row in inventory["entries"]:
        if row["path"] not in expected:
            assert row["path"] == "z.bin" and not row["exactWrite"]
            continue
        entry = {k: row[k] for k in ("path", "mode", "gitBlob", "sha256", "writer")}
        entry["step"] = next((s["id"] for s in row["steps"] if s["plugin"] == row["writer"]), None)
        entries.append(entry)
    selected["entries"] = entries
    manifest = tmp / "selection.json"

    def flags(value, pin=None):
        raw = json.dumps(value, ensure_ascii=False).encode()
        manifest.write_bytes(raw)
        return ["--selection", manifest, "--selection-sha256", pin or digest(raw)]

    args = flags(selected)
    receipt = json.loads(run(*cmd, "checkout", key, tmp / "subset", *args))
    assert receipt["sourceTree"] == key and "tree" not in receipt and receipt["selectionSha256"] == args[-1]
    assert_tree(tmp / "subset", expected)
    reject(key, *flags(dict(selected, entries=entries[:1]), args[-1]))
    reject(key, *flags(dict(selected, snapshot="0" * 64)))
    reject(key, *flags(dict(selected, entries=entries + entries)))
    reject(key, *flags(dict(selected, entries=[entries[0], dict(entries[1], step=entries[0]["step"])])))
    reject(key, *flags(dict(selected, entries=[entries[0], dict(entries[1], mode="100755")])))

    # Last writer fails after the first one ran. An existing empty target stays empty.
    vacant = tmp / "vacant"
    vacant.mkdir()
    late = dict(selected, entries=[entries[0], dict(entries[1], sha256="0" * 64)])
    reject(key, *flags(late), dest=vacant)
    assert vacant.is_dir() and not list(vacant.iterdir())


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as work:
        check(Path(work).resolve())
    print("PASS: checkout identity, publication, selection and refusal controls")
