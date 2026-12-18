"""WG-7171. In-memory Cargo metadata rejection controls, no compiler or source execution."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import cargo_observer as observer
import cargo_products
import cargo_requirements
import cargo_targets
from inventory_audit import encode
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

    def test_native_cfg_probe_rejects_unpinned_compiler_and_ignores_ambient_flags(self):
        rustc = self.cargo.with_name("rustc.exe")
        rustc.write_bytes(b"compiler")
        version = b"rustc 1.0\nhost: x86_64-unknown-linux-gnu\n"
        cfg = (b'unix\ntarget_os="linux"\ntarget_arch="x86_64"\ntarget_vendor="unknown"\n'
               b'target_env="gnu"\ntarget_pointer_width="64"\n')
        calls = []

        def run(args, *, env, **kwargs):
            self.assertEqual(args[0], rustc)
            self.assertFalse(set(env) & {"RUSTFLAGS", "CARGO_BUILD_TARGET", "RUSTC_WRAPPER"})
            calls.append(args[1:])
            return subprocess.CompletedProcess(args, 0, version if args[1:] == ["-vV"] else cfg, b"")

        with patch.object(observer, "_private_tree", side_effect=tempfile.TemporaryDirectory), \
                patch.object(observer.subprocess, "run", run), \
                patch.dict(os.environ, RUSTFLAGS="--cfg windows", CARGO_BUILD_TARGET="other", RUSTC_WRAPPER="fake"):
            with self.assertRaisesRegex(ValueError, "pin mismatch"):
                observer.native_probe(rustc, self.pin)
            self.assertFalse(calls)
            probe = observer.native_probe(rustc, digest(b"compiler"))
        self.assertEqual(calls, [["-vV"], ["--print", "cfg"]])
        self.assertIn(["unix", None], probe["facts"])
        self.assertNotIn(["windows", None], probe["facts"])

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


def cargo_dep(*paths):
    data = b"\x01\x00\x00\x00\xff\x01" + len(paths).to_bytes(4, "little")
    for base, label in paths:
        name = str(Path(label)).encode()
        data += bytes([base]) + len(name).to_bytes(4, "little") + name + b"\x00"
    return data + bytes(4)


def archive(*members):
    data = b"!<arch>\n"
    for name, payload in members:
        data += f"{name:<16}{0:<12}{0:<6}{0:<6}{644:<8}{len(payload):<10}".encode() + bytes([96, 10])
        data += payload + b"\n" * (len(payload) % 2)
    return data


class ProductionBinary(unittest.TestCase):
    """Synthetic producer files. Only the Lake hash oracle is stubbed."""

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.repo = Path(directory.name).resolve()
        self.sources = {
            "pkg/Cargo.toml": b'[package]\nname="app"\nversion="1.0.0"\nedition="2021"\n',
            "pkg/Cargo.lock": b'version=4\n[[package]]\nname="app"\nversion="1.0.0"\n',
            "pkg/src/main.rs": b"mod helper;\nfn main() {}",
            "pkg/src/helper.rs": b"pub fn f() {}"}
        for name, data in self.sources.items():
            path = self.repo / name
            path.parent.mkdir(exist_ok=True, parents=True)
            path.write_bytes(data)
        folder = self.repo / "pkg"
        self.release = folder / "target/release"
        self.release.mkdir(parents=True)
        info = dict(outputs={"a": dict(success=True, stdout="host: x86_64-unknown-linux-gnu\n"),
                             "b": dict(success=True, stdout='target_os="linux"\ntarget_arch="x86_64"\n'
                                       'target_vendor="unknown"\ntarget_env="gnu"\ntarget_pointer_width="64"\n')})
        (folder / "target/.rustc_info.json").write_bytes(encode(info))
        self.query = dict(manifest="pkg/Cargo.toml", facts=cargo_requirements.host_configuration(info)[1],
                          defaults=True, requested=[])
        suffix = "0" * 16
        fp = self.release / ".fingerprint" / ("app-" + suffix)
        fp.mkdir(parents=True)
        (fp / "bin-app").write_bytes(b"1234567890abcdef")
        self.cargo_dep = fp / "dep-bin-app"
        self.cargo_dep.write_bytes(cargo_dep((0, "src/helper.rs"), (0, "src/main.rs")))
        self.record = fp / "bin-app.json"
        self.fingerprint = dict(features="[]", declared_features='["extra"]', rustc=1, deps=[],
                                profile=1, rustflags=[], compile_kind=0, local=[dict(CheckDepInfo=dict(
                                    dep_info=str((fp / "dep-bin-app").relative_to(folder / "target")),
                                    checksum=False))])
        self.record.write_bytes(encode(self.fingerprint))
        filename = "app" + cargo_products.EXE
        self.installed = self.repo / ".lake/build/bin" / filename
        self.installed.parent.mkdir(parents=True)
        product = self.release / filename
        base = self.release / "deps" / ("app-" + suffix)
        base.parent.mkdir()
        image = base.with_suffix(cargo_products.EXE)
        for exe in (self.installed, product, image):
            exe.write_bytes(b"production")
        rust = ["src/main.rs", "src/helper.rs"]
        self.dep = base.with_suffix(".d")
        self.dep.write_text("".join(f"{p}: {' '.join(rust)}\n" for p in (self.dep, image))
                            + "".join(f"{p}:\n" for p in rust), encoding="utf8")
        (self.release / "app.d").write_text(f"{product}: " + " ".join(str(folder / p) for p in rust),
                                             encoding="utf8")
        trace = dict(synthetic=False, outputs=suffix + ".art",
                     log=[dict(level="trace", message=str(folder) +
                               "> cargo build --locked --release --target-dir target")],
                     inputs=[["<collection>", [[str(self.repo / p), suffix] for p in self.sources]],
                             ["<nil>", "00000000000006bb"]])
        Path(str(self.installed) + ".trace").write_bytes(encode(trace))

    def observe(self):
        with patch("inventory_artifacts._hash_batch",
                   side_effect=lambda lean, mode, requests: {p: "0" * 16 for p in requests}):
            return observer.observe_binary(self.repo, self.sources, "app", self.query, {}, None)

    def test_reconcile_modules_and_refuse_drift(self):
        report = self.observe()
        self.assertEqual([r["path"] for r in report["sources"]], ["pkg/src/main.rs", "pkg/src/helper.rs"])
        original = self.dep.read_bytes()
        self.dep.write_bytes(original.replace(b" src/helper.rs", b"").replace(b"src/helper.rs:", b""))
        with self.assertRaisesRegex(ValueError, "module set"):
            self.observe()
        self.dep.write_bytes(original.replace(b"src/helper.rs:", b"unrelated.rs:"))
        with self.assertRaisesRegex(ValueError, "inconsistent dep-info"):
            self.observe()
        self.dep.write_bytes(original)
        self.record.write_bytes(encode(dict(self.fingerprint, features='["extra"]')))
        with self.assertRaisesRegex(ValueError, "features differ"):
            self.observe()
        self.record.write_bytes(encode(self.fingerprint))
        self.installed.write_bytes(b"host build script")
        with self.assertRaisesRegex(ValueError, "different Cargo binary"):
            self.observe()

    def test_cargo_binary_dep_info_cannot_self_authorize(self):
        original = self.cargo_dep.read_bytes()
        main, helper = (0, "src/main.rs"), (0, "src/helper.rs")
        for stale in (original[1:], original[:-1], original + b"\x00", original[:-4] + b"\x01" + bytes(3),
                      cargo_dep(main), cargo_dep(main, main), cargo_dep(main, helper, (0, "extra.rs")),
                      cargo_dep(main, (1, helper[1])), cargo_dep(main, (0, "../helper.rs"))):
            with self.subTest(record=stale), self.assertRaisesRegex(ValueError, "Cargo"):
                self.cargo_dep.write_bytes(stale)
                self.observe()
        output = (1, "release/build/producer/out/code.rs")
        self.assertEqual(cargo_targets.fingerprint_inputs(cargo_dep(output)), [output])

    def test_generator_chain_comes_from_registry_manifest(self):
        run = dict(kind=cargo_products.RUN, lockIndex=1)
        build = dict(kind=cargo_products.BUILD, lockIndex=1)
        check = cargo_products._check_generator
        for package, path in (({}, "build.rs"), ({"build": True}, "build.rs"),
                              ({"build": "tools/gen.rs"}, "tools/gen.rs")):
            crate = self.repo, {path: digest(b"source")}, {"package": package}
            check(crate, "lib-dep", 1, [run])
            check(crate, cargo_products.RUN, 1, [build])
            check(crate, cargo_products.BUILD, 1, [])
            for kind, children in (("lib-dep", []), ("lib-dep", [build]), ("lib-dep", [run, run]),
                                   (cargo_products.RUN, [dict(build, lockIndex=2)]),
                                   (cargo_products.BUILD, [run])):
                with self.subTest(kind=kind, children=children), self.assertRaises(ValueError):
                    check(crate, kind, 1, children)
        disabled = self.repo, {"build.rs": digest(b"source")}, {"package": {"build": False}}
        check(disabled, "lib-dep", 1, [])
        with self.assertRaises(ValueError):
            check(disabled, "lib-dep", 1, [run])
        with self.assertRaises(ValueError):
            check((self.repo, {}, {"package": {"build": True}}), "lib-dep", 1, [run])

    def test_generator_archives_and_bytes_are_bound(self):
        out = self.release / "build/gen/out"
        out.mkdir(parents=True)
        (out.parent / "root-output").write_text(str(out), encoding="utf8")
        (self.repo / "parser.c").write_bytes(b"grammar")
        crate = self.repo, {"parser.c": digest(b"grammar")}, {"package": {"version": "1.0.0"}}
        changed = dict(output=str(Path("release/build/gen/output")), paths=["parser.c"])
        local = [dict(RerunIfChanged=changed)]

        def observe():
            return cargo_products._generated(self.release, "gen", crate, local)

        (out.parent / "output").write_text("cargo:rerun-if-changed=parser.c\n"
                                           "cargo:rustc-link-lib=static=grammar\n"
                                           "cargo:rustc-link-search=native=" + str(out), encoding="utf8")
        with self.assertRaisesRegex(ValueError, "archive set"):
            observe()
        obj = "aabbccddeeff0011-parser.o"
        table = ("//", (obj + "/\n").encode())
        member = ("/0", b"payload")
        lib = out / "libgrammar.a"
        lib.write_bytes(archive(table, member))
        with self.assertRaisesRegex(ValueError, "generated archive member"):
            observe()
        (out / obj).write_bytes(member[1])
        generated = out / "private.rs"
        generated.write_bytes(b"before")
        report = observe()
        pinned = digest(encode(report))
        generated.write_bytes(b"after")
        self.assertNotEqual(pinned, digest(encode(observe())))
        meta = ("lib.rmeta/", b"metadata")
        cargo_products._check_bundle(archive(table, meta, member), report)
        for bundle in (archive(meta), archive(table, meta, ("/0", b"changed"))):
            with self.assertRaisesRegex(ValueError, "rlib members"):
                cargo_products._check_bundle(bundle, report)
        changed["paths"] = ["stale.c"]
        with self.assertRaisesRegex(ValueError, "rerun inputs"):
            observe()
        changed["paths"] = ["parser.c"]
        for bad in (archive(table, member, member), archive(table, ("/2", b"payload")),
                    archive(table, ("/0", b"altered")), archive(table, member)[:-1], b"!<thin>\n"):
            with self.subTest(archive=bad), self.assertRaises(ValueError):
                lib.write_bytes(bad)
                observe()


if __name__ == "__main__":
    unittest.main()
