"use strict";
// Which TypeScript projects an incremental ingest must export again (see scripts/ingest-git.sh).
//
// usage: node tsaffected.cjs --root DIR --projects LIST --ts DIR [--changed FILE]
//
// LIST holds `name TAB tsconfig` (tsconfig relative to the checkout root DIR). A project is affected when it has no
// export or no `DIR/<name>.deps` (from `tsexport.cjs --deps`), when an input listed there is gone or its sha256
// differs, or when FILE (paths changed in git, one per line) names a lockfile or package.json at or above the
// project's directory: dependencies under node_modules are not hashed, so their manifests stand for them.
// Prints the affected names, one per line.
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");

function flag(name, dflt) {
  const i = process.argv.indexOf(name);
  if (i < 0 || i + 1 >= process.argv.length) {
    if (dflt !== undefined) return dflt;
    throw new Error("missing " + name);
  }
  return process.argv[i + 1];
}

const root = path.resolve(flag("--root"));
const tsDir = path.resolve(flag("--ts"));
const projects = fs.readFileSync(flag("--projects"), "utf8").split("\n").filter(Boolean).map((l) => l.replace(/\r$/, "").split("\t"));
const changedFile = flag("--changed", "");
const changed = changedFile ? fs.readFileSync(changedFile, "utf8").split("\n").filter(Boolean) : [];

const manifests = new Set(["package.json", "bun.lock", "bun.lockb", "package-lock.json", "yarn.lock", "pnpm-lock.yaml"]);
const manifestDirs = changed.filter((p) => manifests.has(path.posix.basename(p))).map((p) => path.posix.dirname(p));

const shaCache = new Map();
function sha(abs) {
  if (!shaCache.has(abs)) {
    shaCache.set(abs, fs.existsSync(abs) ? crypto.createHash("sha256").update(fs.readFileSync(abs)).digest("hex") : null);
  }
  return shaCache.get(abs);
}

function affected(name, tsconfig) {
  const deps = path.join(tsDir, name + ".deps");
  if (!fs.existsSync(path.join(tsDir, name + ".tsx1")) || !fs.existsSync(deps)) return true;
  const dir = path.posix.dirname(tsconfig);
  if (manifestDirs.some((m) => m === "." || dir === m || dir.startsWith(m + "/"))) return true;
  const projDir = path.join(root, dir);
  for (const line of fs.readFileSync(deps, "utf8").split("\n")) {
    if (!line) continue;
    const tab = line.indexOf("\t");
    if (sha(path.resolve(projDir, line.slice(tab + 1))) !== line.slice(0, tab)) return true;
  }
  return false;
}

for (const [name, tsconfig] of projects) if (affected(name, tsconfig)) console.log(name);
