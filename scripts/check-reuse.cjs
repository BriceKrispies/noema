"use strict";
// Adversarial reuse histories and independent compiler controls.
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const os = require("node:os");
const {execFileSync} = require("node:child_process");
const {memo} = require("../runtime/compute/node.cjs");
const {batch,outputs} = require("../runtime/inputs/node.cjs");
const tel = {count(){},attr(){},span:(_,f)=>f()};
function probe(name,f) {
  try { f(); console.log("PASS",name); }
  catch (e) { process.exitCode=1; console.error("FAIL",name,e.message); }
}
function temporary(f) {
  const dir=fs.mkdtempSync(path.join(os.tmpdir(),"noema-reuse-"));
  try { f(dir); } finally { fs.rmSync(dir,{recursive:true,force:true}); }
}
probe("negative tuple lookup becomes present",()=>{
  const cache=memo(tel,"slots",{maxEntries:4});
  const fresh=d=>Object.hasOwn(d,0) ? ["body",d[0]] : ["refused","missing"];
  for (const d of [Array(1),["found"],Array(1),[undefined]])
    assert.deepEqual(cache.get("lookup",d,()=>fresh(d)),fresh(d));
});
probe("same-key nested derivations release their full weight",()=>{
  const cache=memo(tel,"nested",{maxEntries:4,maxWeight:2});
  const count=n=>cache.get("count",[n],()=>n ? 1+count(n-1) : 0);
  assert.equal(count(1),1);
  cache.invalidate("count");
  assert.equal(cache.size,0);
  assert.equal(cache.get("next",[],()=>42,2),42);
});
probe("alternating contexts share bounds and invalidate all variants",()=>{
  const cache=memo(tel,"variants",{maxEntries:3,maxWeight:6,maxVariants:2});
  let calls=0;
  const one=(key,deps,generation)=>cache.get(key,deps,()=>++calls,2,generation);
  const a=["same",undefined], b=["same",1], hole=["same",,];
  assert.equal(one("key",a,1),1);
  assert.equal(one("key",b,2),2);
  assert.equal(one("key",a,3),1);
  assert.equal(one("key",hole,4),3);
  assert.equal(cache.size,2);
  assert.equal(one("key",a,5),1);
  assert.equal(one("key",b,6),4);
  assert.equal(one("extra",a,6),5);
  assert.equal(one("more",a,7),6);
  assert.equal(cache.size,3);
  assert.equal(one("key",a,8),7);
  assert.equal(one("key",b,9),8);
  cache.invalidate("key");
  assert.equal(cache.size,1);
  cache.expire(9);
  assert.equal(cache.size,0);
  assert.equal(cache.get("large",[],()=>42,6,10),42);
  assert.equal(cache.size,1);
  const checked=memo(tel,"checked",{maxEntries:3,maxVariants:2,validate:true});
  checked.get("f",a,()=>1);
  checked.get("f",b,()=>2);
  assert.throws(()=>checked.get("f",a,()=>3),/reuse mismatch/);
  assert.equal(checked.size,0);
});
probe("dense edit replay after failure and deletion",()=>{
  const cache=memo(tel,"ordered",{maxEntries:2});
  function fresh(d) {
    if (d.includes("broken")) throw Error("bad input");
    return d.length ? ["body",d.join(",")] : ["refused","missing"];
  }
  const observe=f=>{try {return f();} catch(e) {return ["error",e.message];}};
  for (const d of [[],["a","b"],["b","a"],["broken"],["broken"],[],["a","b"]])
    assert.deepEqual(observe(()=>cache.get("key",d,()=>fresh(d))),observe(()=>fresh(d)));
});
probe("weighted scans retain work across changed order and incompatible contexts",()=>{
  const cache=memo(tel,"workspace",{maxEntries:4,maxWeight:8,maxVariants:2,
    priority:value=>value.score,reusable:(value,key,deps)=>value.key===key && value.text===deps.at(-1)});
  let calls=0;
  function get(key,weight,score,generation,context="A",text="original") {
    const value=cache.get(key,[context,text],()=>({key,score,text,n:++calls}),weight,generation);
    assert(cache.weight<=8 && cache.size<=4);
    return value;
  }
  cache.focus(["A"]);
  get("big",8,0,1);
  for (const key of ["a","b","c","d"]) get(key,2,1,1);
  assert.equal(cache.size,4);
  assert.equal(cache.weight,8);
  cache.focus(["A"]);
  get("big",8,0,2);
  for (const key of ["d","a","b","c"]) get(key,2,1,2);
  assert.equal(calls,6);
  get("a",2,1,2).text="poison";
  assert.equal(get("a",2,1,2).text,"original");
  assert.equal(calls,7);
  cache.focus(["B"]);
  assert.equal(get("a",4,-10,3,"B").n,8);
  assert.equal(get("a",4,-10,3,"B").n,8);
  // The focus is an admission hint. It cannot override the actual text.
  assert.equal(get("a",4,-10,3,"B","edited").text,"edited");
  assert.equal(calls,9);
  cache.invalidate("a");
  cache.expire(3);
  assert.equal(cache.weight,0);
  assert.equal(cache.size,0);
});
probe("failed admission cannot evict a variant or leave a stale priority index",()=>{
  const cache=memo(tel,"variants",{maxEntries:3,maxWeight:6,maxVariants:2,priority:x=>x.score});
  let calls=0;
  function get(k,d,w,score) {
    return cache.get(k,[d],()=>({score,n:++calls}),w,1).n;
  }
  assert.equal(get("a",1,1,1),1);
  assert.equal(get("a",2,1,1),2);
  assert.equal(get("b",1,4,10),3);
  assert.equal(get("a",3,5,2),4);
  assert.equal(get("a",1,1,1),1);
  assert.equal(get("a",2,1,1),2);
  assert.equal(cache.weight,6);
  assert.equal(get("a",3,6,20),5);
  assert.equal(cache.weight,6);
  assert.equal(cache.size,1);
  cache.expire(1);
  assert.equal(cache.weight,0);
  assert.equal(cache.size,0);
});
probe("nested workspace callbacks cannot bypass bounds or retain a failed guard",()=>{
  for (const key of ["same","other"]) {
    const cache=memo(tel,"reentrant",{maxEntries:1,maxWeight:2,maxVariants:2,
      priority:value=>{
        if (value===2) cache.get(key,[],()=>1,2);
        return value;
      },reusable:()=>{throw Error("unreadable result");}});
    assert.equal(cache.get("same",[],()=>2,2),2);
    assert.equal(cache.size,1);
    assert.equal(cache.weight,2);
    assert.throws(()=>cache.get("same",[],()=>3,2),/unreadable result/);
    assert.equal(cache.size,0);
    assert.equal(cache.weight,0);
  }
});
probe("validation rejects a hidden dependency and a failing control",()=>{
  const cache=memo(tel,"hidden",{maxEntries:2,validate:true,same:require("node:util").isDeepStrictEqual});
  const run=f=>cache.get("hidden",[],f);
  run(()=>({body:1}));
  assert.deepEqual(run(()=>({body:1})),{body:1});
  assert.throws(()=>run(()=>({body:2})),/reuse mismatch/);
  assert.equal(cache.size,0);
  run(()=>3);
  assert.throws(()=>run(()=>{throw Error("failure");}),/failure/);
  assert.equal(cache.size,0);
});
probe("a compiler-mutated syntax root is discarded before reuse",()=>temporary(root=>{
  const lib=process.env.TSLIB || path.join(process.env.APPDATA,"npm/node_modules/typescript/lib");
  const cli=require.resolve("../plugins/typescript/export/tsexport.cjs");
  const file=name=>path.join(root,name);
  // Deliberately mutate one parsed root between independent units. Reuse
  // of an unrelated root must still be possible in the same program.
  fs.writeFileSync(file("typescript.js"),`
    const ts=require(${JSON.stringify(path.resolve(lib,"typescript.js"))});
    let prior;
    module.exports=Object.create(ts,{createProgram:{value(args) {
      if (prior) prior.statements.splice(0,1);
      const program=ts.createProgram(args);
      prior=program.getSourceFiles().find(sf=>sf.fileName.endsWith("/changed.ts"));
      if (!prior) throw Error("missing controlled source");
      return program;
    }}});
  `);
  const files=["changed.ts","stable.ts"];
  for (const name of files) fs.writeFileSync(file(name),"export const value = 42;\n");
  const units=["tsconfig.json","second.json"].map((name,i)=>({name,programs:[i]}));
  for (const {name} of units)
    fs.writeFileSync(file(name),JSON.stringify({compilerOptions:{noLib:true,types:[]},files}));
  const programs=units.map(({name},i)=>({unit:name,unitIndex:i,group:i,rank:0,ranks:1,aliasOf:null,files}));
  fs.writeFileSync(file("plan.json"),JSON.stringify({base:".",units,programs}));
  fs.mkdirSync(file("out"));
  execFileSync(process.execPath,[cli,"--project",file("tsconfig.json"),"--tslib",root,
    "--plan",file("plan.json"),"--unit","0,1","--out-dir",file("out"),"--share-sources",
    "--telemetry="+file("trace")],{windowsHide:true,stdio:"pipe",timeout:30000,
    env:{...process.env,NOEMA_VALIDATE_REUSE:"1",NOEMA_JOURNAL:"off",NOEMA_INPUTS:"on",NOEMA_COMPUTE:"on"}});
  const records=fs.readFileSync(file("trace"),"utf8").trim().split("\n").map(JSON.parse);
  for (const event of ["compute.mutated.ts.parse","compute.hit.ts.parse","compute.validated.ts.export"])
    assert(records.some(r=>r.n===event && r.v>0),event);
}));
probe("negative lookups and directory lists",()=>temporary(root=>{
  const failed=batch(tel);
  assert.throws(()=>failed.observe(root,()=>{throw Error("gone");}),/gone/);
  assert.throws(()=>failed.finish(),/lookup failed/);
  const view=batch(tel);
  const file=path.join(root,"new.ts");
  assert.equal(view.observe(file,()=>fs.existsSync(file)),false);
  fs.writeFileSync(file,"x");
  assert.throws(()=>view.finish(),/input changed/);
  const listing=batch(tel);
  listing.observe(root,()=>fs.readdirSync(root)).pop();
  fs.unlinkSync(file);
  assert.throws(()=>listing.finish(),/input changed/);
}));
probe("coalesce only identical predicates and keep every live observation",()=>temporary(root=>{
  const view=batch(tel), path1=path.join(root,"A"), path2=path.join(root,"a");
  let calls=0;
  const exists=view.pathPredicate("exists",f=>{ calls++; return f===path1; });
  const other=view.pathPredicate("exists",f=>{ calls++; return f!==path1; });
  assert.equal(exists(path1),true);
  assert.equal(exists(path1),true);
  assert.equal(exists(path2),false);
  assert.equal(other(path1),false);
  assert.equal(other(path1),false);
  assert.equal(calls,5);
  view.finish();
  assert.equal(calls,8);
  assert.throws(()=>exists(path1),/closed/);
  const extra=batch(tel);
  let n=0;
  const param=extra.pathPredicate("mode",(file,flag)=>{n++;return flag;});
  param(path1,true); param(path1,false); param("relative",true);
  extra.finish();
  assert.equal(n,6);
  const order=[], grouped=batch(tel);
  const first=grouped.pathPredicate("file",s=>{order.push(["file",s]);return false;});
  const second=grouped.pathPredicate("dir",s=>{order.push(["dir",s]);return true;});
  first(path1); second(path1); first(path1);
  grouped.observe("list",()=>{order.push(["list"]);return [];});
  first(path2); second(path1);
  assert.equal(order.length,6);
  grouped.finish();
  assert.deepEqual(order.slice(6),[["file",path1],["dir",path1],["list"],["file",path2]]);
}));
probe("a changed lookup poisons publication even after restoration",()=>temporary(root=>{
  for (const during of [false,true]) {
    const view=batch(tel), sink=outputs(root), file=path.join(root,"arrived.ts");
    const exists=view.pathPredicate("exists",fs.existsSync);
    assert.equal(exists(file),false);
    assert.equal(exists(file),false);
    fs.writeFileSync(sink.output("answer"),"unverified");
    fs.writeFileSync(file,"export {}");
    if (during) {
      assert.throws(()=>exists(file),/input changed/);
      fs.unlinkSync(file);
    }
    assert.throws(()=>sink.publish(view),/input changed/);
    assert(!fs.existsSync(path.join(root,"answer")));
    if (!during) fs.unlinkSync(file);
  }
  const failed=batch(tel);
  const broken=failed.pathPredicate("broken",()=>{throw Error("gone");});
  assert.throws(()=>broken(root),/gone/);
  assert.throws(()=>failed.finish(),/lookup failed/);
}));
probe("publication checks names and bytes",()=>temporary(root=>{
  const candidate=outputs(root), cold=outputs(root);
  fs.writeFileSync(candidate.output("a"),"1");
  assert.throws(()=>candidate.compare(cold),/output names/);
  fs.writeFileSync(cold.output("a"),"2");
  assert.throws(()=>candidate.compare(cold),/mismatch: a/);
}));
for (const kind of ["miss-created","single-read","after-fresh","reused"]) {
  probe("publication "+kind,()=>temporary(root=>{
    const file=path.join(root,"input"), target=path.join(root,"answer");
    const io=batch(tel), sink=outputs(root);
    if (kind!=="miss-created") fs.writeFileSync(file,"old");
    const classify=read=>{try{return "body "+read(file,"utf8");}
      catch(e){if(e.code==="ENOENT")return "refused missing"; throw e;}};
    const prior=classify(io.read);
    if (kind==="after-fresh" || kind==="reused") assert.equal(classify(io.read),prior);
    if (kind==="after-fresh") assert.equal(io.fresh(file).toString(),"old");
    fs.writeFileSync(sink.output("answer"),prior);
    fs.writeFileSync(file,"new");
    try { sink.publish(io); }
    catch(e){assert.match(e.message,/input changed/); assert(!fs.existsSync(target)); return;}
    assert.fail("published a changed input");
  }));
}
for (const byDirectory of [false,true]) {
probe((byDirectory ? "config directory" : "declaration order")+" affects alias verdicts",()=>temporary(root=>{
  const lib=process.env.TSLIB || path.join(process.env.APPDATA,"npm/node_modules/typescript/lib");
  const cli=require.resolve("../plugins/typescript/export/tsexport.cjs");
  const file=n=>path.join(root,n);
  const names=byDirectory ? ["child/tsconfig.json","tsconfig.json"] : ["tsconfig.json","tsconfig.z.json"];
  const write=(n,t)=>fs.writeFileSync(file(n),t);
  write("globals.d.ts","interface Object {} interface Array<T> {} interface Boolean {} interface Function {} "+
    "interface IArguments {} interface Number {} interface RegExp {} interface String {}");
  const files=byDirectory ? ["globals.d.ts","b.ts"] : ["globals.d.ts","a.ts","b.ts"];
  if (byDirectory) {
    write("package.json",JSON.stringify({workspaces:["child"]}));
    write("b.ts","export const x: number = ambient;\n");
    for (const [prefix,type] of [["child/","string"],["","number"]]) {
      const pkg=prefix+"node_modules/@types/ambient";
      fs.mkdirSync(file(pkg),{recursive:true});
      write(pkg+"/index.d.ts","declare const ambient: "+type+";\n");
      write(prefix+"tsconfig.json",JSON.stringify({compilerOptions:{noLib:true,types:["ambient"]},
        files:prefix ? files.map(n=>"../"+n) : files}));
    }
  } else {
    write("a.ts","declare var shared: string;\n");
    write("b.ts","declare var shared: number;\n");
    names.forEach((name,i)=>write(name,JSON.stringify({compilerOptions:{noLib:true,types:[]},
      files:i ? ["globals.d.ts","b.ts","a.ts"] : files})));
  }
  function run(mode,args) {
    execFileSync(process.execPath,[cli,"--project",file("tsconfig.json"),"--tslib",lib,...args],
      {windowsHide:true,stdio:"pipe",timeout:30000,env:{...process.env,NOEMA_VALIDATE_REUSE:mode==="on"?"1":"0",NOEMA_JOURNAL:"off",NOEMA_INPUTS:mode,NOEMA_COMPUTE:mode}});
  }
  write("files.txt",[...names,...files].sort().join("\n")+"\n");
  run("off",["--repo",root,"--tracked",file("files.txt"),"--units-out",file("units.tsv")]);
  const fps=fs.readFileSync(file("units.tsv"),"utf8").split(/\r?\n/).filter(l=>l.startsWith("unit\t"))
    .map(l=>l.split("\t")[3]);
  assert.equal(fps.length,2);
  assert.notEqual(fps[0],fps[1]); // Also force a stale plan below.
  function compare(mode) {
    const units=names.map((name,i)=>({name,programs:[i]}));
    const programs=names.map((unit,i)=>({unit,unitIndex:i,group:0,rank:i,ranks:2,files,
      aliasOf:i ? 0 : null}));
    write("plan.json",JSON.stringify({base:".",units,programs}));
    const dir=file(mode);
    fs.mkdirSync(dir);
    run(mode,["--plan",file("plan.json"),"--unit","0,1","--out-dir",dir,"--share-sources"]);
    return Object.fromEntries(fs.readdirSync(dir).filter(n=>n.startsWith("export-"))
      .map(n=>[n,fs.readFileSync(path.join(dir,n),"utf8")]));
  }
  const fresh=compare("off"), reused=compare("on");
  assert.match(fresh["export-0.tsx1.retry.tsv"],byDirectory ? /^b\.ts\t.*TS2322/m : /^b\.ts\t.*TS2403/m);
  assert.match(fresh["export-1.tsx1"],/^FILE /m);
  assert.deepEqual(reused,fresh);
  if (!byDirectory) {
    // A now-skipped second rank still has yesterday's export and retry data.
    write("b.ts","declare var shared: string;\n");
    write("on/export-1.tsx1.retry.tsv","b.ts\tstale\n");
    assert.throws(()=>run("on",["--plan",file("plan.json"),"--unit","0,1","--out-dir",file("on")]),
      e=>/stale output/.test(String(e.stderr)));
  }
}));
}
