"""Regression checks for declaration ownership, candidate readback and successor matching."""
from copy import deepcopy
from io import BytesIO
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory
from types import SimpleNamespace
from unittest import SkipTest, TestCase, main
from unittest.mock import patch

import lean_author as author


class CompilerTests(TestCase):
    @classmethod
    def setUpClass(cls):
        root = Path(__file__).resolve().parents[1]
        worker = root / ".lake/build/bin" / ("noema-lean-index.exe" if os.name == "nt" else "noema-lean-index")
        if not worker.is_file():
            raise SkipTest("build noema-lean-index for compiler tree checks")
        system = os.environ.get("LEAN_SYSROOT") or subprocess.check_output(
            ["lean", "--print-prefix"], cwd=root, text=True).strip()
        env = dict(os.environ, LEAN_SYSROOT=system,
                   PATH=str(Path(system) / "bin") + os.pathsep + os.environ["PATH"])
        cls.worker = subprocess.Popen([worker, "--lean-grammar-worker"], env=env,
                                      stdin=subprocess.PIPE, stdout=subprocess.PIPE)
        cls.addClassCleanup(cls.worker.communicate)

    def parse(self, src):
        return author.parse(self.worker, "A.lean", src)

    def test_mutual_requires_all_direct_members_in_order(self):
        src = b"mutual\n  def a := 0\n  def b := 1\nend\n"
        data, spans = author.commands(self.parse(src))
        block, = spans
        replacement = dict(group=["a", "b"], command=src.decode().strip().replace(":= 1", ":= 2"))
        plan = dict(group=["a", "b"], old=block["sha256"], new=[replacement])
        new, wanted = author.edit_commands(data, spans, [plan])
        author.check_commands("A.lean", self.parse(new), new, wanted)
        for bad in [dict(plan, group=["a"]), dict(plan, group=["b", "a"]), dict(plan, new=[]),
                    dict(plan, new=[dict(replacement, group=["a"])]),
                    dict(name="a", old=block["sha256"], new=[])]:
            with self.assertRaises(ValueError):
                author.edit_commands(data, spans, [bad])
        changed = new.replace(b"def b", b"def c")
        with self.assertRaisesRegex(ValueError, "unapproved"):
            author.check_commands("A.lean", self.parse(changed), changed, wanted)

    def test_ambiguous_results_and_blocked_members(self):
        for first in ["def a := 0", "def «a» := 0", "mutual\n  def a := 1\n  example := 0\nend",
                      "mutual\n  def a := 1\n  def a := 2\nend"]:
            for name in ("a", "other"):
                data, spans = author.commands(self.parse(f"{first}\ndef {name} := 2\n".encode()))
                change = dict(name=name, old=spans[-1]["sha256"],
                              new=[dict(name="a", command="def a := 3")])
                with self.subTest(first=first, name=name), self.assertRaisesRegex(ValueError, "ambiguous"):
                    author.edit_commands(data, spans, [change])

    def test_outer_declaration_names(self):
        src = b"""example := `(command| def quotedOnly := 0)
@[simp] def foo.{u,v} (x : Type u) := `(command| def nested := 0)
instance named : Inhabited Nat := default
instance : Inhabited Nat := default
mutual
  def left.{u} := `(command| def hidden := 0)
  def right := 2
end
mutual
  def alone := 1
  example := 2
end
mutual
  def dup := 1
  def dup := 2
end
def twice := 1
def twice := 2
"""
        data, spans = author.commands(self.parse(src))
        self.assertEqual(data, src)
        self.assertEqual([s["names"] for s in spans],
                         [[], ["foo"], ["named"], [], ["left", "right"], [], [], ["twice"], ["twice"]])
        for i, name in [(0, "quotedOnly"), (1, "nested"), (1, "u"), (4, "left"), (4, "hidden"),
                        (5, "alone"), (6, "dup"), (7, "twice")]:
            with self.subTest(name=name), self.assertRaises(ValueError):
                author.edit_commands(src, spans, [dict(name=name, old=spans[i]["sha256"], new=[])])

        change = dict(name="foo", old=spans[1]["sha256"])
        good = dict(name="foo", command="def foo.{u} (x : Type u) := x")
        new, wanted = author.edit_commands(src, spans, [dict(change, new=[good])])
        author.check_commands("A.lean", self.parse(new), new, wanted)
        bad = dict(name="quotedOnly", command="example := `(command| def quotedOnly := 0)")
        new, wanted = author.edit_commands(src, spans, [dict(change, new=[bad])])
        with self.assertRaisesRegex(ValueError, "unapproved"):
            author.check_commands("A.lean", self.parse(new), new, wanted)


