"""Adversarial checks on proof requests, independent of formal verdicts."""
import unittest
from inventory_evidence import key_of, root_key
from formal_plan import joint_requests, object_inputs, reader_inputs, reach


class Plan(unittest.TestCase):
    def test_compile_action_requires_independent_recipe(self):
        sources = {"config": "C", "source": "S"}
        recipe = key_of("config", "buildDependency", "build and script inputs")
        roles = {recipe: "buildDependency"}
        dep = [root_key("config")]
        self.assertEqual(object_inputs("config", "source", dep, sources, roles),
                         sorted(["C", "S", recipe]))
        for extra in ([], dep * 2, dep + [root_key("extra")]):
            self.assertIsNone(object_inputs("config", "source", extra, sources, roles))
        self.assertIsNone(object_inputs("config", "source", dep, sources, {}))
        self.assertIsNone(object_inputs("config", "config", dep, sources, roles))

    def test_joint_boundary(self):
        edges = {"x": ["a", "y"], "y": ["x", "b"], "a": ["a"], "b": [],
                 "file": ["reader", "y"], "reader": ["file"], "other": ["x"]}
        roles = dict(x="executable", y="executable", a="declaration", b="source",
                     file="file", reader="reader", other="executable")
        original = {k: list(v) for k, v in edges.items()}
        self.assertCountEqual(list(joint_requests(edges, roles)), [
            dict(role="executable", members=["x", "y"], external=["a", "b"]),
            dict(role="declaration", members=["a"], external=[])])
        self.assertEqual(edges, original)
        self.assertEqual(reach(edges, {"file": "a.lean"})["files"], 0)
        self.assertEqual(list(joint_requests(edges, dict(roles, x="declaration"))),
                         [dict(role="declaration", members=["a"], external=[])])
        with self.assertRaisesRegex(ValueError, "missing dependency"):
            list(joint_requests(dict(edges, other=["missing"]), roles))

    def test_trace(self):
        regular = {"a": ("100644", "one"), "b": ("100755", "two")}
        sources = dict(a="A", b="B")
        a = dict(kind="blob", path="a", mode="100644", gitBlob="one")
        b = dict(kind="blob", path="b", mode="100755", gitBlob="two")
        absent = dict(kind="blob", path="link", mode="", gitBlob="")
        deps = [root_key("b")]

        def project(trace, edges=deps):
            return reader_inputs(trace, regular, {}, sources, "a", edges)

        self.assertEqual(project([a, b, absent, b]), ["A", "B"])
        for trace in ([a], [b, dict(absent, path="a")], [dict(b, mode="100644")],
                      [dict(b, gitBlob="old")], [dict(b, extra=True)],
                      [b, dict(kind="walk", prefix="", filter="**", digest="stale")]):
            with self.assertRaises(ValueError):
                project(trace)
        for edges in ([], deps + deps, deps + [root_key("link")]):
            with self.assertRaises(ValueError):
                project([b, absent], edges)

    def test_deep_chain(self):
        edges = {str(i): [str(i + 1)] for i in range(3000)}
        edges["3000"] = ["2999"]
        groups = list(joint_requests(edges, dict.fromkeys(edges, "declaration")))
        self.assertEqual(groups, [dict(role="declaration", members=["2999", "3000"], external=[])])


if __name__ == "__main__":
    unittest.main()
