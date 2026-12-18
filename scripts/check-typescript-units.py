"""Check the TypeScript units plan (NM-52): candidates are the tracked configurations under the project.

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


def config(include):
    return json.dumps({"compilerOptions": {"strict": True, "noEmit": True}, "include": include})


def main():
    lib = os.environ["TSLIB"]
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp) / "checkout"
        proj = root / "web"
        write(proj / "package.json", json.dumps({"name": "web", "private": True, "workspaces": ["apps/*"]}))
        write(proj / "tsconfig.json", config(["*.ts"]))
        write(proj / "main.ts", "export const main = 1;\n")
        write(proj / "apps/a/tsconfig.json", config(["src"]))
        write(proj / "apps/a/src/a.ts", "export const a = 1;\n")
        write(proj / "packages/b/tsconfig.json", config(["src"]))
        write(proj / "packages/b/src/b.ts", "export const b = 1;\n")
        write(proj / "tools/c/tsconfig.test.json", config(["c.test.ts"]))
        write(proj / "tools/c/c.test.ts", "export const c = 1;\n")
        write(proj / ".gitignore", "node_modules/\nscratch/\n")
        write(proj / "node_modules/dep/tsconfig.json", config(["*.ts"]))
        write(proj / "scratch/tsconfig.json", config(["*.ts"]))
        write(root / "other/tsconfig.json", config(["*.ts"]))
        write(root / "other/o.ts", "export const o = 1;\n")
        git = ["git", "-C", str(root), "-c", "user.name=t", "-c", "user.email=t@example.invalid"]
        subprocess.run(["git", "init", "-q", str(root)], check=True)
        subprocess.run(git + ["add", "."], check=True)
        subprocess.run(git + ["commit", "-qm", "fixture"], check=True)
        tracked = Path(tmp) / "files.txt"
        listed = subprocess.run(["git", "-C", str(root), "ls-files", "--", "web"], check=True, capture_output=True, text=True)
        tracked.write_text(listed.stdout, encoding="utf-8")
        units = Path(tmp) / "units.tsv"
        base = ["node", str(EXPORT), "--tslib", lib, "--project", str(proj / "tsconfig.json"), "--repo", str(root)]
        refused = subprocess.run(base + ["--units-out", str(units)], capture_output=True, text=True)
        if refused.returncode == 0:
            raise ValueError("the plan ran without the tracked list")
        subprocess.run(base + ["--tracked", str(tracked), "--units-out", str(units)], check=True, capture_output=True)
        found, files, unit = set(), {}, None
        for line in units.read_text(encoding="utf-8").splitlines():
            kind, *rest = line.split("\t")
            if kind == "unit":
                unit = rest[0]
                found.add(unit)
            elif kind == "file":
                files.setdefault(unit, set()).add(rest[0])
        want = {"tsconfig.json", "apps/a/tsconfig.json", "packages/b/tsconfig.json", "tools/c/tsconfig.test.json"}
        if found != want:
            raise ValueError(f"units {sorted(found)}, expected {sorted(want)}")
        if files.get("packages/b/tsconfig.json") != {"packages/b/src/b.ts"}:
            raise ValueError(f"packages/b files {files.get('packages/b/tsconfig.json')}")
        print(f"ok: {len(found)} units, untracked, node_modules and out-of-project configurations left out")


if __name__ == "__main__":
    main()
