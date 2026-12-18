"""Check the handoff from authenticated steps to the typed build verifier."""
from argparse import Namespace
from copy import deepcopy
from pathlib import Path
import runpy
import tempfile
import unittest
from unittest.mock import Mock, patch

from inventory_store import digest
from inventory_subject import CLI as EXE, Subject, installation

CLI = runpy.run_path(str(Path(__file__).with_name("check-build-inputs.py")))
request = CLI["request"]
TEXT, SYNTAX = CLI["TEXT"], CLI["SYNTAX"]


class BuildObservers(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        root = Path(folder.name).resolve()
        self.repo = root / "project"
        self.repo.mkdir()
        for name in ("candidate", "copy"):
            directory = root / name
            directory.mkdir()
            (directory / EXE).write_bytes(b"program")
            (directory / "lean.catalog").write_bytes(b"catalog")
        binary = root / "candidate"
        self.subject = Subject(binary, installation(binary))
        self.base = dict(observers=self.subject.binding(),
                         tools=dict(executable=digest(b"program"), catalog=digest(b"catalog")))
        for tool in ("lean", "cargo", "syntax"):
            (root / tool).write_bytes(tool.encode())
        (root / "NoemaDist").mkdir()
        (root / "NoemaDist/CargoProof.olean").write_bytes(b"library")
        self.args = Namespace(repo=self.repo, subject=[str(binary), self.subject.pin], out=root,
                              lean=root / "lean", cargo=root / "cargo", rustc=None, policy=root / "policy")
        self.bind = Mock(return_value={})
        self.shared = Mock()
        self.globals = CLI["checker"].__globals__
        for change in (patch.dict(self.globals, LIB=root, SYNTAX_EXE=root / "syntax",
                                  _pinned=lambda *_: {"policy": self.base}),
                       patch.dict(CLI["CENSUS"]["select_subject"].__globals__, observer_tools=self.shared),
                       patch.dict(CLI["CENSUS"], bindings=self.bind),
                       patch.dict(CLI["FILES"], checker=lambda: {}),
                       patch("subprocess.Popen", side_effect=AssertionError("unexpected observer launch"))):
            change.start()
            self.addCleanup(change.stop)

    def test_selected_and_diagnostic_bindings(self):
        CLI["checker"](self.args, self.base, {})
        self.shared.assert_called_once_with(self.args.lean, self.subject)
        self.bind.assert_called_once_with(self.args.lean, self.subject)
        self.args.subject = self.args.repo = None
        CLI["checker"](self.args, {"observers": {}}, {})
        self.assertFalse(self.bind.call_args.args[1].pin)

    def test_replay_requires_same_installation_before_binding(self):
        policy = dict(version=1, selection={}, inventory="pin", checker={})
        for pair in (None, [str(self.repo.parent / "copy"), self.subject.pin]):
            self.args.subject = pair
            with self.subTest(pair=pair), self.assertRaisesRegex(ValueError, "different subject selection"):
                CLI["check"](self.args, policy)
        self.bind.assert_not_called()

    def test_prepare_rejects_displaced_catalog_and_observers(self):
        with self.assertRaisesRegex(ValueError, "executable or catalog"):
            CLI["checker"](self.args, dict(self.base, tools=dict(self.base["tools"], catalog="0" * 64)), {})
        for tool in ("cargo", "rustc"):
            with self.subTest(tool=tool), patch.object(self.args, tool, self.subject.exe):
                with self.assertRaisesRegex(ValueError, "observer inside subject"):
                    CLI["checker"](self.args, self.base, {})
        with patch.dict(self.globals, SYNTAX_EXE=self.subject.exe):
            with self.assertRaisesRegex(ValueError, "observer inside subject"):
                CLI["checker"](self.args, self.base, {})
        self.bind.assert_not_called()

    def test_implicit_rustc_is_checked_before_binding(self):
        try:
            (self.repo.parent / "rustc").symlink_to(self.subject.exe)
        except OSError as exc:
            self.skipTest(f"symlinks unavailable: {exc}")
        with self.assertRaisesRegex(ValueError, "observer inside subject"):
            CLI["checker"](self.args, self.base, {"binaries": [{}]})
        self.bind.assert_not_called()

    def test_blind_challenge_cannot_omit_installation(self):
        blind = runpy.run_path(str(Path(__file__).with_name("challenge-build-inputs.py")))
        policy = dict(version=1, selection={}, inventory="pin", checker={})
        self.args.subject = None
        with patch.dict(blind["BUILD"], check=CLI["check"]), \
                patch.dict(blind["BUILD"]["CENSUS"], pinned=lambda *_: policy):
            with self.assertRaisesRegex(ValueError, "different subject selection"):
                blind["observe"]({"policy": "pin"}, self.args)
        self.bind.assert_not_called()


def fixture():
    plan = dict(lock="Cargo.lock", manifests=["lib/Cargo.toml"], other=["pins.json"])
    regular = {p: p.encode() for p in CLI["paths"](plan)}
    ids = {}
    entries = []
    for path, src in regular.items():
        sha = digest(src)
        grammar = "json" if path.endswith(".json") else "toml"
        keys = ["shared", "data"]
        if grammar == "json":
            keys.append("shared")
        keys += ["layout:" + sha, "tree:" + sha]
        steps = []
        for plugin, outputs in [(TEXT, keys), (SYNTAX, ["syn.EncodedTree", f"syn.tree:{grammar}:{sha}"])]:
            if plugin == SYNTAX and path.endswith(".lock"):
                continue
            items = []
            for k in outputs:
                ids[k] = digest(k.encode())
                items.append(dict(id=k, content=ids[k]))
            steps.append(dict(plugin=plugin, reads=[], level="meaning" if plugin == TEXT else "syntax",
                              outputs=items))
        entries.append(dict(path=path, sha256=sha, writer=TEXT, exactWrite=True, level="meaning", steps=steps))
    return plan, dict(entries=entries), regular, ids, lambda key, _: key.encode()


class Handoff(unittest.TestCase):
    def setUp(self):
        # Grammar parsing itself is exercised by live replay, not this fixture.
        self.mock = patch.dict(request.__globals__, {"_syntax": lambda src, report, grammar: grammar})
        self.mock.start()
        self.addCleanup(self.mock.stop)

    def test_ordered_shared_type_occurrences_are_preserved(self):
        data = request(*fixture())
        self.assertEqual([k for k, _ in data["objects"]].count("shared"), 1)
        self.assertEqual(data["other"][0]["outputs"][:3], ["shared", "data", "shared"])
        self.assertIsNone(data["lock"]["parsed"])
        self.assertEqual(data["other"][0]["parsed"][0], "json")
        self.assertEqual(data["manifests"][0]["parsed"][0], "toml")

    def test_inputs_must_be_distinct_and_present(self):
        plan, rpc, regular, ids, get = fixture()
        with self.assertRaises(ValueError):
            request(dict(plan, other=[plan["lock"]]), rpc, regular, ids, get)
        del regular[plan["lock"]]
        with self.assertRaises(ValueError):
            request(plan, rpc, regular, ids, get)

    def test_undischarged_prerequisite_and_writer(self):
        plan, rpc, regular, ids, get = fixture()
        for key, value in (("writer", SYNTAX), ("level", "syntax"), ("exactWrite", False)):
            bad = deepcopy(rpc)
            bad["entries"][0][key] = value
            with self.assertRaises(ValueError):
                request(plan, bad, regular, ids, get)
        rpc["entries"][0]["steps"][0]["reads"].append({"kind": "blob", "path": "missing"})
        with self.assertRaises(ValueError):
            request(plan, rpc, regular, ids, get)

    def test_replaced_objects_and_wrong_grammar(self):
        plan, rpc, regular, ids, get = fixture()
        with self.assertRaises(ValueError):
            request(plan, rpc, regular, ids, lambda k, cid: get(k, cid) + b"x")
        bad = deepcopy(rpc)
        bad["entries"][-1]["steps"][1] = rpc["entries"][0]["steps"][1]
        with self.assertRaises(ValueError):
            request(plan, bad, regular, ids, get)
        rpc["entries"][-1]["steps"][0]["outputs"][2]["content"] = "a" * 64
        with self.assertRaises(ValueError):
            request(plan, rpc, regular, ids, get)


if __name__ == "__main__":
    unittest.main()
