"""WG-7156. Reconcile a sealed input tree with independent link observations.

Run directly with python -B scripts/test-inventory-native.py.
"""
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import inventory_native as native


class NativeInventory(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name).resolve() / ".lake" / "build"
        self.exe = self.root / "bin" / "fixture.exe"
        self.archive = self.root / "lib" / "fixture.a"
        self.provider = self.root / "ffi" / "provider.o"
        self.client = self.root / "ir" / "App" / "Client.c.o.noexport"
        for path in (self.exe, self.archive, self.provider, self.client):
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b"not an executable")
        self.files = {
            "lakefile.lean": b'import Lake\ntarget foo where\n',
            "src/App/Client.lean": (b'import App.Other\n/- /- inner -/ @[extern "fake"] -/\n'
                                    b'-- @[extern "ignored"]\n@[extern "host_call", never_extract]\n'
                                    b'opaque action : IO Unit\n'),
            "src/App/Other.lean": b"def n := 1\n",
            "native/provider.c": b'#include "provider.h"\nvoid host_call(void) {}\n',
            "native/provider.h": b"void host_call(void);\n",
            "build.py": b'import json\nraise Exception("must not run")\n',
            "other.c": b"void unlinked(void) {}\n",
        }
        self.trace(self.provider, ["Z:/checkout/native/provider.c"])
        self.link(self.archive, [str(self.provider)])
        self.link(self.exe, [str(self.client), str(self.archive), "-lforeign"])
        self.outputs = {
            self.exe: b"host_call T 202 0\n",
            self.archive: (b"fixture.a[provider.o]: host_call T 0 0\n"
                           b"fixture.a[provider.o]: os_service U 0 0\n"),
            self.client: b"host_call U 0 0\n",
            self.provider: b"host_call T 0 0\nos_service U 0 0\n",
        }

    @staticmethod
    def trace(path, inputs):
        Path(str(path) + ".trace").write_text(json.dumps({
            "synthetic": False, "inputs": [[x, "untrusted"] for x in inputs]
        }), encoding="utf-8")

    def link(self, path, args):
        self.trace(path, [x for x in args if not x.startswith("-")])
        Path(str(path) + ".rsp").write_text("\n".join(map(json.dumps, args)), encoding="utf-8")

    def observe(self, tool, path, *opts):
        if "--coff-imports" in opts:
            return b"Import {\n  Name: sys.dll\n  Symbol: os_service (3)\n}\n"
        return self.outputs[path]

    def rows(self):
        with patch.object(native, "_llvm", return_value=self.exe), patch.object(native, "_observe", self.observe):
            return native.enumerate_native(self.files, self.exe)

    def test_join_and_multiplicity(self):
        rows = self.rows()
        self.files = dict(reversed(list(self.files.items())))
        self.assertEqual(rows, self.rows())
        keys = [(r["owner"], r["kind"], r["statement"]) for r in rows]
        self.assertEqual(keys, sorted(set(keys)))
        self.assertTrue(all(r["reason"] and set(r["deps"]) <= self.files.keys() for r in rows))
        externs = [r for r in rows if r["statement"].startswith("Lean extern ") and r["kind"] == native.FOREIGN]
        self.assertEqual(len(externs), 1)
        self.assertIn("reference=1 definitions=1 linked=1", externs[0]["statement"])
        self.assertEqual(externs[0]["deps"], ["native/provider.c"])
        self.assertTrue(any("sys.dll os_service" in r["statement"] for r in rows))
        self.assertTrue(any(r["owner"] == "other.c" and "no unique" in r["reason"] for r in rows))
        self.assertTrue(any(r["deps"] == ["src/App/Other.lean"] for r in rows))
        self.assertTrue(any(r["deps"] == ["native/provider.h"] for r in rows))

    def test_disconnected_image_declaration_and_input(self):
        for path in (self.client, self.provider, self.archive, self.exe):
            original = self.outputs[path]
            self.outputs[path] = b"other T 0 0\n"
            self.assertTrue(any(r["reason"] == "unreconciled foreign binding" for r in self.rows()))
            self.outputs[path] = original
        self.trace(self.exe, [str(self.client), str(self.client), str(self.archive)])
        self.assertTrue(any("trace disagreement" in r["statement"] for r in self.rows()))
        self.trace(self.provider, ["unknown.c"])
        self.assertTrue(any(r["reason"] == "unreconciled foreign binding" for r in self.rows()))

    def test_no_fallback_execution(self):
        with self.assertRaises(ValueError):
            native.enumerate_native({}, self.exe)
        with self.assertRaises(ValueError):
            native._inside(self.root, "D:/elsewhere/.lake/build/../../outside.o")
        with patch.object(native, "_llvm", return_value=None), patch.object(native.subprocess, "run") as run:
            rows = native.enumerate_native(self.files, self.exe)
            run.assert_not_called()
        self.assertTrue(any(r["reason"] == "trusted observer missing" for r in rows))
        self.assertTrue(any(r["reason"] == "unreconciled foreign binding" for r in rows))


if __name__ == "__main__":
    unittest.main()
