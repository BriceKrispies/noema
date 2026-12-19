"""Regression checks for declaration ownership, candidate readback and successor matching."""
from copy import deepcopy
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase, main
from unittest.mock import patch

import lean_author as author


class AuthorTests(TestCase):
    def setUp(self):
        self.cmd = "def x := 1"
        self.src = ("-- π\n" + self.cmd + "\nend A\n").encode()
        start = self.src.index(b"def")
        self.kind = "Lean.Parser.Command.declaration"
        self.span = dict(names=["x"], kind=self.kind, start=start, end=start + len(self.cmd),
                         sha256=author.digest(self.cmd.encode()))
        self.keep = dict(names=[], kind="Lean.Parser.Command.end", sha256=author.digest(b"end A"))
        self.edit = dict(name="x", old=self.span["sha256"],
                         new=[dict(name="y", command="def y := 2"), dict(name="x", command="def x := y")])
        self.receipt = dict(files={"A.lean": dict(content="model", source="bytes")},
                            origin="parent", snapshot="candidate", revision=3)
        self.successor = dict(files=deepcopy(self.receipt["files"]), snapshot="child", root="R", base="B")

    def test_expansion_uses_byte_offsets_and_preserves_neighbors(self):
        data, want = author.edit_commands(self.src, [self.span, self.keep], [self.edit])
        self.assertEqual(data.decode(), "-- π\ndef y := 2\n\ndef x := y\nend A\n")
        self.assertEqual([s[1] for s in want], [["y"], ["x"], []])
        self.assertEqual(want[-1][2], self.keep["sha256"])

    def test_removal(self):
        data, want = author.edit_commands(self.src, [self.span, self.keep], [dict(self.edit, new=[])])
        self.assertEqual(data.decode(), "-- π\n\nend A\n")
        self.assertEqual(len(want), 1)

    def test_stale_or_unowned_declaration(self):
        for spans, changes in [
                ([], [self.edit]), ([self.span] * 2, [self.edit]),
                ([dict(self.span, names=["x", "z"])], [self.edit]),
                ([dict(self.span, kind="example")], [self.edit]),
                ([self.span], [dict(self.edit, old="stale")]),
                ([self.span], [self.edit] * 2), ([self.span], [])]:
            with self.subTest(spans=spans, changes=changes), self.assertRaises(ValueError):
                author.edit_commands(self.src, spans, changes)

    def test_spill_into_another_command(self):
        data, want = author.edit_commands(self.src, [self.span], [self.edit])
        after = [dict(kind=k, names=n, sha256=h) for k, n, h in want]
        with patch.object(author, "commands", return_value=(data, after + [self.keep])):
            with self.assertRaisesRegex(ValueError, "unapproved"):
                author.check_commands("A.lean", "tree", data, want)

    def test_independent_pin(self):
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "plan"
            path.write_bytes(b"{}")
            self.assertEqual(author.pinned(path, author.digest(b"{}")), {})
            path.write_bytes(b"{ }")
            with self.assertRaisesRegex(ValueError, "changed"):
                author.pinned(path, author.digest(b"{}"))

    def test_changed_head_or_body_stops_before_printing(self):
        with TemporaryDirectory() as tmp:
            db, out = Path(tmp) / "db", Path(tmp) / "out"
            db.touch()
            bad = dict(rev=3, id="lean.author.candidate:A.lean", object=author.value(author.MODEL, "00"))
            for head in [dict(rev=4, snapshot="candidate"), dict(rev=3, snapshot="wrong"),
                         dict(rev=3, snapshot="candidate")]:
                with patch.object(author, "rpc", side_effect=[[head], [bad]]), self.assertRaises(ValueError):
                    author.print_candidate(None, db, out, self.receipt)
                self.assertFalse(out.exists())

    def test_successor_requires_both_identities_and_complete_selection(self):
        self.assertEqual(author.verify(self.receipt, self.successor)["files"], ["A.lean"])
        for changed in [dict(self.successor, files={}), dict(self.successor, snapshot="parent"),
                        dict(self.successor, files={"A.lean": dict(content="other", source="bytes")}),
                        dict(self.successor, files={"A.lean": dict(content="model", source="other")})]:
            with self.assertRaises(ValueError):
                author.verify(self.receipt, changed)


if __name__ == "__main__":
    main()
