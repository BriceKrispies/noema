// WG-7333. node scripts/check-typescript-query-providers.cjs NEW_OUTPUT_DIR
// TSLIB points to the compiler lib directory. Exercise the actual layer-1
// store and compare published call sites with independently resolved symbols.
"use strict";
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");
const {spawnSync} = require("node:child_process");
const root = path.resolve(__dirname, "..");
if (process.argv.length !== 3 || !process.env.TSLIB) throw Error("Provide TSLIB and a new output directory");
const lib = path.resolve(process.env.TSLIB), ts = require(path.join(lib, "typescript.js"));
const out = path.resolve(process.argv[2]), src = path.join(out, "project");
const bins = process.env.NOEMA_BIN_DIR || path.join(root, ".lake/build/bin");
const exe = process.platform === "win32" ? ".exe" : "";
const syntax = process.env.NOEMA_SYNTAX || path.join(bins, "noema-syntax" + exe);
const query = path.join(bins, "noema-ts" + exe);
const bundle = process.env.NSYN || path.join(root, "plugins/syntax/exporter/target/release/nsyn-export" + exe);
fs.mkdirSync(out);
fs.mkdirSync(src);
const file = name => path.join(out, name);
function run(bin, args, refusal) {
  const p = spawnSync(bin, args, {cwd:root, encoding:"utf8", timeout:60000});
  if (p.error) throw p.error;
  if (p.signal || (refusal ? !p.status || !p.stderr.includes(refusal) : p.status !== 0))
    throw Error(`${bin} ${args.join(" ")} exited ${p.status}\n${p.stdout}\n${p.stderr}`);
}
const sources = {
  "source.ts": `export function real() { return 1; }
export function local() { return 2; }
export function pick() { return 3; }
function hidden() { return 4; }
export {hidden as publicName};
`,
  "private.ts": `function pick() { return 5; }\nexport const notPick = 1;\n`,
  "star.ts": `export * from "./private.js";\nexport * from "./source.js";\n`,
  "other.ts": `export function pick() { return 6; }\n`,
  "explicit.ts": `export * from "./other.js";\nexport {pick} from "./source.js";\n`,
  "left.ts": `export {pick as shared} from "./source.js";\n`,
  "right.ts": `export {pick as shared} from "./star.js";\n`,
  "diamond.ts": `export * from "./left.js";\nexport * from "./right.js";\n`,
  "conflict.ts": `export * from "./source.js";
// @ts-expect-error TS2308. Emit the conflict to exercise fail-closed query resolution.
export * from "./other.js";
`,
  "client.ts": `import {real as local, publicName} from "./source.js";
import {pick} from "./star.js";
import {pick as selected} from "./explicit.js";
import {shared} from "./diamond.js";
import {pick as ambiguous} from "./conflict.js";
export function renamed() { return local(); }
export function barrel() { return pick(); }
export function published() { return publicName(); }
export function precedence() { return selected(); }
export function repeated() { return shared(); }
export function shadow(local: () => number) { return local(); }
export function conflict() { return ambiguous(); }
`,
};
const files = Object.keys(sources).sort();
const config = path.join(src, "tsconfig.json");
const options = {target:"ES2022", module:"ES2022", moduleResolution:"bundler", types:[], strict:true, skipLibCheck:true};
fs.writeFileSync(config, JSON.stringify({compilerOptions:options, files}));
for (const name of files) fs.writeFileSync(path.join(src, name), sources[name]);
const parsed = ts.getParsedCommandLineOfConfigFile(config, {}, {
  ...ts.sys, onUnRecoverableConfigFileDiagnostic(d) { throw Error(d.messageText); }
});
assert.deepEqual(parsed.errors, []);
const program = ts.createProgram(parsed.fileNames, parsed.options);
assert.deepEqual(ts.getPreEmitDiagnostics(program).map(d => d.code), []);
// TS may choose a recovered declaration for a suppressed ambiguous star.
// Confirm the actual conflict independently before requiring an unknown.
const host = ts.createCompilerHost(parsed.options);
const read = host.readFile.bind(host);
host.readFile = f => path.basename(f) === "conflict.ts"
  ? read(f).replace("@ts-expect-error", "unsuppressed") : read(f);
