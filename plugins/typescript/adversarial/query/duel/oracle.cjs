"use strict";

const assert = require("node:assert/strict");
const crypto = require("node:crypto");
const fs = require("node:fs");
const path = require("node:path");
const vm = require("node:vm");

const privateDir = __dirname;
const root = path.join(privateDir, "project");
const publicQuestions = path.join(privateDir, "questions.json");
const keyFile = path.join(privateDir, "key.json");
const digest = data => crypto.createHash("sha256").update(data).digest("hex");
const lib = process.argv[2] || process.env.TSLIB || path.join(process.env.APPDATA, "npm/node_modules/typescript/lib");
const tsPath = path.resolve(lib, "typescript.js");
assert.equal(digest(fs.readFileSync(tsPath)), "a7c60341ad521ea4212d623efa39e6bf3650dd6cf9626693d317a08abee1e23a");
const stdlib = fs.readdirSync(lib).filter(f => /^lib.*\.d\.ts$/.test(f)).sort()
  .map(f => f + " " + digest(fs.readFileSync(path.join(lib, f))) + "\n").join("");
assert.equal(digest(stdlib), "7308828cb3f766ff38da179274ffd579ddf5e365b3fa4f4f7ca6a29bb7eb9a80");
const ts = require(tsPath);
assert.equal(ts.version, "5.0.2");
const config = ts.readConfigFile(path.join(root, "tsconfig.json"), ts.sys.readFile);
assert.ok(!config.error);
const parsed = ts.parseJsonConfigFileContent(config.config, ts.sys, root);
assert.deepEqual(parsed.errors, []);
const program = ts.createProgram(parsed.fileNames, parsed.options, ts.createCompilerHost(parsed.options, true));
const diagnostics = ts.getPreEmitDiagnostics(program);
if (diagnostics.length) throw Error(ts.formatDiagnostics(diagnostics, {
  getCurrentDirectory: () => root, getCanonicalFileName: name => name, getNewLine: () => "\n",
}));
const checker = program.getTypeChecker();
const source = name => program.getSourceFile(path.join(root, name + ".ts"));
function collect(node, accept) {
  const found = [];
  function walk(n) {
    if (accept(n)) found.push(n);
    ts.forEachChild(n, walk);
  }
  walk(node);
  return found;
}
function one(nodes) {
  assert.equal(nodes.length, 1, "expected a unique selector");
  return nodes[0];
}
function named(file, name, predicate) {
  return one(collect(file, n => predicate(n) && n.name?.getText() === name));
}
const ledger = source("ledger");
const counter = source("counter");
const fn = name => named(counter, name, ts.isFunctionDeclaration);
const variable = name => named(counter, name, ts.isVariableDeclaration);
const origin = sym => sym.flags & ts.SymbolFlags.Alias ? checker.getAliasedSymbol(sym) : sym;
const resolved = n => origin(checker.getSymbolAtLocation(n));
const basename = n => path.basename(n.getSourceFile().fileName);
const callee = name => one(collect(fn(name).body, ts.isCallExpression)).expression;

// Execute the compiler's in-memory CommonJS output with only the project's local import.
const emitted = new Map();
assert.equal(program.emit(undefined, (f, text) => emitted.set(path.basename(f), text)).emitSkipped, false);
const modules = new Map();
function execute(name) {
  const exports = {};
  function importLocal(specifier) {
    assert.equal(specifier, "./ledger");
    return modules.get("ledger");
  }
  vm.runInNewContext(emitted.get(name + ".js"), { exports, require: importLocal }, {timeout: 1000});
  modules.set(name, exports);
  return exports;
}
execute("ledger");
const run = execute("counter");
const original = resolved(callee("calibrate")).valueDeclaration;
const parameter = resolved(callee("nest")).valueDeclaration;
assert.ok(ts.isParameter(parameter));
const tally = resolved(named(ledger, "tally", ts.isFunctionDeclaration).name);
const directUses = counter.statements.filter(ts.isFunctionDeclaration)
  .filter(f => collect(f.body, n => ts.isIdentifier(n) && resolved(n) === tally).length)
  .map(f => f.name.text).sort();
const selectedMethod = checker.getResolvedSignature(callee("shiftOnce").parent).declaration;
const sample = name => variable(name).initializer;
const answers = {
  Q01: basename(original) + "#" + original.name.text,
  Q02: basename(parameter) + "#" + parameter.parent.name.text + "." + parameter.name.text,
  Q03: directUses,
  Q04: selectedMethod.parent.name.text + "." + selectedMethod.name.text,
  Q05: run.dialReading(3),
  Q06: checker.getTypeAtLocation(variable("columns").name).getProperties().map(s => s.name).sort(),
  Q07: ["countSample", "tagSample"].map(name => checker.getReturnTypeOfSignature(checker.getResolvedSignature(sample(name))).value),
  Q08: checker.typeToString(checker.getTypeAtLocation(variable("drawerSlot").name)),
  Q09: checker.getTypeAtLocation(sample("countSample").expression).getCallSignatures().length,
  Q10: run.finish(4),
  Q11: checker.getExportsOfModule(checker.getSymbolAtLocation(ledger)).filter(sym => origin(sym) === tally).map(sym => sym.name).sort(),
  Q12: [run.routeWest(-2), run.routeEast(-2)].map(String),
};

const { questions } = JSON.parse(fs.readFileSync(publicQuestions, "utf8"));
assert.deepEqual(Object.keys(answers), questions.map(q => q.id));
for (const { id, type } of questions) {
  const value = answers[id];
  assert.ok(type === "string[]" ? Array.isArray(value) && value.every(v => typeof v === "string") : typeof value === type, id);
}
const frozen = fs.readFileSync(keyFile);
const expected = JSON.parse(frozen);
for (const id of Object.keys(answers)) {
  if (JSON.stringify(expected[id]) !== JSON.stringify(answers[id])) throw Error("Oracle disagreement at " + id);
}
assert.deepEqual(Object.keys(expected), Object.keys(answers));
const commitment = digest(frozen);
assert.equal(commitment, fs.readFileSync(path.join(privateDir, "key.sha256"), "utf8").trim());
console.log("Verified " + questions.length + " frozen answers. SHA256 " + commitment);
