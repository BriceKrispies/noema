"use strict";
// Read-only compiler observations. No writer, edit authorization or store commit
// consumes these batches. Version differences and negative answers stay visible.
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");
const {pathToFileURL} = require("node:url");
const {parseArgs} = require("node:util");
const tel = require("./telemetry.cjs");
const pin = require("../pins.json").preview;
const digest = data => crypto.createHash("sha256").update(data).digest("hex");
const slash = s => s.split(path.sep).join("/");

function fingerprint(root) {
  const h = crypto.createHash("sha256");
  function walk(dir) {
    for (const entry of fs.readdirSync(dir,{withFileTypes:true}).sort((a,b)=>a.name<b.name?-1:a.name>b.name?1:0)) {
      const file=path.join(dir,entry.name);
      if (entry.isSymbolicLink()) throw Error("linked compiler input: "+file);
      if (entry.isDirectory()) walk(file);
      else if (/\.(?:[cm]?js|json|d\.ts|exe)$/.test(entry.name)) {
        h.update(path.relative(root,file).split(path.sep).join("/")+"\0");
        h.update(crypto.createHash("sha256").update(fs.readFileSync(file)).digest());
      }
    }
  }
  walk(root);
  return h.digest("hex");
}

async function compiler(modules) {
  const dir = path.resolve(modules,"typescript");
  const platform = process.platform+"-"+process.arch;
  const native = path.resolve(modules,"@typescript/typescript-"+platform);
  if (!pin.native[platform] || fingerprint(dir)!==pin.client || fingerprint(native)!==pin.native[platform])
    throw Error("TypeScript 7 compiler pin differs ("+platform+")");
  const load = file => import(pathToFileURL(path.join(dir,file)).href);
  const {API,flattenDiagnosticMessage} = await load("dist/api/sync/api.js");
  const {isIdentifier,isExpression} = await load("dist/ast/is.js");
  const {SyntaxKind} = await load("enums/syntaxKind.js");
  const {SymbolFlags} = await load("enums/symbolFlags.js");
  const {TypeFormatFlags}=await load("enums/typeFormatFlags.js");
  const framing=await load("dist/api/node/msgpack.js");
  return {API,TypeFormatFlags,framing,flattenDiagnosticMessage,isIdentifier,isExpression,SyntaxKind,SymbolFlags,
    exe:path.join(native,"lib",process.platform==="win32"?"tsc.exe":"tsc")};
}

function atomic(dir,name,value) {
  const dest=path.join(dir,name);
  const tmp=dest+".tmp";
  fs.writeFileSync(tmp,JSON.stringify(value)+"\n",{flag:"wx"});
  fs.renameSync(tmp,dest);
}
const relation=(name,arity,rows)=>({name:"preview_"+name,arity,rows});

