"use strict";
// The generic query boundary runs even when the separate native compiler isn't installed.
const assert=require("node:assert/strict");
const fs=require("node:fs");
const path=require("node:path");
const os=require("node:os");
const execFile=require("node:util").promisify(require("node:child_process").execFile);
const tmp=fs.mkdtempSync(path.join(os.tmpdir(),"noema-preview-"));
const bin=path.resolve(process.env.NOEMA_BIN_DIR || ".lake/build/bin");
async function run(tool,args,failed=false) {
  const exe=path.join(bin,tool+(process.platform==="win32"?".exe":""));
  let result;
  try {
    result=await execFile(exe,args,{encoding:"utf8",windowsHide:true,timeout:30000,
      env:{...process.env,NOEMA_JOURNAL:"off"}});
  } catch(e) {
    if (failed && (e.code===1||e.code===2)) return e.stderr;
    throw e;
  }
  assert(!failed,"unexpected success: "+JSON.stringify(args));
  return result.stdout;
}
// Wait for both readers even on failure, before deleting either fixture.
async function both(a,b) {
  const results=await Promise.allSettled([a,b]);
  for (const result of results) if (result.status==="rejected") throw result.reason;
  return results.map(result=>result.value);
}
const query=(files,program,fail=false,extra=[])=>run("noema-query",
  [...files.flatMap(file=>["--preview",file]),...extra,"datalog","-e",program],fail);
