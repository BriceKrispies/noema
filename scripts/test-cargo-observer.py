"""WG-7171. In-memory Cargo metadata rejection controls, no compiler or source execution."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import cargo_observer as observer
from inventory_store import digest


class CargoObserver(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.cargo = Path(folder.name).resolve() / "cargo.exe"
        self.cargo.write_bytes(b"fixture only")
        self.pin = digest(self.cargo.read_bytes())
        self.sources = {"crates/.cargo/config.toml": b"must not be read",
                        "crates/a/src/lib.rs": b"not to be copied",
                        "crates/b/src/lib.rs": b"nor this"}
        self.packages = []
        for name in ("b", "a"):
            manifest = f"crates/{name}/Cargo.toml"
            text = ('[package]\nname = "' + name + '"\nversion = "1.2.3"\nedition = "2021"\n'
                    '[lib]\npath = "src/lib.rs"\n[dependencies]\n')
            if name == "a":
                text += 'b = { path = "../b" }\n'
            self.sources[manifest] = text.encode()
            self.packages.append(dict(name=name, manifest=manifest, edition="2021", version="1.2.3",
                                      library=f"crates/{name}/src/lib.rs",
                                      dependencies=[["b", "crates/b/Cargo.toml"]] if name == "a" else []))
        self.alter = lambda p: None
        self.calls = []

    def metadata(self, args, *, cwd, env, stdin, **kwargs):
        self.calls.append(args)
        self.assertEqual(args[:-1], [self.cargo, "metadata", "--no-deps", "--format-version",
                                     "1", "--frozen", "--manifest-path"])
        self.assertEqual(stdin, subprocess.DEVNULL)
        self.assertNotIn("RUSTC_WRAPPER", env)
        self.assertNotIn("CARGO_BUILD_RUSTC", env)
        self.assertEqual(env["CARGO_NET_OFFLINE"], "true")
        self.assertTrue(Path(env["CARGO_HOME"]).is_relative_to(cwd))
        root, manifest = cwd / "tree", args[-1]
        paths = {f.relative_to(root).as_posix(): f.read_bytes() for f in root.rglob("*") if f.is_file()}
        self.assertEqual(paths, {k: v if k.endswith("Cargo.toml") else b""
                                 for k, v in self.sources.items() if ".cargo/" not in k})
        name = manifest.parent.name
        target = dict(name=name, kind=["lib"], crate_types=["lib"], edition="2021",
                      src_path=str(manifest.parent / "src/lib.rs"))
        dep = dict(name="b", kind=None, target=None, rename=None, optional=False, source=None,
                   registry=None, features=[], uses_default_features=True, req="*",
                   path=str(manifest.parent / "../b"))
        p = dict(name=name, version="1.2.3", edition="2021", id="local", source=None, features={},
                 manifest_path=str(manifest), targets=[target], dependencies=[dep] if name == "a" else [])
        self.alter(p)
        doc = dict(version=1, resolve=None, packages=[p], workspace_members=["local"])
        return subprocess.CompletedProcess(args, 0, json.dumps(doc).encode(), b"")

    def compare(self):
        with patch.object(observer, "_private_tree", side_effect=tempfile.TemporaryDirectory), \
                patch.object(observer.subprocess, "run", self.metadata):
            return observer.compare(self.cargo, self.pin, self.packages, self.sources)

    def test_normalized_reordered_projection_is_isolated(self):
        with patch.dict(os.environ, RUSTC_WRAPPER="bad", CARGO_BUILD_RUSTC="bad"):
            self.assertEqual(self.compare(), list(reversed(self.packages)))
        self.assertEqual(len(self.calls), 2)

    def test_ambient_project_or_user_configuration_is_refused(self):
        with patch.object(observer.os.path, "lexists", side_effect=lambda p: p.name == "config.toml"):
            with self.assertRaisesRegex(ValueError, "configuration-free"):
                observer._private_tree()

    def test_pin_and_missing_library_stop_before_launch(self):
        self.cargo.write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError, "pin"):
            self.compare()
        self.pin = digest(self.cargo.read_bytes())
        del self.sources["crates/b/src/lib.rs"]
        with self.assertRaises(ValueError):
            self.compare()
        self.assertFalse(self.calls)

    def test_path_escape_or_hidden_manifest_behavior_never_reaches_cargo(self):
        manifest = "crates/a/Cargo.toml"
        original = self.sources[manifest]
        for bad in (b'path = "../../../outside"', b'path = "C:/outside"', b'path = "/outside"',
                    b'path = "../b", optional = true', b'path = "../b", package = "alias"'):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                self.sources[manifest] = original.replace(b'path = "../b"', bad)
                self.compare()
        self.sources[manifest] = original + b'[workspace]\nmembers = ["../../outside"]\n'
        with self.assertRaises(ValueError):
            self.compare()
        self.sources[manifest] = original
        self.sources["crates/b/build.rs"] = b"fn main() {}"
        with self.assertRaises(ValueError):
            self.compare()
        self.assertFalse(self.calls)

    def test_all_metadata_edges_and_unsupported_modes_are_checked(self):
        mutations = [dict(optional=True), dict(kind="build"), dict(kind="dev"), dict(req="^1"),
                     dict(rename="alias"), dict(target="cfg(unix)"), dict(features=["extra"]),
                     dict(uses_default_features=False), dict(source="registry+invalid"),
                     dict(name="other"), dict(path=str(self.cargo.parent))]
        for change in mutations:
            self.alter = lambda p: p["dependencies"][0].update(change)
            with self.subTest(change=change), self.assertRaises(ValueError):
                self.compare()

    def test_mismatched_or_extra_targets_and_missing_edges(self):
        for mutate in (lambda p: p.update(version="1.2.4"), lambda p: p.update(name="wrong"),
                       lambda p: p.update(edition="2024"), lambda p: p["dependencies"].clear(),
                       lambda p: p["targets"].append(p["targets"][0]),
                       lambda p: p["targets"][0].update(kind=["bin"]),
                       lambda p: p["targets"][0].update(src_path=p["manifest_path"])):
            self.alter = mutate
            with self.subTest(mutate=mutate), self.assertRaises(ValueError):
                self.compare()


if __name__ == "__main__":
    unittest.main()
