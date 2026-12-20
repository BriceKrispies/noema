"""Check the complete authoring path with a source-defined grammar.

Run after building the combined tree. All stores and Git inputs are temporary.
"""
from copy import deepcopy
import json
from pathlib import Path
import subprocess
import tempfile
from types import SimpleNamespace
import unittest

import lean_author as author


BIN = Path(".lake/build/bin").resolve()
EXE = BIN / "noema.exe"
WORKER = BIN / "noema-lean-index.exe"


class GrammarImports(unittest.TestCase):
    def test_imported_tactic(self):
        with tempfile.TemporaryDirectory() as tmp:
            work = Path(tmp)
            repo = work / "example"
            repo.mkdir()
            git = ["git", "-C", repo, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.invalid",
                   "-c", "core.autocrlf=false", "-c", "commit.gpgsign=false"]
            subprocess.run([*git, "init", "-q"], check=True)
            (repo / "Lib").mkdir()
            vocab = 'macro "finishHere" : tactic => `(tactic| trivial)\n'
            (repo / "Lib.V.lean").write_bytes(vocab.encode())
            other = 'macro "finishOther" : tactic => `(tactic| trivial)\n'
            (repo / "Lib/V.lean").write_bytes(other.encode())
            (repo / "#Lib").mkdir()
            dotted = vocab.replace("finishHere", "finishDotted")
            split = vocab.replace("finishHere", "finishSplit")
            (repo / "#Lib.V.lean").write_bytes(dotted.encode())
            (repo / "#Lib/V.lean").write_bytes(split.encode())
            wrapper = "src/Pkg/A.B/C D.lean"
            (repo / wrapper).parent.mkdir(parents=True)
            (repo / wrapper).write_bytes(b"import Lib.V\n")
            (repo / "Word.lean").write_bytes(b'macro "fortyTwo" : term => `(42)\n')
            (repo / "Plain.lean").write_bytes(b"import Word\n")
            (repo / "term.lean").write_bytes(b"import Plain\ndef y := fortyTwo\n")
            source = ("import «Lib.V»\nimport Pkg.«A.B».«C D»\n"
                      "import «#Lib.V»\nimport «#Lib».V\n"
                      "example : True := by finishDotted\nexample : True := by finishSplit\n"
                      "example : True := by finishHere\nexample : True := by finishOther\ndef x := 1\n").encode()
            (repo / "use.lean").write_bytes(source)

            def commit(label):
                subprocess.run([*git, "add", "."], check=True)
                subprocess.run([*git, "commit", "-qm", label], check=True)
                return subprocess.check_output([*git, "rev-parse", "HEAD"]).decode().strip()

            def capture(label):
                rev = commit(label)
                db, plan = work / (label + ".db"), work / (label + ".json")
                params = dict(root=str(repo), rev=rev)
                result, = author.rpc(EXE, db, [("ingest.plan", params)])
                plan.write_bytes(author.encode(dict(result=result)))
                genesis, = author.rpc(EXE, db, [("rev.get", {})])
                ingest = json.loads(subprocess.check_output(
                    [EXE, "--db", db, "ingest", repo, "--rev", rev, "--json"]))["result"]
                snapshot = ingest["commit"]["revision"]["snapshot"]
                return author.capture(SimpleNamespace(db=db, plan=plan, exe=EXE, base=rev, snapshot=snapshot,
                                                      foundation=genesis["snapshot"], path=["use.lean", "term.lean"]))

            parent = capture("before")
            self.assertEqual(parent["imports"], {"Lib.V.lean": vocab, "Lib/V.lean": other,
                                                 "#Lib.V.lean": dotted, "#Lib/V.lean": split,
                                                 wrapper: "import Lib.V\n"})
            use = parent["files"]["use.lean"]
            self.assertEqual(set(use["grammarModules"]),
                             {"Lib.V.lean", "Lib/V.lean", "#Lib.V.lean", "#Lib/V.lean"})
            self.assertEqual({k: (d["path"], d["components"]) for k, d in use["dependencies"].items()},
                             {"«Lib.V»": ("Lib.V.lean", ["Lib.V"]),
                              "«#Lib.V»": ("#Lib.V.lean", ["#Lib.V"]),
                              "«#Lib».V": ("#Lib/V.lean", ["#Lib", "V"]),
                              "Lib.V": ("Lib/V.lean", ["Lib", "V"]),
                              "Pkg.«A.B».«C D»": (wrapper, ["Pkg", "A.B", "C D"])})
            term = parent["files"]["term.lean"]
            self.assertFalse(term.get("dependencies"))
            self.assertEqual(set(term["grammarModules"]), {"Word.lean"})
            with self.assertRaisesRegex(ValueError, "edited grammar dependency"):
                author.parse_candidate(None, "term.lean", b"", parent, {"term.lean", "Word.lean"})
            old, = [s for s in parent["files"]["use.lean"]["declarations"] if s["names"] == ["x"]]
            cap, edits = work / "capture", work / "edits"
            cap.write_bytes(author.encode(parent))
            pin = author.digest(cap.read_bytes())
            changes = [dict(name="x", old=old["sha256"], new=[dict(name="x", command="def x := 2")])]
            original, = [s for s in term["declarations"] if s["names"] == ["y"]]
            extra = [dict(name="y", old=original["sha256"], new=[dict(name="y", command="def y := fortyTwo + 1")])]
            edits.write_bytes(author.encode(dict(capture=pin, files={"use.lean": changes, "term.lean": extra})))
            out = work / "writer"
            args = SimpleNamespace(capture=cap, capture_sha256=pin, edits=edits,
                                   edits_sha256=author.digest(edits.read_bytes()), db=work / "candidate.db",
                                   exe=EXE, parser_sha256=author.digest(WORKER.read_bytes()),
                                   out=out, receipt=work / "receipt")
            # The checkout cannot supply the import at stage time.
            (repo / "Lib.V.lean").write_bytes(b"-- unrelated working-tree edit\n")
            receipt = author.stage(args)
            emitted = (out / "use.lean").read_bytes()
            self.assertEqual(emitted, source.replace(b":= 1", b":= 2"))
            (repo / "use.lean").write_bytes(emitted)
            (repo / "term.lean").write_bytes((out / "term.lean").read_bytes())
            (repo / "Lib.V.lean").write_bytes(vocab.encode())
            child = capture("after")
            author.verify(receipt, child)
            (repo / "Word.lean").write_bytes(b'macro "fortyTwo" : term => `(77)\n')
            with self.assertRaisesRegex(ValueError, "grammar dependencies"):
                author.verify(receipt, capture("term-drift"))
            (repo / "Word.lean").write_bytes(b'macro "fortyTwo" : term => `(42)\n')
            (repo / "Lib.V.lean").write_bytes(vocab.encode() + b"-- changed dependency\n")
            with self.assertRaisesRegex(ValueError, "grammar dependencies"):
                author.verify(receipt, capture("changed"))
            for problem in ("edited", "missing", "changed"):
                bad = deepcopy(parent)
                changed = {"use.lean"}
                if problem == "edited":
                    changed.add("Lib.V.lean")
                elif problem == "missing":
                    del bad["imports"]["Lib.V.lean"]
                else:
                    bad["imports"]["Lib.V.lean"] += "-- different\n"
                with subprocess.Popen([WORKER, "--lean-grammar-worker"], stdin=subprocess.PIPE,
                                      stdout=subprocess.PIPE) as proc:
                    try:
                        with self.assertRaisesRegex(ValueError, "grammar dependency|grammar input"):
                            author.parse_candidate(proc, "use.lean", emitted, bad, changed)
                    finally:
                        proc.kill()

            # Even a root match cannot win over a second suffix. An ordinary
            # module and an untracked local file cannot supply a missing one.
            (repo / "src/Lib.V.lean").write_bytes(vocab.encode())
            (repo / "Gone").mkdir()
            (repo / "Gone/V.lean").write_bytes(vocab.encode())
            (repo / "missing.lean").write_bytes("import «Gone.V»\nexample : True := by finishHere\n".encode())
            rev = commit("ambiguous and missing")
            (repo / "Gone.V.lean").write_bytes(vocab.encode())
            command = [EXE, "--db", work / "refused.db", "ingest", repo, "--rev", rev, "--json"]
            subprocess.run(command, check=True, stdout=subprocess.PIPE)
            checked = subprocess.run([*command, "--verify", "--depth", "syntax"], capture_output=True)
            self.assertEqual(checked.returncode, 1, checked.stderr)
            below = json.loads(checked.stdout)["result"]["belowDepth"]
            self.assertEqual({row["path"] for row in below}, {"use.lean", "missing.lean"})
            for row in below:
                self.assertFalse(row["exactWrite"])
                self.assertIn("unresolved grammar import", row["reason"])


if __name__ == "__main__":
    unittest.main()
