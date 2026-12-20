"""WG-7179 source recovery controls using only hand-encoded objects and private SQLite files."""
from contextlib import closing
import hashlib
import os
from pathlib import Path
import sqlite3
import tempfile
from types import SimpleNamespace
import unittest

from inventory_store import digest, encode, nat, snapshot_hash, snapshot_view, string
from successor_tree import emit, insert, read_tree, safe


REPO = "fixture"
TREE = "c" * 40
BINARY = bytes(range(256)) + b"\xff\x01\x80\x00\r\n"
FILES = [("lib/empty", "100644", b""), ("lib/café.bin", "100755", BINARY)]


def corpus(rows):
    """Encode each UInt8 separately, independently of the driver's bulk codec."""
    objects, entries, manifest = {}, [], []
    for path, mode, data in rows:
        blob = hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()
        key = f"source:{REPO}:{mode}:{blob}:{path}"
        header = b"".join(map(string, (REPO, path, mode, blob, digest(data))))
        objects[key] = b"\x0f" + header + nat(len(data)) + b"".join(map(nat, data))
        entries.append((path, key, "bytes", "source snapshot"))
        manifest.append([path, mode, blob, digest(data)])
    raw = b"\x10" + string(REPO) + string(TREE) + nat(len(entries))
    raw += b"".join(string(field) for row in entries for field in row)
    census = f"census:{REPO}:{digest(raw)}"
    objects[census] = raw
    return objects, census, digest(encode(sorted(manifest)))


def fixture(folder, child=True):
    objects, census, manifest = corpus(FILES)
    head = 3 if child else 2
    path = folder / "store.db"
    foundation = {"base": b"\0\0\0"}
    parent = {**foundation, **{k: v for k, v in objects.items() if k != census}}
    snapshots = [{}, foundation, parent, {**foundation, **objects}]
    if not child:
        del snapshots[2]
    pins = []
    with closing(sqlite3.connect(path)) as db:
        db.executescript("""
            CREATE TABLE meta(key PRIMARY KEY,value);
            INSERT INTO meta VALUES('schema_version','3');
            CREATE TABLE branches(name,rev,pos);
            CREATE TABLE revisions(id PRIMARY KEY,parents,snapshot_id,meta);
            CREATE TABLE revision_edits(rev,seq,op,n,obj_id,content_id);
            CREATE TABLE objects(content_id PRIMARY KEY,kind,bytes);
        """)
        db.execute("INSERT INTO branches VALUES('main',?,0)", (head,))
        kinds = {0: "type", 15: "source", 16: "census"}
        for raw in snapshots[-1].values():
            db.execute("INSERT INTO objects VALUES(?,?,?)", (digest(raw), kinds[raw[0]], raw.hex()))
        for rev, snapshot in enumerate(snapshots):
            pairs = sorted((k, digest(v)) for k, v in snapshot.items())
            pins.append(snapshot_hash(pairs))
            previous = "00" if rev == 0 else "01" + nat(rev - 1).hex()
            db.execute("INSERT INTO revisions VALUES(?,?,?,'')", (rev, previous, pins[-1]))
            if rev > 1:
                db.execute("INSERT INTO revision_edits VALUES(?,0,'d',?,NULL,NULL)",
                           (rev, len(snapshots[rev - 1])))
            db.executemany("INSERT INTO revision_edits VALUES(?,?,'i',0,?,?)",
                           [(rev, i, k, cid) for i, (k, cid) in enumerate(pairs, int(rev > 1))])
        db.commit()
    args = SimpleNamespace(db=path, receipt=folder / "receipt", out=folder / "tree")
    receipt = dict(repo=REPO, tree=TREE, census=census, revision=head, foundation=pins[1],
                   snapshot=pins[-1], parent=pins[2] if child else None, files=len(FILES),
                   manifest=manifest, base="a" * 40, commit="b" * 40, root="root",
                   changed=["lib/café.bin"], inserted=[])
    return args, receipt


def pin(args, receipt):
    raw = encode(receipt) + b"\n"
    args.receipt.write_bytes(raw)
    args.sha256 = digest(raw)


