"""Run with python -B scripts/test-cargo-targets.py (WG-7171)."""
import unittest
from copy import deepcopy

import cargo_items
import cargo_requirements
from cargo_targets import project, syntax_tree, verify
from inventory_store import nat, string

MANIFEST = "pkg/Cargo.toml"
PKG = b'[package]\nname="my-tool"\nversion="0.1.0"\nedition="2021"\n'
BIN = b'[[bin]]\nname="my-tool"\npath="src/main.rs"\n'


def files(*names):
    return [MANIFEST, *("pkg/" + name for name in names)]


class CargoTargets(unittest.TestCase):
    def test_default_and_explicit_binary(self):
        inventory = files("src/main.rs", "src/helper.rs")
        expected = [dict(name="my-tool", kind="bin", path="pkg/src/main.rs")]
        for raw in (PKG, PKG + BIN):
            self.assertEqual(verify(inventory, MANIFEST, raw, expected), expected)
            self.assertEqual(cargo_requirements.project(MANIFEST, raw, [], False, [])["requirements"], [])
        self.assertEqual(project(files("src/lib.rs"), MANIFEST, PKG),
                         [dict(name="my_tool", kind="lib", path="pkg/src/lib.rs")])

    def test_declared_order_then_sorted_automatic_targets(self):
        raw = (PKG + b'[lib]\ncrate-type=["rlib"]\nname="custom"\npath="../shared/lib.rs"\n'
               b'[[bin]]\nname="z"\npath="src/bin/renamed.rs"\n' + BIN)
        inventory = files("examples/zed.rs", "src/bin/b.rs", "src/main.rs", "examples/a.rs",
                          "src/bin/renamed.rs", "src/bin/a.rs") + ["shared/lib.rs", "sibling/tests/x.rs"]
        expected = [
            dict(name="custom", kind="rlib", path="shared/lib.rs"),
            dict(name="z", kind="bin", path="pkg/src/bin/renamed.rs"),
            dict(name="my-tool", kind="bin", path="pkg/src/main.rs"),
            dict(name="a", kind="bin", path="pkg/src/bin/a.rs"),
            dict(name="b", kind="bin", path="pkg/src/bin/b.rs"),
            dict(name="a", kind="example", path="pkg/examples/a.rs"),
            dict(name="zed", kind="example", path="pkg/examples/zed.rs"),
        ]
        self.assertEqual(project(inventory, MANIFEST, raw), expected)
        for claim in (expected[:-1], expected[::-1], expected + expected[:1],
                      [dict(expected[0], path="pkg/src/main.rs"), *expected[1:]]):
            with self.assertRaises(ValueError):
                verify(inventory, MANIFEST, raw, claim)

    def test_unaccounted_or_aliased_sources(self):
        for extra in ("build.rs", "tests/new.rs", "benches/new.rs", "examples/nested/main.rs",
                      "src/bin/nested/main.rs", "src/bin/README", "SRC/BIN/tool.rs",
                      "src/main.rs", "Src/main.rs", "src/bin/MY_tool.rs", "cargo.toml"):
            with self.subTest(extra=extra), self.assertRaises(ValueError):
                project(files("src/main.rs", extra), MANIFEST, PKG)
        for inventory in ([], files(), ["pkg/src/main.rs"]):
            with self.assertRaises(ValueError):
                project(inventory, MANIFEST, PKG)

    def test_unsupported_declarations_and_missing_paths(self):
        for extra in (b'[[bin]]\nname="x"\n', b'[[bin]]\nname="x"\npath="../../main.rs"\n',
                      b'[[bin]]\nname="x"\npath="missing.rs"\n', BIN + BIN,
                      BIN + b'[[bin]]\nname="alternate"\npath="./src/main.rs"\n',
                      BIN + b'required-features=["feature"]\n', b'[lib]\nname="bad-name"\n',
                      b'[lib]\ncrate-type=["cdylib"]\n', b'[lib]\npath="alt.rs"\n',
                      b'[[bin]]\nname="other"\npath="alt.rs"\n'):
            with self.subTest(extra=extra), self.assertRaises(ValueError):
                project(files("src/main.rs", "src/lib.rs", "alt.rs"), MANIFEST, PKG + extra)


