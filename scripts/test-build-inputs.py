"""Check the handoff from authenticated steps to the typed build verifier."""
from copy import deepcopy
from pathlib import Path
import runpy
import unittest
from unittest.mock import patch

from inventory_store import digest

CLI = runpy.run_path(str(Path(__file__).with_name("check-build-inputs.py")))
request = CLI["request"]
TEXT, SYNTAX = CLI["TEXT"], CLI["SYNTAX"]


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
