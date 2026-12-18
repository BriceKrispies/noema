"""Run with python -B scripts/test-cargo-requirements.py (WG-7171)."""
from copy import deepcopy
import unittest

from cargo_requirements import project, verify

PATH = "workspace/pkg/Cargo.toml"
WIN = [("windows", None), ("target_arch", "x86_64")]
WEB = [["target_arch", "wasm32"]]
PKG = b'[package]\nname="host"\nversion="0.1.0"\nedition="2021"\n'
DOC = PKG + b"""
[features]
default = ["base"]
base = ["extra", "dep:ui"]
extra = ["base"]
view = ["dep:panel"]
[dependencies]
core = { version="=1.0.0", default-features=false, features=["b","a"] }
ui = { path="../ui", optional=true }
panel = { path="./view", optional=true }
plain = { version="=2.0.0", optional=true }
[target.'cfg(all(windows, not(target_arch = "wasm32")))'.dependencies]
native = "=3.0.0"
[target.'cfg(any(target_arch = "wasm32", target_os = "macos"))'.dependencies]
bridge = "=4.0.0"
"""


def requirement(name, version=None, path=None, default=True, features=()):
    return dict(name=name, version=version, manifest=path, defaultFeatures=default, features=list(features))


class Requirements(unittest.TestCase):
    def test_order_recursive_closure_and_explicit_selection(self):
        core = requirement("core", "1.0.0", default=False, features=["b", "a"])
        expected = dict(features=["base", "default", "extra"], activatedDependencies=["ui"],
                        requirements=[core, requirement("ui", path="workspace/ui/Cargo.toml"),
                                      requirement("native", "3.0.0")])
        self.assertEqual(verify(PATH, DOC, WIN, True, [], expected), expected)
        view = project(PATH, DOC, WEB, False, ["view", "plain"])
        self.assertEqual(view, dict(features=["plain", "view"], activatedDependencies=["panel", "plain"],
                                    requirements=[core, requirement("panel", path="workspace/pkg/view/Cargo.toml"),
                                                  requirement("plain", "2.0.0"), requirement("bridge", "4.0.0")]))
        self.assertEqual(project(PATH, DOC, WIN, False, ["default"]), expected)

    def test_inactive_target_still_has_an_activated_terminal(self):
        doc = PKG + b'[features]\nf=["dep:x"]\n[target."cfg(windows)".dependencies]\nx={optional=true,version="=1.0.0"}'
        self.assertEqual(project(PATH, doc, WEB, False, ["f"]),
                         dict(features=["f"], activatedDependencies=["x"], requirements=[]))

    def test_stale_flags_platform_features_and_claim_shape(self):
        baseline = project(PATH, DOC, WIN, True, [])
        for facts, defaults, requested in ((WIN, False, []), (WEB, True, []), (WIN, True, ["view"])):
            with self.subTest(facts=facts, defaults=defaults, requested=requested), self.assertRaises(ValueError):
                verify(PATH, DOC, facts, defaults, requested, baseline)
        for field, value in (("features", []), ("activatedDependencies", []), ("unknown", True),
                             ("requirements", baseline["requirements"][::-1])):
            with self.subTest(field=field), self.assertRaises(ValueError):
                verify(PATH, DOC, WIN, True, [], dict(baseline, **{field: value}))
        changed = deepcopy(baseline)
        changed["requirements"][0]["defaultFeatures"] = 0
        with self.assertRaises(ValueError):
            verify(PATH, DOC, WIN, True, [], changed)
        for raw in (DOC.replace(b"=false", b"=true"), DOC.replace(b'"b","a"', b'"a","b"'),
                    DOC.replace(b"../ui", b"../sibling")):
            with self.assertRaises(ValueError):
                verify(PATH, raw, WIN, True, [], baseline)

    def test_unsupported_inactive_rules_aliases_and_escapes(self):
        for suffix in (b'[dependencies]\nx={path="../../.."}', b'[dependencies]\nx={path="."}',
                       b'[dependencies]\nx={path="/other"}', b'[dependencies]\nx={path="C:/other"}',
                       b'[dependencies]\nx={path="../a"}\ny={path="../A"}',
                       b'[dependencies]\na-b="=1.0.0"\na_b="=1.0.0"',
                       b'[dependencies]\nx={package="alias",version="=1.0.0"}',
                       b'[target."cfg(unix)".dependencies]\nx="^1.0.0"',
                       b'[target."cfg(any(windows, test))".dependencies]\nx="=1.0.0"',
                       b'[target."cfg(not(windows, unix))".dependencies]\nx="=1.0.0"',
                       b'[target."cfg(windows)junk".dependencies]\nx="=1.0.0"',
                       b'[features]\nf=["dep:missing"]', b'[features]\nf=["other/feature"]',
                       b'[build-dependencies]\nx="=1.0.0"', b'[workspace]\nmembers=["x"]'):
            with self.subTest(suffix=suffix), self.assertRaises(ValueError):
                project(PATH, PKG + suffix, WIN, True, [])

    def test_input_validation_and_suppressed_implicit_feature(self):
        for path, facts, defaults, requested in ((PATH, WIN, False, ["ui"]), (PATH, WIN, 1, []),
                                                 (PATH, [("feature", "f")], False, []),
                                                 ("../Cargo.toml", WIN, True, [])):
            with self.assertRaises(ValueError):
                project(path, DOC, facts, defaults, requested)


if __name__ == "__main__":
    unittest.main()
