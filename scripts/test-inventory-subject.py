"""Adversarial checks for explicit installation selection, without executing a subject."""
from argparse import Namespace
from contextlib import contextmanager
import os
from pathlib import Path
import runpy
import sys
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
        self.api = runpy.run_path(str(OBSERVER / "scripts/check-formal-inventory.py"))
        self.sysroot = root / "trusted"
        self.library = self.sysroot / "lib" / "lean"
        self.library.mkdir(parents=True)
        (self.library / "Lean.olean").write_bytes(b"parser")
        (self.sysroot / "bin").mkdir()
        self.tools = {}
        for name in ("lean", "git", "python", "llvm-nm", "llvm-readobj", "llvm-ar", "llvm-objdump"):
            path = self.sysroot / "bin" / (name + self.api["SUFFIX"])
            path.write_bytes(name.encode())
            self.tools[name] = path

    @contextmanager
    def observers(self, **overrides):
        tools = dict(self.tools, **overrides)

        def which(name):
            return str(tools["python" if name == "python3" else name.removesuffix(".exe")])

        with patch.dict(os.environ, LEAN_SYSROOT=str(tools["lean"].parent.parent)), \
                patch("shutil.which", side_effect=which), patch.object(sys, "executable", str(tools["python"])), \
                patch.dict(self.api["observer_tools"].__globals__, _llvm=tools.__getitem__), \
                patch("formal_replay.LIB", self.sysroot / "replay"), \
                patch("formal_replay.SYNTAX", self.sysroot / "syntax"), \
                patch("inventory_artifacts._observer_gcc", return_value=self.tools["lean"]), \
                patch("subprocess.Popen", side_effect=AssertionError("premature launch")) as process:
            yield Namespace(repo=self.repo, subject=self.pair, lean=tools["lean"], out=self.repo.parent / "out",
                            role_pins=None, exclude=[], rev="a" * 40)
            process.assert_not_called()

    def test_disjoint_tools(self):
        with self.observers() as args:
            subject = self.api["select_subject"](args.subject, args.repo, args.lean)
            self.assertEqual(subject.binary, self.bin)
            self.assertEqual(self.api["observer_tools"](args.lean, subject)[1], {
                name: path for name, path in self.tools.items() if name != "lean"})
        with self.observers(git=self.bin / "helper"):
            diagnostic = self.api["select_subject"](None, self.repo, None)
            self.assertEqual(diagnostic, self.api["DEFAULT"])
            self.assertEqual(diagnostic.binding(), {})
            with self.assertRaisesRegex(ValueError, "different subject"):
                self.api["collect"](Namespace(repo=self.repo, out=self.repo.parent / "out",
                                              subject=None, lean=None), {"observers": subject.binding()})

    def test_observer_substitution_before_launch(self):
        subject = Subject.select(self.pair, self.repo)
        for name in self.tools:
            with self.subTest(name=name), self.observers(**{name: self.bin / "helper"}) as args:
                with self.assertRaisesRegex(ValueError, "observer inside subject"):
                    self.api["prepare"](args)
                with self.assertRaisesRegex(ValueError, "observer inside subject"):
                    self.api["bindings"](args.lean, subject)

    def test_challenge_and_optional_observers(self):
        challenge = runpy.run_path(str(OBSERVER / "scripts/challenge-formal-files.py"))
        with self.observers() as args:
            for field, path in (("SYNTAX", self.bin / "helper"), ("LIB", self.bin)):
                with self.subTest(field=field), patch("formal_replay." + field, path):
                    with self.assertRaisesRegex(ValueError, "observer (inside|contains) subject"):
                        challenge["observe"]({}, args)
            with patch("inventory_artifacts._observer_gcc", return_value=self.bin / "helper"):
                with self.assertRaisesRegex(ValueError, "observer inside subject"):
                    self.api["prepare"](args)

    def test_capture_and_both_replay_subjects_checked_first(self):
        first = self.repo.parent / "first"
        first.mkdir()
        for name in (CLI, "lean.catalog"):
            (first / name).write_bytes(name.encode())
        with self.observers(python=self.bin / "helper") as args:
            with self.assertRaisesRegex(ValueError, "observer inside subject"):
                self.api["capture_pair"](args)
            self.assertFalse(args.out.exists())
            with self.assertRaisesRegex(ValueError, "observer inside subject"):
                self.api["collect"](args, {})
            args.subject = [[str(first), installation(first)], self.pair]
            with self.assertRaisesRegex(ValueError, "observer inside subject"):
                self.api["reproduce"](args)

    def test_parser_and_enclosing_toolchain(self):
        with self.observers() as args, patch.dict(self.api["observer_tools"].__globals__,
                                                 observer_scripts=lambda subject: [self.bin / "helper"]):
            with self.assertRaisesRegex(ValueError, "observer inside subject"):
                self.api["prepare"](args)
        compiler = self.bin.parent / "other-bin" / "lean"
        compiler.parent.mkdir()
        compiler.write_bytes(b"outside")
        with self.observers(lean=compiler) as args:
            with self.assertRaisesRegex(ValueError, "observer contains subject"):
                self.api["prepare"](args)

    def test_library_aliases(self):
        for name, target in (("Shadow.olean", self.bin / "helper"), ("Nested", self.bin)):
            link = self.library / name
            try:
                link.symlink_to(target, target_is_directory=target.is_dir())
            except OSError as exc:
                self.skipTest(f"symlinks unavailable: {exc}")
            with self.subTest(name=name), self.observers() as args:
                with self.assertRaisesRegex(ValueError, "observer (inside|contains) subject"):
                    self.api["prepare"](args)
            link.unlink()

    def test_invocation(self):
        api = self.api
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
