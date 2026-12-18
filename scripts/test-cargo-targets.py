"""Run with python -B scripts/test-cargo-targets.py (WG-7171)."""
import unittest

import cargo_requirements
from cargo_targets import project, verify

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


if __name__ == "__main__":
    unittest.main()
