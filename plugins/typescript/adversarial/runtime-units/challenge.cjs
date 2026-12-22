"use strict";
// WG-7327. Run after exporting this fixture with --runtime-links.
// node challenge.cjs EXPORT_DIR [NEW_PRIVATE_DIR]
// All mutations are made on independent copies. Never rewrite benchmark evidence.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");
const {verify:verifyAt} = require("../../export/link.cjs");
const verify = dir => verifyAt(dir,__dirname,"image-map.json");

const src = path.resolve(process.argv[2]);
const tmp = process.argv[3] ? path.resolve(process.argv[3]) :
  fs.mkdtempSync(path.join(src, "challenge-"));
if (process.argv[3]) fs.mkdirSync(tmp);
const original = verify(src);
const files = fs.readdirSync(src).filter(f =>
  /^(?:export-\d+\.tsx1|candidate-\d+\.tsx1|runtime-\d+\.json)$/.test(f));
const proofs = files.filter(f => f.endsWith(".json")).map(f => JSON.parse(fs.readFileSync(path.join(src, f))));
const owner = file => {
  const matches = proofs.filter(p => p.files.some(f => f.path === file));
  assert.equal(matches.length, 1, file);
  return matches[0].index;
};
const client = owner("src/client/live.ts");
const provider = owner("src/provider/state.ts");
const decoy = owner("src/decoy/state.ts");
assert.equal(new Set([client, provider, decoy]).size, 3);
const admitted = result => result.admissions.find(a => a.index === client);
const valid = admitted(original);
assert(valid, "original client must have a checked runtime view");
assert(valid.edges.some(e => e.target === "src/provider/state.ts" && e.file === "src/client/live.ts"));
assert(!valid.edges.some(e => e.file === "src/client/erased.ts"));
const mapped = spec => valid.edges.find(e=>e.spec===spec && e.reason==="mapped-esm");
assert.equal(mapped("fixture-runtime-self").loader.kind,"package-self");
assert.equal(mapped("#counter").loader.kind,"package-imports");
assert.equal(mapped("fixture-runtime-map").loader.scope,"./src/client/");
assert.equal(mapped("../provider/mapped").loader.scope,"./");
assert.equal(mapped("fixture-runtime-map").target,mapped("../provider/mapped").target);
assert(!mapped("#require-only"));
assert(original.admissions.some(a=>a.index===decoy && a.edges.some(e=>e.spec==="#decoy")),
  "a same-unit package import needs its own checked view");
