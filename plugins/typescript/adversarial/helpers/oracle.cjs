"use strict";
// Supply a controlled external ESM provider. Its definitions come from this
// compiler's own inline emit, never from a package found on the host machine.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const { pathToFileURL } = require("node:url");
const [lib, out] = process.argv.slice(2);
const ts = require(path.join(lib, "typescript.js"));
const config = path.join(__dirname, "tsconfig.json");
const parsed = ts.getParsedCommandLineOfConfigFile(config, {}, {
  ...ts.sys, onUnRecoverableConfigFileDiagnostic: d => { throw Error(d.messageText); }
});
function check(ds) {
  if (ds.length) throw Error(ts.formatDiagnostics(ds, {
    getCurrentDirectory: () => __dirname, getCanonicalFileName: p => p, getNewLine: () => "\n"
  }));
}
check(parsed.errors);
const program = ts.createProgram(parsed.fileNames, parsed.options);
check(ts.getPreEmitDiagnostics(program));
const emitted = new Map();
const result = program.emit(undefined, (file, text) => emitted.set(path.basename(file), text));
check(result.diagnostics);
assert(!result.emitSkipped);

const helpers = ["__decorate", "__metadata", "__param"];
function ast(file, text) {
  return ts.createSourceFile(file, text, ts.ScriptTarget.ES2022, true, ts.ScriptKind.JS);
}
// Establish that the code being executed really imports helpers, including
// in the module whose decorated class declaration is never reached.
for (const [file, names] of [["active.js", helpers], ["dormant.js", ["__decorate"]],
                            ["combined.js", []], ["isolated.js", []]]) {
  const imports = ast(file, emitted.get(file)).statements
    .filter(s => ts.isImportDeclaration(s) && s.moduleSpecifier.text === "tslib")
    .flatMap(s => s.importClause.namedBindings.elements.map(e => (e.propertyName || e.name).text));
  assert.deepEqual(imports.sort(), names, file);
}
const source = fs.readFileSync(path.join(__dirname, "src/active.ts"), "utf8");
const inline = ts.transpileModule(source, {
  fileName: "active.ts", compilerOptions: { ...parsed.options, importHelpers: false }
});
const definitions = new Map();
for (const s of ast("active.js", inline.outputText).statements) {
  if (!ts.isVariableStatement(s)) continue;
  for (const d of s.declarationList.declarations) {
    if (helpers.includes(d.name.text)) definitions.set(d.name.text, d.getText());
  }
}
assert.deepEqual([...definitions.keys()].sort(), helpers);
const provider = helpers.map(name => "export var " + definitions.get(name) + ";").join("\n");
const write = (base, file, text) => fs.writeFileSync(path.join(base, file), text);
const hex = s => Buffer.from(s, "utf16le").swap16().toString("hex");
const str = s => "str:" + hex(s);
const witness = str("tslib.legacy.v1");
const intrinsic = file => "[intrinsic," + str("src/" + file + ".ts") + "," + witness + "]";
const cases = [], expected = [];
function add(id, key, tape, outcome, requests) {
  cases.push([id, key, ...(tape.length ? ["host:" + tape.join("|")] : [])].join("\t"));
  expected.push({id, key, outcome: outcome + (requests.length ? "\t" + requests.join(";") : "")});
}

async function observe(id, name, files, value) {
  // A separate graph per entry prevents module and package reuse by Node.
  const dir = path.join(out, id);
  const pkg = path.join(dir, "node_modules", "tslib");
  fs.mkdirSync(pkg, {recursive: true});
  write(pkg, "package.json", '{"type":"module","exports":"./index.js"}');
  write(pkg, "index.js", provider);
  write(dir, "package.json", '{"type":"module"}');
  for (const [file, text] of emitted) write(dir, file, text);
  const reads = [];
  const saved = new Map();
  try {
    for (const key of ["metadata", "decorate"]) {
      saved.set(key, Object.getOwnPropertyDescriptor(Reflect, key));
      Object.defineProperty(Reflect, key, {configurable: true, get() { reads.push(key); }});
    }
    const entry = await import(pathToFileURL(path.join(dir, id + ".js")).href);
    assert.equal(entry[name](), value);
  } finally {
    for (const [key, desc] of saved) {
      if (desc) Object.defineProperty(Reflect, key, desc);
      else delete Reflect[key];
    }
  }
  assert.deepEqual(reads, files.includes("active") ? ["metadata", "decorate", "decorate"] : []);
  const n = Buffer.alloc(8);
  n.writeDoubleBE(value);
  add(id, "src/" + id + ".ts:" + name, [...files.map(() => witness), ...reads.map(() => "undef")],
    "num:" + n.toString("hex"), [...files.map(intrinsic),
      ...reads.map(k => "[get,hostfn:" + hex("Reflect") + "," + str(k) + "]")]);
}

(async () => {
  await observe("active", "readActive", ["active"], 144);
  await observe("dormant", "readDormant", ["dormant"], 7);
  await observe("combined", "readBoth", ["active", "dormant"], 151);
  await observe("isolated", "readIsolated", [], 42);
  const denied = "fail:js.refused.intrinsic-provider";
  add("denied", "src/active.ts:readActive", ["undef"], denied, [intrinsic("active")]);
  add("wrongKind", "src/dormant.ts:readDormant", ["hostfn:" + hex("tslib.legacy.v1")],
    denied, [intrinsic("dormant")]);
  add("wrongVersion", "src/combined.ts:readBoth", [witness, str("tslib.legacy.v2")],
    denied, [intrinsic("active"), intrinsic("dormant")]);
  add("missing", "src/dormant.ts:readDormant", [], "nohost", [intrinsic("dormant")]);
  write(out, "cases.tsv", cases.join("\n") + "\n");
  write(out, "expected.json", JSON.stringify(expected));
})().catch(error => { console.error(error); process.exitCode = 1; });
