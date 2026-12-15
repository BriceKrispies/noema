// Coordinator entry: node oracle.cjs ABSOLUTE_PATH_TO_TYPESCRIPT_LIB
// Emits JSON answers. --check additionally compares the independently authored key.
"use strict";
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");
const vm = require("node:vm");
const assert = require("node:assert/strict");
const root = path.join(__dirname, "project");
const pins = {
  "src/checkout.ts": "2a9f846d57da28e08a44bbb814b5124302d00326d00537156ae668dfde75426d",
  "src/index.ts": "00fd53c2fcbaf2a3392364ca75a4164ca5202e33bfe6230145a65288268ae47d",
  "src/model.ts": "bf982c35fc49ad5235f529987c828afc05bd1af5f2f2f443c419be24a90700d6",
  "src/pricing.ts": "c7deb9633a3d4e571aed41b2e0e2039512efebada8c04be53b3229b9cba4fb05",
  "src/rules.ts": "e2247b2124b7533d0d422de01467c0319af20a43cc214589f2b83094c8e893b5",
  "tsconfig.json": "c2a8535d1f0080ebd9e1fa5030c4a50dc015ab3b2249f389bbb8e81a0c4a6d3e",
};
const digest = data => crypto.createHash("sha256").update(data).digest("hex");
for (const [file, hash] of Object.entries(pins)) {
  assert.equal(digest(fs.readFileSync(path.join(root, file))), hash, file);
}
const lib = process.argv[2] || process.env.TSLIB;
assert.ok(lib && path.isAbsolute(lib), "supply the absolute installed TypeScript lib directory");
const compiler = path.join(lib, "typescript.js");
assert.equal(digest(fs.readFileSync(compiler)), "a7c60341ad521ea4212d623efa39e6bf3650dd6cf9626693d317a08abee1e23a");
const declarations = fs.readdirSync(lib).filter(f => /^lib.*\.d\.ts$/.test(f)).sort();
const stdlib = declarations.map(f => f + " " + digest(fs.readFileSync(path.join(lib, f))) + "\n").join("");
assert.equal(digest(stdlib), "7308828cb3f766ff38da179274ffd579ddf5e365b3fa4f4f7ca6a29bb7eb9a80");
const ts = require(compiler);
assert.equal(ts.version, "5.0.2");
const cfg = ts.readConfigFile(path.join(root, "tsconfig.json"), ts.sys.readFile);
assert.ok(!cfg.error);
const parsed = ts.parseJsonConfigFileContent(cfg.config, ts.sys, root);
assert.equal(parsed.errors.length, 0);
const relative = file => path.relative(root, file).split(path.sep).join("/");
const files = Object.keys(pins).filter(f => f.endsWith(".ts")).sort();
assert.deepEqual(parsed.fileNames.map(relative).sort(), files);
const program = ts.createProgram(parsed.fileNames, parsed.options);
const diagnostics = ts.getPreEmitDiagnostics(program);
if (diagnostics.length) throw Error(ts.formatDiagnosticsWithColorAndContext(diagnostics, {
  getCurrentDirectory: () => root, getNewLine: () => "\n", getCanonicalFileName: f => f,
}));
const checker = program.getTypeChecker();
const source = f => program.getSourceFile(path.join(root, f));
function visit(node, fn) {
  fn(node);
  ts.forEachChild(node, child => visit(child, fn));
}
function origin(symbol) {
  if (!symbol) return undefined;
  return (symbol.flags & ts.SymbolFlags.Alias) ? checker.getAliasedSymbol(symbol) : symbol;
}
function describe(symbol, kind = false) {
  const target = origin(symbol);
  const decl = target.valueDeclaration || target.declarations[0];
  const result = {file: relative(decl.getSourceFile().fileName), name: target.getName()};
  if (kind) result.kind = ts.SyntaxKind[decl.kind];
  return result;
}
function anchor(query) {
  const f = source(query.file);
  const start = f.text.indexOf(query.anchor);
  assert.ok(start >= 0 && start === f.text.lastIndexOf(query.anchor), "nonunique anchor");
  const matches = [];
  visit(f, node => {
    if (ts.isIdentifier(node) && node.text === query.token &&
        node.getStart() >= start && node.end <= start + query.anchor.length) matches.push(node);
  });
  assert.equal(matches.length, 1, "nonunique identifier in anchor");
  return matches[0];
}
function enclosing(node) {
  for (let n = node.parent; n; n = n.parent) {
    if (ts.isFunctionDeclaration(n)) return n.name.text;
  }
}
function typeName(type) {
  const symbol = type.aliasSymbol || type.getSymbol();
  return symbol ? symbol.getName() : checker.typeToString(type);
}
// Only the verified fixture is emitted into this realm. Its module loader
// resolves sibling project modules and supplies no host-facing capabilities.
const context = vm.createContext(Object.create(null), {codeGeneration: {strings: false, wasm: false}});
const run = script => new vm.Script(script).runInContext(context, {timeout: 1500});
const modules = files.map(f => {
  const js = ts.transpileModule(source(f).text, {
    compilerOptions: {target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS},
  }).outputText;
  return JSON.stringify(path.basename(f, ".ts")) + ":function(exports,require){\n" + js + "\n}";
}).join(",\n");
run("const factories={" + modules + "}; const loaded=Object.create(null);" +
    "function use(name){if(!Object.hasOwn(factories,name))throw Error('unknown module');" +
    "if(!Object.hasOwn(loaded,name)){const exp=Object.create(null); loaded[name]=exp;" +
    "factories[name](exp,s=>{if(!/^\\.\\/[a-z]+$/.test(s))throw Error('unknown import');return use(s.slice(2));});}" +
    "return loaded[name];}");