assert.throws(()=>verifyAt(src,__dirname),{code:"ERR_ASSERTION"});
const {loader}=require("../../export/loader.cjs");
const rewrite=path.join(tmp,"rewrite");
fs.mkdirSync(rewrite);
fs.writeFileSync(path.join(rewrite,"package.json"),'{"type":"module"}');
fs.writeFileSync(path.join(rewrite,"map.json"),JSON.stringify({imports:{
  "./provider.ts":"./provider.js","./provider.js":"./decoy.js"
}}));
const image=loader(rewrite,"map.json");
assert(!image.resolve("client.ts","./provider.ts","provider.ts"));
assert(!image.resolve("client.ts","./provider.js","provider.ts"));
assert(image.resolve("client.ts","./provider.js","decoy.ts"));
// The earlier sibling is a valid edge. Its body must not run when the
// subsequent alias or declaration has no runtime provider.
for (const file of ["unmapped", "absent-js", "absent-mjs", "absent-cjs", "condition"]) {
  assert.deepEqual(valid.edges.filter(e=>e.file==="src/client/"+file+".ts").map(e=>e.target),
    ["src/provider/earlier.ts"]);
}
const copy = (label, omit = []) => {
  const dir = path.join(tmp, label);
  fs.mkdirSync(dir);
  for (const name of files) {
    if (!omit.includes(name)) fs.copyFileSync(path.join(src, name), path.join(dir, name), fs.constants.COPYFILE_EXCL);
  }
  return dir;
};
assert.deepEqual(verify(copy("control")), original);
const failures = [];
let checks = 0;
function deny(label, change, omit) {
  const dir = copy(label, omit);
  change(dir);
  ++checks;
  let result;
  try {
    result = verify(dir);
  } catch (err) {
    // Invalid witnesses may fail validation before admission.
    if (err.code === "ERR_ASSERTION") return;
    throw err;
  }
  if (admitted(result)) failures.push(label);
}
function update(dir, i, edit) {
  const file = path.join(dir, "runtime-" + i + ".json");
  const proof = JSON.parse(fs.readFileSync(file));
  const before = JSON.stringify(proof);
  edit(proof);
  assert.notEqual(JSON.stringify(proof), before);
  fs.writeFileSync(file, JSON.stringify(proof) + "\n");
}
const flip = sha => (sha.startsWith("0") ? "1" : "0") + sha.slice(1);
// Mutate the caller's selected image in a fresh directory. Keep both
// checker manifests and all their hashes unchanged.
function stale(label,edit) {
  const root=path.join(tmp,label);
  fs.mkdirSync(root);
  fs.cpSync(path.join(__dirname,"src"),path.join(root,"src"),{recursive:true});
  fs.cpSync(path.join(__dirname,"ambient"),path.join(root,"ambient"),{recursive:true});
  fs.copyFileSync(path.join(__dirname,"image-map.json"),path.join(root,"image-map.json"));
  assert.deepEqual(verifyAt(src,root,"image-map.json"),original);
  edit(root);
  assert.throws(()=>verifyAt(src,root,"image-map.json"),{code:"ERR_ASSERTION"});
  ++checks;
}
stale("edited-import-map",root=>fs.appendFileSync(path.join(root,"image-map.json"),"\n"));
stale("new-nearest-scope",root=>fs.writeFileSync(path.join(root,"src/client/package.json"),'{"type":"module"}'));
stale("non-module-target",root=>fs.writeFileSync(path.join(root,"src/provider/package.json"),'{"type":"commonjs"}'));
stale("invalid-target-scope",root=>fs.writeFileSync(path.join(root,"src/decoy/package.json"),'{"type":'));
stale("changed-implementation",root=>fs.appendFileSync(path.join(root,"src/provider/mapped.ts"),"\n"));
stale("changed-relative-sibling",root=>fs.appendFileSync(path.join(root,"src/provider/seed.ts"),"\n"));
stale("changed-conditions",root=>{
  const file=path.join(root,"src/package.json");
  const config=JSON.parse(fs.readFileSync(file));
  config.exports["."]={default:"./decoy/state.js",import:"./provider/counter.js"};
  fs.writeFileSync(file,JSON.stringify(config));
});
deny("invented-condition",dir=>update(dir,client,p=>p.policy.conditions.push("require")));
deny("forged-package-witness",dir=>update(dir,client,p=>{
  for(const q of [p,p.view]) {
    const r=q.requests.find(e=>e.spec==="#counter");
    r.loader.sha=flip(r.loader.sha);
  }
}));
deny("invented-map-scope",dir=>update(dir,client,p=>{
  for(const q of [p,p.view]) q.requests.find(e=>e.spec==="fixture-runtime-map").loader.scope="./";
}));
const state = file => file.path === "src/provider/state.ts";
const seed = edge => edge.file === "src/client/live.ts" && edge.spec === "../provider/seed.js";
deny("different-environment", dir => update(dir, provider, p => {
  const flags = JSON.parse(p.environment);
  flags[0] += "-incompatible";
  p.environment = JSON.stringify(flags);
}));
deny("checked-with-errors", dir => update(dir, provider, p => { p.errors = true; }));
deny("no-owner", () => {}, ["export-" + provider + ".tsx1", "runtime-" + provider + ".json",
  "candidate-" + provider + ".tsx1"]);
deny("stale-source", dir => update(dir, client, p => {
  const file = p.view.files.find(state);
  file.sha = flip(file.sha);
}));
deny("owner-disagrees", dir => update(dir, client, p => {
  p.view.requests.find(seed).target = "src/decoy/state.ts";
}));
deny("sidecars-omit-effect", dir => update(dir, client, p => {
  for (const record of [p, p.view]) record.requests = record.requests.filter(edge => !seed(edge));
}));
for (const name of ["export-" + provider + ".tsx1", "candidate-" + client + ".tsx1"]) {
  deny("stale-" + name, dir => fs.appendFileSync(path.join(dir, name), "\n"));
}