class AuthorTests(TestCase):
    def test_module_path_components(self):
        self.assertEqual(author.module_parts("Lib.«V.X»"), ("Lib", "V.X"))
        self.assertEqual(author.module_parts("«Lib.V»"), ("Lib.V",))
        self.assertEqual(author.module_parts("Lib.V"), ("Lib", "V"))
        for name in ("#Lib.V", "?Lib.V", "Lib.V._inaccessible", "Lib.V._hyg", "Lib✝.V"):
            with self.assertRaisesRegex(ValueError, "ambiguous legacy"):
                author.import_parts(name, {})
        for path in ("../Lib.V.lean", "C:/Lib.V.lean", "/Lib.V.lean", "dir\\bad/Lib.V.lean"):
            with self.assertRaisesRegex(ValueError, "unsafe source path"):
                author.grammar_dependencies(dict(dependencies={"«Lib.V»": dict(path=path)}))
        self.assertEqual(author.module_parts("«if».«two words».«A.B»"), ("if", "two words", "A.B"))
        for name in ("A..B", "«A.B", "«A»B", "A.«»", "«A/B»"):
            with self.subTest(name=name), self.assertRaisesRegex(ValueError, "invalid grammar import"):
                author.module_parts(name)

    def test_worker_import_identity(self):
        name, path = "«Lib.V»", "src/Lib.V.lean"
        dependency = dict(path=path, source=author.digest(b"grammar"))
        row = dict(grammarModules={}, dependencies={name: dependency})
        parent = dict(files={"A.lean": row}, imports={path: "grammar"})

        def replay(*requests):
            tree = dict(tree=author.value(author.MODEL, "ab"))
            stream = b"".join(author.encode(r) + b"\n" for r in [*requests, tree])
            worker = SimpleNamespace(stdin=BytesIO(), stdout=BytesIO(stream))
            return author.parse_candidate(worker, "A.lean", b"", parent, set())

        legacy = {"import": name}
        current = dict(legacy, components=["Lib.V"])
        self.assertEqual(replay(legacy), "ab")
        self.assertEqual(replay(current), "ab")
        dependency["components"] = ["Lib.V"]
        with self.assertRaisesRegex(ValueError, "unexpected grammar import"):
            replay(current, dict(legacy, components=["Lib", "V"]))
        with self.assertRaisesRegex(ValueError, "changed grammar import components"):
            replay(dict(legacy, components=["src", "Lib.V"]))
        for parts in (None, "Lib.V", [], [None], [""], ["."], [".."], ["a/b"], ["a\\b"], ["a:b"], ["\0"]):
            with self.subTest(parts=parts), self.assertRaisesRegex(ValueError, "invalid grammar import components"):
                replay(dict(legacy, components=parts))
        dependency["path"] = "src/Lib/V.lean"
        with self.assertRaisesRegex(ValueError, "wrong grammar dependency path"):
            replay(current)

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
        self.receipt = dict(files={"A.lean": dict(content="model", source="bytes", grammarModules={})},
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
                        dict(self.successor, files={"A.lean": dict(content="other", source="bytes", grammarModules={})}),
                        dict(self.successor, files={"A.lean": dict(content="model", source="other", grammarModules={})})]:
            with self.assertRaises(ValueError):
                author.verify(self.receipt, changed)

    def test_legacy_records_cannot_claim_grammar_verification(self):
        legacy = deepcopy(self.receipt)
        del legacy["files"]["A.lean"]["grammarModules"]
        with self.assertRaisesRegex(ValueError, "missing grammar pins"):
            author.verify(legacy, self.successor)
        with self.assertRaisesRegex(ValueError, "missing grammar pins"):
            author.parse_candidate(None, "A.lean", b"", legacy, set())


if __name__ == "__main__":
    main()
