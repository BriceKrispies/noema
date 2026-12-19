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

const {atomic,provider}=require("./demand.cjs");
const relation=(name,arity,rows)=>({name:"preview_"+name,arity,rows});

async function preview({modules,config,out,focus=[],checkout,demandMs}) {
  const start=performance.now();
  const demand=demandMs!==undefined;
  if (demand && (!/^[1-9]\d*$/.test(demandMs) || Number(demandMs)>600000))
    throw Error("expected --demand-ms 1..600000");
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
    // Checker lookups can change subsequent diagnostic results in the native
    // API. Reserve a second program in the SAME filesystem snapshot for all
    // diagnostics, so the choice and timing of queries cannot prime its checker.
    const spec={rootFiles:parsed.fileNames,compilerOptions:parsed.options,
      options:{projectReferences:parsed.projectReferences}};
    snap=tel.span("ts7.program",()=>api.createSnapshot({createPrograms:demand?[spec,spec]:[spec]}));
    const [{program,checker},reference]=snap.getProjects();
    const checked=demand?reference?.program:program;
    if (demand) {
      const same=(a,b)=>a.length===b.length && a.every((path,i)=>path===b[i]);
      if (!checked || checked===program || !same(checked.getRootFileNames(),program.getRootFileNames()) ||
          !same([...checked.getSourceFileNames()].sort(),[...program.getSourceFileNames()].sort()))
        throw Error("diagnostic and query programs disagree on compiler inputs");
    }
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
    const rootFacts=[metadata,relation("root",2,files.map((f,i)=>[f,i])),
      relation("included",1,program.getSourceFileNames().map(f=>[relative(f)]))];
    publish("roots.json","roots","loaded",rootFacts);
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
    function source(i) {
      const f=files[i], file=roots.get(f);
      const sf=program.getSourceFile(file);
      if (!sf) throw Error("missing compiler source: "+f);
      const hash=checkSource(file,sf.text);
      if (inputs.has(f) && inputs.get(f)!==hash) throw Error("source changed: "+f);
      inputs.set(f,hash);
      return sf;
    }
    function extract(i,wantSymbols=true,wantTypes=true) {
      const f=files[i], sf=source(i);
      const ids=[], nodes=[];
      function visit(n) {
        if (wantSymbols && ts.isIdentifier(n)) ids.push(n);
        if (wantTypes && (ts.isExpression(n)||ts.isIdentifier(n))) nodes.push(n);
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
      const symbolFacts=[relation("identifier",6,sites),relation("symbol",3,symbols),
        relation("declaration",4,declarations),relation("alias",2,aliases)];
      const typeFacts=relation("type",4,typed);
      tel.count("ts7.files",1);
      tel.count("ts7.types",typed.length);
      if (demand) return wantTypes?[typeFacts]:symbolFacts;
      publish(i+".json","file:"+f,"observed",[
        metadata,relation("source",2,[[f,inputs.get(f)]]),symbolFacts[0],typeFacts,...symbolFacts.slice(1)
      ]);
      if (i===0) {
        status("queryable",{first:f,ms:performance.now()-start});
        tel.count("ts7.first_ms",Math.round(performance.now()-start));
      }
    }
    let service,diagnosticFacts;
    const first=Math.min(files.length,Math.max(1,priority.length));
    if (demand) {
      const spec=(name,arity,key=0)=>({name:"preview_"+name,arity,key});
      service=provider({dir:out,snapshot,producer,keys:files,tel,groups:[
        {partitioned:false,relations:[spec("project",4),spec("root",2),spec("included",1)],produce:()=>rootFacts},
        {partitioned:false,relations:[spec("diagnostic",8)],produce:()=>diagnosticFacts},
        {partitioned:true,relations:[spec("source",2,1)],produce:(i,f)=>{
          source(i);
          return [relation("source",2,[[f,inputs.get(f)]])];
        }},
        {partitioned:true,relations:[spec("identifier",6,1),spec("symbol",3),spec("declaration",4),spec("alias",2)],
          produce:i=>extract(i,true,false)},
        {partitioned:true,relations:[spec("type",4,1)],produce:i=>extract(i,false,true)}
      ]});
      service.drain();
    } else {
      for(let i=0;i<first;i++) tel.span("ts7.extract",()=>extract(i));
    }
    const diagnostics=tel.span("ts7.diagnostics",()=>{
      const rows=[];
      if (service) {
        // Earlier diagnostic phases can themselves force a whole-program
        // check. Warm the isolated checker's cache before ANY of those calls.
        // Only the complete diagnostic passes below supply published results.
        const filesToCheck=checked.getSourceFileNames();
        if (filesToCheck.length>64) for(let i=0;i<filesToCheck.length;i+=64) {
          tel.span("ts7.check-group",()=>checked.getSemanticDiagnostics(filesToCheck.slice(i,i+64)));
          service.drain();
        }
      }
      for(const phase of ["ConfigFileParsing","Program","Global","Syntactic","Semantic"]) {
        service?.drain();
        for(const d of tel.span("ts7.diagnostics."+phase,()=>checked["get"+phase+"Diagnostics"]()))
          rows.push([phase,d.fileName?relative(d.fileName):"",String(d.pos),String(d.end),
            d.code,d.category,ts.flattenDiagnosticMessage(d,"\n"),JSON.stringify(d)]);
      }
      return rows;
    });
    diagnosticFacts=[relation("diagnostic",8,diagnostics)];
    publish("diagnostics.json","diagnostics","diagnosed",[metadata,...diagnosticFacts]);
    tel.count("ts7.diagnostics",diagnostics.length);
    if (service) {
      // Compare every root with the compiler text, even if no query asked
      // about it. Only requested scopes require a semantic tree walk.
      tel.span("ts7.validate-sources",()=>{
        for(let i=0;i<files.length;i++) {
          if (i%8===0) service.drain();
          if (!inputs.has(files[i])) source(i);
        }
      });
      service.drain();
      const details={roots:inputs.size,diagnostics:diagnostics.length,ms:performance.now()-start};
      service.status("checked-inputs",details);
      await service.serveUntil(start+Number(demandMs),path.join(out,"stop"));
    } else {
      for(let i=first;i<files.length;i++) tel.span("ts7.extract",()=>extract(i));
    }
    tel.span("ts7.recheck",()=>{
      transport?.validate();
      if (!fs.readFileSync(project).equals(configBytes)) throw Error("configuration changed");
      for(const [f,hash] of inputs) if(digest(fs.readFileSync(roots.get(f)))!==hash)
        throw Error("source changed: "+f);
    });
    const details={roots:inputs.size,diagnostics:diagnostics.length,ms:performance.now()-start};
    if (service) {
      publish("sources.json","sources","validated",[relation("source",2,files.map(f=>[f,inputs.get(f)]))]);
      service.status("closed",details);
    }
    else status("observations-complete",details);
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
  const {values}=parseArgs({args,options:{"demand-ms":{type:"string"},checkout:{type:"string"},modules:{type:"string"},config:{type:"string"},
    out:{type:"string"},focus:{type:"string",multiple:true}}});
  tel.spanAsync("ts7.preview",()=>preview({...values,demandMs:values["demand-ms"]})).catch(e=>{console.error(e);process.exitCode=1;});
}