// Rehashing edited bytes prevents these checks from passing solely because
// a transport digest changed. The typed request graph must agree as well.
const hex = text => Buffer.from(text, "utf16le").swap16().toString("hex");
deny("owner-options-disagree", dir => {
  const file = path.join(dir, "export-" + decoy + ".tsx1");
  const data = fs.readFileSync(file, "utf8").replace(/^OPTIONS (\S+)$/m, (_, encoded) => {
    const flags = JSON.parse(Buffer.from(encoded, "hex").swap16().toString("utf16le"));
    const define = flags.find(pair => pair[0] === "useDefineForClassFields");
    define[1] = !define[1];
    return "OPTIONS " + hex(JSON.stringify(flags));
  });
  fs.writeFileSync(file, data);
  update(dir, decoy, p => { p.sha = crypto.createHash("sha256").update(data).digest("hex"); });
});
function tamper(label, change) {
  deny(label, dir => {
    const file = path.join(dir, "candidate-" + client + ".tsx1");
    const lines = fs.readFileSync(file, "utf8").split("\n");
    const id = name => lines.find(l => l.startsWith("FILE ") && l.split(" ")[2] === hex(name)).split(" ")[1];
    const request = (name, spec) => lines.findIndex(l =>
      l.startsWith("IMPORT " + id(name) + " ") && l.split(" ")[3] === hex(spec));
    const before = lines.join("\n");
    change(lines, id, request);
    const data = lines.join("\n");
    assert.notEqual(data, before);
    fs.writeFileSync(file, data);
    update(dir, client, p => { p.view.sha = crypto.createHash("sha256").update(data).digest("hex"); });
  });
}
tamper("decoy-with-same-basename", (lines, id, request) => {
  const i = request("src/client/live.ts", "../provider/state.js");
  lines[i] = lines[i].replace(/ F\d+$/, " F" + id("src/decoy/state.ts"));
});
// Keep all source hashes, request edges and compiler headers intact. Change
// one checked fact in the consumer's copy of a separately owned provider.
function perturb(label, edit) {
  tamper("provider-" + label, (lines, id) => {
    const file = id("src/provider/state.ts");
    const rows = lines.map(line => line.split(" "));
    const find = (tag, key) => rows.find(r => r[0] === tag && r[1] === key);
    const nodes = rows.filter(r => r[0] === "NODE" && r[1] === file);
    const node = kind => nodes.find(r => r[4] === kind);
    const literal = node("NumericLiteral");
    const name = nodes.find(r => r[4] === "Identifier" && find("SYM", r[10])[2] === hex("count"));
    const symbol = find("SYM", name[10]);
    assert.equal(symbol[4], file);
    assert.equal(find("TEXT", literal[2])[2], hex("1"));
    edit({node, name, literal, symbol, type: find("TYPE", literal[11]),
      text: find("TEXT", literal[2]), decoyFile: id("src/decoy/state.ts")});
    rows.forEach((row, i) => { lines[i] = row.join(" "); });
  });
}
perturb("parent", ({node, name}) => { name[3] = node("SourceFile")[2]; });
perturb("kind", ({node}) => { node("PostfixUnaryExpression")[4] = "PrefixUnaryExpression"; });
perturb("flags", ({node}) => {
  const declaration = node("VariableDeclarationList");
  declaration[9] = String(Number(declaration[9]) ^ 3); // let to const
});
perturb("literal", ({text}) => { text[2] = text[3] = hex("2"); });
perturb("type-text", ({type}) => { type[2] = hex("2"); });
perturb("type-flags", ({type}) => { type[3] = String(Number(type[3]) ^ 1); });
perturb("symbol-name", ({symbol}) => { symbol[2] = hex("other"); });
perturb("symbol-declaration", ({symbol}) => { symbol[5] = String(Number(symbol[5]) + 1); });
perturb("symbol-path", ({symbol, decoyFile}) => { symbol[4] = decoyFile; });
tamper("checker-alias-becomes-runtime-provider", (lines, id, request) => {
  const i = request("src/client/unmapped.ts", "fixture-runtime-no-loader");
  lines[i] = lines[i].replace(/ \S+$/, " F" + id("src/provider/state.ts"));
});
// Both requests have a known local target but no executable implementation.
// Reclassifying either as an unresolved named host import loses its link barrier.
for (const [name, spec] of [
  ["unmapped", "fixture-runtime-no-loader"],
  ["absent-mjs", "../provider/absent.mjs"],
]) {
  tamper(name + "-as-host", (lines, id, request) => {
    const i = request("src/client/" + name + ".ts", spec);
    assert(/ E[0-9a-f]+$/.test(lines[i]), "expected a checked project request");
    lines[i] = lines[i].replace(/ E[0-9a-f]+$/, " U" + hex(spec));
  });
}
for (const [from, to, name, spec] of [
  ["kept", "erased", "src/client/live.ts", "../provider/seed.js"],
  ["erased", "kept", "src/client/erased.ts", "../provider/absent.mjs"],
]) {
  tamper(from + "-to-" + to, (lines, id, request) => {
    const node = lines[request(name, spec)].split(" ")[2];
    const i = lines.indexOf("REQUEST " + node + " " + from);
    assert(i >= 0);
    lines[i] = "REQUEST " + node + " " + to;
  });
}
assert.deepEqual(verify(src), original);
assert.deepEqual(failures, [], "improperly admitted client after " + failures.join(", "));
console.log("Checked", checks, "link challenges against the admitted runtime view");