class Recovery(unittest.TestCase):
    def test_binary_tree(self):
        with tempfile.TemporaryDirectory() as folder:
            args, receipt = fixture(Path(folder))
            pin(args, receipt)
            self.assertEqual(emit(args)["manifest"], receipt["manifest"])
            for path, mode, data in FILES:
                dest = args.out / path
                self.assertEqual(dest.read_bytes(), data)
                if os.name != "nt":
                    self.assertEqual(dest.stat().st_mode & 0o777, int(mode, 8) & 0o777)
            with self.assertRaises(FileExistsError):
                emit(args)

    def test_receipt_and_snapshot_pins(self):
        with tempfile.TemporaryDirectory() as folder:
            args, receipt = fixture(Path(folder))
            pin(args, receipt)
            args.receipt.write_bytes(args.receipt.read_bytes() + b" ")
            with self.assertRaisesRegex(ValueError, "receipt digest"):
                emit(args)
            for key in ("foundation", "snapshot", "parent", "manifest"):
                with self.subTest(key=key):
                    pin(args, receipt | {key: "0" * 64})
                    with self.assertRaises(ValueError):
                        emit(args)
                    self.assertFalse(args.out.exists())
            pin(args, receipt)
            with closing(sqlite3.connect(args.db)) as db:
                db.execute("UPDATE objects SET bytes='0f00' WHERE kind='source'")
                db.commit()
            with self.assertRaisesRegex(ValueError, "content hash"):
                emit(args)
            self.assertFalse(args.out.exists())

    def test_parentless_ingest_cannot_stand_in_for_child(self):
        with tempfile.TemporaryDirectory() as folder:
            args, receipt = fixture(Path(folder), child=False)
            pin(args, receipt)
            with self.assertRaises(ValueError):
                emit(args)
            self.assertFalse(args.out.exists())

    def test_ordinary_reader_still_requires_a_fresh_ingest(self):
        with tempfile.TemporaryDirectory() as folder:
            args, receipt = fixture(Path(folder))
            with self.assertRaises(ValueError):
                with snapshot_view(args.db, 3, receipt["snapshot"], receipt["foundation"]):
                    self.fail("child opened without a parent pin")

    def test_source_authentication(self):
        objects, census, _ = corpus([("x", "100644", b"\x80")])
        key, = set(objects) - {census}
        # Dropping the final LEB128 byte decodes to the same payload under
        # a permissive bulk decoder. The canonical source must still differ.
        for tail in (b"\x80", b"\x81\x01", b"\x80\x01\0"):
            with self.subTest(tail=tail), self.assertRaises(ValueError):
                forged = objects | {key: objects[key][:-2] + tail}
                read_tree(forged.__getitem__, REPO, TREE, census)
        objects, census, _ = corpus([("link", "120000", b"target")])
        with self.assertRaises(ValueError):
            read_tree(objects.__getitem__, REPO, TREE, census)

    def test_paths(self):
        for path in ("../x", "/x", "x/./y", "a//b", ".GiT/config", "a\\b", "c:x",
                     "nul.txt", "aux", "a/b. ", "x/\x00y"):
            with self.subTest(path=path), self.assertRaises(ValueError):
                safe(path)
        for paths in (("a", "a"), ("lib/X", "lib/x"), ("dir", "DIR/x"),
                      ("dir/y", "DIR"), ("Dir/x", "dir/y")):
            objects, census, _ = corpus([(path, "100644", b"x") for path in paths])
            with self.subTest(paths=paths), self.assertRaises(ValueError):
                read_tree(objects.__getitem__, REPO, TREE, census)

    def test_single_insertion(self):
        for proposal in (b"xabc", b"ab\x00\xffc", b"abcx", b"abbc"):
            self.assertEqual(insert(b"abc", proposal), proposal)
        for proposal in (b"abc", b"ac", b"axc", b"axxc", b"axbyc"):
            with self.subTest(proposal=proposal), self.assertRaises(ValueError):
                insert(b"abc", proposal)


if __name__ == "__main__":
    unittest.main()
