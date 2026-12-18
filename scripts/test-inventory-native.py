"""WG-7156, WG-7180. Reconcile a sealed input tree with independent link observations.

Run directly with python -B scripts/test-inventory-native.py.
"""
from hashlib import sha256
from io import BytesIO
import json
import os
from pathlib import Path
import struct
import tempfile
import unittest
from unittest.mock import patch

import inventory_artifacts as artifacts
import inventory_link as link
import inventory_native as native
import inventory_selection as selection
from inventory_link_ownership import append_selection
from inventory_ownership import Graph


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

    def artifact_fixture(self):
        """Keep Lake trace shapes. Stand in for the binary hash worker only."""
        def output(path, ext):
            value = sha256(path.read_bytes()).hexdigest()[:16]
            Path(str(path) + ".hash").write_text(value, encoding="ascii")
            return value + ext

        def trace(path, inputs, outputs):
            Path(str(path) + ".trace").write_text(json.dumps(
                dict(synthetic=False, inputs=inputs, outputs=outputs)), encoding="utf-8")

        def edge(path):
            return [str(path), Path(str(path) + ".hash").read_text(encoding="ascii")]

        for obj in (self.client, self.service, self.unused):
            name = obj.name.split(".")[0]
            source = obj.with_name(name + ".c")
            stem = self.root / "lib/lean/App" / name
            stem.parent.mkdir(parents=True, exist_ok=True)
            olean = stem.with_suffix(".olean")
            olean.write_bytes(("public " + name).encode())
            c = output(source, ".c")
            self.module(obj, lake_hash=c[:16])
            trace(stem, [[f"Module.name: App.{name}", "a" * 16],
                         ["deps", [["fixture/App:extraDep", [["@fixture:extraDep", "0" * 16]]]]],
                         [f"Z:/original/App/{name}.lean", "b" * 16]],
                  dict(c=c, o=[output(olean, ".olean")]))
            job = json.loads(Path(str(obj) + ".trace").read_bytes())["inputs"]
            trace(obj, job, output(obj, ".o"))
        trace(self.provider, [["Z:/original/provider.c", "c" * 16],
                              ["x86_64-w64-windows-gnu", "d" * 16],
                              ["traceArgs: #[-O2]", "e" * 16],
                              ["<nil>", "00000000000006bb"]], output(self.provider, ".o"))
        members = [self.provider, self.client, self.service, self.unused]
        trace(self.archive, [["objs", list(map(edge, members))]], output(self.archive, ".a"))
        trace(self.exe, [["App.Client:linkInfo", [["Module.moreLinkObjs",
              [edge(self.client), edge(self.archive)]]]]], output(self.exe, ".exe" if os.name == "nt" else ""))

    def test_artifact_chain(self):
        self.artifact_fixture()
        report = self.report()
        images = {"lake-image/fixture.exe": report}

        def hashes(root, labels, lean):
            return {p: sha256((root / p).read_bytes()).hexdigest()[:16] for p in labels}

        with patch.object(artifacts, "_lake_hashes", side_effect=hashes) as worker:
            artifacts.bind_artifacts(self.root, images, self.exe)
            worker.assert_called_once()
            self.assertEqual(report["entryModule"], "App.Client")
            records = report["artifactHashes"]
            self.assertEqual(len(records), 12)  # image, archive, four objects, three C and olean pairs
            c = records["ir/App/Service.c"]
            self.assertEqual((c["sourcePath"], c["sourceLakeHash"]), ("Z:/original/App/Service.lean", "b" * 16))
            self.assertEqual(c["extraDeps"], [["@fixture:extraDep", "0" * 16]])
            self.assertEqual(records[c["olean"]]["module"], "App.Service")
            (self.root / c["olean"]).write_bytes(b"changed olean with stale hash")
            with self.assertRaisesRegex(ValueError, "Lake byte hash mismatch"):
                artifacts.bind_artifacts(self.root, images, self.exe)

    def test_embedded_inputs(self):
        # A build from a different checkout can have identical Lean source,
        # but still embed older text or an older directory of binary files.
        owner = "src/App.lean"
        sources = {owner: b"def n := 1", "msg": b"hello\r\n", "copy": b"hello\r\n",
                   "assets/a": b"\xff", "assets/b": b"b"}
        files = dict.fromkeys(sources, ("100644", "unused"))
        rows = [("Input", 0, [p, sha256(sources[p]).hexdigest()]) for p in ("msg", "assets/a", "assets/b")]
        rows.append(("Walk", 0, ["assets/", ["assets/a", "assets/b"]]))
        expected = {owner: dict(module="App", compilerInputs=rows)}
        leaves = [["@pkg:extraDep", "0" * 16], [r"Z:\original\msg", "1" * 16],
                  ["Z:/original/assets", "2" * 16]]
        artifact = dict(sourcePath="Z:/original/" + owner, extraDeps=leaves)
        images = {"image": dict(modules=[dict(module="App", generatedC={"path": "ir/App.c"})],
                                artifactHashes={"ir/App.c": artifact})}

        def verify():
            artifacts.verify_embedded_inputs(images, expected, files, sources, self.exe)

        hashes = {"/": ["0" * 16], "msg": ["1" * 16], "assets/": ["2" * 16]}
        with patch.object(artifacts, "_hash_batch", return_value=hashes) as worker:
            verify()
            worker.assert_called_once_with(self.exe, "--inputs", {
                "/": ["/", []], "msg": ["msg", ["hello\r\n"]], "assets/": ["assets/", [[255], "b"]]})
            for key in tuple(hashes):
                with patch.dict(hashes, {key: ["3" * 16]}), self.assertRaisesRegex(ValueError, "stale compiler"):
                    verify()
            worker.reset_mock()
            for other in (leaves[:-1], leaves + leaves[1:], [leaves[0], *reversed(leaves[1:])],
                          [leaves[0], ["Z:/original/copy", "1" * 16], leaves[2]],
                          [leaves[0], ["Z:/other/msg", "1" * 16], leaves[2]]):
                with patch.dict(artifact, extraDeps=other), self.assertRaises(ValueError):
                    verify()
            with patch.dict(sources, msg=b"hello\n"), self.assertRaisesRegex(ValueError, "disagree"):
                verify()
            with patch.dict(sources, {"assets/c": b"x"}), patch.dict(files, {"assets/c": ("100644", "")}):
                with self.assertRaisesRegex(ValueError, "disagree"):
                    verify()
            with patch.dict(files, msg=("120000", "")), self.assertRaisesRegex(ValueError, "irregular"):
                verify()
            with patch.dict(expected[owner], compilerInputs=rows[:-1]), self.assertRaisesRegex(ValueError, "disagree"):
                verify()
            worker.assert_not_called()

    def test_broken_artifact_links(self):
        self.artifact_fixture()
        compiler = self.root / "lib/lean/App/Client.trace"
        for path, old, new, error in [
            (compiler, b'"synthetic": false', b'"synthetic": true', "invalid trace"),
            (compiler, b"fixture/App:extraDep", b"unknown", "opaque extra"),
            (compiler, b"Module.name: App.Client", b"Module.name: App.Other", "ambiguous compiler"),
            (compiler, b'.c"', b'.o"', "trace output mismatch"),
            (Path(str(self.exe) + ".trace"), b"App.Client:linkInfo", b"App.Service:linkInfo", "unlinked"),
            (Path(str(self.archive) + ".trace"), Path(str(self.provider) + ".hash").read_bytes(),
             b"f" * 16, "link input hash mismatch"),
        ]:
            with self.subTest(error=error), patch.object(artifacts, "_lake_hashes") as worker:
                original = path.read_bytes()
                try:
                    path.write_bytes(original.replace(old, new, 1))
                    report = self.report()
                    with self.assertRaisesRegex(ValueError, error):
                        artifacts.bind_artifacts(self.root, {"lake-image/fixture.exe": report}, self.exe)
                    self.assertNotIn("entryModule", report)
                    worker.assert_not_called()
                finally:
                    path.write_bytes(original)


