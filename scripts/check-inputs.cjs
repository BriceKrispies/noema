"use strict";
// Exercise the read boundary independently of any one compiler.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const os = require("node:os");
const {execFileSync} = require("node:child_process");
const io = require("../runtime/inputs/node.cjs");
const root = fs.mkdtempSync(path.join(os.tmpdir(),"noema-inputs-"));
const counts = new Map();
const tel = {span:(_,f)=>f(), attr:()=>{}, count:(n,v)=>counts.set(n,(counts.get(n)||0)+v)};
function run(exe,args,mode) {
  const env = {...process.env,NOEMA_INPUTS:mode,NOEMA_JOURNAL:"off"};
  return execFileSync(exe,args,{env,timeout:30000,encoding:"utf8",windowsHide:true});
}
try {
  const file = path.join(root,"shared.txt");
  const original = Buffer.from([0xff,0xfe,65,0,13,0,10,0]);
  fs.writeFileSync(file,original);
  const initial = fs.readFileSync;
  const view = io.batch(tel);
  const decode = view.wrap(f=>fs.readFileSync(f).subarray(2).toString("utf16le"));
  assert.equal(decode(file),"A\r\n");
  view.read(file).fill(0);
  assert.deepEqual(view.read(file),original);
  assert.equal(counts.get("input.hits"),2);
  assert.throws(view.wrap(()=>{ throw Error("unwind"); }),/unwind/);
  assert.equal(initial,fs.readFileSync);
  view.finish();
  assert.equal(counts.get("input.rechecks"),1);
  assert.throws(()=>view.read(file),/closed/);
  const tiny = io.batch(tel,{bytes:1});
  tiny.read(file);
  fs.writeFileSync(file,"one");
  assert.equal(tiny.read(file,"utf8"),"one");
  tiny.finish();

  // Same size, restored mtime, an atomic replacement and a swallowed
  // missing-file error must all prevent publication.
  for (const kind of ["overwrite","replace","remove"]) {
    fs.writeFileSync(file,"old");
    const stat = fs.statSync(file);
    const next = io.batch(tel), pending = io.outputs(root);
    assert.equal(next.read(file,"utf8"),"old");
    next.read(file);
    fs.writeFileSync(pending.output("result"),"unverified");
    if (kind === "remove") {
      fs.unlinkSync(file);
      try { next.read(file); } catch {}
      fs.writeFileSync(file,"old");
    } else {
      if (kind === "replace") {
        fs.writeFileSync(file+".new","new");
        fs.renameSync(file+".new",file);
      } else fs.writeFileSync(file,"new");
      fs.utimesSync(file,stat.atime,stat.mtime);
    }
    assert.throws(()=>pending.publish(next),/input changed/);
    assert(!fs.existsSync(path.join(root,"result")));
  }
  // Identical metadata is insufficient, even if the platform rounds all times.
  const stat = fs.statSync;
  const fixed = stat(file,{bigint:true});
  fs.statSync = () => fixed;
  try {
    const mutable = io.batch(tel);
    mutable.read(file);
    mutable.read(file);
    fs.writeFileSync(file,"new");
    assert.throws(()=>mutable.finish(),/input changed/);
  } finally { fs.statSync = stat; }

  // Same exact mixed-language bundle, refusal stream and counts, with the
  // read-ahead disabled and enabled. Check the large-file continuation too.
  const nsyn = process.env.NSYN || path.resolve(".lake/build/bin/nsyn-export.exe");
  const files = {"a.py":"print('ok')\n","b.ts":"const x = ;\n","c.cs":"class C {}\n",
    "d.rs":"//"+"x".repeat(4194304)+"\nfn main() {}\n"};
  for (const [name,text] of Object.entries(files)) fs.writeFileSync(path.join(root,name),text);
  const list = path.join(root,"list");
  fs.writeFileSync(list,"d.rs\nb.ts\nc.cs\na.py\nb.ts\n");
  function bundle(mode) {
    const dest = path.join(root,mode);
    const summary = run(nsyn,["bundle","--base",root,"--out",dest,"--refusals",dest+".txt","--list",list],mode);
    return [summary,fs.readFileSync(dest),fs.readFileSync(dest+".txt","utf8")];
  }
  const baseline = bundle("off");
  assert.match(baseline[2],/b\.ts/);
  assert.deepEqual(bundle("on"),baseline);
  // Two independent compiler programs share a BOM-encoded dependency. Keep
  // a type error so the comparison covers negative evidence as well as bytes.
  const lib = process.env.TSLIB || path.join(process.env.APPDATA,"npm/node_modules/typescript/lib");
  const compiler = path.resolve("plugins/typescript/export/tsexport.cjs");
  const project = path.join(root,"tsconfig.json");
  const config = {compilerOptions:{strict:true,noLib:true,types:[]},files:["source.ts","bad.ts","globals.d.ts"]};
  fs.writeFileSync(project,JSON.stringify(config));
  fs.writeFileSync(path.join(root,"other.json"),JSON.stringify(config));
  fs.writeFileSync(path.join(root,"globals.d.ts"),
    "interface Object {} interface Array<T> {} interface Boolean {} interface Function {} "+
    "interface IArguments {} interface Number {} interface RegExp {} interface String {}");
  fs.writeFileSync(path.join(root,"dep.ts"),Buffer.from("\ufeffexport const x = 4;\r\n","utf16le"));
  fs.writeFileSync(path.join(root,"source.ts"),"import {x} from './dep'; export const y = x + 1;\r\n");
  fs.writeFileSync(path.join(root,"bad.ts"),"export const z: number = 'error';\n");
  const units = ["tsconfig.json","other.json"].map((name,i)=>({name,programs:[i]}));
  const programs = units.map(({name},i)=>({unit:name,unitIndex:i,group:i,rank:0,ranks:1,
    aliasOf:null,files:["source.ts","bad.ts"]}));
  const plan = path.join(root,"plan.json");
  fs.writeFileSync(plan,JSON.stringify({base:".",units,programs}));
  function compile(mode) {
    const dir = fs.mkdtempSync(path.join(root,"exports-"));
    const trace = path.join(root,mode+".jsonl");
    run(process.execPath,[compiler,"--project",project,"--tslib",lib,"--plan",plan,
      "--unit","0,1","--out-dir",dir,"--telemetry="+trace],mode);
    const records = fs.readFileSync(trace,"utf8").trim().split("\n").map(JSON.parse);
    assert.equal(records.some(r=>r.n==="input.hits"), mode==="on");
    assert.equal(records.some(r=>r.n==="input.rechecks"), mode==="on");
    const files = Object.fromEntries(fs.readdirSync(dir).map(n=>[n,fs.readFileSync(path.join(dir,n))]));
    assert.match(files["export-1.tsx1.refused.tsv"].toString(),/TS2322/);
    assert.match(files["export-1.tsx1"].toString(),/^FILE /m);
    return files;
  }
  assert.deepEqual(compile("on"),compile("off"));
  console.log("input isolation, mutation refusal, ordered bundle and compiler output equivalence passed");
} finally {
  fs.rmSync(root,{recursive:true,force:true});
}
