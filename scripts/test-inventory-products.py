"""An independently pinned build can only extend the matching generation."""
import unittest
from copy import deepcopy

from inventory_audit import encode, parse
from inventory_ownership import Graph
from inventory_products import supplement
from inventory_roles import role_summary
from inventory_store import digest


class Products(unittest.TestCase):
    def setUp(self):
        self.sha = digest(b"product")
        g = Graph()
        policy = dict(sourceRoles=None)
        subject = dict(snapshot="base", root="r", policy=digest(encode(policy)))
        generation = digest(encode(subject))
        g.node("generation", "r", generation)
        g.node("tool", "registered/1", self.sha)
        g.node("object", "rust", self.sha)
        names = ["Cargo.toml", "Cargo.lock", "src/lib.rs"]
        for name in names:
            g.node("source", name, self.sha, sha256=self.sha, source="src", mode="100644", classification=None)
        self.base = encode(dict(subject=subject, nodes=g.nodes, observations=g.events))
        self.doc = dict(snapshot="base", root="r", policy=policy, policySha256=subject["policy"],
                        toolHashes=["absent", self.sha],
                        ownership=dict(sha256=digest(self.base), generation=generation, **role_summary(None, None)))
        self.owner = dict(path=names[-1], tree="rust", content=self.sha, source="src", mode="100644")
        records = [dict(path=k, sha256=self.sha) for k in names]
        self.binary = dict(root="bin", manifest=names[0], lock=names[1], lockSha256=self.sha,
                           sources=records[-1:], installed=dict(path=".lake/build/bin/parse",
                           sha256=self.sha, traceSha256=self.sha, inputs=records),
                           units={"bin": dict(role="target", products={"exe": self.sha}, dependencies=["lib"]),
                                  "lib": dict(role="host", outputs={"header": self.sha}, dependencies=[])})
        self.owner["configurations"] = [dict(binarySha256=digest(encode(self.binary)))]

    def test_join(self):
        data = supplement(self.base, self.doc, [self.binary], [self.owner])
        records = [r for rows in data["observations"].values() for r in rows]
        self.assertIn(["registered-image", "tool:registered/1", "artifact:bin/parse"], records)
        self.assertEqual(sum(r[0] == "build-input" for r in records), 1)
        self.assertEqual(sum(r[0] == "built-by" for r in records), 2)
        self.assertNotIn("runs", {r[0] for r in records})

    def test_product_requires_role_scope_and_configuration(self):
        graph = parse(self.base)
        records = {}
        for item in self.binary["installed"]["inputs"]:
            row = dict(mode="100644", sha256=self.sha, roles=["authored"], basis=dict(authored=item))
            records[item["path"]] = graph["nodes"]["source:" + item["path"]]["classification"] = row

        def join(release, products):
            manifest = dict(schema=1, configurationSha256=self.doc["policySha256"], products=products,
                            release=release, sources=records)
            pin = digest(encode(manifest))
            policy = dict(self.doc["policy"], sourceRoles=manifest)
            key = graph["subject"]["policy"] = digest(encode(policy))
            identity = graph["nodes"]["generation:r"]["content"] = digest(encode(graph["subject"]))
            raw = encode(graph)
            ownership = dict(sha256=digest(raw), generation=identity, **role_summary(manifest, pin))
            doc = dict(self.doc, policy=policy, policySha256=key, ownership=ownership)
            return supplement(raw, doc, [self.binary], [self.owner], pin)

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
                supplement(self.base, doc, binaries, owners)


if __name__ == "__main__":
    unittest.main()
