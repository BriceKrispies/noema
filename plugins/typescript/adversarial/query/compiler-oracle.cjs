// Coordinator entry: node compiler-oracle.cjs ROUND_DIR ABSOLUTE_PATH_TO_TYPESCRIPT_LIB
// Emits JSON answers. --check additionally compares the independently authored key.
"use strict";
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");
const vm = require("node:vm");
const {spawnSync} = require("node:child_process");
const assert = require("node:assert/strict");
const challenge = path.resolve(process.argv[2] || "");
const root = path.join(challenge, "project");
const pins = JSON.parse(fs.readFileSync(path.join(challenge, "oracle-pins.json"), "utf8"));
const digest = data => crypto.createHash("sha256").update(data).digest("hex");
for (const [file, hash] of Object.entries(pins)) {
  assert.equal(digest(fs.readFileSync(path.join(root, file))), hash, file);
}
const lib = process.argv[3] || process.env.TSLIB;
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
const variantIndex = process.argv.indexOf("--variant");
const variant = variantIndex === -1 ? "" : process.argv[variantIndex + 1];
const variants = Object.hasOwn(pins, "variants.json") ? JSON.parse(fs.readFileSync(path.join(root, "variants.json"), "utf8")) : {};
const host = ts.createCompilerHost(parsed.options, true);
const change = variant ? variants[variant] : undefined;
if (variant) {
  assert.ok(change && files.includes(change.file) && ["negative","valid"].includes(change.mode));
  const original = fs.readFileSync(path.join(root, change.file), "utf8");
  assert.equal(original.split(change.find).length, 2, "variant must replace exactly one site");
  const modified = original.replace(change.find, () => change.replace);
  const readSource = host.getSourceFile.bind(host);
  host.getSourceFile = (f, language, ...rest) => relative(f) === change.file
    ? ts.createSourceFile(f, modified, language, true) : readSource(f, language, ...rest);
}
const program = ts.createProgram(parsed.fileNames, parsed.options, host);
const diagnostics = ts.getPreEmitDiagnostics(program);
if (change?.mode === "negative") assert.ok(diagnostics.some(d => d.category === ts.DiagnosticCategory.Error));
else if (diagnostics.length) throw Error(ts.formatDiagnosticsWithColorAndContext(diagnostics, {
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
function queryNode(q, accept, prefix = false) {
  const f = source(q.file);
  const nodes = [];
  visit(f, n => {
    if (accept(n) && (prefix ? n.getText().startsWith(q.anchor) : n.getText() === q.anchor)) nodes.push(n);
  });
  assert.equal(nodes.length, 1, "selector did not identify one syntax node");
  return nodes[0];
}
function signatureShape(sig, at) {
  assert.ok(sig);
  const type = t => checker.typeToString(t, at, ts.TypeFormatFlags.NoTruncation);
  return {
    parameters: sig.getParameters().map(s => type(checker.getTypeOfSymbolAtLocation(s, s.valueDeclaration || at))),
    result: type(checker.getReturnTypeOfSignature(sig)),
  };
}
// Only the verified fixture is emitted into this realm. Its module loader
// resolves sibling project modules and supplies no host-facing capabilities.
const context = vm.createContext(Object.create(null), {codeGeneration: {strings: false, wasm: false}});
const run = script => new vm.Script(script).runInContext(context, {timeout: 1500});
const modules = (change?.mode === "negative" ? [] : files).map(f => {
  const js = ts.transpileModule(source(f).text, {
    compilerOptions: {target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS},
  }).outputText;
  return JSON.stringify(path.basename(f, ".ts")) + ":function(exports,require){\n" + js + "\n}";
}).join(",\n");
run("const factories={" + modules + "}; const loaded=Object.create(null);" +
    "function use(name){if(!Object.hasOwn(factories,name))throw Error('unknown module');" +
    "if(!Object.hasOwn(loaded,name)){const exp=Object.create(null); loaded[name]=exp;" +
    "factories[name](exp,s=>{if(!/^\\.\\/[a-z-]+$/.test(s))throw Error('unknown import');return use(s.slice(2));});}" +
    "return loaded[name];}");
async function interpret(q) {
  if (q.op === "diagnostics") return diagnostics.filter(d => d.category === ts.DiagnosticCategory.Error)
    .map(d => ({file: relative(d.file.fileName), code: d.code}))
    .sort((a,b) => a.file.localeCompare(b.file) || a.code - b.code);
  assert.notEqual(change?.mode, "negative", "only the diagnostics of the invalid variant may be observed");
  if (q.op === "callResolution") {
    const call = queryNode(q, ts.isCallExpression);
    const target = origin(checker.getSymbolAtLocation(call.expression));
    const decl = target?.valueDeclaration;
    if (decl && ts.isParameter(decl) && checker.getTypeAtLocation(decl).getCallSignatures().length) {
      return {resolution: "dynamic", target: null};
    }
    assert.ok(decl && ts.isFunctionDeclaration(decl));
    return {resolution: "static", target: describe(target)};
  }
  if (q.op === "dispatchTargets") {
    const call = queryNode(q, ts.isCallExpression);
    const access = call.expression;
    assert.ok(ts.isElementAccessExpression(access));
    const decl = checker.getSymbolAtLocation(access.expression).valueDeclaration;
    assert.ok(ts.isVariableDeclaration(decl) && (decl.parent.flags & ts.NodeFlags.Const));
    assert.ok(ts.isObjectLiteralExpression(decl.initializer));
    const union = checker.getTypeAtLocation(access.argumentExpression);
    const lanes = (union.isUnion() ? union.types : [union]).map(type => {
      assert.ok(type.isStringLiteral());
      return type.value;
    }).sort();
    return lanes.map(key => {
      const prop = decl.initializer.properties.find(p => ts.isPropertyAssignment(p) && p.name.getText() === key);
      assert.ok(prop && ts.isIdentifier(prop.initializer));
      return {key, target: describe(checker.getSymbolAtLocation(prop.initializer))};
    });
  }
  if (q.op === "importRole") {
    for (const n of source(q.file).statements) {
      if (!ts.isImportDeclaration(n) || !n.importClause) continue;
      const c = n.importClause;
      const result = (form, typeOnly) => ({form, usage: typeOnly ? "type" : "value", module: n.moduleSpecifier.text});
      if (c.name?.text === q.name) return result("default", c.isTypeOnly);
      if (c.namedBindings && ts.isNamespaceImport(c.namedBindings) && c.namedBindings.name.text === q.name)
        return result("namespace", c.isTypeOnly);
      if (c.namedBindings && ts.isNamedImports(c.namedBindings)) {
        const spec = c.namedBindings.elements.find(e => e.name.text === q.name);
        if (spec) return result("named", c.isTypeOnly || spec.isTypeOnly);
      }
    }
    throw Error("missing import binding");
  }
  if (q.op === "typeProperties" || q.op === "typeLiterals") {
    const decl = source(q.file).statements.find(s => ts.isTypeAliasDeclaration(s) && s.name.text === q.alias);
    const t = checker.getTypeFromTypeNode(decl.type);
    if (q.op === "typeProperties") return checker.getPropertiesOfType(t).map(p => p.getName()).sort();
    const literals = t.isUnion() ? t.types : [t];
    assert.ok(literals.every(t => t.isStringLiteral()));
    return literals.map(t => t.value).sort();
  }
  if (q.op === "overload") {
    const n = queryNode(q, ts.isCallExpression);
    return signatureShape(checker.getResolvedSignature(n), n);
  }
  if (q.op === "callable") {
    const n = anchor(q);
    const sigs = checker.getTypeAtLocation(n).getCallSignatures();
    assert.equal(sigs.length, 1);
    return signatureShape(sigs[0], n);
  }
  if (q.op === "callbackParameters") {
    const n = queryNode(q, ts.isArrowFunction, true);
    return n.parameters.map(p => typeName(checker.getTypeAtLocation(p.name)));
  }
  if (q.op === "atProperties") {
    return checker.getPropertiesOfType(checker.getTypeAtLocation(anchor(q))).map(p => p.getName()).sort();
  }
  if (q.op === "awaitedProperties") {
    const fn = source(q.file).statements.find(s => ts.isFunctionDeclaration(s) && s.name.text === q.function);
    const resolved = checker.getAwaitedType(checker.getReturnTypeOfSignature(checker.getSignatureFromDeclaration(fn)));
    assert.ok(resolved);
    return checker.getPropertiesOfType(resolved).map(p => p.getName()).sort();
  }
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
  if (q.op === "runAsyncCases") {
    const results = [];
    for (const args of q.cases) {
      const promise = run("Promise.resolve(" + member + "(..." + JSON.stringify(args) + ")).then(v=>JSON.stringify(v))");
      results.push(JSON.parse(await promise));
    }
    return results;
  }
  if (q.op === "runtimeKeys") return JSON.parse(run("JSON.stringify(Object.keys(" + member + ").sort())"));
  if (q.op === "exportValue") return JSON.parse(run("JSON.stringify(" + member + ")"));
  if (q.op === "runCases") return q.cases.map(args => JSON.parse(run("JSON.stringify(" + member + "(..." + JSON.stringify(args) + "))")));
  throw Error("unknown question operation");
}
async function main() {
  const questions = JSON.parse(fs.readFileSync(path.join(challenge, "questions.json"), "utf8"));
  const answers = [];
  for (const q of questions.filter(q => (q.query.variant || "") === variant)) {
    answers.push({id: q.id, answer: await interpret(q.query)});
  }
  if (!variant) {
    for (const name of [...new Set(questions.map(q => q.query.variant).filter(Boolean))]) {
      assert.ok(Object.hasOwn(variants, name));
      const child = spawnSync(process.execPath, [__filename, challenge, lib, "--variant", name],
                              {encoding: "utf8", timeout: 40000, maxBuffer: 1024 * 1024});
      if (child.status !== 0) throw Error("variant checker failed: " + child.stderr);
      answers.push(...JSON.parse(child.stdout));
    }
    const order = new Map(questions.map((q, i) => [q.id, i]));
    answers.sort((a,b) => order.get(a.id) - order.get(b.id));
    if (process.argv.includes("--check")) {
      assert.deepEqual(answers, JSON.parse(fs.readFileSync(path.join(challenge, "key.json"), "utf8")));
    }
  }
  process.stdout.write(JSON.stringify(answers) + "\n");
}
main().catch(e => { console.error(e); process.exitCode = 1; });
