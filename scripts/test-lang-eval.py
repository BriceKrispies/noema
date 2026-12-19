"""Exercise noema-lang eval against files and a temporary SQLite store (WG-7273)."""
import os
from pathlib import Path
import sqlite3
import subprocess
import tempfile
import unittest


BIN = Path(os.getenv("NOEMA_BIN_DIR", Path(__file__).resolve().parents[1] / ".lake/build/bin"))
LANG = BIN / ("noema-lang.exe" if os.name == "nt" else "noema-lang")

# Both invalid functions ignore their argument and would otherwise return true.
ROOTS = """module probe.
def $ok :: arrow(unit, [], bool).
$ok(X) := lit(bool(true)).
def $wrong :: arrow(int, [], bool).
$wrong(X) := lit(bool(true)).
object(probe.generic, defn(defDecl(1, arrow(unit, [], bool),
    fn(unit, [], bool, lit(bool(true)))))).
object(probe.open, defn(defDecl(0, arrow(unit, [], array(tvar(0))),
    fn(unit, [], array(tvar(0)), prim(arrEmpty(tvar(0)), []))))).
object(probe.ask, effect(effDecl(unit, bool))).
object(probe.wait, defn(defDecl(0, arrow(unit, [probe.ask], bool),
    fn(unit, [probe.ask], bool, perform(probe.ask, var(0)))))).
"""


class LangEval(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = Path(tmp.name)
        self.source = self.folder / "input.noema"
        self.source.write_text(ROOTS, encoding="utf8")
        self.db = self.folder / "store.db"

    def cli(self, command, *args, rc=0):
        result = subprocess.run([LANG, command, "--in", self.source, *args],
                                capture_output=True, encoding="utf8", timeout=90)
        self.assertEqual(result.returncode, rc, result.stdout + result.stderr)
        return result.stdout.splitlines()

    def test_success_and_fuel(self):
        self.assertEqual(self.cli("eval", "--root", "probe.ok"), ["probe.ok = Noema.Lit.bool true"])
        self.assertEqual(self.cli("eval", "--root", "probe.ok", "--fuel", "0", rc=1),
                         ["probe.ok EXHAUSTED after 0 steps"])

    def test_missing_root_does_not_stop_later_roots(self):
        self.assertEqual(self.cli("eval", "--root", "probe.absent", "--root", "probe.ok", rc=1),
                         ["probe.absent MISSING: no such definition", "probe.ok = Noema.Lit.bool true"])

    def test_invalid_signatures(self):
        for root in ("probe.wrong", "probe.generic", "probe.open"):
            with self.subTest(root=root):
                line, = self.cli("eval", "--root", root, rc=1)
                self.assertTrue(line.startswith(root + " INVALID:"), line)

    def test_failure_does_not_add_an_output_record(self):
        self.source.write_text(r'''module probe.
def $failed :: arrow(unit, [], bool).
$failed(X) := fail(bool, "line one\nline two").
''', encoding="utf8")
        line, = self.cli("eval", "--root", "probe.failed", rc=1)
        self.assertTrue(line.startswith("probe.failed FAILED"), line)
        self.assertIn(r"line one\nline two", line)

    def test_effect_stops_at_request(self):
        line, = self.cli("eval", "--root", "probe.wait", rc=1)
        self.assertRegex(line, r"^probe\.wait REQUESTED effect probe\.ask after [1-9][0-9]* steps$")

    def test_check_reachable_bodies_before_evaluation(self):
        self.source.write_text(ROOTS + """object(probe.bad, defn(defDecl(0, arrow(unit, [], bool),
    fn(int, [], bool, lit(bool(true)))))).
def $alias :: arrow(unit, [], bool).
$alias(X) := app(ref(probe.bad), X).
""", encoding="utf8")
        lines = self.cli("eval", "--root", "probe.bad", "--root", "probe.alias",
                         "--root", "probe.ok", rc=1)
        self.assertEqual(lines, ["probe.bad INVALID: ill-typed definition or dependency",
                                 "probe.alias INVALID: ill-typed definition or dependency",
                                 "probe.ok = Noema.Lit.bool true"])

    def test_missing_store_is_not_created(self):
        self.cli("eval", "--db", self.db, "--root", "probe.ok", rc=1)
        self.assertEqual(list(self.folder.glob("store.db*")), [])

    def test_store_overlay_is_read_only(self):
        self.source.write_text("""module saved.
def $value :: arrow(unit, [], bool).
$value(X) := lit(bool(false)).
""", encoding="utf8")
        self.cli("commit", "--db", self.db, "--author", "eval-test")
        self.source.write_text("""module probe.
def $from_store :: arrow(unit, [], bool).
$from_store(X) := app(ref(saved.value), X).
""", encoding="utf8")

        def snapshot():
            return {p.name: p.read_bytes() for p in self.folder.glob("store.db*")}

        before = snapshot()
        # A second writer cannot start BEGIN IMMEDIATE. A reader can still load the committed head.
        writer = sqlite3.connect(self.db.as_uri() + "?mode=rw", uri=True)
        try:
            writer.execute("BEGIN IMMEDIATE")
            self.assertEqual(self.cli("eval", "--db", self.db, "--root", "probe.from_store"),
                             ["probe.from_store = Noema.Lit.bool false"])
        finally:
            writer.close()
        self.assertEqual(snapshot(), before)
        # In WAL mode SQLite manages sidecars even for a reader. Compare the
        # committed image while a second connection has an uncommitted change.
        writer = sqlite3.connect(self.db)
        try:
            self.assertEqual(writer.execute("PRAGMA journal_mode=WAL").fetchone(), ("wal",))
            writer.execute("BEGIN IMMEDIATE")
            writer.execute("CREATE TABLE uncommitted_test (n INTEGER)")
            version = writer.execute("PRAGMA data_version").fetchone()
            self.assertEqual(self.cli("eval", "--db", self.db, "--root", "probe.from_store"),
                             ["probe.from_store = Noema.Lit.bool false"])
            self.assertEqual(writer.execute("PRAGMA data_version").fetchone(), version)
        finally:
            writer.rollback()
            writer.close()


if __name__ == "__main__":
    unittest.main()
