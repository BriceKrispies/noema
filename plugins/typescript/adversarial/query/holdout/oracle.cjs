"use strict";

const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");
const digest = data => crypto.createHash("sha256").update(data).digest("hex");
const root = path.join(__dirname, "project");
const publicDir = __dirname;
const lib = process.argv[2] || process.env.TSLIB || path.join(process.env.APPDATA, "npm/node_modules/typescript/lib");
const compiler = path.resolve(lib, "typescript.js");
assert.equal(digest(fs.readFileSync(compiler)), "a7c60341ad521ea4212d623efa39e6bf3650dd6cf9626693d317a08abee1e23a");
const stdlib = fs.readdirSync(lib).filter(name => /^lib.*\.d\.ts$/.test(name)).sort()
  .map(name => name + " " + digest(fs.readFileSync(path.join(lib, name))) + "\n").join("");
assert.equal(digest(stdlib), "7308828cb3f766ff38da179274ffd579ddf5e365b3fa4f4f7ca6a29bb7eb9a80");
const ts = require(compiler);
assert.equal(ts.version, "5.0.2");
const config = ts.readConfigFile(path.join(root, "tsconfig.json"), ts.sys.readFile);
assert.ok(!config.error);
const parsed = ts.parseJsonConfigFileContent(config.config, ts.sys, root);
assert.deepEqual(parsed.errors, []);
const program = ts.createProgram(parsed.fileNames, parsed.options, ts.createCompilerHost(parsed.options, true));
assert.equal(ts.getPreEmitDiagnostics(program).length, 0, "compiler diagnostics");
const checker = program.getTypeChecker();
const forms = program.getSourceFile(path.join(root, "forms.ts"));
function unique(node, predicate) {
  const matches = [];
  function visit(n) {
    if (predicate(n)) matches.push(n);
    ts.forEachChild(n, visit);
  }
  visit(node);
  assert.equal(matches.length, 1, "selector must identify one node");
  return matches[0];
}
const variable = name => unique(forms, n => ts.isVariableDeclaration(n) && n.name.text === name);
const fn = name => unique(forms, n => ts.isFunctionDeclaration(n) && n.name?.text === name);
const packet = variable("packet");
const annotated = checker.getTypeAtLocation(packet.name);
function target(node) {
  const sym = checker.getSymbolAtLocation(node);
  return (sym.flags & ts.SymbolFlags.Alias ? checker.getAliasedSymbol(sym) : sym).valueDeclaration;
}
const callee = target(unique(fn("accent").body, ts.isCallExpression).expression);
const read = target(unique(fn("crease").body, n => ts.isIdentifier(n) && n.text === "nudge"));
assert.ok(ts.isParameter(read));
const basename = n => path.basename(n.getSourceFile().fileName);

const emitted = new Map();
assert.equal(program.emit(undefined, (f, text) => emitted.set(path.basename(f), text)).emitSkipped, false);
const modules = new Map();
for (const name of ["press", "forms"]) {
  const exports = {};
  function requireLocal(specifier) {
    assert.equal(specifier, "./press");
    return modules.get("press.ts");
  }
  vm.runInNewContext(emitted.get(name + ".js"), { exports, require: requireLocal }, {timeout: 1000});
  modules.set(name + ".ts", exports);
}
const results = new Map();
const rows = fs.readFileSync(path.join(publicDir, "cases.tsv"), "utf8").trim().split(/\r?\n/);
for (const row of rows) {
  const [id, targetName, arg] = row.split("\t");
  const [file, name] = targetName.split(":");
  assert.match(arg, /^num:[\da-f]{16}$/);
  assert.ok(!results.has(id), "duplicate case ID");
  const value = Buffer.from(arg.slice(4), "hex").readDoubleBE();
  results.set(id, modules.get(file)[name](value));
}
assert.deepEqual([...results.keys()], ["Q07", "Q08.1", "Q08.2"]);
const answers = {
  Q01: annotated.getProperties().map(s => s.name).sort(),
  Q02: packet.initializer.properties.map(p => p.name.text).sort(),
  Q03: checker.typeToString(checker.getIndexTypeOfType(annotated, ts.IndexKind.String)),
  Q04: basename(callee) + "#" + callee.name.text,
  Q05: basename(read) + "#" + read.parent.name.text + "." + read.name.text,
  Q06: ["firstSwatch", "secondSwatch"].map(name => checker.getResolvedSignature(variable(name).initializer).getReturnType().value),
  Q07: results.get("Q07"),
  Q08: ["Q08.1", "Q08.2"].map(id => String(results.get(id))),
};
const { questions } = JSON.parse(fs.readFileSync(path.join(publicDir, "questions.json"), "utf8"));
assert.deepEqual(Object.keys(answers), questions.map(q => q.id));
const frozen = fs.readFileSync(path.join(__dirname, "key.json"));
const expected = JSON.parse(frozen);
assert.deepEqual(Object.keys(expected), Object.keys(answers));
for (const { id, type } of questions) {
  const v = answers[id];
  assert.ok(type === "string[]" ? Array.isArray(v) && v.every(item => typeof item === "string") : typeof v === type, id);
  assert.ok(JSON.stringify(v) === JSON.stringify(expected[id]), "key disagreement at " + id);
}
const commitment = digest(frozen);
assert.equal(commitment, fs.readFileSync(path.join(__dirname, "key.sha256"), "utf8").trim());
console.log(commitment);
