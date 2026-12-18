"""Position reconciliation and parser state controls for the combined stack."""
import os
from pathlib import Path
import unittest

from inventory_lean import _commands, command_bindings


class Commands(unittest.TestCase):
    def test_position(self):
        source = "αβ\r\ndef ℕx := 0\r\nend".encode()
        commands = [dict(normalizedStart=5, normalizedEnd=18),
                    dict(normalizedStart=19, normalizedEnd=22)]
        spans = [[2, 0, 2, 11], [2, 4, 2, 6], [2, 4, 2, 6], [], [1, 0, 2, 1],
                 [2, 4, 3, 2], [2, 4, 2, 4], [2, 4, 2, 12], [3, 0, 3, 3]]
        members = [dict(name=str(i), range=s) for i, s in enumerate(spans)]
        self.assertEqual(command_bindings(source, commands, members),
                         {"0": 0, "1": 0, "2": 0, "8": 1})

    def test_parser_state_is_file_local(self):
        repo = Path(__file__).resolve().parents[1]
        lean = Path(os.environ["LEAN_SYSROOT"]) / "bin" / ("lean.exe" if os.name == "nt" else "lean")
        use = b"example : True := by\r\n  localStep\r\n"
        # This expansion would fail elaboration. Parsing must never invoke it.
        decl = '/-- Ω -/\r\nmacro "localStep" : tactic => doesNotExist\r\n'.encode()
        path = "Noema/Graph/Canon.lean"
        sources = {"First.lean": decl + use, "Next.lean": use, path: (repo / path).read_bytes()}
        result = {p: dict(commands=[], blockers=[]) for p in sources}
        _commands(sources, lean, result, (repo / "lean-toolchain").read_text().strip())
        for p in ("First.lean", path):
            self.assertFalse(result[p]["blockers"], result[p])
        first, last = result["First.lean"]["commands"]
        self.assertEqual(last["startByte"], len(decl))
        self.assertEqual(last["normalizedStart"], len(decl.replace(b"\r\n", b"\n")))
        self.assertEqual(first["startByte"], 0)
        self.assertTrue(result["Next.lean"]["blockers"])


if __name__ == "__main__":
    unittest.main()
