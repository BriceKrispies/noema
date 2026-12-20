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
  const env = {...process.env,NOEMA_VALIDATE_REUSE:mode==="on"?"1":"0",NOEMA_INPUTS:mode,NOEMA_COMPUTE:mode,NOEMA_JOURNAL:"off"};
  return execFileSync(exe,args,{env,timeout:30000,encoding:"utf8",windowsHide:true});
}
try {
  const {memo} = require("../runtime/compute/node.cjs");
  const cache = memo(tel,"example",{maxEntries:2,maxWeight:4});
  let calls = 0;
  const calc = () => ++calls;
  const deps = ["text",1];
  assert.equal(cache.get("key",deps,calc,2),1);
  assert.equal(cache.get("key",deps,()=>1,2),1);
  deps[1] = 2;
  assert.equal(cache.get("key",deps,calc,2),2);
  deps[0] = "changed";
  assert.throws(()=>cache.get("key",deps,()=>{throw Error("retry");}),/retry/);
  assert.equal(cache.get("key",deps,calc,2),3);
  cache.get("large",[],calc,4,1);
  assert.equal(cache.size,1);
  cache.get("oversize",[],calc,5,2);
  assert.equal(cache.size,1);
  cache.expire(1);
  assert.equal(cache.size,0);
  cache.flush();
  assert.equal(counts.get("compute.hit.example"),1);
  assert.equal(counts.get("compute.invalidate.example"),2);
  assert.equal(counts.get("compute.evict.example"),2);
  // Two scans longer than the cache must retain a useful working set.
  const scan = memo(tel,"scan",{maxEntries:3});
  let seen = 0;
  for (const gen of [1,2]) for (let i=0;i<8;i++)
    assert.equal(scan.get(i,[],()=>{seen++;return i;},1,gen),i);
  assert.equal(seen,16); // generic callbacks must be independently replayed
  scan.flush();
  assert.equal(counts.get("compute.hit.scan"),3);
  scan.expire(2);
  assert.equal(scan.size,0);
  // Exercise eviction across Map compaction and explicit invalidation.
  for (let i=0;i<1000;i++) {
    assert.equal(scan.get(i,[],()=>i),i);
    if (i%10===0) scan.invalidate(i);
    assert(scan.size<=3);
  }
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
  assert.throws(()=>tiny.read(file,"utf8"),/input changed/);
  assert.throws(()=>tiny.finish(),/input changed/);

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

  // Encoding and pathname spellings share the same byte obligation,
  // including uncached reads and a decoder that owns its mutable options.
  for (const [location,encoding] of [
    [file,{encoding:"utf8",flag:"r"}],[file,"utf-8"],
    [Buffer.from(file),"utf16le"],[require("node:url").pathToFileURL(file),"hex"],
    [path.relative(process.cwd(),file),"base64"]
  ]) {
    const input = io.batch(tel), sink = io.outputs(root);
    fs.writeFileSync(file,original);
    const read = input.wrap(()=>fs.readFileSync(location,encoding));
    const expected = fs.readFileSync(location,encoding);
    assert.equal(read(),expected);
    assert.equal(read(),expected);
    assert.deepEqual(input.fresh(location),original);
    fs.writeFileSync(sink.output("result"),expected);
    fs.writeFileSync(file,"new");
    assert.throws(()=>sink.publish(input),/input changed/);
    assert(!fs.existsSync(path.join(root,"result")));
    assert.throws(()=>input.fresh(file),/closed/);
  }
  // Unreplayable operations poison the batch even when their caller
  // suppresses the failure. A rejected write flag must never truncate.
  const fd = fs.openSync(file,"r");
  try {
    for (const read of [()=>fs.readFileSync(fd),()=>fs.readFileSync(file,{flag:"w"}),()=>Promise.resolve(1)]) {
      const guarded = io.batch(tel);
      assert.throws(guarded.wrap(read),/input changed/);
      assert.throws(()=>guarded.finish(),/input changed/);
      assert.equal(fs.readFileSync(file,"utf8"),"new");
    }
  } finally { fs.closeSync(fd); }
  const probes = io.batch(tel), filter = [".ts"], names = [];
  const listMatching = extensions=>names.filter(n=>extensions.some(ext=>n.endsWith(ext)));
  assert.deepEqual(probes.lookup("list",listMatching,[filter]),[]);
  filter[0]=".js";
  names.push("late.ts");
  assert.throws(()=>probes.finish(),/input changed/);
  // Structured cloning alone aliases SharedArrayBuffer views. Never
  // accept stale observations or argument tuples through those aliases.
  for (const kind of ["argument","result","falsey"]) {
    const guarded=io.batch(tel), bytes=new Uint8Array(new SharedArrayBuffer(1));
    assert.throws(()=>{
      if (kind==="argument") guarded.lookup("shared",index=>index[0],[bytes]);
      else guarded.observe("shared",()=>{ if (kind==="falsey") throw 0; return bytes; });
    });
    assert.throws(()=>guarded.finish(),/lookup failed/);
  }
  // A comparison authorizes only its exact output set. A caught failure,
  // replacement, deletion or extra file cannot publish a partial batch.
  for (const kind of ["accepted","caught","replacement","missing","extra","self","collision","falsey"]) {
    const candidate=io.outputs(root), cold=io.outputs(root), input=io.batch(tel);
    const name="compared-"+kind, target=path.join(root,name), pending=candidate.output(name);
    fs.writeFileSync(pending,"old");
    fs.writeFileSync(cold.output(name),kind==="caught"?"other":"old");
    if (kind==="collision") {
      fs.writeFileSync(candidate.output("z"),"other");
      fs.writeFileSync(cold.output("z"),"other");
      fs.mkdirSync(path.join(root,"z"));
    }
    if (kind==="caught") assert.throws(()=>candidate.compare(cold),/mismatch/);
    else if (kind==="self") assert.throws(()=>candidate.compare(candidate),/independent output/);
    else if (kind==="falsey") {
      const read = fs.readFileSync;
      try {
        fs.readFileSync = ()=>{ throw null; };
        assert.throws(()=>candidate.compare(cold));
      } finally { fs.readFileSync = read; }
    } else candidate.compare(cold);
    if (kind==="replacement") fs.writeFileSync(pending,"new");
    if (kind==="missing") fs.unlinkSync(pending);
    if (kind==="extra") fs.writeFileSync(path.join(candidate.dir,"extra"),"unverified");
    if (kind==="accepted") {
      candidate.publish(input);
      assert.equal(fs.readFileSync(target,"utf8"),"old");
    } else {
      assert.throws(()=>candidate.publish(input),/mismatch|unexpected batch output|already exists/);
      assert(!fs.existsSync(target));
    }
  }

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
  // Three compiler programs share a BOM-encoded dependency. The first and
  // last use identical parser settings but different ambient declarations.
  // The interposed unit must not overwrite the earlier syntax or leak types.
  const lib = process.env.TSLIB || path.join(process.env.APPDATA,"npm/node_modules/typescript/lib");
  const compiler = path.resolve("plugins/typescript/export/tsexport.cjs");
  const project = path.join(root,"tsconfig.json");
  // Cross the compact NODE/TEXT block boundary, then emit more rows.
  fs.writeFileSync(path.join(root,"wide.ts"),'export const s="'+"x".repeat(34000)+'"; export const tail=42;');
  // A recursive callback can alternate between a refused declaration and a
  // callable one. A caller and a separate, stable recursion distinguish the
  // refusal from a wholesale rejection of the component or program.
  fs.writeFileSync(path.join(root,"cycle.ts"),`interface Branch { children: Branch[]; }
export function flatten(tree: Branch): Branch[] {
  const all = tree.children.map(child => flatten(child)).flat();
  return [tree, ...all];
}
export function size(tree: Branch): number {return flatten(tree).length;}
export function count(n: number): number {return n===0?0:1+count(n-1);}`);
  const config = {compilerOptions:{strict:true,noLib:true,types:[]},files:["source.ts","bad.ts","globals.d.ts","wide.ts","cycle.ts"]};
  for (const [name,type] of [["tsconfig","number"],["alternate","boolean"],["other","string"]]) {
    const decl = name+".d.ts";
    fs.writeFileSync(path.join(root,decl),"declare const ambient: "+type+";");
    const compilerOptions = name==="alternate" ? {...config.compilerOptions,jsx:"react"} : config.compilerOptions;
    fs.writeFileSync(path.join(root,name+".json"),JSON.stringify({compilerOptions,files:[...config.files,decl]}));
  }
  fs.writeFileSync(path.join(root,"globals.d.ts"),
    "interface Object {} interface Array<T> { length:number; map<U>(cb:(item:T)=>U):U[]; flat<U>(this:U[][]):U[]; } "+
    "interface Boolean {} interface Function {} "+
    "interface IArguments {} interface Number {} interface RegExp {} interface String {}");
  fs.writeFileSync(path.join(root,"dep.ts"),Buffer.from("\ufeffexport const x = 4;\r\n","utf16le"));
  fs.writeFileSync(path.join(root,"source.ts"),"import {x} from './dep'; export const y = x + 1; export const a = ambient; export function g(x:number){return x+1;} export function f(){return g(1);}\r\n" +
    // Exercise nested child views and host-dependent calls in the full-round comparison.
    "export function chain(x?: {a?: {b?: number}}) {return x?.a?.b ?? 0;}\r\n" +
    "export function apply(cb: (x:number)=>number) {return cb(g(2));}\r\n" +
    "export function use(){return apply(g);}\r\n");
  fs.writeFileSync(path.join(root,"bad.ts"),"export const z: number = 'error';\n");
  const units = ["tsconfig.json","alternate.json","other.json"].map((name,i)=>({name,programs:[i]}));
  const programs = units.map(({name},i)=>({unit:name,unitIndex:i,group:i,rank:0,ranks:1,
    aliasOf:null,files:["source.ts","bad.ts"]}));
  units[0].programs.push(3,4,5);
  programs.push({...programs[0],group:3,files:["source.ts"]});
  programs.push({...programs[0],group:4,files:["wide.ts"]});
  programs.push({...programs[0],group:5,files:["cycle.ts"]});
  // A compiler registry string can conflate an absent setting with a
  // literal "undefined". Isolation also controls synthetic imports without
  // necessarily appearing in that registry. Require separate trees.
  fs.writeFileSync(path.join(root,"widget.tsx"),"export const element = <div/>;\n");
  const implicit = {jsx:"react-jsx"};
  const explicit = {...implicit,jsxImportSource:"undefined"};
  for (const settings of [implicit,explicit,{...explicit,isolatedModules:true},
      {...explicit,verbatimModuleSyntax:true}]) {
    const unitIndex=units.length, group=programs.length, name="jsx-"+unitIndex+".json";
    fs.writeFileSync(path.join(root,name),JSON.stringify({
      compilerOptions:{...config.compilerOptions,...settings},files:["globals.d.ts","widget.tsx"]}));
    units.push({name,programs:[group]});
    programs.push({...programs[0],unit:name,unitIndex,group,files:["widget.tsx"]});
  }
  const plan = path.join(root,"plan.json");
  fs.writeFileSync(plan,JSON.stringify({base:".",units,programs}));
  function compile(mode) {
    const dir = fs.mkdtempSync(path.join(root,"exports-"));
    const trace = path.join(root,mode+".jsonl");
    run(process.execPath,[compiler,"--project",project,"--tslib",lib,"--plan",plan,
      "--unit",units.map((_,i)=>i).join(","),"--share-sources","--out-dir",dir,"--telemetry="+trace],mode);
    const records = fs.readFileSync(trace,"utf8").trim().split("\n").map(JSON.parse);
    assert.equal(records.some(r=>r.n==="compute.validated.ts.export"),mode==="on");
    assert.equal(records.some(r=>r.n==="input.hits"), mode==="on");
    assert.equal(records.some(r=>r.n==="input.rechecks"), mode==="on");
    assert.equal(records.some(r=>r.n==="compute.hit.utf16" && r.v>0),mode==="on");
    const files = Object.fromEntries(fs.readdirSync(dir).map(n=>[n,fs.readFileSync(path.join(dir,n))]));
    assert(!records.some(r=>["compute.hit.ts.parse","compute.hit.ts.render","ts.source.shared",
      "ts.source.shared_nodes","shared_check"].includes(r.n) && r.v>0));
    assert(records.some(r=>r.n==="ts.source.parsed_nodes" && r.v>0));
    if (mode==="on") for (const {name} of units.slice(3)) {
      const i=records.findIndex(r=>r.k==="a" && r.n==="unit" && r.s===name);
      assert(i>=0,name);
      const end=records.findIndex(r=>r.k==="e" && r.id===records[i].id);
      assert(end>i,name);
      const unit=records.slice(i,end);
      assert(unit.some(r=>r.n==="ts.source.parsed"),name);
      assert(!unit.some(r=>r.n==="ts.source.shared"),"cross-context reuse in "+name);
    }
    const wide = files["export-4.tsx1"].toString();
    assert.match(wide,/^TEXT .*\nNODE .*\n/m);
    assert(wide.length>256*1024);
    assert(records.some(r=>r.k==="a" && r.n==="lines" && r.v===wide.split("\n").length-1));
    if (mode==="on") assert(records.some(r=>r.n==="input.lookup_observations" && r.v>0));
    for (const i of [1,2]) {
      assert.match(files["export-"+i+".tsx1.refused.tsv"].toString(),/TS2322/);
      assert.match(files["export-"+i+".tsx1"].toString(),/^FILE /m);
    }
    const types = i=>files["export-"+i+".tsx1"].toString().match(/^TYPE .*$/gm);
    assert.notDeepEqual(types(0),types(1),"changed ambient type must reach the second checker");
    assert.notDeepEqual(types(0),types(2),"the third checker must observe its own ambient declarations");
    assert.notDeepEqual(types(1),types(2),"alternate parser context must stay isolated");
    if (mode === "on") {
      const exe = path.resolve(process.env.NOEMA_BIN_DIR || ".lake/build/bin","noema-ts.exe");
      const input = path.join(dir,"export-0.tsx1");
      const up = path.join(root,"up.tsv");
      const log = path.join(root,"both.jsonl");
      const invoke = (cmd,...args)=>run(exe,[cmd,input,root,...args],mode).replace(/\r\n/g,"\n");
      const syntax = invoke("census");
      const js = invoke("js-census",up);
      const original = fs.readFileSync(up);
      fs.unlinkSync(up);
      assert.equal(invoke("census-both",up,"--telemetry="+log),syntax+"NOEMA-JS-CENSUS-BEGIN\n"+js);
      assert.deepEqual(fs.readFileSync(up),original);
      const events = fs.readFileSync(log,"utf8").trim().split("\n").map(JSON.parse);
      assert.match(original.toString(), /source\.ts:chain\t/);
      assert.match(original.toString(), /source\.ts:apply\t/);
      assert(events.some(r=>r.n==="js.fixpoint.syntax"));
      const handoff = path.join(root,"handoff");
      const manifest = path.join(root,"checked.tsv");
      const traceFile = path.join(root,"checked.jsonl");
      fs.writeFileSync(manifest,"l2-0\t"+input+"\t\n");
      run(exe,["checked-batch",root,handoff,"--db",path.join(root,"checked.db"),
        "--list",manifest,"--commit-only","--telemetry="+traceFile],mode);
      const report = fs.readFileSync(path.join(handoff,"04-both-0.out"),"utf8").replace(/\r\n/g,"\n");
      assert.equal(report,syntax+"NOEMA-JS-CENSUS-BEGIN\n"+js.replace(up,handoff+"/up-0.tsv"));
      assert.deepEqual(fs.readFileSync(path.join(handoff,"up-0.tsv")),original);
      assert.equal(fs.readFileSync(path.join(handoff,"04-both-0.status"),"utf8").trim(),"0");
      const shared = fs.readFileSync(traceFile,"utf8").trim().split("\n").map(JSON.parse);
      assert.equal(shared.filter(x=>x.k==="b" && x.n==="ts.export.check").length,2);
      assert(shared.some(x=>x.n==="compute.validated.compiler.document"));
      for (const key of ["ts.translate","ts.verdicts"]) {
        assert.equal(events.filter(r=>r.k==="b" && r.n===key).length,1);
        assert(events.some(r=>r.n==="compute.validated."+key));
        if (key==="ts.verdicts") assert(events.some(r=>r.n==="compute.hit."+key));
      }
      // Validation compares the full run, including definition bodies,
      // refusal locations and verdicts, with the unaccelerated scheduler.
      const cycle = path.join(root,"cycle.jsonl");
      run(exe,["census-both",path.join(dir,"export-5.tsx1"),root,up,"--telemetry="+cycle],mode);
      const rows=fs.readFileSync(up,"utf8");
      assert.match(rows,/\tcycle\.ts:flatten\trefused\t[^\t]+\tjs\.refused\.fixpoint-limit\r?$/m);
      assert.match(rows,/\tcycle\.ts:size\trefused\t[^\t]+\tjs\.refused\.callee-refused\r?$/m);
      assert.match(rows,/\tcycle\.ts:count\tdefined\t/);
      const trace=fs.readFileSync(cycle,"utf8").trim().split("\n").map(JSON.parse);
      const attrs=(name,key)=>trace.filter(r=>r.k==="b" && r.n===name)
        .map(s=>trace.find(r=>r.k==="a" && r.id===s.id && r.n===key).v);
      assert.deepEqual(attrs("js.fixpoint.cycle","period"),[1]);
      const rounds=attrs("js.fixpoint.seqround","round");
      assert.equal(attrs("js.fixpoint.replay","evaluated").length,rounds.length);
      assert.equal(rounds.at(-1),12);
      assert.equal(rounds.length+attrs("js.fixpoint.cycle","skipped")[0],13);
      assert(rounds.length<13);
      assert.deepEqual(attrs("js.fixpoint.unsettled","constructs"),[1]);
      assert(trace.some(r=>r.n==="compute.validated.ts.translate"));
      fs.writeFileSync(input,"TSX1\nbroken\n");
      assert.throws(()=>invoke("census-both",up),e=>e.status===1);
    }
    return files;
  }
  assert.deepEqual(compile("on"),compile("off"));
  require("./check-reuse.cjs");
  console.log("input isolation, mutation refusal, ordered bundle and compiler output equivalence passed");
} finally {
  fs.rmSync(root,{recursive:true,force:true});
}
