"""Check WG-7275 against real NMRX exports from the pinned compiler.

Run after building noema-mir-export (release) and noema-rust-translate.
"""
from collections import Counter
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
EXE = ".exe" if os.name == "nt" else ""
EXPORT = ROOT / "plugins/rust/mir-export/target/release" / ("noema-mir-export" + EXE)
TRANSLATE = ROOT / ".lake/build/bin" / ("noema-rust-translate" + EXE)
SOURCES = {
    "alpha": """pub fn leaf(x: u32) -> u32 { x }
pub fn caller(x: u32) -> u32 { leaf(leaf(x)) }
pub fn borrow(x: &mut u32) -> &mut u32 { x }
pub fn write(x: &mut u32) { *borrow(x) = 17; }
pub fn field(p: &mut (u32, u32)) -> &mut u32 { &mut p.1 }
pub fn update(x: u32) -> u32 { let mut p = (x, x); *field(&mut p) = 29; p.1 }
pub fn effect(x: &mut u32) -> &mut u32 { *x = 7; x }
pub fn read(mut x: u32) -> u32 { *effect(&mut x) }
pub fn check(x: &mut u32) -> &mut u32 { assert!(*x != 0); x }
pub fn checked(mut x: u32) -> u32 { *check(&mut x) }
pub fn pid() -> u32 { std::process::id() }
""",
    "zeta": """pub fn leaf<T>(x: T) -> T { x }
pub fn concrete(x: u32) -> u32 { leaf(x) }
pub fn borrowed() -> &'static u32 { &42 }
""",
}


