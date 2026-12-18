"""WG-7171. Run directly with python -B scripts/test-cargo-lock.py."""
from copy import deepcopy
import unittest

from cargo_lock import project, verify

A = "registry+https://one.example/index"
B = "registry+https://two.example/second"
SHA = "0123456789abcdef" * 4


def package(name, version="1.0.0", *, source=None, refs=()):
    row = f'\n[[package]]\nname = "{name}"\nversion = "{version}"\n'
    if source is not None:
        row += f'source = "{source}"\nchecksum = "{SHA}"\n'
    if refs:
        row += 'dependencies = [' + ', '.join(f'"{r}"' for r in refs) + ']\n'
    return row


def lock(*rows, version=4):
    return (f"version = {version}\n" + "".join(rows)).encode()


class LockGraph(unittest.TestCase):
    def test_forward_references_all_rows_and_version_forms(self):
        version = "2.0.0-rc.1+sdk-1.001"
        rows = [package("root", refs=[f"dep {version} ({B})", "dep 1.0.0", "local"]),
                package("dep", source=A), package("dep", version, source=A),
                package("dep", version, source=B), package("local"), package("unreachable")]
        expected = [
            dict(name="root", version="1.0.0", source=None, checksum=None, dependencies=[3, 1, 4]),
            dict(name="dep", version="1.0.0", source=A, checksum=SHA, dependencies=[]),
            dict(name="dep", version=version, source=A, checksum=SHA, dependencies=[]),
            dict(name="dep", version=version, source=B, checksum=SHA, dependencies=[]),
            dict(name="local", version="1.0.0", source=None, checksum=None, dependencies=[]),
            dict(name="unreachable", version="1.0.0", source=None, checksum=None, dependencies=[]),
        ]
        for schema in (3, 4):
            raw = lock(*rows, version=schema)
            self.assertEqual(project(raw), expected)
            verify(raw, expected)

    def test_local_priority_after_version_resolution(self):
        local = package("dep", refs=["root"])
        remote = package("dep", source=B)
        root = package("root", refs=["dep", f"dep 1.0.0 ({B})"])
        graph = project(lock(root, remote, local))
        self.assertEqual(graph[0]["dependencies"], [2, 1])
        self.assertEqual(graph[2]["dependencies"], [0])
        with self.assertRaises(ValueError):
            project(lock(root, remote, local, package("dep", "2.0.0")))

    def test_refuse_duplicates_even_when_unreachable(self):
        for rows in ([package("leaf")] * 2, [package("leaf", source=A)] * 2,
                     [package("unused", refs=["leaf", "leaf 1.0.0"]), package("leaf")],
                     [package("unused", refs=["leaf", f"leaf 1.0.0 ({A})"]), package("leaf", source=A)]):
            with self.subTest(rows=rows), self.assertRaises(ValueError):
                project(lock(package("root"), *rows))

    def test_refuse_bad_references(self):
        for ref in ("", "missing", "dep", "dep 1.0.0", "dep 2.0.0", "dep  1.0.0",
                    "dep 1.0.0 (registry+https://other)", f"dep 1.0.0 {A}",
                    f"dep 1.0.0 ({A}) extra", " dep", "dep 01.0.0", "dep 1.0.0 ()"):
            with self.subTest(ref=ref), self.assertRaises(ValueError):
                project(lock(package("root", refs=[ref]), package("dep", source=A), package("dep", source=B)))

    def test_reject_malformed_and_unsupported_data(self):
        base = lock(package("ok"))
        registry = lock(package("ok", source=A))
        invalid = [
            b"\xff", b"version=4\npackage=[]", base + b"unknown=true\n",
            b"meta = 0\n" + base, base + b'name = "twice"\n', base + b'checksum = "a"\n',
            base + b"dependencies = [1]\n", base + b'dependencies = "abc"\n',
            base.replace(b"version = 4", b"version = 4.0"), lock(package("ok"), version=5),
            registry.replace(SHA.encode(), b"A" * 64), registry.replace(SHA.encode(), b"a" * 63),
            registry.split(b"checksum")[0],
        ]
        invalid += [lock(package("bad", v)) for v in
                    ("01.2.3", "0.1", "1.0.0-01", "1.2.3+a..b", "18446744073709551616.0.0")]
        invalid += [lock(package(n)) for n in ("_", "9pkg", "non.ascii", "é")]
        invalid += [lock(package("ok", source=s)) for s in
                    ("git+https://host/repo", "registry+http://host", A + "//path", A + "/..",
                     "registry+https://bad-.example", A + "#rev", A + "?redirect")]
        for raw in invalid:
            with self.subTest(raw=raw), self.assertRaises(ValueError):
                project(raw)

    def test_reject_stale_resolution_and_tampered_graph(self):
        raw = lock(package("root", refs=["dep 1.0.0"]), package("dep", source=A),
                   package("dep", "2.0.0", source=B))
        graph = project(raw)
        for changed in (raw.replace(b"dep 1.0.0", b"dep 2.0.0"),
                        raw.replace(SHA.encode(), b"0" * 64, 1), raw.replace(A.encode(), B.encode())):
            with self.subTest(changed=changed), self.assertRaises(ValueError):
                verify(changed, graph)
        for field, value in [("dependencies", [True]), ("dependencies", [1.0]),
                             ("dependencies", [2]), ("checksum", "fake"), ("unexpected", 1)]:
            tampered = deepcopy(graph)
            tampered[0][field] = value
            with self.subTest(field=field, value=value), self.assertRaises(ValueError):
                verify(raw, tampered)
        for wrong in (graph[:-1], graph[::-1], graph + graph[:1]):
            with self.assertRaises(ValueError):
                verify(raw, wrong)


if __name__ == "__main__":
    unittest.main()