const negative = ts.createProgram(parsed.fileNames, parsed.options, host);
assert.deepEqual(ts.getPreEmitDiagnostics(negative).map(d => [path.basename(d.file.fileName),d.code]),
                 [["conflict.ts",2308]]);
const ck = program.getTypeChecker(), client = program.getSourceFile(path.join(src, "client.ts"));
const loc = p => {
  const {line,character} = client.getLineAndCharacterOfPosition(p);
  return (line+1) + ":" + (character+1);
};
const expected = [];
for (const fn of client.statements.filter(ts.isFunctionDeclaration)) {
  const caller = fn.name.text, call = fn.body.statements[0].expression;
  assert(ts.isCallExpression(call));
  let sym = ck.getSymbolAtLocation(call.expression);
  assert(sym);
  if (sym.flags & ts.SymbolFlags.Alias) sym = ck.getAliasedSymbol(sym);
  const decl = sym.valueDeclaration;
  let target = "";
  if (caller === "shadow") assert(ts.isParameter(decl));
  else if (caller !== "conflict") {
    assert(ts.isFunctionDeclaration(decl) && decl.body);
    target = "ts-syntax:" + path.basename(decl.getSourceFile().fileName) + ":" + decl.name.text;
  }
  expected.push([target ? "edge" : "unknown", "ts-syntax:client.ts:" + caller, target,
                 loc(call.getStart(client)) + "-" + loc(call.end)]);
}
assert.equal(expected.length, 7);
fs.writeFileSync(file("compiler.json"), JSON.stringify(expected,null,2));
const checked = file("checked.tsx1"), db = file("store.db");
run(process.execPath, [path.join(root,"plugins/typescript/export/tsexport.cjs"), "--tslib",lib,
                       "--project",config,"--out",checked]);
fs.mkdirSync(file("kinds"));
run(bundle, ["kinds","--out-dir",file("kinds"),"--all"]);
fs.writeFileSync(file("paths"), files.join("\n")+"\n");
fs.writeFileSync(file("index"), files.map(name => {
  const b = Buffer.from(sources[name]);
  const oid = crypto.createHash("sha1").update("blob "+b.length+"\0").update(b).digest("hex");
  return "100644 "+oid+" 0\t"+name+"\0";
}).join(""));
run(bundle, ["bundle","--base",src,"--out",file("tree.nsyb"),"--refusals",file("refusals"),"--list",file("paths")]);
const store = ["--db",db,"--repo","providers"];
run(syntax, ["commit",...store,"--commit","1".repeat(40),"--base",src,"--files",file("index"),
             "--bundle",file("tree.nsyb"),"--refusals",file("refusals"),"--kinds",file("kinds")]);
run(syntax, ["print",...store,"--base",src]);
function materialize(label, input, refusal) {
  const list = file(label+".list");
  fs.writeFileSync(list, "calls\t"+input+"\t\n");
  run(query, ["query-batch",...store,"--list",list,"--out",file(label)], refusal);
}
materialize("valid",checked);
assert.equal(fs.readFileSync(file("valid/calls.done"),"utf8").trim(),"committed");
const actual = [];
for (const line of fs.readFileSync(file("valid/calls.tsv"),"utf8").split(/\r?\n/)) {
  if (!line) continue;
  const parts = line.split("\t");
  assert.equal(parts.length,7);
  const [kind,rel,caller,target,why,name,span] = parts;
  if (rel !== "calls") continue;
  assert.equal(name,"client.ts");
  if (kind === "edge") assert.equal(why,"checker-symbol");
  else assert.equal(kind,"unknown");
  actual.push([kind,caller,target,span]);
}
assert.deepEqual(actual.sort(), expected.sort());
fs.writeFileSync(file("invalid.tsx1"), "BAD!\nEND\n");
materialize("invalid",file("invalid.tsx1"),"not a TSX1 export");
for (const suffix of ["tsv","done"]) assert(!fs.existsSync(file("invalid/calls."+suffix)));
console.log("TypeScript",ts.version,"agreed on five resolved providers, two unknowns and rejection of a malformed export.");
