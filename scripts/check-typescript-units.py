"""Check TypeScript configuration discovery from the tracked tree (WG-7273).

A project inside a larger checkout declares its own workspaces, has a package no workspace pattern or reference names, an
untracked configuration, one under node_modules and one outside the project. Only the tracked ones inside the project
are units, and the plan refuses to run without the tracked list.
Needs node and TSLIB (the directory holding typescript.js)."""
import json
import os
from pathlib import Path
import subprocess
import tempfile

EXPORT = Path(__file__).resolve().parents[1] / "plugins/typescript/export/tsexport.cjs"


def write(path, text):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(text, encoding="utf-8")


def config(include, **options):
    return json.dumps({"compilerOptions": {"strict": True, "noEmit": True}, "include": include, **options})


def main():
    lib = os.environ.get("TSLIB") or str(Path(os.environ["APPDATA"]) / "npm/node_modules/typescript/lib")
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp) / "checkout"
        proj = root / "web"
        write(proj / "package.json", json.dumps({"name": "web", "private": True, "workspaces": ["apps/*"]}))
        write(proj / "tsconfig.json", config(["*.ts"], references=[{"path": "./special/build.json"}]))
        write(proj / "main.ts", "export const main = 1;\n")
        write(proj / "special/build.json", config(["*.ts"]))
        write(proj / "special/index.ts", "export const special = 1;\n")
        write(proj / "apps/a/tsconfig.json", config(["src"]))
        write(proj / "apps/a/src/a.ts", "export const a = 1;\n")
        write(proj / "packages/b/tsconfig.json", config(["src"]))
        write(proj / "packages/b/src/b.ts", "export const b = 1;\n")
        write(proj / "tools/c/tsconfig.test.json", config(["c.test.ts"]))
        write(proj / "tools/c/c.test.ts", "export const c = 1;\n")
        write(proj / "café/tsconfig.json", config(["*.ts"]))
        write(proj / "café/entrée.ts", "export const value = 1;\n")
        write(proj / "node_modules/dep/tsconfig.json", config(["*.ts"]))
        write(root / "other/tsconfig.json", config(["*.ts"]))
        write(root / "other/o.ts", "export const o = 1;\n")
        git = ["git", "-C", str(root), "-c", "core.quotePath=false"]
        subprocess.run(["git", "init", "-q", str(root)], check=True)
        # Include both negative controls even with a global node_modules ignore rule.
        subprocess.run(git + ["add", "-f", "."], check=True)
        write(proj / "tsconfig.generated.json", config(["*.ts"]))
        write(proj / "scratch/tsconfig.json", config(["*.ts"]))
        tracked = Path(tmp) / "files.txt"
        listed = subprocess.check_output(git + ["ls-files"])
        controls = {"other/tsconfig.json", "web/node_modules/dep/tsconfig.json", "web/café/tsconfig.json"}
        if not controls.issubset(listed.decode("utf-8").splitlines()):
            raise ValueError("missing tracked control paths")
        tracked.write_bytes(listed)
        units = Path(tmp) / "units.tsv"
        base = ["node", str(EXPORT), "--tslib", lib, "--project", str(proj / "tsconfig.json"), "--repo", str(root)]
        refused = subprocess.run(base + ["--units-out", str(units)], capture_output=True)
        if refused.returncode == 0 or b"missing --tracked" not in refused.stderr or units.exists():
            raise ValueError(("expected refusal without --tracked", refused.stdout, refused.stderr))
        subprocess.run(base + ["--tracked", str(tracked), "--units-out", str(units)], check=True, capture_output=True)
        found, files, unit = set(), {}, None
        for line in units.read_text(encoding="utf-8").splitlines():
            kind, *rest = line.split("\t")
            if kind == "unit":
                unit = rest[0]
                if unit in found:
                    raise ValueError(f"duplicate unit {unit}")
                found.add(unit)
            elif kind == "file":
                files.setdefault(unit, set()).add(rest[0])
        want = {"tsconfig.json", "apps/a/tsconfig.json", "packages/b/tsconfig.json",
                "tools/c/tsconfig.test.json", "special/build.json", "café/tsconfig.json"}
        if found != want:
            raise ValueError(f"units {sorted(found)}, expected {sorted(want)}")
        if files.get("packages/b/tsconfig.json") != {"packages/b/src/b.ts"}:
            raise ValueError(f"packages/b files {files.get('packages/b/tsconfig.json')}")
        if files.get("café/tsconfig.json") != {"café/entrée.ts"}:
            raise ValueError(f"Unicode files {files.get('café/tsconfig.json')}")
        # A tracked path that has disappeared from the checkout cannot be silently dropped.
        (proj / "packages/b/tsconfig.json").unlink()
        missing = Path(tmp) / "missing.tsv"
        refused = subprocess.run(base + ["--tracked", str(tracked), "--units-out", str(missing)],
                                 capture_output=True)
        if refused.returncode == 0 or b"missing project configuration" not in refused.stderr or missing.exists():
            raise ValueError(("expected refusal for missing tracked config", refused.stdout, refused.stderr))
        print(f"ok: {len(found)} units, missing tracked config refused, unrelated configs excluded")


if __name__ == "__main__":
    main()
