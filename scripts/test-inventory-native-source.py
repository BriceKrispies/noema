"""WG-7189. Run on the combined stack with python -B scripts/test-inventory-native-source.py."""
from copy import deepcopy
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import inventory_artifacts as artifacts
import inventory_cc as cc


class Compilation(unittest.TestCase):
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
            environment={}, target="x86_64-w64-mingw32",
            argv=cc.invocation(self.gcc, self.checkout / ".lake/build" / self.obj, src, self.flags),
            inputs=[cc.identity(p) if p == self.system else
                    dict(path=str(p), sha256=cc.sha(self.sources[p.relative_to(self.checkout).as_posix()]))
                    for p in files],
            recorderSha256=cc.sha(self.sources["scripts/inventory_cc.py"]),
            depfileSha256=cc.sha(self.dep), macroSha256=cc.sha(self.macros))
        self.value = "a" * 16
        self.trace = [[str(src), self.value], ["x86_64-w64-windows-gnu", "b" * 16],
                      ["traceArgs: #[" + ", ".join(self.flags) + "]", "c" * 16],
                      ["native: " + cc.sha(cc.encode(self.obs)), "d" * 16]]
        self.row = dict(sha256=cc.sha(b"object"), sourceCheckout=self.root.parent.parent.as_posix(),
                        sourcePath=str(src), sourceLakeHash=self.value)
        self.report = dict(objects=[dict(object=self.obj, sha256=self.row["sha256"])],
                           artifactHashes={self.obj: self.row})
        self.images = {"app": self.report}
        for suffix, raw in ((".d", self.dep), (".macros", self.macros),
                            (".native.json", cc.encode(dict(observation=self.obs, objectSha256=self.row["sha256"])))):
            (self.root / (self.obj + suffix)).write_bytes(raw)

    def read(self):
        self.row["nativeCompilation"] = artifacts._compilation(self.root, self.obj, self.row, self.trace)

    def verify(self):
        tools = {"gcc": str(self.gcc), "python": str(self.python), "python3": str(self.python)}
        with patch.object(artifacts.shutil, "which", side_effect=tools.get), \
             patch.object(artifacts, "_hash_batch", return_value={self.path: self.value}) as worker:
            artifacts.verify_native_sources(self.images, self.files, self.sources, self.python)
            worker.assert_called_once_with(self.python, "--native-text",
                                           {self.path: [self.path, self.sources[self.path].decode()]})

    def test_relocated_build(self):
        self.assertEqual(artifacts._native_input(self.trace, self.obj), (self.row["sourcePath"], self.value))
        self.read()
        self.images["helper"] = deepcopy(self.report)
        self.verify()
        self.assertEqual(self.row["nativeSource"], dict(
            path=self.path, mode="100755", lakeHash=self.value, sha256=cc.sha(self.sources[self.path])))
        record = self.row["nativeCompilation"]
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
