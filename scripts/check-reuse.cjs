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
  let hits=0;
  const one=(key,deps,generation)=>cache.get(key,deps,()=>{
    hits++;
    return Object.hasOwn(deps,1) ? String(deps[1]) : "hole";
  },2,generation);
  const a=["same",undefined], b=["same",1], hole=["same",,];
  assert.equal(one("key",a,1),"undefined");
  assert.equal(one("key",b,2),"1");
  assert.equal(one("key",a,3),"undefined");
  assert.equal(one("key",hole,4),"hole");
  assert.equal(cache.size,2);
  assert.equal(one("key",a,5),"undefined");
  assert.equal(one("key",b,6),"1");
  assert.equal(one("extra",a,6),"undefined");
  assert.equal(one("more",a,7),"undefined");
  assert.equal(cache.size,3);
  assert.equal(one("key",a,8),"undefined");
  assert.equal(one("key",b,9),"1");
  assert.equal(hits,10);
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
    priority:value=>value,reusable:(value,key,deps)=>typeof value==="number" && typeof deps.at(-1)==="string"});
  function get(key,weight,score,generation,context="A",text="original") {
    const value=cache.get(key,[context,text],()=>score,weight,generation);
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
  for (const key of ["d","a","b","c"]) assert.equal(get(key,2,1,2),1);
  assert.equal(cache.size,4);
  cache.focus(["B"]);
  assert.equal(get("a",4,-10,3,"B"),-10);
  assert.equal(get("a",4,-10,3,"B"),-10);
  assert.equal(get("a",4,2,3,"B","edited"),2);
  cache.invalidate("a");
  cache.expire(3);
  assert.equal(cache.weight,0);
  assert.equal(cache.size,0);
});
probe("failed admission cannot evict a variant or leave a stale priority index",()=>{
  const cache=memo(tel,"variants",{maxEntries:3,maxWeight:6,maxVariants:2,priority:x=>x});
  function get(k,d,w,score) {
    return cache.get(k,[d],()=>score,w,1);
  }
  assert.equal(get("a",1,1,1),1);
  assert.equal(get("a",2,1,1),1);
  assert.equal(get("b",1,4,10),10);
  assert.equal(get("a",3,5,2),2);
  assert.equal(get("a",1,1,1),1);
  assert.equal(get("a",2,1,1),1);
  assert.equal(cache.weight,6);
  assert.equal(get("a",3,6,20),20);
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
probe("mutable state never authorizes reuse and validation cannot be disabled",()=>{
  for (const same of [Object.is,()=>true,async()=>false,()=>({equal:false})]) {
    const cache=memo(tel,"hidden",{maxEntries:2,validate:false,same});
    const run=f=>cache.get("hidden",[],f);
    run(()=>1);
    assert.throws(()=>run(()=>2),/reuse mismatch/);
    assert.equal(cache.size,0);
    run(()=>3);
    assert.throws(()=>run(()=>{throw Error("failure");}),/failure/);
    assert.equal(cache.size,0);
  }
  const cache=memo(tel,"mutable",{maxEntries:2,reusable:()=>true});
  const state=Object.freeze({binding:{literal:42}});
  const use=()=>[cache.get(state,[],()=>state.binding.literal),
                cache.get("key",[state],()=>state.binding.literal)];
  assert.deepEqual(use(),[42,42]);
  state.binding.literal=43;
  assert.deepEqual(use(),[43,43]);
  const read=()=>cache.get("tree",[],()=>({node:{flags:2}}));
  read().node.flags=1;
  assert.equal(read().node.flags,2);
  assert.equal(cache.size,0);
});
probe("retired compiler sharing options fail before opening the project",()=>{
  const cli=require.resolve("../plugins/typescript/export/tsexport.cjs");
  for (const [args,options] of [
    [["--share-sources"],{}],[["--share-window","2"],{}],[["--share-window=1"],{}],
    [[],{NOEMA_SHARE_SOURCES:"1"}],[[],{NOEMA_SHARE_WINDOW:"2"}]
  ]) {
    assert.throws(()=>execFileSync(process.execPath,[cli,...args],{
      env:{...process.env,NOEMA_JOURNAL:"off",...options},windowsHide:true,stdio:"pipe",timeout:10000
    }),e=>e.status===1 && /compiler sharing has been removed/.test(e.stderr.toString()));
  }
});
probe("project compiles and rename services own separate declaration trees",()=>{
  const {project,toolchain}=require("../plugins/typescript/project/compiler.cjs");
  const {verify}=require("../plugins/typescript/project/native-reads.cjs");
  const lib=process.env.TSLIB || path.join(process.env.APPDATA,"npm/node_modules/typescript/lib");
  const tools=toolchain(lib);
  const files=new Map([
    ["tsconfig.json",JSON.stringify({compilerOptions:{target:"es5",lib:["es5"],skipLibCheck:true,strict:true},files:["main.ts"]})],
    ["main.ts","export const count = 42;\n"]
  ]);
  const a=project(tools,files);
  const declaration=p=>p.getSourceFile("/tslib/lib.es5.d.ts");
  const prior=declaration(a.program), marker=Symbol("first compiler only");
  prior.statements[0][marker]=true;
  const b=project(tools,files);
  const left=a.languageService(), right=b.languageService();
  try {
    const nodes=[prior,declaration(b.program),declaration(left.getProgram()),declaration(right.getProgram())];
    assert.equal(new Set(nodes).size,4);
    for (const node of nodes.slice(1)) assert(!node.statements[0][marker]);
  } finally { left.dispose(); right.dispose(); }
  verify(tools.ts,a,b,[],false,"main.ts");
  a.checked=[];
  assert.throws(()=>verify(tools.ts,a,b,[],false,"main.ts"),/checked program coverage differs/);
});
probe("project discovery rechecks inventory and consumed bytes",()=>temporary(root=>{
  const {readDirectory}=require("../plugins/typescript/project/compiler.cjs");
  const file=path.join(root,"a.ts");
  fs.writeFileSync(file,"before");
  const saved=readDirectory(root);
  assert.equal(saved.get("a.ts"),"before");
  fs.writeFileSync(file,"edited");
  assert.throws(()=>saved.get("a.ts"),/input changed/);
  assert.throws(()=>saved.finish(),/input changed/);
  const changed=readDirectory(root);
  assert.equal(changed.get("a.ts"),"edited");
  fs.writeFileSync(file,"latest");
  assert.throws(()=>changed.finish(),/input changed/);
  const added=readDirectory(root);
  fs.writeFileSync(path.join(root,"new.ts"),"export {}");
  assert.throws(()=>added.finish(),/input changed/);
  const stable=readDirectory(root);
  assert.equal(stable.get("a.ts"),"latest");
  stable.finish();
}));
probe("compiler-owned trees never cross checker boundaries",()=>temporary(root=>{
  const lib=process.env.TSLIB || path.join(process.env.APPDATA,"npm/node_modules/typescript/lib");
  const cli=require.resolve("../plugins/typescript/export/tsexport.cjs");
  const file=name=>path.join(root,name);
  // Fault injection changes children without changing the source or root.
  fs.writeFileSync(file("typescript.js"),`
    const ts=require(${JSON.stringify(path.resolve(lib,"typescript.js"))});
    let prior, index=0;
    module.exports=Object.create(ts,{createProgram:{value(args) {
      if (prior) {
        const list=prior.statements[0].declarationList;
        list.declarations[0].initializer.text="43";
        list.flags=ts.NodeFlags.Let;
        if (index===2) prior.statements.splice(0,1);
      }
      index++;
      const program=ts.createProgram(args);
      const previous=prior;
      prior=program.getSourceFiles().find(sf=>sf.fileName.endsWith("/changed.ts"));
      if (!prior || prior===previous) throw Error("missing or reused source");
      return program;
    }}});
  `);
  const files=["changed.ts","stable.ts"];
  for (const name of files) fs.writeFileSync(file(name),"export const value = 42;\n");
  const units=["tsconfig.json","second.json","third.json"].map((name,i)=>({name,programs:[i]}));
  for (const {name} of units)
    fs.writeFileSync(file(name),JSON.stringify({compilerOptions:{noLib:true,types:[]},files}));
  const programs=units.map(({name},i)=>({unit:name,unitIndex:i,group:i,rank:0,ranks:1,aliasOf:null,files}));
  fs.writeFileSync(file("plan.json"),JSON.stringify({base:".",units,programs}));
  fs.mkdirSync(file("out"));
  execFileSync(process.execPath,[cli,"--project",file("tsconfig.json"),"--tslib",root,
    "--plan",file("plan.json"),"--unit","0,1,2","--out-dir",file("out"),
    "--telemetry="+file("trace")],{windowsHide:true,stdio:"pipe",timeout:30000,
    env:{...process.env,NOEMA_VALIDATE_REUSE:"1",NOEMA_JOURNAL:"off",NOEMA_INPUTS:"on",NOEMA_COMPUTE:"on"}});
  const records=fs.readFileSync(file("trace"),"utf8").trim().split("\n").map(JSON.parse);
  assert(!records.some(r=>r.n==="compute.hit.ts.parse" || r.n==="ts.source.shared"));
  assert(records.some(r=>r.n==="compute.validated.ts.export" && r.v>0));
  const rows=i=>fs.readFileSync(file("out/export-"+i+".tsx1"),"utf8").split("\n")
    .filter(line=>!line.startsWith("PROGRAM "));
  assert.deepEqual(rows(1),rows(0));
  assert.deepEqual(rows(2),rows(0));
  assert(rows(1).some(line=>line.startsWith("TEXT ") && line.endsWith(" 00340032 00340032")));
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
    run(mode,["--plan",file("plan.json"),"--unit","0,1","--out-dir",dir]);
    assert(!fs.readdirSync(dir).some(n=>/^check-u\d+\.json$/.test(n)));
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
probe("a save during a single compiler read cannot publish mixed source and facts",()=>temporary(root=>{
  const cli=require.resolve("../plugins/typescript/export/tsexport.cjs");
  const lib=process.env.TSLIB || path.join(process.env.APPDATA,"npm/node_modules/typescript/lib");
  const file=name=>path.join(root,name);
  const source=file("main.ts"), project=file("tsconfig.json"), save=file("save.cjs");
  const before="export function foo(){return 42;}\n", after=before.replace("foo","bar");
  fs.writeFileSync(project,JSON.stringify({compilerOptions:{noLib:true,types:[]},files:["main.ts"]}));
  fs.writeFileSync(file("plan.json"),JSON.stringify({base:".",units:[{name:"tsconfig.json",programs:[0]}],
    programs:[{unit:"tsconfig.json",unitIndex:0,rank:0,ranks:1,group:0,aliasOf:null,files:["main.ts"]}]}));
  // Let the stock compiler receive its original buffer, then save an edit of
  // equal length before the exporter asks for the bytes that it will stamp.
  fs.writeFileSync(save,[
    'const fs=require("node:fs"),path=require("node:path"),read=fs.readFileSync;',
    'const target='+JSON.stringify(source)+'; let saved=false;',
    'fs.readFileSync=function(name,...args){',
    '  const data=read.call(this,name,...args);',
    '  if(!saved && typeof name==="string" && path.resolve(name)===target){',
    '    saved=true; fs.writeFileSync(target,'+JSON.stringify(after)+');',
    '  }',
    '  return data;',
    '};'
  ].join("\n"));
  for(const plan of [false,true]){
    const dir=file(plan?"unit":"single");
    fs.mkdirSync(dir);
    const out=path.join(dir,plan?"export-0.tsx1":"single.tsx1");
    const args=plan?["--plan",file("plan.json"),"--unit","0","--out-dir",dir]:["--out",out];
    fs.writeFileSync(source,before);
    assert.throws(()=>execFileSync(process.execPath,["--require",save,cli,"--tslib",lib,"--project",project,...args],
      {windowsHide:true,stdio:"pipe",timeout:10000,env:{...process.env,NOEMA_JOURNAL:"off",
        NOEMA_VALIDATE_REUSE:"0",NOEMA_INPUTS:plan?"off":"on"}}),
      err=>/input changed during batch/.test(String(err.stderr)));
    assert.equal(fs.readFileSync(source,"utf8"),after);
    assert(!fs.existsSync(out));
  }
}));
