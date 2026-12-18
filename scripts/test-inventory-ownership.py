"""Tamper controls for generation, role and occurrence bindings."""
from copy import deepcopy
import unittest

from inventory_audit import encode, parse
from inventory_evidence import inventory, key_of, root_key
from inventory_ownership import Graph, ROLES, _paths, check_roles, generation
from inventory_store import digest


class Ownership(unittest.TestCase):
    def setUp(self):
        self.sha = digest(b"pinned")
        self.step = dict(id="reader", content=digest(b"reader"), plugin="test",
                         reads=[dict(kind="blob", path="a", mode="100644", gitBlob="c" * 40),
                                dict(kind="blob", path="a", mode="100644", gitBlob="c" * 40),
                                dict(kind="walk", prefix="", filter="**", digest=self.sha),
                                dict(kind="walk", prefix="corpus/", filter="**", digest=digest(b""))],
                         outputs=[dict(id="output", content=self.sha)])
        self.policy = dict(commit="a" * 40, tree="b" * 40, toolHashes=[self.sha],
                           tools={"executable": self.sha}, root="root", files=1,
                           exclusions=["docs/", "corpus/", "projects/"], runtimeTrace=None,
                           sourceRoles=None)
        self.rpc = dict(toolHashes=[self.sha], toolContent=self.sha, root="root", tool="worker",
                        revision=2, snapshot=self.sha, rootContent=self.sha, entries=[
                            dict(path="a", mode="100644", gitBlob="c" * 40, sha256=self.sha,
                                 source="a-id", sourceContent=self.sha, steps=[self.step])])

    def test_report(self):
        raw, stats = generation(self.policy, self.rpc, {}, {})
        self.assertEqual(raw, encode(parse(raw)))
        self.assertEqual(stats["classified"], 0)
        self.assertFalse(stats["runtimeTracePinned"])
        self.assertEqual(stats["crossingEdges"], 4)
        reads = parse(raw)["observations"][self.step["content"]]
        self.assertEqual(reads[2], reads[3])
        self.step["reads"].pop(1)
        changed = generation(self.policy, self.rpc, {}, {})[1]
        self.assertNotEqual(stats["sha256"], changed["sha256"])
        self.assertEqual(stats["occurrences"], changed["occurrences"] + 1)

    def test_absence_is_a_dependency_of_the_filtered_view(self):
        miss = dict(kind="blob", path="b", mode="", gitBlob="")
        self.step["reads"] = [miss, miss.copy(), dict(miss, path="docs/nested/x")]
        raw, summary = generation(self.policy, self.rpc, {}, {})
        graph = parse(raw)
        edges = graph["observations"][self.step["content"]]
        self.assertEqual(edges[2:], [["miss", "reader:reader", "absent:b"]] * 2 +
                         [["miss", "reader:reader", "absent:docs/nested/x"],
                          ["output", "reader:reader", "object:output"]])
        self.assertEqual(graph["crossings"], [[self.step["content"], 4, "docs/"]])
        self.assertNotIn("source:b", graph["nodes"])
        for altered in (dict(miss, path="a"), dict(miss, path="A"), dict(miss, path="../b"),
                        dict(miss, mode="100644"), dict(miss, gitBlob="1" * 40),
                        dict(miss, path="a", mode="100644", gitBlob="1" * 40),
                        dict(kind="blob", path="b")):
            self.step["reads"][0] = altered
            with self.subTest(altered=altered), self.assertRaises(ValueError):
                generation(self.policy, self.rpc, {}, {})
        # Adding the file must invalidate every old negative occurrence.
        self.step["reads"][0] = miss
        self.rpc["entries"].append(dict(self.rpc["entries"][0], path="b", steps=[]))
        self.policy["files"] += 1
        with self.assertRaisesRegex(ValueError, "present source"):
            generation(self.policy, self.rpc, {}, {})
        self.step["reads"][:2] = [dict(miss, mode="100644", gitBlob="c" * 40)] * 2
        _, new = generation(self.policy, self.rpc, {}, {})
        self.assertNotEqual(summary["sha256"], new["sha256"])
        self.rpc["entries"].pop()
        self.policy["files"] -= 1
        with self.assertRaisesRegex(ValueError, "missing endpoint"):
            generation(self.policy, self.rpc, {}, {})

    def test_misses_share_spelling_but_do_not_occupy_git_leaves(self):
        entries = self.rpc["entries"]
        entries.extend([dict(entries[0], path="d/file", steps=[], mode="100755", source="file-id"),
                        dict(entries[0], path="lean-toolchain", steps=[], mode="120000", source="link-id")])
        self.policy["files"] = len(entries)
        paths = ["lean-toolchain", "d", "a/child", "missing", "missing/child"]
        misses = [dict(kind="blob", path=p, mode="", gitBlob="") for p in paths]
        hit = dict(kind="blob", path="d/file", mode="100755", gitBlob="c" * 40)
        self.step["reads"] = misses + [hit]
        graph = parse(generation(self.policy, self.rpc, {}, {})[0])
        self.assertEqual(graph["nodes"]["source:lean-toolchain"]["mode"], "120000")
        self.assertEqual(graph["observations"][self.step["content"]][2:-1],
                         [["miss", "reader:reader", "absent:" + p] for p in paths] +
                         [["read", "reader:reader", "source:d/file"]])

        report = dict(leanVersion="v", entries=[dict(r, level="bytes", exactWrite=False) for r in entries])
        ids = {r["source"]: r["sourceContent"] for r in entries}
        ids[self.step["id"]] = self.step["content"]
        items, _ = inventory(report, {r["path"]: b"" for r in entries}, {}, [], [], ids, None)
        reader = items[key_of("a", "buildDependency", "reader test")]
        self.assertEqual(reader["deps"], [root_key("d/file")])
        self.assertEqual(reader["details"]["reads"], misses + [hit])

        for invalid in (dict(hit, path="lean-toolchain", mode="120000"),
                        dict(hit, path="lean-toolchain"), dict(misses[0], path="D"),
                        dict(misses[0], path="Missing/sibling"), dict(misses[0], path="A/child")):
            self.step["reads"] = misses + [invalid]
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                generation(self.policy, self.rpc, {}, {})
        self.step["reads"] = misses
        entries[-1]["mode"] = "100644"
        with self.assertRaisesRegex(ValueError, "present source"):
            generation(self.policy, self.rpc, {}, {})

    def test_roles(self):
        files, sources = {"a": ("100644", "c" * 40)}, {"a": b"pinned"}
        for label in ROLES:
            record = dict(roles=[label], sha256=self.sha, mode="100644", basis="signed manifest")
            check_roles({"a": record}, files, sources)
            self.policy["sourceRoles"] = {"a": record}
            raw, summary = generation(self.policy, self.rpc, {}, {})
            self.assertEqual(parse(raw)["nodes"]["source:a"]["classification"], record)
            self.assertEqual(summary["roles"], {label: 1})
        for change in (dict(roles=["unknown"]), dict(roles=["tool", "tool"]), dict(roles=[]),
                       dict(mode="100755"), dict(sha256="0" * 64), dict(basis="")):
            with self.subTest(change=change), self.assertRaises(ValueError):
                check_roles({"a": dict(record, **change)}, files, sources)
        with self.assertRaises(ValueError):
            check_roles({}, files, sources)

    def test_paths_and_ends(self):
        for paths in (["a", "A/b"], ["a", "a/b"], ["A/x", "a/y"], ["d/../a"], ["u."],
                      ["NUL.txt"], ["x:stream"], ["a", "a"], ["a//b"], ["a\\b"]):
            with self.subTest(paths=paths), self.assertRaises(ValueError):
                _paths(paths)
        with self.assertRaisesRegex(ValueError, "tool or root"):
            generation(self.policy, dict(self.rpc, toolHashes=["0" * 64]), {}, {})
        self.step["reads"][0]["path"] = "missing"
        with self.assertRaisesRegex(ValueError, "endpoint"):
            generation(self.policy, self.rpc, {}, {})

    def test_runtime(self):
        def graph():
            g = Graph()
            g.node("artifact", "app", self.sha)
            g.node("source", "x", self.sha)
            return g

        events = [dict(index=i, operation=op, process=p, target=t, content=self.sha)
                  for i, (op, p, t) in enumerate([("start", -1, "artifact:app"),
                                                  ("start", 0, "artifact:app"),
                                                  ("load", 1, "artifact:app"),
                                                  ("stages", 1, "source:x")])]
        pin = digest(encode(events))
        g = graph()
        g.runtime(events, pin)
        self.assertEqual([x[0] for x in g.events[pin]], ["runs", "launch", "runs", "load", "stages"])
        with self.assertRaises(ValueError):
            g.runtime(events, pin)
        for change in (dict(index=0), dict(index=True), dict(process=2), dict(target="source:x"),
                       dict(content="0" * 64), dict(operation="unknown")):
            altered = deepcopy(events)
            altered[1].update(change)
            with self.subTest(change=change), self.assertRaises(ValueError):
                graph().runtime(altered, digest(encode(altered)))
        with self.assertRaises(ValueError):
            graph().runtime(events[:-1], pin)
        with self.assertRaises(ValueError):
            g.edge(pin, 0, "stages", "process:" + pin + "/1", "source:x")
        with self.assertRaises(ValueError):
            g.node("artifact", "app", "0" * 64)

    def test_build(self):
        artifact = dict(sha256=self.sha, traceSha256=self.sha)
        native = dict(path="a", mode="100644", sha256=self.sha)
        header = dict(path="ext/h", sha256=self.sha)
        build = dict(gitInputs={"a": native}, inputs=[native, header, header],
                     systemInputs={"ext/h": self.sha}, compiler=dict(path="cc", sha256=self.sha))
        obj = dict(artifact, nativeSource=native, nativeCompilation=build)
        image = dict(exe="app", sha256=self.sha, artifactHashes={"app": artifact, "obj": obj},
                     jobs=[dict(path="app", inputs=["obj"])], objects=[dict(object="obj")],
                     modules=[], unselectedModules=[])
        events = [dict(index=0, operation="start", process=-1, target="artifact:app", content=self.sha)]
        self.policy["runtimeTrace"] = dict(root="root", events=events, sha256=digest(encode(events)))
        raw, summary = generation(self.policy, self.rpc, {"image": image}, {})
        self.assertTrue(summary["runtimeTracePinned"])
        self.assertEqual(2, sum(row[0] == "system-include"
                                for group in parse(raw)["observations"].values() for row in group))
        self.assertTrue(any(row == ["compiled-from", "artifact:obj", "source:a"]
                            for group in parse(raw)["observations"].values() for row in group))
        native["sha256"] = "0" * 64
        with self.assertRaisesRegex(ValueError, "stale compilation"):
            generation(self.policy, self.rpc, {"image": image}, {})


if __name__ == "__main__":
    unittest.main()
