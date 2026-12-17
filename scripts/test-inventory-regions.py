"""Small in-memory rejection controls for source and region enumeration."""
import unittest

from inventory_regions import enumerate_regions
from inventory_store import digest, nat, string


def blob(payload):
    return nat(len(payload)) + payload


def tree(grammar, length, *items, base=0):
    version = 2 if any(item.startswith(b"\x04") for item in items) else 1
    return (b"NSYN" + nat(version) + string(grammar) + string("pin") + b"\x01\x01"
            + nat(base) + nat(length) + b"\x01" + nat(len(items)) + b"".join(items))


def token(text):
    return b"\0" + blob(text)


def region(grammar, lo, hi, child, mapping=None):
    if mapping is None:
        mapping = b"\x01\0" + nat(hi - lo)
    return b"\x04" + string(grammar) + nat(lo) + nat(hi) + blob(mapping) + blob(child)


def inventory(path, source, grammar=None, raw=b""):
    objects = {}
    if grammar:
        ty = string("syn.EncodedTree")
        objects[f"syn.tree:{grammar}:{digest(source)}"] = (
            b"\x0e\x07" + ty + b"\0\x01\x01" + ty + b"\0\x01\x0e\x0d" + blob(raw))
    ids = {k: digest(v) for k, v in objects.items()}
    steps = [dict(plugin="elaborator:syntax", level="syntax",
                  outputs=[dict(id=k, content=v) for k, v in ids.items()])] if objects else []
    return list(enumerate_regions({path: source}, {path: steps}, ids, objects.__getitem__))


class RegionInventory(unittest.TestCase):
    def test_nonempty_even_with_no_reader(self):
        rows = inventory("asset.unknown", b"")
        self.assertEqual([r["kind"] for r in rows], ["source", "unsupported"])
        self.assertTrue(all(r["owner"] == "asset.unknown" and r["reason"] for r in rows))

    def test_data_reader_has_no_value(self):
        rows = inventory("data.json", b"{}", "json", tree("json", 2, token(b"{}")))
        self.assertTrue(any("missing reader output data.value:json:" in r["reason"] for r in rows))

    def test_hidden_site_and_missing_markdown_table(self):
        source = b"~~~json\n{}\n~~~\n"
        rows = inventory("guide.md", source, "markdown", tree("markdown", len(source), token(source)))
        self.assertIn("source site has no matching syntax region", [r["reason"] for r in rows])
        self.assertIn("missing Markdown document", [r["reason"] for r in rows])

    def test_nested_reused_child_keeps_both_occurrences(self):
        child = tree("css", 1, token(b"x"))
        middle = tree("javascript", 2, region("css", 0, 1, child), region("css", 1, 2, child))
        raw = tree("html", 2, region("javascript", 0, 2, middle))
        rows = inventory("example.html", b"xx", "html", raw)
        claims = [r["statement"] for r in rows if r["kind"] == "semantics"]
        self.assertEqual(len(set(claims)), 3)
        self.assertFalse(any(r["kind"] == "unsupported" for r in rows))

    def test_equal_length_map_and_boundary_attacks(self):
        child = tree("css", 1, token(b"x"))
        for item in (region("css", 1, 2, child), region("html", 0, 1, child),
                     region("css", 0, 1, child, b"\0"), region("css", 0, 1, child, b"\x01\0\x01\0"),
                     region("css", 0, 1, tree("css", 1, token(b"y")))):
            with self.subTest(item=item):
                rows = inventory("h.html", b"x", "html", tree("html", 1, item))
                self.assertTrue(any(r["kind"] == "unsupported" for r in rows))

    def test_escape_cannot_hide_different_child_semantics(self):
        child = tree("css", 1, token(b"y"))
        mapped = region("css", 0, 1, child, b"\x01\x01\x01\x01x")
        rows = inventory("h.html", b"x", "html", tree("html", 1, mapped))
        self.assertIn("escape interpretation unproved", [r["reason"] for r in rows])


if __name__ == "__main__":
    unittest.main()
