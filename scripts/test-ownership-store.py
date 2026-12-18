"""Canonical revision-3 delta controls. No external tools or retained stores."""
from contextlib import closing
from pathlib import Path
import shutil
import sqlite3
import tempfile
import unittest

from inventory_audit import encode
from inventory_store import apply, digest, nat, snapshot_hash, snapshot_view, string
from ownership_delta import (AUTHOR, GEN, IMAGE, MESSAGE, PATH, _types, additions, history,
                             selected_providers, verify_delta)


def fixture(folder):
    """Hand-encode one direct input with singleton image and path sequences."""
    before, after = folder / "base.db", folder / "copy.db"
    old = b"\0\0\0"
    ids = {key: digest(old) for key in ("base", "neighbor", "tail")}
    base = snapshot_hash(sorted(ids.items()))
    h = digest(b"pin")
    header = [h, h, base, "c" * 40, "root", h, h]
    image = [h, "artifact:bin", h]
    path = [2, "artifact:o", h, -1, "artifact:o", h, 3, "a", "source:id", h]
    value = header + [[(IMAGE, 0, image + [[(PATH, 0, path)]])]]
    sigs = [(GEN, 0, 8), ("source.model.Sequence", 1, 1), (IMAGE, 0, 4), (PATH, 0, 10)]
    raw = b"\x0e\x07" + string(GEN) + b"\0\x01\x04"
    raw += b"".join(string(name) + nat(tag) + nat(n) for name, tag, n in sigs)
    def texts(xs):
        return b"".join(b"\x03" + string(x) for x in xs)

    raw += b"\x0e" + texts(header) + b"\x0f\x10" + texts(image) + b"\x0f\x11"
    raw += b"\0\x04" + texts(path[1:3]) + b"\0\x01" + texts(path[4:6]) + b"\0\x06" + texts(path[7:])
    with closing(sqlite3.connect(before)) as db:
        db.executescript("""
        CREATE TABLE objects(content_id PRIMARY KEY,kind,bytes);
        CREATE TABLE revisions(id PRIMARY KEY,parents,snapshot_id,meta);
        CREATE TABLE revision_edits(rev,seq,op,n,obj_id,content_id);
        CREATE TABLE meta(key PRIMARY KEY,value);
        CREATE TABLE branches(name,rev,pos);
        INSERT INTO meta VALUES ('schema_version','3'),('clock','3'),('next_proposal','0');
        INSERT INTO branches VALUES ('main',2,0);
        """)
        for name in ("proposals", "deployments", "provenance", "traces", "verification_results", "artifacts"):
            db.execute("CREATE TABLE " + name + "(body)")
        db.execute("INSERT INTO objects VALUES (?,?,?)", (digest(old), "type", old.hex()))
        db.executemany("INSERT INTO revisions VALUES (?,?,?,'')",
                       [(0, "00", snapshot_hash([])), (1, "0100", base), (2, "0101", base)])
        db.executemany("INSERT INTO revision_edits VALUES (1,?,'i',0,?,?)",
                       [(i, k, cid) for i, (k, cid) in enumerate(sorted(ids.items()))])
        db.execute("INSERT INTO revision_edits VALUES (2,0,'k',3,NULL,NULL)")
        db.commit()
    with snapshot_view(before, 2, base, base, copy_to=after) as (_, _, sql):
        history_pin = digest(encode(history(sql, 2)))
    extra = additions(value)
    sid = snapshot_hash(sorted((ids | extra).items()))
    with closing(sqlite3.connect(after)) as db:
        db.execute("UPDATE branches SET rev=3")
        db.execute("UPDATE meta SET value='4' WHERE key='clock'")
        meta = (string(AUTHOR) + string(MESSAGE) + b"\x03\x03\x00").hex()
        db.execute("INSERT INTO revisions VALUES (3,'0102',?,?)", (sid, meta))
        db.execute("INSERT INTO revision_edits VALUES (3,0,'k',2,NULL,NULL)")
        for i, (k, cid) in enumerate(sorted(extra.items()), 1):
            b = _types().get(k, raw)
            db.execute("INSERT INTO objects VALUES (?,?,?)", (digest(b), "type" if b[0] == 0 else "value", b.hex()))
            db.execute("INSERT INTO revision_edits VALUES (3,?,'i',0,?,?)", (i, k, cid))
        db.execute("INSERT INTO revision_edits VALUES (3,5,'k',1,NULL,NULL)")
        db.commit()
    return before, after, ids, value, sid, history_pin


