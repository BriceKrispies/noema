"""WG-7276 coordinator agreement check for the trusted Rust fixture below.

Requires the pinned MIR exporter, noema-rust-translate, rustc, Node and TypeScript.
There is deliberately no command-line input for executing arbitrary source.
"""
import hashlib
import itertools
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
EXE = ".exe" if os.name == "nt" else ""
EXPORT = ROOT / "plugins/rust/mir-export/target/release" / ("noema-mir-export" + EXE)
TOOL = ROOT / ".lake/build/bin" / ("noema-rust-translate" + EXE)
CRATE = """pub fn step(x: u8) -> u8 { x * 5 + 7 }
pub fn both(x: u8) -> u8 { step(step(x)) }
pub fn sum(x: u32, y: u32) -> u32 { x + y }
pub fn mix(x: u32, y: u32) -> u32 { sum(x, y) * y - x }
pub fn choose(x: i16, y: i16) -> i16 { if x < y { x } else { y } }
pub fn constant() -> u32 { 19 }
pub fn wide(x: u64) -> u64 { x }
pub fn recursive(x: u32) -> u32 { if x == 0 { 0 } else { recursive(x - 1) } }
pub fn foreign() -> u32 { std::process::id() }
"""
U32 = (0, 1, 2, 2147483647, 2147483648, 4000000001, 4294967295)
I16 = (-32768, -32767, -1, 0, 1, 32766, 32767)
CASES = {
    "both": ("u8", [(x,) for x in range(256)]),
    "mix": ("u32", list(itertools.product(U32, repeat=2))),
    "choose": ("i16", list(itertools.product(I16, repeat=2))),
    "constant": ("u32", [()]),
}


def run(*cmd, cwd=None, env=None):
    return subprocess.check_output(cmd, cwd=cwd, env=env, timeout=90)


def refuse(reason, *args):
    p = subprocess.run([TOOL, *args], capture_output=True, timeout=45)
    if p.returncode == 0 or p.stdout.strip() or reason.encode() not in p.stderr:
        raise AssertionError((args, reason, p.returncode, p.stdout[:100], p.stderr[:400]))


def tools():
    pins = json.loads((ROOT / "plugins/typescript/pins.json").read_bytes())
    node = Path(shutil.which("node") or "node").resolve(strict=True)
    lib = Path(os.environ.get("TSLIB", Path(os.environ.get("APPDATA", "")) / "npm/node_modules/typescript/lib"))
    tsc = (lib / "tsc.js").resolve(strict=True)
    for path, key, rel in ((node, "node", node.name), (tsc, "typescript", "lib/tsc.js")):
        if pins[key]["files"].get(rel) != hashlib.sha256(path.read_bytes()).hexdigest():
            raise ValueError(f"unrecognized {key} toolchain: {path}")
    return node, tsc


