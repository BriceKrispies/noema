"""Compile the trusted integer fixture and check it against Noema.IntWidth (WG-7276).

Coordinator check after lake build noematargettest. The executable has no
external source input. Never use this harness to execute an ingested program.
"""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]


def main():
    pins = json.loads((ROOT / "plugins/typescript/pins.json").read_bytes())
    node = Path(shutil.which("node") or "node").resolve(strict=True)
    lib = Path(os.environ.get("TSLIB", Path(os.environ.get("APPDATA", "")) / "npm/node_modules/typescript/lib"))
    compiler = (lib / "tsc.js").resolve(strict=True)
    for path, key, rel in ((node, "node", node.name), (compiler, "typescript", "lib/tsc.js")):
        digest = hashlib.sha256(path.read_bytes()).hexdigest()
        if pins[key]["files"].get(rel) != digest:
            raise ValueError(f"unrecognized {key} toolchain: {path}")

    exe = ROOT / ".lake/build/bin" / ("noema-target-test.exe" if os.name == "nt" else "noema-target-test")
    fixture = json.loads(subprocess.check_output([exe, "--typescript-integers"], cwd=ROOT, timeout=60))
    with tempfile.TemporaryDirectory(prefix="noema-ts-agreement-") as tmp:
        path = Path(tmp)
        (path / "package.json").write_text('{"type":"module"}')
        (path / "integer.ts").write_text(fixture["source"], encoding="utf-8")
        (path / "cases.json").write_text(json.dumps(fixture["cases"]))
        (path / "check.mjs").write_text("""
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const m = await import("./integer.js");
const cases = JSON.parse(readFileSync("cases.json", "utf8"));
const seen = new Set();
for (const [name, [x, [y, result]]] of cases) {
  assert.equal(m[name](x, y), result, name + "(" + x + ", " + y + ")");
  seen.add(name);
}
assert.equal(seen.size, 18);
assert.equal(cases.length, 666);
assert.equal(m.number(-128, 0), 127);
assert.equal(m.nested(-1, 0), -1);
assert.equal(m.muli32(-1, 0), 0);
assert.equal(m.mulu32(4000000001, 3900000019), Number(BigInt.asUintN(32, 4000000001n * 3900000019n)));
assert.deepEqual(Object.keys(m).sort(), [...seen, "number", "nested"].sort());
console.log(cases.length, "fixed-width comparisons and module boundary controls passed");
""", encoding="utf-8")
        env = {k: v for k, v in os.environ.items() if k not in ("NODE_OPTIONS", "NODE_PATH")}
        subprocess.run([node, compiler, "--strict", "--target", "ES2020", "--module", "ES2020",
                        "--skipLibCheck", "--noEmitOnError", "integer.ts"], cwd=path, env=env, check=True, timeout=60)
        subprocess.run([node, "check.mjs"], cwd=path, env=env, check=True, timeout=30)


if __name__ == "__main__":
    main()