function interpret(q) {
  if (q.op === "valueExports") return checker.getExportsOfModule(checker.getSymbolAtLocation(source(q.file)))
    .filter(s => origin(s).flags & ts.SymbolFlags.Value).map(s => s.getName()).sort();
  if (q.op === "binding") return describe(checker.getSymbolAtLocation(anchor(q)), true);
  if (q.op === "typeAt" || q.op === "unionAt") {
    const type = checker.getTypeAtLocation(anchor(q));
    return q.op === "typeAt" ? typeName(type) : (type.isUnion() ? type.types : [type]).map(typeName).sort();
  }
  if (q.op === "directCalls") {
    const decl = source(q.file).statements.find(s => ts.isFunctionDeclaration(s) && s.name.text === q.function);
    const targets = [];
    visit(decl.body, n => {
      if (ts.isCallExpression(n) && enclosing(n) === q.function) targets.push(describe(checker.getSymbolAtLocation(n.expression)));
    });
    return targets;
  }
  if (q.op === "callsTo") {
    const wanted = checker.getExportsOfModule(checker.getSymbolAtLocation(source(q.target.file))).find(s => s.getName() === q.target.name);
    assert.ok(wanted);
    const sites = [];
    for (const file of files) visit(source(file), n => {
      if (ts.isCallExpression(n) && origin(checker.getSymbolAtLocation(n.expression)) === origin(wanted)) {
        sites.push({file, function: enclosing(n)});
      }
    });
    return sites;
  }
  assert.ok(files.includes(q.file));
  const member = "use(" + JSON.stringify(path.basename(q.file, ".ts")) + ")[" + JSON.stringify(q.export) + "]";
  if (q.op === "exportValue") return JSON.parse(run("JSON.stringify(" + member + ")"));
  if (q.op === "runCases") return q.cases.map(args => JSON.parse(run("JSON.stringify(" + member + "(..." + JSON.stringify(args) + "))")));
  throw Error("unknown question operation");
}
const questions = JSON.parse(fs.readFileSync(path.join(__dirname, "questions.json"), "utf8"));
const answers = questions.map(q => ({id: q.id, answer: interpret(q.query)}));
if (process.argv.includes("--check")) {
  assert.deepEqual(answers, JSON.parse(fs.readFileSync(path.join(__dirname, "key.json"), "utf8")));
}
process.stdout.write(JSON.stringify(answers) + "\n");
