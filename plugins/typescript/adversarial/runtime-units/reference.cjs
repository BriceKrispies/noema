"use strict";
// WG-7327. Run under the test sandbox with this fixture and TSLIB read-only.
// node reference.cjs TSLIB NEW_DIR
// Node resolves package conditions and package imports itself. Install
// only the fixture's explicitly selected scoped map in the reference.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const {pathToFileURL} = require("node:url");

const [lib, dir] = process.argv.slice(2);
assert(lib && dir, "expected TSLIB and a new output directory");
const ts = require(path.resolve(lib, "typescript.js"));
const out = path.resolve(dir);
const dist = path.join(out, "dist", "src");
fs.mkdirSync(out);
const input = file => fs.readFileSync(path.join(__dirname, file), "utf8").replace(/\r\n/g, "\n");
const rows = file => input(file).trimEnd().split("\n").map(line => line.split("\t"));
const host = {...ts.sys, onUnRecoverableConfigFileDiagnostic: d => { throw Error(String(d.messageText)); }};
const config = ts.getParsedCommandLineOfConfigFile(path.join(__dirname, "tsconfig.json"), {outDir: dist}, host);
const program = ts.createProgram(config.fileNames, config.options);
const diagnostics = [...config.errors, ...ts.getPreEmitDiagnostics(program)];
if (diagnostics.length) throw Error(ts.formatDiagnostics(diagnostics, {
  getCanonicalFileName: f => f, getCurrentDirectory: () => __dirname, getNewLine: () => "\n"
}));
const emitted = program.emit();
assert(!emitted.emitSkipped && !emitted.diagnostics.length, "compiler emit failed");
fs.copyFileSync(path.join(__dirname,"src","package.json"),path.join(dist,"package.json"));
const url = rel => pathToFileURL(path.join(dist, rel)).href;
const entry = file => url(file.replace(/^src\//, "").replace(/\.ts$/, ".js"));
const map = JSON.parse(input("image-map.json"));
const base = pathToFileURL(path.dirname(dist)+path.sep).href;
require("node:module").registerHooks({
  resolve(spec,context,next) {
    const parent = context.parentURL;
    if (parent?.startsWith(base)) {
      const key = spec.startsWith(".") ? new URL(spec,parent).href : spec;
      const scopes=Object.entries(map.scopes).sort(([a],[b])=>b.length-a.length);
      for (const [scope,entries] of [...scopes,["./",map.imports]]) {
        if (!parent.startsWith(new URL(scope,base).href)) continue;
        for (const [from,to] of Object.entries(entries)) {
          if (key===(from.startsWith(".") ? new URL(from,base).href : from)) {
            if (to===null) throw Error("blocked by import map");
            return next(new URL(to,base).href,context);
          }
        }
      }
    }
    return next(spec,context);
  }
});

async function main() {
  const observations = [];
  for (const [id, key] of rows("cases.tsv")) {
    const [file, name] = key.split(":");
    const module = await import(entry(file));
    const value = module[name]();
    assert.equal(typeof value, "number", key);
    const bits = Buffer.alloc(8);
    bits.writeDoubleBE(value);
    observations.push(id + "\tnum:" + bits.toString("hex") + "\n");
  }
  assert.equal(observations.join(""), input("node.tsv"));
  fs.writeFileSync(path.join(out, "node.tsv"), observations.join(""));
  const rejected = rows("refusals.tsv");
  for (const [id, key] of rejected) {
    const [file] = key.split(":");
    await assert.rejects(import(entry(file)), error => {
      if (id === "condition") return error.code === "ERR_PACKAGE_IMPORT_NOT_DEFINED";
      if (error.code !== "ERR_MODULE_NOT_FOUND") return false;
      if (id === "unmapped") return error.message.includes("fixture-runtime-no-loader");
      return error.url === url("provider/absent." + id.slice("absent-".length));
    }, key);
  }
  console.log("TypeScript", ts.version, "checked", observations.length, "calls and", rejected.length, "link failures");
}

main().catch(error => { console.error(error); process.exitCode = 1; });