def syntax(*children):
    """Small lossless NSYN fixture. Production independently replays the parser."""
    source, kinds = bytearray(), [""]

    def node(item):
        if isinstance(item, str):
            data = item.encode()
            source.extend(data)
            return nat(2) + nat(len(data)) + data
        kind, *parts = item
        kinds.append(kind)
        return nat((len(kinds) - 1) * 4 + 1) + nat(len(parts)) + b"".join(map(node, parts))

    body = node(("source_file", *children))
    raw = (b"NSYN" + nat(1) + string("rust") + string("pin") + nat(14) + nat(len(kinds))
           + nat(0) + nat(len(source)) + body)
    return bytes(source), syntax_tree(raw, source, kinds)


class ItemSelection(unittest.TestCase):
    def setUp(self):
        self.entry, self.child = "pkg/src/main.rs", "pkg/src/outer/child.rs"
        self.sources = {MANIFEST: PKG + b'[features]\nextra = []\n'}
        self.trees = {}
        self.probe = dict(target="native", version="host: native\n", facts=[["windows", None]])
        self.binary = dict(manifest=MANIFEST, target=dict(path=self.entry), root="root",
                           selection=dict(manifest=MANIFEST, facts=[["windows", None]], defaults=True, requested=[]),
                           configuration=dict(target="native", compilerVersion=["host: native"], features=[],
                                              activatedDependencies=[], requirements=[]),
                           units={"root": dict(features=[], declaredFeatures=["extra"])},
                           sources=[dict(path=self.entry), dict(path=self.child)])
        self.external = ("mod_item", "mod ", ("identifier", "child"), ";")
        self.outer = ("mod_item", "mod ", ("identifier", "outer"),
                      ("declaration_list", "{", self.external, "}"))
        self.put(self.entry, self.outer)
        self.fn = ("function_item", "fn ", ("identifier", "f"), "() {}")
        inline = ("mod_item", "mod ", ("identifier", "sys"), ("declaration_list", "{", self.fn, "}"))
        self.put(self.child, ("attribute_item", "#[cfg(all(windows, not(feature=\"extra\")))]"),
                 inline, ("attribute_item", "#[cfg(not(windows))]"), inline)

    def put(self, path, *items):
        self.sources[path], self.trees[path] = syntax(*items)

    def select(self):
        return cargo_items.select(self.binary, self.sources, self.trees, self.probe)

    def test_cfg_selection_and_nested_module_ownership(self):
        rows = self.select()[self.child]["declarations"]
        self.assertEqual([r["active"] for r in rows], [True, True, False, False])
        self.assertEqual(rows[1]["module"], ["outer", "child", "sys"])
        self.assertEqual((rows[1]["name"], rows[1]["parentStart"]), ("f", rows[0]["start"]))
        self.binary["selection"]["requested"] = ["extra"]
        self.binary["configuration"]["features"] = ["extra"]
        self.binary["units"]["root"]["features"] = ["extra"]
        self.assertFalse(any(row["active"] for row in self.select()[self.child]["declarations"]))

    def test_reject_candidate_flags_and_missing_feature_provenance(self):
        for field, change in (("selection", dict(facts=[["unix", None]])),
                              ("configuration", dict(target="different")),
                              ("configuration", dict(compilerVersion=["host: other"])),
                              ("configuration", dict(features=["extra"])),
                              ("units", dict(root=dict(features=[], declaredFeatures=[])))):
            candidate = deepcopy(self.binary)
            candidate[field].update(change)
            with self.subTest(change=change), self.assertRaises(ValueError):
                cargo_items.select(candidate, self.sources, self.trees, self.probe)
        for attr in ('#[cfg(feature="unbound")]', '#[cfg(any(windows, injected))]',
                     '#[cfg_attr(windows, path="other.rs")]', '#[path="other.rs"]',
                     '#[cfg(not(windows, unix))]', '#[custom]'):
            self.put(self.child, ("attribute_item", attr), self.fn)
            with self.subTest(attr=attr), self.assertRaises(ValueError):
                self.select()

    def test_refuse_missing_extra_ambiguous_and_macro_modules(self):
        for children in ((), (self.outer, self.outer), (("macro_invocation", "make_module!{}"),),
                         (("inner_attribute_item", "#![cfg(unix)]"), self.outer)):
            self.put(self.entry, *children)
            with self.subTest(children=children), self.assertRaises(ValueError):
                self.select()
        self.put(self.entry, self.outer)
        self.sources["pkg/src/outer/child/mod.rs"] = b""
        with self.assertRaisesRegex(ValueError, "ambiguous"):
            self.select()
        del self.sources["pkg/src/outer/child/mod.rs"]
        del self.trees[self.child]
        self.binary["sources"].pop()
        with self.assertRaisesRegex(ValueError, "unobserved"):
            self.select()


if __name__ == "__main__":
    unittest.main()