class RustAccount(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tmp = tempfile.TemporaryDirectory()
        cls.addClassCleanup(tmp.cleanup)
        cls.out = Path(tmp.name)
        rustc = Path(subprocess.check_output(
            ["rustup", "which", "--toolchain", "nightly-2026-04-16", "rustc"],
            text=True).strip())
        env = dict(os.environ, NOEMA_MIR_OUT=tmp.name, NOEMA_SRC_ROOT=tmp.name,
                   NOEMA_MODEL_ITEMS="", NOEMA_MODEL_CRATES="", NOEMA_WORKSPACE_CRATES="")
        env["PATH"] = str(rustc.parent) + os.pathsep + env["PATH"]
        if os.name != "nt":
            lib = rustc.parent.parent / "lib"
            env["LD_LIBRARY_PATH"] = os.pathsep.join(
                [str(lib)] + ([env["LD_LIBRARY_PATH"]] if env.get("LD_LIBRARY_PATH") else []))
        cls.blobs = []
        cls.expected = Counter()
        for name, source in SOURCES.items():
            path = cls.out / f"{name}.rs"
            path.write_text(source, encoding="utf-8")
            subprocess.run([EXPORT, rustc, "--crate-type", "lib", "--crate-name", name,
                            "--emit=metadata", "--edition=2021", "--out-dir", cls.out, path],
                           env=env, check=True)
            cls.blobs.append(cls.out / f"{name}.lib.nmrx")
            census = json.loads((cls.out / f"{name}.lib.census.json").read_bytes())
            cls.expected[name, "body"] = census["bodies"]
            cls.expected[name, "instance"] = census["sizes"]["instances"]
            cls.expected[name, "promoted"] = census["sizes"]["promoted_bodies"]
        cls.raw = subprocess.check_output([TRANSLATE, "account", *cls.blobs])
        cls.report = json.loads(cls.raw)

    def test_reconcile_export(self):
        self.assertEqual(self.report["schema"], "noema.rust.account.v1")
        self.assertEqual(self.report["scope"], "local-translation")
        rows = self.report["rows"]
        self.assertEqual(Counter((r["crate"], r["kind"]) for r in rows), +self.expected)
        totals = self.report["totals"]
        self.assertEqual(totals["bodies"], len(rows))
        self.assertEqual(totals["translated"] + totals["refused"], len(rows))
        self.assertEqual(totals["unselected_instances"], 1)
        for status in ("translated", "refused"):
            self.assertEqual(totals[status], sum(r["status"] == status for r in rows))
        for row in rows:
            with self.subTest(path=row["path"]):
                self.assertEqual(bool(row["definitions"]), row["status"] == "translated")
                self.assertEqual(bool(row["refusals"]), row["status"] == "refused")
                for reason in row["refusals"]:
                    self.assertTrue(reason["name"])
                    self.assertIsInstance(reason["detail"], str)

    def test_paths_and_decisions(self):
        rows = {r["path"]: r for r in self.report["rows"]}
        self.assertEqual(set(rows), {
            "alpha::leaf", "alpha::caller", "alpha::pid", "alpha::borrow", "alpha::write", "zeta::leaf", "zeta::concrete",
            "alpha::field", "alpha::update", "alpha::effect", "alpha::read", "alpha::check", "alpha::checked",
            "zeta::leaf@u32", "zeta::borrowed", "zeta::borrowed::{promoted#0}",
        })
        caller = rows["alpha::caller"]
        self.assertEqual(caller["source"]["file"], "alpha.rs")
        self.assertEqual(caller["source"]["line_lo"], 2)
        self.assertEqual(caller["dependencies"], ["alpha::leaf"])
        self.assertIn("rust.alpha::leaf", caller["references"])
        self.assertIn("rust.alpha::leaf", rows["alpha::leaf"]["definitions"])
        self.assertIn("rust.alpha::caller::bb0", caller["definitions"])
        writer = rows["alpha::write"]
        self.assertEqual(writer["dependencies"], ["alpha::borrow"])
        self.assertEqual(writer["status"], "translated", writer["refusals"])
        self.assertNotIn("rust.alpha::borrow", writer["references"])
        pid = rows["alpha::pid"]
        self.assertIn("std::process::id", pid["items"])
        self.assertIn("call:effect-item", [r["name"] for r in pid["refusals"]])
        instance = rows["zeta::leaf@u32"]
        self.assertEqual(instance["kind"], "instance")
        self.assertIn("account:instance-not-selected", [r["name"] for r in instance["refusals"]])
        promoted = rows["zeta::borrowed::{promoted#0}"]
        self.assertEqual(promoted["kind"], "promoted")
        self.assertIsNone(promoted["source"])

    def test_getter_substitution(self):
        rows = {r["path"]: r for r in self.report["rows"]}
        # An alias-only translation would erase the write or assertion.
        for caller, callee in (("read", "effect"), ("checked", "check")):
            row = rows["alpha::" + caller]
            self.assertIn("alpha::" + callee, row["dependencies"])
            self.assertEqual(row["status"], "refused")
            self.assertIn(dict(name="call:returned-reference", detail="alpha::" + callee), row["refusals"])
            self.assertEqual(row["definitions"], [])
        plan = self.out / "plan.txt"
        plan.write_bytes(b"fn 0 alpha::caller u32 u32\ncase 0 4294967295\n"
                         b"fn 1 alpha::update u32 u32\ncase 1 0\ncase 1 1\n")
        got = subprocess.check_output([TRANSLATE, "corpus-run", plan, *self.blobs], text=True)
        self.assertEqual(got.splitlines(), ["0 4294967295 => 4294967295", "1 0 => 29", "1 1 => 29"])

    def test_order_independent(self):
        paths = [r["path"] for r in self.report["rows"]]
        self.assertEqual(paths, sorted(set(paths)))
        self.assertEqual(self.raw, subprocess.check_output(
            [TRANSLATE, "account", *reversed(self.blobs)]))

    def test_no_partial_report(self):
        first, second = self.blobs
        truncated = self.out / "truncated.nmrx"
        truncated.write_bytes(second.read_bytes()[:-1])
        for bad in (first, truncated, self.out / "missing.nmrx"):
            with self.subTest(file=bad):
                result = subprocess.run([TRANSLATE, "account", first, bad], capture_output=True)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(result.stdout.strip(), b"")
                self.assertIn(b"duplicate crate identity" if bad == first else bad.name.encode(),
                              result.stderr)


if __name__ == "__main__":
    unittest.main()
