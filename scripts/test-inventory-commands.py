"""Position reconciliation and parser state controls for the combined stack."""
import os
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from formal_scoring import _roles
from inventory_audit import encode
from inventory_compare import _graph
from inventory_evidence import inventory
from inventory_lean import _commands, command_bindings, command_owner, command_spans
from inventory_store import digest, nat, string


class Commands(unittest.TestCase):
    def test_position(self):
        source = "αβ\r\ndef ℕx := 0\r\nend".encode()
        commands = command_spans(source, [("def", 5, 18), ("end", 19, 22)])
        spans = [[2, 0, 2, 11], [2, 4, 2, 6], [2, 4, 2, 6], [], [1, 0, 2, 1],
                 [2, 4, 3, 2], [2, 4, 2, 4], [2, 4, 2, 12], [3, 0, 3, 3]]
        members = [dict(name=str(i), range=s) for i, s in enumerate(spans)]
        self.assertEqual(command_bindings(source, commands, members),
                         {"0": 0, "1": 0, "2": 0, "8": 1})
        self.assertEqual([(c["startByte"], c["endByte"]) for c in commands], [(6, 19), (21, 24)])
        for invalid in (commands[::-1], commands * 2,
                        [dict(commands[0], endByte=18)], [dict(commands[1], normalizedStart=True)],
                        [dict(commands[0], normalizedEnd=20, endByte=22), commands[1]]):
            with self.assertRaises(ValueError):
                command_bindings(source, invalid, members)
        with self.assertRaisesRegex(ValueError, "Unicode scalar"):
            command_spans(source, [("partial", 5, 10)])
        with self.assertRaisesRegex(ValueError, "ambiguous compiler declaration"):
            command_bindings(source, commands, members + members[:1])

    def test_stored_command_ownership(self):
        # A header and a command separated by trivia. Only their token
        # extents own the corresponding parser roots.
        src = b"prelude\r\n#check Nat\r\n"
        kinds = ["Lean.Parser.Module.module", "Lean.Parser.Module.header", "null",
                 "Lean.Parser.Module.prelude", "atom", "Lean.Parser.Command.check",
                 "leading trivia", "ident", "Lean.Parser.Command.eoi"]

        def branch(k, *children):
            return nat(4 * k + 1) + nat(len(children)) + b"".join(children)

        def leaf(k, data, form=0):
            return nat(4 * k + form) + nat(len(data)) + data

        def token(gap, text, k=4):
            return branch(6, leaf(0, gap, 2), leaf(k, text))

        tree = (b"NSYN\x01" + string("lean") + string("leanprover/lean4:vtest") +
                nat(1) + nat(len(kinds)) + nat(0) + nat(len(src)) +
                branch(0, branch(1, branch(2), branch(2, branch(3, leaf(4, b"prelude"))), branch(2)),
                       branch(2, branch(5, token(b"\r\n", b"#check"), token(b" ", b"Nat", 7)),
                              branch(8, token(b"\r\n", b"")))))
        commands = command_spans(src, [("prelude", 0, 7), (kinds[5], 8, 18)])
        key = "lean.grammar.source:" + digest(src)
        step = dict(plugin="elaborator:lean-compiler-syntax", outputs=[dict(id=key, content="cid")])

        def owner(raw=tree, rows=commands, steps=(step,), blockers=()):
            file = dict(commands=rows, blockers=blockers)
            with patch("inventory_lean.Reader.value", return_value=(kinds, raw)):
                return command_owner(src, file, steps, {key: "cid"}, lambda _: b"", "test")

        self.assertEqual(owner(), (key, None))
        for obj, problem in (owner(tree + b"\0"), owner(tree.replace(b"Nat", b"Int")),
                             owner(rows=commands[:1]), owner(rows=[commands[0], dict(commands[1], kind="x")]),
                             owner(rows=command_spans(src, [("prelude", 0, 7), (kinds[5], 8, 17)])),
                             owner(steps=[]), owner(steps=[step, step]),
                             owner(steps=[dict(step, plugin="other")]), owner(blockers=["lean/syntax/gap"])):
            self.assertIsNone(obj)
            self.assertTrue(problem)

        path = "Test.lean"
        ids = {key: "cid", "src": "git", "step": "reader"}
        step.update(id="step", content="reader", reads=[])
        entry = dict(path=path, steps=[step], source="src", sourceContent="git",
                     sha256=digest(src), level="syntax", writer=step["plugin"], exactWrite=True)
        report = dict(entries=[entry], files=1, leanVersion="test")
        source_row = dict(owner=path, kind="source", statement=f"Git source [0,{len(src)}) {digest(src)}",
                          reason="source proof")
        file = dict(path=path, module="Test", imports=[], sha256=digest(src),
                    declarations=[], commands=commands, blockers=[])
        hidden = dict(name="helper", range=[], kind=1, unsafe=False, typeUses=[], uses=[])

        def get(_):
            return b""

        for raw, declarations, target, covered in ((tree, [], key, 1), (tree, [hidden], key, 0),
                                                   (tree + b"\0", [], None, 0)):
            file["declarations"] = declarations
            with patch("inventory_lean.Reader.value", return_value=(kinds, raw)), \
                    patch("inventory_receipts.read_receipts", return_value=({}, file, True, [], [])), \
                    TemporaryDirectory() as folder:
                items, summary = inventory(report, {path: src}, {path: file}, [], [source_row], ids, get)
                self.assertEqual(summary["evidence"]["reportedCommandCoverage"], 1)
                self.assertEqual(summary["evidence"]["reconciledCommandCoverage"], covered)
                _, _, bindings = _roles(report, {path: src}, items, ids, get)
                self.assertEqual([v for role, v in bindings.values() if role == "command"], [target] * 2)
                data = b"".join(encode(dict(key=k, **items[k])) + b"\n" for k in sorted(items))
                graph = Path(folder) / "obligations.jsonl"
                graph.write_bytes(data)
                doc = dict(summary, graphSha256=digest(data), policy=dict(observers={}),
                           paths={path: dict(open=len(items), sourceProofs=[], agreements=[])})
                _graph(graph, doc, ids, report, {path: src}, get)

    def test_parser_state_is_file_local(self):
        repo = Path(__file__).resolve().parents[1]
        lean = Path(os.environ["LEAN_SYSROOT"]) / "bin" / ("lean.exe" if os.name == "nt" else "lean")
        use = b"example : True := by\r\n  localStep\r\n"
        # This expansion would fail elaboration. Parsing must never invoke it.
        decl = '/-- Ω -/\r\nmacro "localStep" : tactic => doesNotExist\r\n'.encode()
        path = "Noema/Graph/Canon.lean"
        syntax = (b"import Lean\nset_option autoImplicit false\n"
                  b'syntax "announce" ident : command\nannounce foo\n'
                  b'elab "parseThis% " x:ident : term => doesNotExist\n'
                  b"@[inline] private def foo := parseThis% Nat\n"
                  b"attribute [simp] foo\n#check foo\n")
        sources = {"First.lean": decl + use + b"def localStep := 0\n", "Next.lean": use,
                   "Grammar.lean": syntax, "Scoped.lean": b'local syntax "item" : term\ndef x := item\n',
                   "Duplicate.lean": decl + decl + use, path: (repo / path).read_bytes()}
        result = {p: dict(commands=[], blockers=[]) for p in sources}
        _commands(sources, lean, result, (repo / "lean-toolchain").read_text().strip())
        for p in ("First.lean", "Grammar.lean", path):
            self.assertFalse(result[p]["blockers"], result[p])
        first, last, _ = result["First.lean"]["commands"]
        self.assertEqual(last["startByte"], len(decl))
        self.assertEqual(last["normalizedStart"], len(decl.replace(b"\r\n", b"\n")))
        self.assertEqual(first["startByte"], 0)
        self.assertTrue(result["Next.lean"]["blockers"])
        roots = result["Grammar.lean"]["commands"]
        self.assertEqual([syntax[c["startByte"]:c["endByte"]] for c in roots], syntax.splitlines())
        for path in ("Scoped.lean", "Duplicate.lean"):
            self.assertIn("unsupported grammar", result[path]["blockers"][0])


if __name__ == "__main__":
    unittest.main()