def compile_fixture(base):
    rustc = Path(run("rustup", "which", "--toolchain", "nightly-2026-04-16", "rustc").decode().strip())
    env = dict(os.environ, NOEMA_MIR_OUT=str(base), NOEMA_SRC_ROOT=str(base),
               NOEMA_MODEL_ITEMS="", NOEMA_MODEL_CRATES="", NOEMA_WORKSPACE_CRATES="")
    env["PATH"] = str(rustc.parent) + os.pathsep + env["PATH"]
    if os.name != "nt":
        env["LD_LIBRARY_PATH"] = os.pathsep.join([str(rustc.parent.parent / "lib"),
                                                  env.get("LD_LIBRARY_PATH", "")])
    opts = ["--edition=2021", "-C", "overflow-checks=off", "--out-dir", base]
    (base / "probe.rs").write_text(CRATE, encoding="utf-8")
    run(EXPORT, rustc, "--crate-type", "lib", "--crate-name", "probe", "--emit=metadata",
        *opts, base / "probe.rs", cwd=base, env=env)
    blob = base / "probe.lib.nmrx"
    run("lean", "--run", ROOT / "scripts/check-rust-account.lean", blob, cwd=ROOT,
        env=dict(os.environ, LEAN_PATH=str(ROOT / ".lake/build/lib/lean")))
    # The rejected nested item must never resolve to the caller's generated return block.
    (base / "collision.rs").write_text(
        'pub fn f(x: u8) -> u8 { #[inline(never)] fn bb1(x: u8) -> u8 { '
        'unsafe { core::arch::asm!(""); } !x } bb1(x) }', encoding="utf-8")
    run(EXPORT, rustc, "--crate-type", "lib", "--crate-name", "collision", "--emit=metadata",
        *opts, base / "collision.rs", cwd=base, env=env)
    collision = base / "collision.lib.nmrx"
    refuse("generated identity", "account", collision)
    refuse("generated identity", "snapshot", "collision::f", "--", collision)
    program = ["mod probe;", "fn main() {"]
    plan, calls = [], []
    for i, (name, (ty, rows)) in enumerate(CASES.items()):
        plan.append(f"fn {i} probe::{name} {','.join([ty] * len(rows[0]))} {ty}")
        for args in rows:
            program.append('println!("{}", probe::' + name + '(' + ', '.join(map(str, args)) + '));')
            plan.append(f"case {i}" + "".join(f" {n}" for n in args))
            calls.append([name, args])
    (base / "main.rs").write_text("\n".join(program + ["}"]), encoding="utf-8")
    run(rustc, "-A", "dead_code", *opts, base / "main.rs", cwd=base, env=env)
    rust = [int(s) for s in run(base / ("main" + EXE), cwd=base, env=env).splitlines()]
    (base / "calls").write_bytes(("\n".join(plan) + "\n").encode())
    cek = run(TOOL, "corpus-run", base / "calls", blob).decode().splitlines()
    expected = [f"{i} {args} => {r}" for (i, args), r in zip(
        (p[5:].partition(" ")[::2] for p in plan if p.startswith("case ")), rust)]
    if len(rust) != len(calls) or cek != expected:
        raise AssertionError(("reference machine disagrees", [(a, b) for a, b in
                              itertools.zip_longest(cek, expected) if a != b][:3]))
    return blob, calls, rust


def export_snapshot(base, dest):
    blob, calls, rust = compile_fixture(base)
    roots = ["probe::" + name for name in CASES]
    raw = run(TOOL, "snapshot", *roots, "--", blob)
    assert run(TOOL, "snapshot", *reversed(roots), "--", blob) == raw
    data = json.loads(raw)
    assert data["schema"] == "noema.snapshot.export.v1"
    assert data["roots"] == sorted("rust." + r for r in roots)
    objects = {o["id"]: o for o in data["objects"]}
    assert len(objects) == len(data["objects"])
    assert "rust.probe::step" in objects and "rust.probe::wide" not in objects
    for obj in objects.values():
        assert set(obj["dependencies"]) <= objects.keys()
        if "body" in obj:
            assert obj["source"]["file"].endswith("probe.rs")
    refuse("snapshot.duplicate-root", "snapshot", roots[0], roots[0], "--", blob)
    refuse("snapshot.missing", "snapshot", "probe::absent", "--", blob)
    refuse("snapshot.not-body-entry", "snapshot", "probe::both::bb0", "--", blob)
    refuse("snapshot.", "snapshot", *roots, "probe::foreign", "--", blob)
    for bad, why in [("wide", "64"), ("recursive", "lowering.recursion")]:
        info = json.loads(run(TOOL, "snapshot", f"probe::{bad}", "--", blob))
        path = dest / (bad + ".bin")
        path.write_bytes(bytes.fromhex(info["snapshot_hex"]))
        refuse(why, "typescript", path, info["sha256"], f"bad=rust.probe::{bad}")
    return data, objects, calls, rust


