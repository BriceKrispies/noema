"""WG-7171. Run directly with python -B scripts/test-cargo-archives.py."""
import hashlib
import os
from pathlib import Path
import tempfile
import unittest

import cargo_archives
import cargo_lock

A, B = "registry+https://a.example/index", "registry+https://b.example/index"
DATA = b"opaque archive bytes\n"
SHA = hashlib.sha256(DATA).hexdigest()


def package(name="dep", source=A):
    return (f'\n[[package]]\nname = "{name}"\nversion = "1.0.0"\n'
            f'source = "{source}"\nchecksum = "{SHA}"\n')


def lock(*packages):
    return ('version = 4\n[[package]]\nname = "local"\nversion = "1.0.0"\n'
            + ''.join(packages)).encode()


class Archives(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name).resolve()
        self.cache = self.root / "archives"
        self.cache.mkdir()
        self.file = self.cache / "dep-1.0.0.crate"
        self.raw = lock(package())
        self.graph = cargo_lock.project(self.raw)

    def test_exact_mapping_missing_and_stale_bytes(self):
        raw = lock(package(), package("missing"), package("dep", B))
        second = self.root / "other"
        second.mkdir()
        self.file.write_bytes(DATA)
        stale = b"same name and version but from the other registry"
        (second / self.file.name).write_bytes(stale)
        result = cargo_archives.check(raw, cargo_lock.project(raw), {A: self.cache, B: second})
        self.assertEqual([result[k] for k in ("checked", "missing", "mismatches")], [1, 1, 1])
        self.assertEqual([r["index"] for r in result["rows"]], [1, 2, 3])
        good, absent, bad = result["rows"]
        self.assertEqual((good["actual"], good["bytes"], good["status"]), (SHA, len(DATA), "checked"))
        self.assertEqual((absent["reason"], absent["actual"]), ("missing-archive", None))
        self.assertEqual((bad["source"], bad["actual"], bad["status"]),
                         (B, hashlib.sha256(stale).hexdigest(), "mismatch"))

    def test_no_search_and_no_ambient_mapping(self):
        (self.root / self.file.name).write_bytes(DATA)
        for mapping, reason in (({}, "unmapped-source"), ({B: self.root}, "unmapped-source"),
                                ({A: self.cache}, "missing-archive"), ({A: self.root / "absent"}, "missing-directory")):
            with self.subTest(reason=reason):
                result = cargo_archives.check(self.raw, self.graph, mapping)
                self.assertEqual(result["missing"], 1)
                self.assertEqual(result["rows"][0]["reason"], reason)

    def test_duplicate_or_detached_input(self):
        duplicate = lock(package(), package())
        alias = lock(package(), package("DEP"))
        for raw, claim in ((duplicate, self.graph), (self.raw, self.graph + self.graph),
                           (alias, cargo_lock.project(alias)), (self.raw, [*self.graph[:-1],
                            dict(self.graph[-1], name="../dep")])):
            with self.subTest(raw=raw), self.assertRaises(ValueError):
                cargo_archives.check(raw, claim, {A: self.cache})

    def test_refuse_directory_aliases_and_unsafe_files(self):
        for mapping in ({A: self.cache, B: self.cache}, {A: Path("relative")},
                        {A: self.root / ".." / self.root.name}):
            with self.subTest(mapping=mapping), self.assertRaises(ValueError):
                cargo_archives.check(self.raw, self.graph, mapping)
        self.file.mkdir()
        with self.assertRaises(ValueError):
            cargo_archives.check(self.raw, self.graph, {A: self.cache})

    def test_refuse_hardlinks(self):
        outside = self.root / "outside"
        outside.write_bytes(DATA)
        try:
            os.link(outside, self.file)
        except OSError as exc:
            self.skipTest(str(exc))
        with self.assertRaises(ValueError):
            cargo_archives.check(self.raw, self.graph, {A: self.cache})

    def test_refuse_symlinks_in_file_and_ancestors(self):
        outside = self.root / "outside"
        outside.write_bytes(DATA)
        alias = self.root / "link"
        try:
            self.file.symlink_to(outside)
            alias.symlink_to(self.cache, target_is_directory=True)
        except OSError as exc:
            self.skipTest(str(exc))
        for root in (self.cache, alias, alias / "missing"):
            with self.subTest(root=root), self.assertRaises(ValueError):
                cargo_archives.check(self.raw, self.graph, {A: root})


if __name__ == "__main__":
    unittest.main()