const write=(f,obj)=>fs.writeFileSync(f,JSON.stringify(obj));
async function isolation() {
  const a=path.join(tmp,"a.json"),b=path.join(tmp,"b.json");
  const row={name:"preview_value",arity:2,rows:[["answer",42]]};
  const sample={schema:"noema.preview.v1",snapshot:"s",producer:"test",scope:"a",state:"observed",relations:[row]};
  const q="? preview_value(K,V).";
  write(a,sample);
  assert.match(await query([a],q),/answer\t42/);
  assert.match(await query([a,a],q,true),/duplicate scope/);
  assert.match(await query([a],q,true,["--db",path.join(tmp,"absent.db")]),/only reads/);
  for(const [patch,why] of [
    [{snapshot:"other"},/mixed preview/],[{producer:"other"},/mixed preview/],
    [{schema:"unknown"},/unknown preview schema/],
    [{relations:[{...row,name:"fact"}]},/invalid preview relation/],
    [{relations:[{...row,name:"preview_batch"}]},/invalid preview relation/],
    [{relations:[{...row,arity:3}]},/inconsistent preview arity/],
    [{relations:[{...row,rows:[[1]]}]},/invalid preview row/]
  ]) {
    write(b,{...sample,scope:"b",...patch});
    assert.match(await query([a,b],q,true),why);
  }
}
async function integration() {
  if (process.env.NOEMA_TS7) {
    const modules=path.resolve(process.env.NOEMA_TS7);
    const root=path.join(tmp,"src"),db=path.join(tmp,"project.db");
    const facts=path.join(tmp,"facts"),bad=path.join(tmp,"bad");
    fs.mkdirSync(root);
    write(path.join(root,"tsconfig.json"),{compilerOptions:{target:"es2022",module:"esnext",
      strict:true,types:[],skipLibCheck:true},files:["a.ts","b.ts"]});
    const source="import {x} from './a'; /*🌠*/ export const y = x + 1;\r\n";
    fs.writeFileSync(path.join(root,"a.ts"),"export const x = 3;\n");
    const file=path.join(root,"b.ts");
    fs.writeFileSync(file,source);
    const project=(cmd,args,fail=false)=>run("noema-ts",["project",cmd,"--db",db,"--repo","test",...args],fail);
    const ingest=(out,fail=false,tools=modules)=>project("ingest",
      ["--root",root,"--ts7",tools,"--preview",out,"--focus","b.ts"],fail);
    const status=dir=>JSON.parse(fs.readFileSync(path.join(dir,"status.json"),"utf8"));
    const show=()=>project("show",["--file","b.ts"]);
    await ingest(facts);
    assert.equal(status(facts).state,"observations-complete");
    assert.equal(status(facts).diagnostics,0);
    assert.equal(await show(),source);
    const first=path.join(facts,"0.json");
    const result=await query([first],
      'ans(P,T) :- preview_identifier("b.ts",P,E,"y","VariableDeclaration",I), preview_type("b.ts",P,E,T). ? ans(P,T).');
    assert(result.includes(source.indexOf("y =")+"\tnumber"),result);
    const alias=await query([first,path.join(facts,"1.json")],
      'target(F) :- preview_identifier("b.ts",P,E,"x","ImportSpecifier",I), preview_alias(I,J), preview_declaration(J,F,N,K). ? target(F).');
    assert.match(alias,/a\.ts/);
    fs.appendFileSync(file,"const bad:number='no';\n");
    // Compare the native named-pipe client with the sandbox's anonymous-pipe
    // transport, including the intentionally failed program and its diagnostic.
    const out=path.join(tmp,"sandbox");
    async function sandbox() {
      if (process.platform!=="win32") return;
      fs.mkdirSync(out);
      const dir=path.join(out,"facts");
      const launcher=run("noema-sandbox-demo",[process.execPath,
        "--grant-r",root,"--grant-r",path.resolve("plugins/typescript"),
        "--grant-r",path.resolve("runtime/demand"),"--grant-r",path.resolve("runtime/telemetry"),"--grant-r",path.join(modules,"typescript"),
        "--grant-r",path.join(modules,"@typescript/typescript-win32-x64"),"--grant-w",out,
        "--procs","2","--child-pipes","--mem","1500000000","--cpu","20000","--wall","20000","--temp","--",
        "--preserve-symlinks","--preserve-symlinks-main",path.resolve("plugins/typescript/export/preview.cjs"),
        "--modules",modules,"--checkout",root,"--config",path.join(root,"tsconfig.json"),
        "--out",dir,"--focus","b.ts","--demand-ms","15000"]);
      async function request() {
        const end=Date.now()+15000;
        while(!fs.existsSync(path.join(dir,"catalog.json"))) {
          if(Date.now()>=end) throw Error("compiler did not publish the demand catalog");
          await new Promise(resolve=>setTimeout(resolve,20));
        }
        try {
          assert.deepEqual(fs.readdirSync(path.join(dir,"blocks")),[]);
          const ask=q=>run("noema-query",["--demand",dir,"--scope","b.ts","datalog","-e",q]);
          const demandResult=await ask('ans(P,T) :- preview_identifier("b.ts",P,E,"y","VariableDeclaration",I), preview_type("b.ts",P,E,T). ? ans(P,T).');
          assert.equal(demandResult,result);
          assert.deepEqual(fs.readdirSync(path.join(dir,"blocks")).sort(),["3-0.json","4-0.json"]);
          assert.equal(await ask('target(F) :- preview_identifier("b.ts",P,E,"x","ImportSpecifier",I), preview_alias(I,J), preview_declaration(J,F,N,K). ? target(F).'),alias);
        } finally { fs.writeFileSync(path.join(dir,"stop"),""); }
      }
      return (await both(launcher,request()))[0];
    }
    const [error,launcher]=await both(ingest(bad,true),sandbox());
    assert.match(error,/project diagnostics/);
    assert.match(await query([path.join(bad,"diagnostics.json")],"? preview_diagnostic(P,F,S,E,C,K,M,J)."),/2322/);
    assert.equal(await show(),source);
    if (process.platform==="win32") {
      assert.match(launcher,/EXIT 0 timedOut=false mem=false cpu=false/);
      for(const name of ["roots.json","diagnostics.json"]) {
        const read=dir=>JSON.parse(fs.readFileSync(path.join(dir,name),"utf8")).relations;
        assert.deepEqual(read(path.join(out,"facts")),read(bad));
      }
      assert.equal(status(path.join(out,"facts")).state,"closed");
      assert.equal(status(path.join(out,"facts")).roots,2);
    }
    const wrong=path.join(tmp,"wrong");
    fs.mkdirSync(path.join(wrong,"typescript"),{recursive:true});
    assert.match(await ingest(path.join(tmp,"refused"),true,wrong),/compiler pin differs/);
    assert.equal(await show(),source);
    console.log("TS7 preview, symbol targets, UTF-16, diagnostics, pin refusal and unchanged checked store passed");
  } else console.log("Set NOEMA_TS7 to run the pinned native compiler integration.");
}
both(isolation().then(()=>require("./check-demand.cjs")(tmp,run)),integration()).catch(error=>{
  console.error(error);
  process.exitCode=1;
}).finally(()=>{
  fs.rmSync(tmp,{recursive:true,force:true});
});