async function preview({modules,config,out,focus=[],checkout}) {
  const start=performance.now();
  const project=path.resolve(config), root=path.dirname(project);
  const relative=file=>slash(path.relative(root,file));
  const snapshot=crypto.randomUUID();
  const producer="typescript@"+pin.version;
  fs.mkdirSync(out);
  const status=(state,extra={})=>atomic(out,"status.json",{snapshot,producer,state,...extra});
  const publish=(file,scope,state,relations)=>atomic(out,file,{
    schema:"noema.preview.v1",snapshot,producer,scope,state,relations
  });
  let api,snap;
  try {
    status("opening");
    const ts=await tel.spanAsync("ts7.compiler",()=>compiler(modules));
    const transport=checkout && require("./pipe-transport.cjs")(ts.exe,slash(root),checkout,ts.framing);
    api=new ts.API(transport ? {transport} : {tsserverPath:ts.exe,cwd:slash(root)});
    const configBytes=fs.readFileSync(project);
    const parsed=tel.span("ts7.config",()=>api.parseConfigFile(slash(project)));
    if (parsed.errors?.length) throw Error(parsed.errors.map(d=>ts.flattenDiagnosticMessage(d,"\n")).join("\n"));
    snap=tel.span("ts7.program",()=>api.createSnapshot({createPrograms:[{
      rootFiles:parsed.fileNames,compilerOptions:parsed.options,
      options:{projectReferences:parsed.projectReferences}
    }]}));
    const [{program,checker}]=snap.getProjects();
    const roots=new Map(program.getRootFileNames().map(f=>[relative(f),f]));
    const priority=[...new Set(focus.map(f=>relative(path.resolve(root,f))))];
    for (const f of priority) if(!roots.has(f)) throw Error("focus file outside compiler roots: "+f);
    const files=[...new Set([...priority,...roots.keys()])];
    if (!fs.readFileSync(project).equals(configBytes)) throw Error("configuration changed");
    function checkSource(file,text) {
      const bytes=fs.readFileSync(file);
      const decoded=bytes.toString("utf8");
      if (!Buffer.from(decoded).equals(bytes) || (text!==decoded && text!==decoded.replace(/^\uFEFF/,"")))
        throw Error("compiler source differs or encoding unsupported: "+file);
      return digest(bytes);
    }
    const inputs=new Map();
    const configHash=digest(configBytes);
    const metadata=relation("project",4,[[slash(project),configHash,files.length,program.getSourceFileNames().length]]);
    publish("roots.json","roots","loaded",[metadata,relation("root",2,files.map((f,i)=>[f,i])),
      relation("included",1,program.getSourceFileNames().map(f=>[relative(f)]))]);
    tel.count("ts7.roots",files.length);
    const printed=new Map();
    function renderAll(types) {
      const pending=[...new Set(types.filter(ty=>!printed.has(ty)))];
      for(let j=0;j<pending.length;j+=512) {
        const batch=pending.slice(j,j+512);
        const results=api.batch(...batch.map(ty=>checker.typeToString.gen(ty,undefined,ts.TypeFormatFlags.NoTruncation)));
        if(results.length!==batch.length) throw Error("incomplete compiler type display");
        batch.forEach((ty,i)=>printed.set(ty,results[i]));
      }
    }
    function extract(i) {
      const f=files[i], file=roots.get(f);
      const sf=program.getSourceFile(file);
      if (!sf) throw Error("missing compiler source: "+f);
      const ids=[], nodes=[];
      function visit(n) {
        if (ts.isIdentifier(n)) ids.push(n);
        if (ts.isExpression(n)||ts.isIdentifier(n)) nodes.push(n);
        n.forEachChild(visit);
      }
      visit(sf);
      const syms=ids.length ? checker.getSymbolAtLocation(ids) : [];
      const types=nodes.length ? checker.getTypeAtLocation(nodes) : [];
      if (types.length!==nodes.length || syms.length!==ids.length) throw Error("incomplete compiler response");
      renderAll(types);
      const sites=[],typed=[],symbols=[],declarations=[],aliases=[];
      const seen=new Set();
      function addSymbol(s) {
        const key=String(s.id);
        if (seen.has(key)) return;
        seen.add(key);
        symbols.push([key,s.name,s.flags]);
        for(const d of s.declarations) declarations.push([key,relative(d.path),d.index,ts.SyntaxKind[d.kind]]);
        if (s.flags & ts.SymbolFlags.Alias) {
          const target=checker.getAliasedSymbol(s);
          if (target && target.declarations.length) {
            aliases.push([key,String(target.id)]);
            addSymbol(target);
          }
        }
      }
      for(let j=0;j<nodes.length;j++) {
        const n=nodes[j];
        typed.push([f,n.getStart(sf),n.end,printed.get(types[j])]);
      }
      for(let j=0;j<ids.length;j++) {
        const n=ids[j], s=syms[j];
        const key=s ? String(s.id) : "";
        sites.push([f,n.getStart(sf),n.end,n.getText(sf),ts.SyntaxKind[n.parent.kind],key]);
        if(s) addSymbol(s);
      }
      const hash=checkSource(file,sf.text);
      inputs.set(f,hash);
      publish(i+".json","file:"+f,"observed",[
        metadata,relation("source",2,[[f,hash]]),relation("identifier",6,sites),
        relation("type",4,typed),relation("symbol",3,symbols),relation("declaration",4,declarations),relation("alias",2,aliases)
      ]);
      tel.count("ts7.files",1);
      tel.count("ts7.types",typed.length);
      if (i===0) {
        status("queryable",{first:f,ms:performance.now()-start});
        tel.count("ts7.first_ms",Math.round(performance.now()-start));
      }
    }
    // Answer the requested files before requesting whole-program diagnostics.
    const first=Math.min(files.length,Math.max(1,priority.length));
    for(let i=0;i<first;i++) tel.span("ts7.extract",()=>extract(i));
    const diagnostics=tel.span("ts7.diagnostics",()=>{
      const rows=[];
      for(const phase of ["ConfigFileParsing","Program","Global","Syntactic","Semantic"]) {
        for(const d of program["get"+phase+"Diagnostics"]())
          rows.push([phase,d.fileName?relative(d.fileName):"",String(d.pos),String(d.end),
            d.code,d.category,ts.flattenDiagnosticMessage(d,"\n"),JSON.stringify(d)]);
      }
      return rows;
    });
    publish("diagnostics.json","diagnostics","diagnosed",[metadata,relation("diagnostic",8,diagnostics)]);
    tel.count("ts7.diagnostics",diagnostics.length);
    for(let i=first;i<files.length;i++) tel.span("ts7.extract",()=>extract(i));
    tel.span("ts7.recheck",()=>{
      transport?.validate();
      if (!fs.readFileSync(project).equals(configBytes)) throw Error("configuration changed");
      for(const [f,hash] of inputs) if(digest(fs.readFileSync(roots.get(f)))!==hash)
        throw Error("source changed: "+f);
    });
    status("observations-complete",{roots:files.length,diagnostics:diagnostics.length,ms:performance.now()-start});
    return {inputs,configHash};
  } catch(err) {
    status("failed",{message:String(err.message)});
    throw err;
  } finally {
    try {snap?.dispose();} finally {api?.close();}
  }
}
module.exports={preview};
if(require.main===module) {
  const args=process.argv.slice(2).filter(a=>!a.startsWith("--telemetry=")&&!a.startsWith("--telemetry-run="));
  const {values}=parseArgs({args,options:{checkout:{type:"string"},modules:{type:"string"},config:{type:"string"},
    out:{type:"string"},focus:{type:"string",multiple:true}}});
  tel.spanAsync("ts7.preview",()=>preview(values)).catch(e=>{console.error(e);process.exitCode=1;});
}
