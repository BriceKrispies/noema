"""WG-7189. Run on the combined stack with python -B scripts/test-inventory-native-source.py."""
from copy import deepcopy
import os
from pathlib import Path
import stat
import subprocess
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

import inventory_artifacts as artifacts
import inventory_cc as cc
from inventory_subject import CLI, Subject, installation


class Compilation(unittest.TestCase):
    def test_platform_sqlite_recipe(self):
        for platform in ("nt", "posix"):
            with self.subTest(platform=platform), \
                 patch.object(artifacts, "os", SimpleNamespace(name=platform)), \
                 patch.object(cc, "observe", return_value=({}, None)) as observe:
                artifacts._scan_native("ffi/sqlite3.o", "third_party/sqlite/sqlite3.c",
                                       self.root, {}, {}, self.python, {"staged": True}, self.gcc)
                expected = ["-O2", "-DSQLITE_THREADSAFE=0", "-DSQLITE_OMIT_LOAD_EXTENSION",
                            "-DSQLITE_DEFAULT_FOREIGN_KEYS=1"]
                if platform != "nt":
                    expected.append("-DSQLITE_DISABLE_LFS")
                self.assertEqual(observe.call_args.args[3], expected)

    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        base = Path(directory.name).resolve()
        self.checkout = base / "old checkout"
        self.root = base / "new checkout/.lake/build"
        (self.root / "native").mkdir(parents=True)
        self.obj = "native/wrapper.o"
        self.path = "src/wrapper.c"
        self.header = "include/config.h"
        self.generated = "runtime/generated.c"
        self.sources = {self.path: b"/* source */\r\n", self.header: b"#define N 4\n",
                        self.generated: b"int x = N;\n",
                        "scripts/inventory_cc.py": Path(cc.__file__).read_bytes()}
        self.files = dict.fromkeys(self.sources, ("100644", "blob"))
        self.files[self.path] = ("100755", "blob")
        self.gcc = base / "tool/bin/gcc.exe"
        self.system = base / "tool/include/packing.h"
        self.python = base / "python.exe"
        self.cc1 = self.gcc.with_name("cc1.exe")
        self.assembler = self.gcc.with_name("as.exe")
        for path in (self.python, self.gcc, self.system, self.cc1, self.assembler):
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(path.name.encode())
        src = self.checkout / self.path
        files = [src, self.system, self.checkout / self.header, self.checkout / self.generated, self.system]
        rule = "native: " + " \\\r\n ".join(p.as_posix().replace(" ", "\\ ") for p in files) + "\r\n"
        self.dep = rule.encode()
        self.macros = b"#define N 4\n"
        self.flags = ["-I", str(self.checkout / "include"), "-O2", "-DSETTING=1"]
        self.obs = dict(
            compiler=cc.identity(self.gcc), python=cc.identity(self.python), cwd=str(self.checkout),
            programs={"cc1": cc.identity(self.cc1), "as": cc.identity(self.assembler)},
            environment={k: cc.sha(cc.encode(v)) for k, v in cc.environment(self.gcc).items()},
            target="x86_64-w64-mingw32",
            argv=cc.invocation(self.gcc, self.checkout / ".lake/build" / self.obj, src, self.flags),
            inputs=[cc.identity(p) if p == self.system else
                    dict(path=str(p), sha256=cc.sha(self.sources[p.relative_to(self.checkout).as_posix()]))
                    for p in files],
            recorderSha256=cc.sha(self.sources["scripts/inventory_cc.py"]),
            depfileSha256=cc.sha(self.dep), macroSha256=cc.sha(self.macros))
        self.fresh = deepcopy(self.obs)
        stage = base / "fresh scan"
        self.fresh["cwd"] = str(stage)
        self.fresh["argv"] = [a.replace(str(self.checkout), str(stage)) for a in self.obs["argv"]]
        for item in self.fresh["inputs"]:
            item["path"] = item["path"].replace(str(self.checkout), str(stage))
        self.fresh["depfileSha256"] = cc.sha(b"relocated depfile")
        self.value = "a" * 16
        self.trace = [[str(src), self.value], ["x86_64-w64-windows-gnu", "b" * 16],
                      ["traceArgs: #[" + ", ".join(self.flags) + "]", "c" * 16],
                      ["native: " + cc.sha(cc.encode(self.obs)), "d" * 16]]
        self.leaves = deepcopy(self.trace[1:])
        self.row = dict(sha256=cc.sha(b"object"), sourceCheckout=self.root.parent.parent.as_posix(),
                        sourcePath=str(src), sourceLakeHash=self.value, nativeDepHash="e" * 16)
        self.report = dict(objects=[dict(object=self.obj, sha256=self.row["sha256"])],
                           artifactHashes={self.obj: self.row})
        self.images = {"app": self.report}
        for suffix, raw in ((".d", self.dep), (".macros", self.macros),
                            (".native.json", cc.encode(dict(observation=self.obs, objectSha256=self.row["sha256"])))):
            (self.root / (self.obj + suffix)).write_bytes(raw)

    def read(self):
        self.row["nativeCompilation"] = artifacts._compilation(self.root, self.obj, self.row, self.trace)

    def verify(self, subject=None, scan=None):
        tools = {"gcc": str(self.gcc), "python": str(self.python), "python3": str(self.python)}
        hashes = {self.path: [self.value, self.leaves, "e" * 16]}
        with patch.object(artifacts.shutil, "which", side_effect=tools.get), \
             patch.object(artifacts, "_observer_gcc", return_value=self.gcc), \
             patch.object(artifacts, "_scan_native", side_effect=scan, return_value=self.fresh), \
             patch.object(artifacts, "_hash_batch", return_value=hashes) as worker:
            artifacts.verify_native_sources(self.images, self.files, self.sources, self.python, subject=subject)
            request = [self.path, self.sources[self.path].decode(), self.flags, cc.sha(cc.encode(self.obs))]
            worker.assert_called_once_with(self.python, "--native-text", {self.path: request})

    def test_relocated_build(self):
        self.assertEqual(artifacts._native_input(self.trace, self.obj), (self.row["sourcePath"], self.value))
        self.read()
        self.images["helper"] = deepcopy(self.report)
        self.verify()
        self.assertEqual(self.row["nativeSource"], dict(
            path=self.path, mode="100755", lakeHash=self.value, sha256=cc.sha(self.sources[self.path])))
        record = self.row["nativeCompilation"]
        self.assertEqual(record["recorderPath"], "scripts/inventory_cc.py")
        self.assertEqual(set(record["gitInputs"]), {self.path, self.header, self.generated})
        self.assertEqual(record["systemInputs"], {str(self.system): cc.sha(self.system.read_bytes())})
        self.assertEqual(len(record["inputs"]), 5)

    def test_refuse_missing_stale_or_ambiguous_source(self):
        with self.assertRaisesRegex(ValueError, "compiler evidence"):
            self.verify()
        self.read()
        for label in [self.path, self.header, self.generated, "scripts/inventory_cc.py"]:
            with self.subTest(label=label), patch.dict(self.sources, {label: b"changed"}), self.assertRaises(ValueError):
                self.verify()
            with patch.dict(self.files, {label: ("120000", "")}), self.assertRaises(ValueError):
                self.verify()
            with patch.dict(self.sources), self.assertRaises(ValueError):
                del self.sources[label]
                self.verify()
        with patch.dict(self.sources, {self.path: b"/* source */\n"}), self.assertRaisesRegex(ValueError, "stale"):
            self.verify()
        with patch.dict(self.files, {"wrapper.c": ("100644", "blob")}), self.assertRaisesRegex(ValueError, "ambiguous"):
            self.verify()
        self.images["helper"] = deepcopy(self.report)
        self.images["helper"]["artifactHashes"][self.obj]["sourceLakeHash"] = "f" * 16
        with self.assertRaisesRegex(ValueError, "stale native source hash"):
            self.verify()
        self.assertNotIn("nativeSource", self.row)

    def test_tool_and_system_drift(self):
        self.read()
        for path in (self.gcc, self.python, self.system, self.cc1, self.assembler):
            with self.subTest(path=path), self.assertRaises(ValueError):
                original = path.read_bytes()
                try:
                    path.write_bytes(b"altered")
                    self.verify()
                finally:
                    path.write_bytes(original)

    def test_native_observers_before_preprocessing(self):
        self.read()
        binary = self.root / "bin"
        binary.mkdir()
        for name in (CLI, "lean.catalog", "cc1.exe", "as.exe", "gcc.exe", "python.exe"):
            (binary / name).write_bytes(name.encode())
        subject = Subject(binary, installation(binary))
        calls = []
        answers = {"-print-prog-name=cc1": str(self.cc1), "-print-prog-name=as": str(self.assembler),
                   "-dumpmachine": self.obs["target"]}

        def probe(args, *, cwd, env):
            self.assertEqual(args[0], self.gcc)
            self.assertEqual(env, cc.environment(self.gcc))
            calls.append((args[1], cwd))
            return answers[args[1]].encode()

        def scan(obj, owner, stage, *args):
            self.assertEqual(calls, [(flag, stage) for flag in answers])
            calls.append(("scan", stage))
            return self.fresh

        def forbidden(*args):
            self.fail("preprocessing started before observer checks")

        with patch.object(subprocess, "check_output", side_effect=probe):
            for attr in ("gcc", "python"):
                with self.subTest(attr=attr), patch.object(self, attr, binary / getattr(self, attr).name), \
                     self.assertRaisesRegex(ValueError, "observer inside subject"):
                    self.verify(subject, forbidden)
                self.assertEqual(calls, [])
            for name in ("cc1", "as"):
                # The report still names the original, independent program.
                # Reject the actual probe result before the scan can use it.
                key = "-print-prog-name=" + name
                with self.subTest(name=name), patch.dict(answers, {key: str(binary / (name + ".exe"))}), \
                     self.assertRaisesRegex(ValueError, "observer inside subject"):
                    self.verify(subject, forbidden)
                self.assertIn(key, [flag for flag, _ in calls])
                calls.clear()
            with patch.dict(answers, {"-dumpmachine": "wrong-machine"}), \
                 self.assertRaisesRegex(ValueError, "observer programs or target"):
                self.verify(subject, forbidden)
            calls.clear()
            self.verify(subject, scan)
            self.assertEqual(calls[-1][0], "scan")
            calls.clear()
            self.verify(Subject(binary))
            self.assertEqual(calls, [])

    def test_nested_include_subject_before_preprocessing(self):
        self.read()
        binary = self.root / "bin"
        binary.mkdir()
        for name in (CLI, "lean.catalog", "packing.h"):
            (binary / name).write_bytes(name.encode())
        subject = Subject(binary, installation(binary))
        try:
            (self.system.parent / "vendor").symlink_to(binary, target_is_directory=True)
        except OSError as exc:
            self.skipTest(f"symlinks unavailable: {exc}")
        answers = [str(self.cc1).encode(), str(self.assembler).encode(), self.obs["target"].encode()]
        with patch.object(subprocess, "check_output", side_effect=answers), \
             self.assertRaisesRegex(ValueError, "observer contains subject"):
            self.verify(subject, AssertionError("preprocessing with redirected headers"))

    def test_trace_structure_and_sidecars(self):
        source, target, flags, stamp = self.trace
        for trace in (self.trace[1:], [source, *self.trace], [source, source, flags, stamp],
                      [["job", [source]], target, flags, stamp], [source, target, flags, ["extra", [source]]]):
            with self.subTest(trace=trace), self.assertRaises(ValueError):
                artifacts._native_input(trace, self.obj)
        for suffix in (".d", ".macros", ".native.json"):
            path = self.root / (self.obj + suffix)
            with self.subTest(suffix=suffix), self.assertRaises(ValueError):
                original = path.read_bytes()
                try:
                    path.write_bytes(original.replace(b"native", b"forged") + b" ")
                    self.read()
                finally:
                    path.write_bytes(original)
        self.trace[2][0] = "traceArgs: #[-O3]"
        with self.assertRaises(ValueError):
            self.read()
        self.trace[2][0] = self.leaves[1][0]
        for index in (1, 2, 3):
            with self.subTest(index=index), self.assertRaisesRegex(ValueError, "stale native trace"):
                self.trace[index][1] = "f" * 16
                self.read()
                self.verify()
            self.trace[index][1] = self.leaves[index - 1][1]
        with patch.dict(self.row, nativeDepHash="f" * 16), self.assertRaisesRegex(ValueError, "stale native trace"):
            self.read()
            self.verify()

    def test_reject_consistently_rehashed_sidecars(self):
        for change in ("environment", "target", "compiler", "macros", "flags", "omitted", "resequenced"):
            with self.subTest(change=change):
                obs = deepcopy(self.obs)
                dep, macros = self.dep, self.macros
                if change == "environment":
                    obs["environment"] = {}
                elif change == "target":
                    obs["target"] = "other-platform"
                elif change == "compiler":
                    obs["compiler"]["path"] = obs["argv"][0] = str(self.checkout / "untrusted.exe")
                elif change == "macros":
                    macros = b"#define N 5\n"
                elif change == "flags":
                    obs["argv"][7] = "@untrusted.rsp"
                elif change in ("omitted", "resequenced"):
                    items = obs["inputs"]
                    if change == "omitted":
                        del items[2]
                    else:
                        items[2], items[3] = items[3], items[2]
                    dep = ("native: " + " ".join(Path(i["path"]).as_posix().replace(" ", "\\ ")
                                                for i in items) + "\n").encode()
                obs.update(macroSha256=cc.sha(macros), depfileSha256=cc.sha(dep))
                self.trace[2][0] = "traceArgs: #[" + ", ".join(obs["argv"][5:-5]) + "]"
                self.trace[3][0] = "native: " + cc.sha(cc.encode(obs))
                record = cc.encode(dict(observation=obs, objectSha256=self.row["sha256"]))
                for suffix, raw in ((".d", dep), (".macros", macros), (".native.json", record)):
                    (self.root / (self.obj + suffix)).write_bytes(raw)
                self.read()
                with self.assertRaisesRegex(ValueError, "replay disagrees|changed native build tool"):
                    self.verify()

    def test_observer_controls_replay(self):
        observer = Path(artifacts.__file__).resolve().parent.parent
        labels = [p.relative_to(observer).as_posix() for d in ("ffi", "third_party/sqlite", "codegen/runtime")
                  for p in (observer / d).rglob("*") if p.is_file()] + ["lakefile.lean"]
        sources = {p: (observer / p).read_bytes() for p in labels}
        files = dict.fromkeys(labels, ("100644", "blob"))
        obj = "ffi/noema_sqlite.o"
        owner = "ffi/noema_sqlite.c"
        stage = self.root / "staging area"
        with patch.object(cc, "observe", return_value=({}, b"")) as scan:
            for altered in (owner, "third_party/sqlite/sqlite3.h", "codegen/runtime/noema_appc.c",
                            "ffi/sqlite3.h", "ffi/gate/gate.h", "lakefile.lean"):
                with self.subTest(altered=altered), patch.dict(sources, {altered: b"#error untrusted\n"}), \
                     self.assertRaises(ValueError):
                    artifacts._scan_native(obj, owner, stage / altered, files, sources, self.python, {}, self.gcc)
            # MinGW's string.h includes <sec_api/string_s.h>. The SQLite
            # include directory is searched before the system headers.
            for shadow in ("third_party/sqlite/sec_api/string_s.h", "Third_Party/sqlite/sec_api/string_s.h"):
                with self.subTest(shadow=shadow), patch.dict(files, {shadow: ("100644", "blob")}), \
                     patch.dict(sources, {shadow: b"/* shadow */"}), self.assertRaisesRegex(ValueError, "source set"):
                    artifacts._scan_native(obj, owner, stage, files, sources, self.python, {}, self.gcc)
            with patch.dict(files, {"ffi/gate/gate.h": ("120000", "blob")}), \
                 self.assertRaisesRegex(ValueError, "untrusted native replay input"):
                artifacts._scan_native(obj, owner, stage / "link", files, sources, self.python, {}, self.gcc)
            occupied = stage / "occupied"
            (occupied / "third_party/sqlite/sec_api").mkdir(parents=True)
            with self.assertRaisesRegex(ValueError, "not empty"):
                artifacts._scan_native(obj, owner, occupied, files, sources, self.python, {}, self.gcc)
            with self.assertRaises(ValueError):
                artifacts._scan_native("ffi/noema_entry.o", "codegen/runtime/noema_entry.c",
                                       stage, files, sources, self.python, {}, self.gcc)
            scan.assert_not_called()
            work = stage / "clean tree"
            cache = {}
            for _ in range(2):
                artifacts._scan_native(obj, owner, work, files, sources, self.python, cache, self.gcc)
            scan.assert_called_once_with(self.gcc, work / ".lake/build" / obj, work / owner,
                                         ["-I", str(self.python.parent.parent / "include"),
                                          "-I", str(work / "third_party/sqlite"), "-O2"], cwd=work)
            self.assertEqual((work / owner).read_bytes(), sources[owner])
            self.assertEqual((work / "ffi/gate/gate.h").read_bytes(), sources["ffi/gate/gate.h"])
        with patch.dict(os.environ, {"CPATH": str(self.checkout), "GCC_EXEC_PREFIX": str(self.checkout),
                                    "DEPENDENCIES_OUTPUT": str(self.checkout)}):
            env = cc.environment(self.gcc)
            self.assertTrue(set(env).isdisjoint({"CPATH", "GCC_EXEC_PREFIX", "DEPENDENCIES_OUTPUT"}))
            self.assertEqual(env["PATH"], str(self.gcc.parent))

    def test_native_tree_entries(self):
        observer = self.root / "observer"
        directory = observer / "third_party/sqlite/sec_api"
        directory.mkdir(parents=True)
        with self.assertRaisesRegex(ValueError, "empty native directory"):
            artifacts._native_tree(observer, "third_party/sqlite")
        header = directory / "string_s.h"
        header.write_bytes(b"/* header */")
        self.assertEqual(artifacts._native_tree(observer, "third_party/sqlite"),
                         {"third_party/sqlite/sec_api/string_s.h"})

        # Simulate a reparse point without requiring Windows symlink privileges.
        original = Path.lstat
        for target in (observer / "third_party", directory, header):
            def redirected(path, target=target):
                if path == target:
                    return SimpleNamespace(st_mode=original(path).st_mode,
                                           st_file_attributes=stat.FILE_ATTRIBUTE_REPARSE_POINT)
                return original(path)

            with self.subTest(target=target), patch.object(Path, "lstat", redirected), \
                 self.assertRaisesRegex(ValueError, "linked"):
                artifacts._native_tree(observer, "third_party/sqlite")
        os.link(header, observer / "alias")
        with self.assertRaisesRegex(ValueError, "linked"):
            artifacts._native_tree(observer, "third_party/sqlite")

    def test_path_resolution(self):
        files = {"src/x.c", "x.c"}
        folded = {p.casefold(): [p] for p in files}

        def owner(label):
            return artifacts._native_owner(label, "D:/here", files, folded)

        self.assertEqual(owner(r"d:\here\src\x.c"), "src/x.c")
        self.assertEqual(owner("src/x.c"), "src/x.c")
        for label in ("D:/here/missing/x.c", "missing/x.c", "Z:/old/src/x.c", "D:src/x.c",
                      "D:/here/../src/x.c", "D:/here//src/x.c", "//server/src/x.c", "a\0b/x.c"):
            with self.subTest(label=label), self.assertRaises(ValueError):
                owner(label)

    def test_lake_normalizes_only_line_endings(self):
        # Use the pinned compiler worker for this control. No project modules are imported.
        prefix = subprocess.check_output(["lean", "--print-prefix"], cwd=Path(__file__).parent).decode().strip()
        lean = Path(prefix) / "bin" / ("lean.exe" if os.name == "nt" else "lean")
        values = {"lf": "a\nb", "crlf": "a\r\nb", "cr": "a\rb", "changed": "a\nc"}
        hashes = artifacts._hash_batch(lean, "--native-text", {k: [k, v] for k, v in values.items()})
        self.assertEqual(hashes["lf"], hashes["crlf"])
        self.assertEqual(len(set(hashes.values())), 3)


if __name__ == "__main__":
    unittest.main()
