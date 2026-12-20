"""Independent graph controls for WG-7275. Run with python -B."""
import json
import unittest

from translation_blockers import explain


def body(path, deps=(), refs=(), refused=False):
    return dict(path=path, crate="sample", kind="body", status="refused" if refused else "translated",
                dependencies=list(deps), references=list(refs), items=[], traits=[],
                definitions=[] if refused else ["def." + path],
                refusals=[dict(name="unsupported", detail="test")] if refused else [])


def encode(*rows):
    refused = sum(r["status"] == "refused" for r in rows)
    return json.dumps(dict(schema="noema.rust.account.v1", scope="local-translation",
                           totals=dict(bodies=len(rows), translated=len(rows)-refused,
                                       refused=refused, unselected_instances=0), rows=rows)).encode()


class Witnesses(unittest.TestCase):
    def test_shortest_path_through_cycle_and_definition_edge(self):
        rows = [body("root", ["b", "a"]), body("a", ["root"], ["def.c"]),
                body("b", ["c"]), body("c", ["d"]), body("d", refused=True),
                body("other", ["lost"])]
        a = explain(encode(*rows), "root")
        self.assertEqual(a["reached"], ["a", "b", "c", "d", "root"])
        self.assertEqual(a["blockers"], [dict(kind="refused", target="d",
                         detail="unsupported: test", via=["root", "a", "c", "d"])])
        self.assertEqual(a["blockers"], explain(encode(*reversed(rows)), "root")["blockers"])

    def test_unresolved_obligations_are_distinct(self):
        a = body("first", ["gone"], ["gone"])
        a.update(items=["gone"], traits=["gone"])
        report = encode(a)
        blocks = explain(report, "first")["blockers"]
        self.assertEqual({b["kind"] for b in blocks},
                         {"missing-body", "unresolved-definition", "unresolved-item", "unresolved-trait"})
        self.assertTrue(all(b["via"] == ["first"] for b in blocks))
        with self.assertRaisesRegex(ValueError, "unknown root"):
            explain(report, "gone")

    def test_invalid_inventories(self):
        a, b = body("a"), body("b")
        b["definitions"] = a["definitions"]
        for data in (encode(a, a), encode(a, b), encode(a).replace(b'"bodies": 1', b'"bodies": 0'),
                     encode(a).replace(b'"translated"', b'"refused"'),
                     encode(a).replace(b'"a"', b'""'), b'{"rows":[],"rows":[]}'):
            with self.assertRaises(ValueError):
                explain(data, "a")

    def test_no_universal_verdict_from_absence_of_blockers(self):
        report = explain(encode(body("loop", ["loop"])), "loop")
        self.assertEqual(report["blockers"], [])
        self.assertEqual(report["scope"], "reported-dependencies")
        self.assertNotIn("verified", report)


if __name__ == "__main__":
    unittest.main()
