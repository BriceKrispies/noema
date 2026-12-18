"""An independently pinned build can only extend the matching generation."""
import unittest
from copy import deepcopy

from inventory_audit import encode, parse
from inventory_ownership import generation
from inventory_products import supplement
from inventory_store import digest


class Products(unittest.TestCase):
    def setUp(self):
        self.sha = digest(b"product")
        names = ["Cargo.toml", "Cargo.lock", "src/lib.rs"]
        hashes = [digest(b"cli"), self.sha, "absent"]
        policy = dict(sourceRoles=None, runtimeTrace=None, exclusions=["corpus/", "docs/", "projects/"],
                      files=len(names), root="r", toolHashes=hashes, tools=dict(executable=hashes[0]),
                      tree="a" * 40, commit="b" * 40)
        entries = [dict(path=p, source="src:" + p, sourceContent=digest(p.encode()), mode="100644",
                        sha256=self.sha, gitBlob="c" * 40, steps=[]) for p in names]
        miss = dict(kind="blob", path="docs/input", mode="", gitBlob="")
        self.origin = digest(b"reader")
        entries[-1]["steps"] = [dict(id="step", content=self.origin, plugin="syntax", reads=[miss, miss],
                                     outputs=[dict(id="rust", content=self.sha)])]
        self.rpc = dict(entries=entries, root="r", rootContent=digest(b"root"), toolHashes=hashes, revision=2,
                        snapshot=digest(b"base"), tool="worker", toolContent=digest(b"worker"))
        self.base, summary = generation(policy, self.rpc, {}, {})
        self.doc = dict(snapshot=self.rpc["snapshot"], root="r", policy=policy, policySha256=digest(encode(policy)),
                        toolHashes=hashes, ownership=summary)
        self.owner = dict(path=names[-1], tree="rust", content=self.sha, source=entries[-1]["source"], mode="100644")
        records = [dict(path=k, sha256=self.sha) for k in names]
        self.binary = dict(root="bin", manifest=names[0], lock=names[1], lockSha256=self.sha,
                           sources=records[-1:], installed=dict(path=".lake/build/bin/parse",
                           sha256=self.sha, traceSha256=self.sha, inputs=records),
                           units={"bin": dict(role="target", products={"exe": self.sha}, dependencies=["lib"]),
                                  "lib": dict(role="host", outputs={"header": self.sha}, dependencies=[])})
        self.owner["configurations"] = [dict(binarySha256=digest(encode(self.binary)))]

    def test_join(self):
        data = supplement(self.base, self.doc, [self.binary], [self.owner], rpc=self.rpc)
        records = [r for rows in data["observations"].values() for r in rows]
        self.assertIn(["registered-image", "tool:registered/1", "artifact:bin/parse"], records)
        self.assertEqual(sum(r[0] == "build-input" for r in records), 1)
        self.assertEqual(sum(r[0] == "built-by" for r in records), 2)
        self.assertNotIn("runs", {r[0] for r in records})

    def test_repinning_a_graph_cannot_replace_the_store_projection(self):
        def reject(graph, why):
            raw = encode(graph)
            totals = dict(sha256=digest(raw), nodes=len(graph["nodes"]),
                          occurrences=sum(map(len, graph["observations"].values())),
                          crossingEdges=len(graph["crossings"]))
            doc = dict(self.doc, ownership=dict(self.doc["ownership"], **totals))
            with self.assertRaisesRegex(ValueError, why):
                supplement(raw, doc, [self.binary], [self.owner], rpc=self.rpc)

        for key in ("source:Cargo.toml", "object:rust", "reader:step", "tool:worker", "tool:registered/0"):
            graph = parse(self.base)
            graph["nodes"][key]["content"] = digest(b"substituted")
            with self.subTest(key=key):
                reject(graph, "stale ownership endpoint")
        graph = parse(self.base)
        graph["nodes"]["object:extra"] = graph["nodes"]["object:rust"]
        reject(graph, "foreign ownership endpoint")
        graph = parse(self.base)
        graph["observations"][self.origin].pop(2)
        graph["crossings"].pop()
        reject(graph, "ordered ownership occurrences")
        graph = parse(self.base)
        graph["observations"][self.origin].reverse()
        reject(graph, "ordered ownership occurrences")
        graph = parse(self.base)
        graph["observations"][digest(b"foreign")] = [graph["observations"][self.origin][-1]]
        reject(graph, "foreign ownership occurrence")
        graph = parse(self.base)
        graph["crossings"][1] = graph["crossings"][0]
        reject(graph, "exclusion crossings")
        graph = parse(self.base)
        graph["observations"][self.doc["ownership"]["generation"]].pop()
        reject(graph, "ordered ownership occurrences")

    def test_product_requires_role_scope_and_configuration(self):
        records = {}
        for item in self.binary["installed"]["inputs"]:
            row = dict(mode="100644", sha256=self.sha, roles=["authored"], basis=dict(authored=item))
            records[item["path"]] = row

        def join(release, products):
            manifest = dict(schema=1, configurationSha256=self.doc["policySha256"], products=products,
                            release=release, sources=records)
            pin = digest(encode(manifest))
            policy = dict(self.doc["policy"], sourceRoles=manifest)
            raw, ownership = generation(policy, self.rpc, {}, {}, pin)
            doc = dict(self.doc, policy=policy, policySha256=digest(encode(policy)), ownership=ownership)
            return supplement(raw, doc, [self.binary], [self.owner], pin, rpc=self.rpc)

        products = [digest(encode(self.binary))]
        self.assertTrue(join(sorted(records), products)["observations"])
        with self.assertRaisesRegex(ValueError, "configuration"):
            join(sorted(records), [digest(b"other cfg")])
        for omitted in records:
            with self.subTest(omitted=omitted), self.assertRaisesRegex(ValueError, "release scope"):
                join(sorted(records.keys() - {omitted}), products)

    def test_reject(self):
        other = digest(b"other")
        stale = deepcopy(self.binary)
        stale["installed"]["inputs"][0]["sha256"] = other
        detached = deepcopy(self.binary)
        detached["units"]["bin"]["dependencies"] = []
        for doc, binaries, owners in [
                (dict(self.doc, snapshot="candidate"), [self.binary], [self.owner]),
                (dict(self.doc, toolHashes=[other]), [self.binary], [self.owner]),
                (self.doc, [self.binary], []), (self.doc, [self.binary], [dict(self.owner, content=other)]),
                (self.doc, [self.binary], [dict(self.owner, configurations=[])]),
                (self.doc, [self.binary], [dict(self.owner, configurations=[dict(binarySha256=other)])]),
                (self.doc, [self.binary, self.binary], [self.owner]),
                (self.doc, [stale], [self.owner]), (self.doc, [detached], [self.owner])]:
            with self.subTest(binaries=len(binaries)), self.assertRaises(ValueError):
                supplement(self.base, doc, binaries, owners, rpc=self.rpc)


if __name__ == "__main__":
    unittest.main()
