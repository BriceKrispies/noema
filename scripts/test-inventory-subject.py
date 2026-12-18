"""Adversarial checks for explicit installation selection, without executing a subject."""
import os
from pathlib import Path
import runpy
import tempfile
import unittest
from unittest.mock import patch

from inventory_audit import encode
from inventory_subject import CLI, OBSERVER, Subject, installation


class Selection(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        root = Path(folder.name).resolve()
        self.repo = root / "project"
        self.repo.mkdir()
        self.bin = root / "separate" / "bin"
        self.bin.mkdir(parents=True)
        for name in (CLI, "lean.catalog", "helper"):
            (self.bin / name).write_bytes(name.encode())
        self.pair = [str(self.bin), installation(self.bin)]

    def test_invocation(self):
        api = runpy.run_path(str(OBSERVER / "scripts/check-formal-inventory.py"))
        candidate = Subject.select(self.pair, self.repo)
        self.assertNotEqual(candidate.exe, api["EXE"])
        with patch.dict(os.environ, GIT_ALTERNATE_OBJECT_DIRECTORIES="old",
                        LEAN_PATH="old", NOEMA_PLUGIN_PATH="old"), \
                patch("subprocess.check_output", return_value=encode({"result": {"ok": True}})) as call:
            api["preflight"](self.repo, "a"*40, candidate)
        args, kw = call.call_args
        self.assertEqual(args[0][0], candidate.exe)
        self.assertEqual(kw["env"]["PATH"], str(self.bin))
        self.assertFalse(Path(kw["cwd"]).exists())
        self.assertFalse({"GIT_ALTERNATE_OBJECT_DIRECTORIES", "LEAN_PATH", "NOEMA_PLUGIN_PATH"} & kw["env"].keys())
        self.assertEqual(candidate.catalog, self.bin / "lean.catalog")
        with self.assertRaisesRegex(ValueError, "different subject"):
            api["anchor"]({"observers": candidate.binding()}, None, self.repo, {}, {})

    def test_drift(self):
        for name in (CLI, "lean.catalog", "helper", "new"):
            path = self.bin / name
            with self.subTest(name=name):
                candidate = Subject.select(self.pair, self.repo)
                with self.assertRaisesRegex(ValueError, "changed"), candidate.launch():
                    path.write_bytes(b"different")
                with self.assertRaisesRegex(ValueError, "changed"):
                    Subject.select(self.pair, self.repo)
                if name == "new":
                    path.unlink()
                else:
                    path.write_bytes(name.encode())

    def test_aliases(self):
        for root in (self.bin, self.bin.parent, self.bin / "child"):
            root.mkdir(exist_ok=True)
            with self.assertRaisesRegex(ValueError, "overlaps"):
                Subject.select(self.pair, root)
        os.link(self.bin / "helper", self.repo / "other")
        with self.assertRaisesRegex(ValueError, "linked"):
            Subject.select(self.pair, self.repo)


if __name__ == "__main__":
    unittest.main()