def check():
    node, tsc = tools()
    with tempfile.TemporaryDirectory(prefix="noema-ts-") as tmp:
        dest = Path(tmp)
        with tempfile.TemporaryDirectory(prefix="noema-source-") as src:
            data, objects, calls, rust = export_snapshot(Path(src), dest)
        # No source or compiler export remains at code generation time.
        snapshot = dest / "snapshot.bin"
        payload = bytes.fromhex(data["snapshot_hex"])
        snapshot.write_bytes(payload)
        digest = hashlib.sha256(payload).hexdigest()
        assert digest == data["sha256"]
        plan = dest / "calls.json"
        plan.write_text(json.dumps([[f"rust.probe::{n}", [[CASES[n][0], str(x)] for x in xs]]
                                    for n, xs in calls]), encoding="utf-8")
        stored = run("lean", "--run", ROOT / "scripts/check-snapshot-calls.lean", snapshot, plan,
                     cwd=ROOT, env=dict(os.environ, LEAN_PATH=str(ROOT / ".lake/build/lib/lean")))
        if [int(x) for x in stored.splitlines()] != rust:
            raise AssertionError("stored kernel program disagrees with compiled Rust")
        names = [f"{name}=rust.probe::{name}" for name in CASES]
        args = ["typescript", snapshot, digest]
        raw = run(TOOL, *args, *names, cwd=dest)
        assert run(TOOL, *args, *reversed(names), cwd=dest) == raw
        result = json.loads(raw)
        assert result["snapshot_id"] == data["snapshot_id"] and result["sha256"] == digest
        symbols = result["symbols"]
        assert len({s["name"] for s in symbols}) == len(symbols)
        assert {s["name"] for s in symbols if s["exported"]} == set(CASES)
        assert {s["id"] for s in symbols} == {k for k, o in objects.items() if "body" in o}
        for s in symbols:
            assert s["content_id"] == objects[s["id"]]["content_id"]
        refuse("lowering.duplicate-export", *args, *names, names[0])
        refuse("lowering.missing-definition", *args, *names, "missing=absent")
        refuse("name.then-export", *args, "then=rust.probe::both")
        refuse("name.shadow", *args, "a0=rust.probe::step", names[0])
        snapshot.write_bytes(payload + b"\x00")
        refuse("snapshot.digest-mismatch", *args, *names)
        refuse("snapshot.invalid-encoding", "typescript", snapshot, hashlib.sha256(payload + b"\x00").hexdigest(), *names)
        env = {k: v for k, v in os.environ.items() if k not in ("NODE_OPTIONS", "NODE_PATH")}
        (dest / "package.json").write_text('{"type":"module"}', encoding="utf-8")
        (dest / "run.mjs").write_text(
            'import * as m from "./module.js";\n'
            'const cases = ' + json.dumps(calls) + ';\n'
            'console.log(JSON.stringify([Object.keys(m).sort(), cases.map(([n,x])=>m[n](...x))]));\n',
            encoding="utf-8")

        def execute(source):
            (dest / "module.ts").write_text(source, encoding="utf-8")
            run(node, tsc, "--strict", "--target", "ES2020", "--module", "ES2020",
                "--skipLibCheck", "--noEmitOnError", "module.ts", cwd=dest, env=env)
            keys, values = json.loads(run(node, "run.mjs", cwd=dest, env=env))
            assert keys == sorted(CASES)
            return values

        source = result["source"]
        if execute(source) != rust:
            raise AssertionError("emitted module disagrees with compiled Rust")
        mutant = source.replace("Math.imul(", "Math.max(")
        if mutant == source or execute(mutant) == rust:
            raise AssertionError("changed arithmetic escaped detection")
        print(f"{len(calls)} Rust, MIR reference, stored kernel and TypeScript results agree. "
              f"{len(symbols)} functions traced. Changed arithmetic detected.")


if __name__ == "__main__":
    check()