class DeploymentSelection(unittest.TestCase):
    """Pinned CLI and helper shapes. No compiler, linker or executable runs."""

    ENTRY = "ir/NoemaDist/Main.c.o.noexport"
    INIT = "initialize_noema_NoemaDist_Main"
    DIRECT = "ir/NoemaShell/Telemetry.c.o.export"
    OFFER = "ir/NoemaShell/Telemetry.c.o.noexport"
    SYMBOL = "initialize_noema_NoemaShell_Telemetry"
    WRAPPER = "ffi/noema_entry.o"
    ARCHIVE = "lib/noemasqlite.a"

    def setUp(self):
        self.defs = {self.ENTRY: {self.INIT}, self.DIRECT: {self.SYMBOL}, self.OFFER: {self.SYMBOL},
                     self.WRAPPER: {"__wrap_lean_run_main"}}
        self.report = dict(
            exe="bin/noema.exe", entryModule="NoemaDist.Main",
            jobs=[dict(inputs=[self.ENTRY, self.DIRECT, self.ARCHIVE]),
                  dict(path=self.ARCHIVE, inputs=[self.WRAPPER, self.OFFER])],
            objects=[dict(object=obj, direct=obj in (self.ENTRY, self.DIRECT), contributesSections=obj != self.OFFER)
                     for obj in self.defs],
            modules=[dict(module="NoemaDist.Main", symbol=self.INIT, selectedObject=self.ENTRY,
                          objectCandidates=[dict(object=self.ENTRY)]),
                     dict(module="NoemaShell.Telemetry", symbol=self.SYMBOL, selectedObject=self.DIRECT,
                          objectCandidates=[dict(object=self.DIRECT), dict(object=self.OFFER)])])
        self.log = [dict(message="ld.lld: Loaded noemasqlite.a(noema_entry.o) for __wrap_lean_run_main")]
        self.members, extracted, unused = selection._loads(self.report, self.defs, self.log)
        entry = [[self.INIT, 4096], ["run_main", 4200], ["_lean_main", 4300]]
        wrapper = [["__wrap_lean_run_main", 5000], ["__wrap_lean_io_mark_end_initialization", 5100]]
        telemetry = [[self.SYMBOL, 8192], [selection.AUTO, 8300], ["noema_record_main", 8400]]
        runtime = {"lean_run_main": 9100, "lean_io_mark_end_initialization": 9200}
        self.post = dict(entryModule="NoemaDist.Main", entryObject=self.ENTRY,
                         direct=sorted([self.ENTRY, self.DIRECT]), extracted=extracted, unextracted=unused, discarded=[],
                         providers={self.ENTRY: entry, self.DIRECT: telemetry, self.WRAPPER: wrapper},
                         external=dict(runtime=runtime),
                         startup=dict(targets=[
                             [self.ENTRY, ".text$main", 61, self.INIT, self.INIT, 4096],
                             [self.ENTRY, ".text$main", 101, "run_main", "run_main", 4200],
                             [self.ENTRY, ".text$run_main", 100, "_lean_main", "_lean_main", 4300],
                             [self.ENTRY, ".text$main", 69, "lean_io_mark_end_initialization", wrapper[1][0], 5100],
                             [self.ENTRY, ".text$main", 111, "lean_run_main", wrapper[0][0], 5000],
                             [self.WRAPPER, ".text", 164, "noema_record_main", "noema_record_main", 8400],
                             [self.WRAPPER, ".text", 458, selection.AUTO, selection.AUTO, 8300],
                             [self.WRAPPER, ".text", 486, "__real_lean_io_mark_end_initialization",
                              "lean_io_mark_end_initialization", 9200],
                             [self.WRAPPER, ".text", 571, "__real_lean_run_main", "lean_run_main", 9100],
                         ]))
        self.report["selection"] = self.post

    def test_post_link_entry_independent_of_catalog(self):
        selection.validate_selection(self.report, "NoemaDist.Main")
        self.report["catalog"] = {"NoemaDist.Main": self.INIT}
        for key in ("entryObject", "entryModule", "startup"):
            with self.subTest(key=key), patch.dict(self.post), self.assertRaisesRegex(ValueError, "entry"):
                del self.post[key]
                selection.validate_selection(self.report, "NoemaDist.Main")
        with patch.dict(self.report, exe="bin/noema-lean-index.exe"), self.assertRaisesRegex(ValueError, "entry"):
            selection.validate_selection(self.report, "NoemaDist.Main")
        with patch.dict(self.post["startup"], targets=self.post["startup"]["targets"][1:]), \
                self.assertRaisesRegex(ValueError, "missing recorded startup"):
            selection.validate_selection(self.report, "NoemaDist.Main")
        with patch.dict(self.post["providers"], {self.OFFER: [[self.SYMBOL, 8192]]}), \
                self.assertRaisesRegex(ValueError, "unextracted"):
            selection.validate_selection(self.report, "NoemaDist.Main")
        self.report["modules"][1]["selectedObject"] = self.OFFER
        with self.assertRaisesRegex(ValueError, "wrong selected object"):
            selection.validate_selection(self.report, "NoemaDist.Main")

    def test_ownership_follows_selected_objects_only(self):
        graph = Graph()
        pin = sha256(b"image").hexdigest()
        exe = graph.node("artifact", self.report["exe"], pin)
        archive = graph.node("artifact", self.ARCHIVE, pin)
        for path in self.defs:
            graph.node("artifact", path, pin)
        append_selection(graph, pin, self.report)
        rows = graph.events[pin]
        self.assertIn(["direct-object", exe, "artifact:" + self.DIRECT], rows)
        self.assertIn(["extracted-member", archive, "artifact:" + self.WRAPPER], rows)
        self.assertIn(["unextracted-member", archive, "artifact:" + self.OFFER], rows)
        self.assertIn(["selected-provider", exe, "artifact:" + self.WRAPPER], rows)
        self.assertEqual([row[2] for row in rows if row[0] == "initializer"],
                         ["artifact:" + self.ENTRY, "artifact:" + self.DIRECT])
        self.assertNotIn(["selected-provider", exe, "artifact:" + self.OFFER], rows)
        self.post["discarded"] = [self.DIRECT]
        with self.assertRaisesRegex(ValueError, "inconsistent live"):
            append_selection(graph, pin, self.report)

    def test_addresses_extractions_and_variants(self):
        self.assertEqual(self.members, {"noema_entry.o": self.WRAPPER})
        self.assertEqual(self.post["unextracted"], [[self.ARCHIVE, self.OFFER]])
        with self.assertRaisesRegex(ValueError, "ambiguous extraction"):
            selection._loads(self.report, self.defs, self.log * 2)
        with self.assertRaisesRegex(ValueError, "unbound"):
            selection._loads(self.report, self.defs, [dict(message=self.log[0]["message"].replace(
                "__wrap_lean_run_main", self.INIT))])

        def resolve(file, rva):
            raw = ("Address  Size     Align Out     In      Symbol\n"
                   "00001000 00003000  4096 .text\n"
                   f"00002000 00000020    16         {file}:(.text${self.SYMBOL})\n"
                   f"{rva:08x} 00000000     0                 {self.SYMBOL}\n").encode()
            paths = ["Z:/.lake/build/" + self.DIRECT, "Z:/.lake/build/" + self.ENTRY]
            spellings = selection._spellings(paths + [paths[0].replace("/", "\\")], {self.DIRECT, self.ENTRY})
            return selection._mapped(BytesIO(raw), spellings, self.members,
                                     self.defs, {self.SYMBOL: 8192}, self.ENTRY)[0]

        self.assertEqual(resolve("Z:/.lake/build/" + self.DIRECT, 8192), {self.SYMBOL: self.DIRECT})
        self.assertEqual(resolve(("Z:/.lake/build/" + self.DIRECT).replace("/", "\\\\"), 8192),
                         {self.SYMBOL: self.DIRECT})
        with self.assertRaisesRegex(ValueError, "unknown direct"):
            resolve("Y:/.lake/build/" + self.DIRECT, 8192)
        for target in (Path(self.OFFER).name, "Z:/.lake/build/" + self.ENTRY):
            with self.subTest(target=target), self.assertRaisesRegex(ValueError, "provider"):
                resolve(target, 8192)
        with self.assertRaisesRegex(ValueError, "RVA"):
            resolve("Z:/.lake/build/" + self.DIRECT, 8193)

    def test_wrapper_target_is_read_from_image(self):
        # main+0x6f is the REL32 operand for lean_run_main in this CLI object.
        site = 0x106f
        wrapper, unwrapped = 0x2000, 0x3000
        for actual in (wrapper, unwrapped):
            raw = bytes(0x6e) + b"\xe8" + struct.pack("<i", actual - site - 4)
            args = BytesIO(raw), (0x1000, len(raw), 0), site, wrapper, False
            if actual == wrapper:
                selection._relative(*args)
            else:
                with self.assertRaisesRegex(ValueError, "substituted startup target"):
                    selection._relative(*args)


if __name__ == "__main__":
    unittest.main()
