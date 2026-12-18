"""WG-7156, WG-7180. Reconcile a sealed input tree with independent link observations.

Run directly with python -B scripts/test-inventory-native.py.
"""
from hashlib import sha256
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import inventory_link as link
import inventory_native as native


class LakeFixture(unittest.TestCase):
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
        self.link(self.exe, [str(self.client), str(self.archive), "-lforeign"])

    @staticmethod
    def trace(path, inputs):
        Path(str(path) + ".trace").write_text(json.dumps({
            "synthetic": False, "inputs": [[x, "untrusted"] for x in inputs]
        }), encoding="utf-8")

    def link(self, path, args):
        self.trace(path, [x for x in args if not x.startswith("-")])
        Path(str(path) + ".rsp").write_text("\n".join(map(json.dumps, args)), encoding="utf-8")


class NativeInventory(LakeFixture):
    def setUp(self):
        super().setUp()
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
        self.outputs = {
            self.exe: b"host_call T 202 0\n",
            self.archive: (b"fixture.a[provider.o]: host_call T 0 0\n"
                           b"fixture.a[provider.o]: os_service U 0 0\n"),
            self.client: b"host_call U 0 0\n",
            self.provider: b"host_call T 0 0\nos_service U 0 0\n",
        }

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


class LeanLink(LakeFixture):
    """Only the installed observer processes are replaced. Read actual files and traces."""

    def setUp(self):
        super().setUp()
        self.archive.write_bytes(b"!<arch>\nfixture")
        self.service = self.client.with_name("Service.c.o.export")
        self.unused = self.client.with_name("Unused.c.o")
        self.symbols = {self.provider: b"host_call T 0 0\n"}
        for path in (self.client, self.service, self.unused):
            self.module(path)
        self.image = (self.symbols[self.client] + self.symbols[self.service] +
                      b"initialize_Runtime T 0 0\n")
        # One direct object also appears in the archive. Preserve both occurrences.
        members = [self.provider, self.client, self.service, self.unused]
        self.link(self.archive, list(map(str, members)))
        self.listing = "".join(
            f"rw-r--r-- 0/0 {p.stat().st_size} Jan 1 00:00 1970 {p.name}\n" for p in members
        ).encode()
        self.payload = b"".join(p.read_bytes() for p in members)

    def module(self, path, *, job=None, lake_hash="0123456789abcdef", checkout="Z:/original"):
        name = path.name.split(".")[0]
        path.write_bytes(("object " + path.name).encode())
        path.with_name(name + ".c").write_bytes(("generated " + name).encode())
        source = f"{checkout}/.lake/build/ir/App/{name}.c"
        Path(str(path) + ".trace").write_text(json.dumps({
            "synthetic": False, "inputs": [[job or f"App.{name}:c", [[source, lake_hash]]]]
        }), encoding="utf-8")
        self.symbols[path] = f"initialize_fixture_App_{name} T 0 0\n".encode()

    def observe(self, tool, path, *opts):
        if tool == self.archive:
            self.assertEqual(path, self.archive)
            return {("tv",): self.listing, ("p",): self.payload}[opts]
        self.assertEqual(tool, self.exe)
        self.assertIn("--defined-only", opts)
        self.assertIn("--extern-only", opts)
        if path == self.exe:
            return self.image
        self.assertIn("--print-file-name", opts)
        return b"".join(str(p).encode() + b": " + self.symbols[p]
                        for p in (*opts, path) if isinstance(p, Path))

    def report(self):
        tools = {"llvm-nm": self.exe, "llvm-ar": self.archive}
        with patch.object(link, "_llvm", tools.get), patch.object(link, "_observe", self.observe):
            return link.observe_link(self.exe)

    def test_direct_and_archive_only(self):
        report = self.report()
        self.assertEqual(len(report["objects"]), 4)
        client, service = report["modules"]
        direct, = client["objectCandidates"]
        archived, = service["objectCandidates"]
        self.assertEqual((client["module"], direct["direct"]), ("App.Client", True))
        self.assertEqual((service["module"], archived["direct"]), ("App.Service", False))
        self.assertEqual(service["symbol"], "initialize_fixture_App_Service")
        self.assertEqual(archived["sha256"], sha256(self.service.read_bytes()).hexdigest())
        self.assertEqual(archived["object"], "ir/App/Service.c.o.export")
        self.assertEqual(direct["archives"], ["lib/fixture.a"])
        self.assertEqual(archived["archives"], direct["archives"])
        self.assertEqual([r["module"] for r in report["unselectedModules"]], ["App.Unused"])
        self.assertEqual(report["externalInitializers"], ["initialize_Runtime"])
        self.assertEqual(report["externalArguments"], ["-lforeign"])
        self.assertEqual(report["symbolsSha256"], sha256(self.image).hexdigest())

    def test_missing_extra_or_duplicate_definitions(self):
        original = self.image
        for image, error in [
            (self.symbols[self.service], "missing direct initializer"),
            (original + b"initialize_fixture_App_Other T 0 0\n", "unaccounted local initializer"),
            (original + self.symbols[self.service], "ambiguous initializer"),
        ]:
            with self.subTest(error=error), self.assertRaisesRegex(ValueError, error):
                self.image = image
                self.report()
        self.image = original
        self.symbols[self.service] = b"initialize_fixture_App_Impostor T 0 0\n"
        with self.assertRaisesRegex(ValueError, "module and initializer disagree"):
            self.report()

    def test_archive_substitution_or_missing_input(self):
        # Same length and symbol table. Alter an unselected member as well.
        original = self.payload
        for member in (self.service, self.unused):
            with self.subTest(member=member), self.assertRaisesRegex(ValueError, "member bytes differ"):
                self.payload = original.replace(member.read_bytes(), b"!" * member.stat().st_size)
                self.report()
        self.payload = original
        self.service.unlink()
        with self.assertRaisesRegex(ValueError, "missing link input"):
            self.report()

    def test_inconsistent_trace(self):
        self.module(self.service, job="App.Wrong:c")
        with self.assertRaisesRegex(ValueError, "module trace mismatch"):
            self.report()
        self.module(self.service)
        self.trace(self.archive, list(map(str, [self.client, self.provider, self.service, self.unused])))
        with self.assertRaisesRegex(ValueError, "trace and response inputs differ for lib/"):
            self.report()
        self.trace(self.exe, [str(self.client), str(self.client), str(self.archive)])
        with self.assertRaisesRegex(ValueError, "trace and response inputs differ for bin/"):
            self.report()

    def test_ambiguous_module_across_distinct_objects(self):
        other = self.client.with_name("Client.c.o.export")
        self.module(other)
        self.link(self.exe, list(map(str, [self.client, other, self.archive])))
        with self.assertRaisesRegex(ValueError, "ambiguous module"):
            self.report()

    def test_export_variants_keep_both_candidates(self):
        other = self.client.with_name("Client.c.o.export")
        self.module(other)
        self.link(self.exe, [str(other), str(self.archive)])
        client, _ = self.report()["modules"]
        self.assertEqual(client["module"], "App.Client")
        self.assertEqual(client["symbol"], "initialize_fixture_App_Client")
        self.assertEqual(client["generatedC"]["path"], "ir/App/Client.c")
        self.assertEqual(client["generatedC"]["sha256"], sha256(b"generated Client").hexdigest())
        self.assertNotIn("object", client)
        self.assertEqual({(r["direct"], r["object"], r["sha256"]) for r in client["objectCandidates"]}, {
            (True, "ir/App/Client.c.o.export", sha256(other.read_bytes()).hexdigest()),
            (False, "ir/App/Client.c.o.noexport", sha256(self.client.read_bytes()).hexdigest())})
        for change in (dict(lake_hash="fedcba9876543210"), dict(checkout="Z:/another")):
            with self.subTest(change=change), self.assertRaisesRegex(ValueError, "ambiguous module"):
                self.module(other, **change)
                self.report()
        self.module(other)
        self.symbols[self.client] = b"initialize_different_App_Client T 0 0\n"
        with self.assertRaisesRegex(ValueError, "ambiguous module"):
            self.report()
        self.module(self.client)
        self.client.with_name("Client.c").unlink()
        with self.assertRaisesRegex(ValueError, "missing generated C input"):
            self.report()


if __name__ == "__main__":
    unittest.main()
