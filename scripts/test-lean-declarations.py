"""Exercise native definition ingestion on a built checkout, including rejected readbacks."""
from pathlib import Path
import os
import runpy
import subprocess
import tempfile
import unittest

tool = runpy.run_path(str(Path(__file__).with_name("replay-lean-declarations.py")))


class NativeDeclarations(unittest.TestCase):
    def test_inventory_and_replay(self):
        # A previously blocked consumer remains in the request even when
        # executable extraction succeeds. Its provider is an extra record.
        report = dict(roots=["Noema.FFmt.quiet", "Noema.IntWidth.casesOn"],
                      blockers=[dict(capability="site", roots=["Noema.FFmt.quiet"],
                                     causes=[dict(name="Nat.bitwise", roots=["Noema.FFmt.quiet"])])])
        roots, targets, pairs = tool["select"](report, "site")
        self.assertEqual(targets, ["Noema.FFmt.quiet"])
        self.assertEqual(pairs, [["Nat.bitwise", ["Nat.bitwise"]], ["Noema.FFmt.quiet", ["Nat.bitwise"]]])
        pairs.append([roots[1], [roots[1]]])
        source = tool["driver"]([])
        with tempfile.TemporaryDirectory() as folder:
            out = Path(folder)
            db = out / "native.db"
            (out / "roots.json").write_bytes(tool["packed"](roots))
            (out / "requests.json").write_bytes(tool["packed"](pairs))
            # Exercise the record binding with controlled distinct pins.
            # Full import inventory hashing belongs to the production driver.
            run = tool["run_lean"]
            run(out, source, "inventory")
            self.assertEqual(tool["load"](out / "extraction.json")["acceptedRoots"], roots[:1])
            run(out, source, "capture", "original")
            rows = tool["load"](out / "export.json")
            schema = tool["load"](out / "schema.json")
            rev, data = tool["store"](db, schema, rows, None)
            self.assertEqual(tool["store"](db, schema, rows, rev), (rev, data))
            readback = out / "readback.json"
            readback.write_bytes(tool["packed"](data))
            run(out, source, "replay", "original")
            result = tool["load"](out / "checks.json")
            self.assertEqual([x["root"] for x in result], [p[0] for p in pairs])
            self.assertTrue(all("axioms" in item and "refused" not in item for item in result))
            self.assertEqual(result[-1]["kinds"], ["dependentMotive"])
            for wrong, pin, message in [
                (data, "changed", "stale metadata"),
                (data[::-1], "original", "wrong declaration key"),
                (data[:-1], "original", "wrong readback count"),
                ([[data[0][0], data[1][1]], *data[1:]], "original", "stale metadata"),
                ([[data[0][0], "ff"], *data[1:]], "original", "malformed value"),
            ]:
                readback.write_bytes(tool["packed"](wrong))
                with self.assertRaisesRegex(ValueError, message):
                    run(out, source, "replay", pin)
            with self.assertRaisesRegex(ValueError, "modified readback"):
                tool["store"](db, schema, [[data[0][0], data[1][1]], *data[1:]], rev)

    def test_controls(self):
        env = dict(os.environ, LEAN_PATH=str(tool["LIB"]))
        for script in ["CheckSortAnalysis", "CheckSortLowering", "CheckSortReplay"]:
            subprocess.run(["lean", "-DwarningAsError=true", "scripts/" + script + ".lean"],
                           cwd=tool["ROOT"], env=env, check=True)

    def test_request_validation(self):
        for bad in [["a", "a"], [""], [], ["a", None]]:
            with self.assertRaises(ValueError):
                tool["names"](bad)
        with self.assertRaises(ValueError):
            tool["driver"](["A\n#eval 42"])


if __name__ == "__main__":
    unittest.main()