class OwnershipStore(unittest.TestCase):
    def test_no_selected_providers(self):
        for image in ({}, {"selection": {}}, {"selection": {"providers": {"unused.o": []}}}):
            with self.assertRaisesRegex(ValueError, "missing selected-provider observation for image"):
                selected_providers("image", image)

    def test_delta(self):
        with tempfile.TemporaryDirectory() as tmp:
            base, copy, ids, value, sid, pin = fixture(Path(tmp))
            self.assertEqual(verify_delta(base, copy, ids, value, pin), sid)
            with self.assertRaises(ValueError):
                verify_delta(base, base, ids, value, pin)
            for statement in (
                "UPDATE revisions SET meta='00' WHERE id=2",
                "UPDATE revisions SET parents='0101' WHERE id=3",
                "UPDATE revisions SET meta='00' WHERE id=3",
                "UPDATE objects SET bytes='00' WHERE kind='value'",
                "DELETE FROM revision_edits WHERE rev=3 AND seq=2",
                "INSERT INTO verification_results VALUES ('unverified')",
                "INSERT INTO objects VALUES ('stale','type','00')",
                "UPDATE revision_edits SET op='d' WHERE rev=3 AND seq=0",
            ):
                with self.subTest(statement=statement):
                    target = Path(tmp) / "changed.db"
                    shutil.copyfile(copy, target)
                    with closing(sqlite3.connect(target)) as db:
                        db.execute(statement)
                        db.commit()
                    with self.assertRaises(ValueError):
                        verify_delta(base, target, ids, value, pin)
            # The databases still agree and every snapshot hash still matches.
            for path in (base, copy):
                with closing(sqlite3.connect(path)) as db:
                    db.execute("UPDATE revisions SET meta='00' WHERE id=2")
                    db.commit()
            with self.assertRaisesRegex(ValueError, "changed parent or schema"):
                verify_delta(base, copy, ids, value, pin)

    def test_equivalent_edits_are_not_the_recorded_delta(self):
        with tempfile.TemporaryDirectory() as tmp:
            base, copy, ids, value, sid, pin = fixture(Path(tmp))
            for name, replacement in (
                ("split keep", [("k", 1, None, None), ("k", 1, None, None)]),
                ("reinsert", [("d", 1, None, None), ("i", 0, "base", ids["base"]), ("k", 1, None, None)]),
            ):
                with self.subTest(name=name):
                    target = Path(tmp) / "equivalent.db"
                    shutil.copyfile(copy, target)
                    with closing(sqlite3.connect(target)) as db:
                        db.execute("DELETE FROM revision_edits WHERE rev=3 AND seq=0")
                        db.execute("UPDATE revision_edits SET seq=seq+? WHERE rev=3", (len(replacement) - 1,))
                        db.executemany("INSERT INTO revision_edits VALUES (3,?,?,?,?,?)",
                                       [(i, *row) for i, row in enumerate(replacement)])
                        db.commit()
                        edits = db.execute("SELECT seq,op,n,obj_id,content_id FROM revision_edits "
                                           "WHERE rev=3 ORDER BY seq")
                        self.assertEqual(snapshot_hash(apply(sorted(ids.items()), edits)), sid)
                    with self.assertRaisesRegex(ValueError, "not the exact additive revision"):
                        verify_delta(base, target, ids, value, pin)

    def test_parent_bytes_changed_after_backup(self):
        with tempfile.TemporaryDirectory() as tmp:
            base, copy, ids, value, _, pin = fixture(Path(tmp))
            with closing(sqlite3.connect(base)) as db:
                db.execute("UPDATE objects SET bytes='00'")
                db.commit()
            with self.assertRaisesRegex(ValueError, "changed parent object"):
                verify_delta(base, copy, ids, value, pin)


if __name__ == "__main__":
    unittest.main()
