"use strict";
const fs = require("node:fs");
const path = require("node:path");
const {createHash} = require("node:crypto");
const {isDeepStrictEqual:equal} = require("node:util");
const {span,spanAsync,count} = require("../export/telemetry.cjs");
const {project,logical} = require("./compiler.cjs");
const {exportProgram} = require("../export/tsexport.cjs");
const {inspect} = require("./native-paths.cjs");
const reads = require("./native-reads.cjs");
const expressions = require("./native-expressions.cjs");

const read = file => fs.readFileSync(file,"utf8").replace(/^\uFEFF/,"");
const json = file => JSON.parse(read(file));
const hash = x => createHash("sha256").update(typeof x==="string" ? x : JSON.stringify(x)).digest("hex");
function requireSame(a,b,reason) {
  if (!equal(a,b)) throw Error("native.mismatch " + reason);
}
function inventory(manifest, file) {
  return {...manifest,files:manifest.files.map(f=>f.path===file ?
    {path:f.path,checked:f.checked,suppressed:f.suppressed} : f)};
}

async function run({cmd,o,exe,db,stored,tools,texts,result:before,staged,envelope,native,startCheckedEdit}) {
  const {ts} = tools;
  if (o.out) throw Error("native edit checkout is separate; use project write --base REV");
  const census = cmd==="native-census" || cmd==="native-export";
  const reading = cmd==="native-read" || cmd==="native-probe" || census;
  if (!reading && !o.plan) throw Error("native edit requires --plan");
  const plan = reading ? null : json(o.plan);
  const selector = reading ? o : plan.target;
  const file = census ? "" : selector.file;
  if (reading && o.key && o.symbol) throw Error("supply one native selector");
  const key = census ? "" : selector.key || file + ":" + selector.symbol;
  const symbol = key.startsWith(file+":") ? key.slice(file.length+1) : key;
  if (!census && (!file || !(selector.key || selector.symbol) || !symbol || typeof file!=="string"))
    throw Error("native definition requires a file and symbol");
  const verify = (database,payload) => native(exe,["project-verify","--db",database,"-"],JSON.stringify(payload)+"\n");
  const base = envelope(o.repo,stored.base,before,texts,stored.snapshot);
  span("ts.native.verify-base",()=>verify(db,base));
  function prepare(model,files) {
    const {text,manifest} = exportProgram(tools,model);
    const input = {key,export:text,sources:Object.fromEntries(files)};
    return {manifest,invoke(extra={}) {
      const response = native(exe,["project-native-view"],JSON.stringify({...input,...extra})+"\n");
      return JSON.parse(response);
    }};
  }
  const original = span("ts.native.translate-base",()=>prepare(before,texts));
  if (cmd==="native-export")
    return span("ts.native.export",()=>original.invoke({exportProgram:true}));
  const checked = new Set(original.manifest.files.filter(f=>f.checked && !f.suppressed).map(f=>f.path));
  const identity={compiler:hash(original.manifest),rules:createHash("sha256").update(fs.readFileSync(exe)).digest("hex")};
  function locations(source) {
    const sites = expressions.candidates(ts,before,source);
    const name = source.key.slice(source.file.length+1);
    let parameters;
    try { parameters=inspect(ts,before,source.file,name,source.paths); }
    catch (e) {
      if (!e.message.startsWith("writer.typescript.lower.unsupported")) throw e;
    }
    const editable = checked.has(source.file);
    return {sites,parameters,editable};
  }
  if (census) {
    const {definitions,constructs,objects,equations} = original.invoke({census:true});
    const rows = span("ts.native.census",()=>definitions.map(source=>{
      const {sites,parameters,editable}=locations(source);
      const {key,file,kind,start,end}=source;
      const counts={};
      for (const s of sites) counts[s.kind]=(counts[s.kind]||0)+1;
      return {key,file,kind,start,end,content:source.content,counts,parameters:parameters?.sites.length||0,
        checked:editable,candidate:editable && (sites.length>0 || !!parameters?.sites.length)};
    }));
    count("ts.native.definitions",rows.length);
    count("ts.native.candidates",rows.filter(r=>r.candidate).length);
    return {identity,summary:{objects,constructs,definitions:rows.length,equations,canonical:rows.length-equations,
      parameterTrees:rows.filter(r=>r.parameters).length,
      candidates:rows.filter(r=>r.candidate).length,unchecked:rows.filter(r=>!r.checked).length},rows};
  }
  const revision = {repo:o.repo,store:fs.realpathSync(db),base:stored.base,snapshot:stored.snapshot,file,symbol,
    key,...identity};
  if (!reading) {
    if (typeof plan.definition !== "string" || !plan.definition.trim() ||
        (plan.witness!==undefined && typeof plan.witness!=="boolean") ||
        (plan.related!==undefined && (!Array.isArray(plan.related) || plan.related.some(r=>
          !r || typeof r.key!=="string" || typeof r.definition!=="string" || Object.keys(r).length!==2))) ||
        Object.keys(plan).some(k=>!["target","definition","changes","witness","related"].includes(k)))
      throw Error("expected target, definition and changes");
    requireSame({...plan.target,content:undefined},{...revision,content:undefined},"stale revision or toolchain");
  }
  const intent = reading ? {} : {replacement:plan.definition,related:plan.related};
  const requested = span("ts.native.intent",()=>original.invoke(intent));
  const target = {...revision,content:requested.base};
  if (!reading) requireSame(plan.target,target,"wrong base definition");
  requireSame(requested.source.file,file,"wrong construct owner");
  const {sites,parameters,editable}=span("ts.native.origins",()=>locations(requested.source));
  const runNative = (side,raw) => original.invoke({...(side==="after" ? intent : {}),cases:raw})
    .map(row=>JSON.stringify(row)).join("\n")+"\n";
  if (cmd==="native-probe") {
    if (!editable) throw Error("native.unchecked " + file);
    if (!o.symbol || o.regression || o.plan || o.receipt)
      throw Error("native-probe requires a named export and optional direct cases");
    const batch = o.cases ? {cases:read(o.cases)} : span("ts.native.generate",()=>
      require("./native-probes.cjs").generate(ts,before,file,symbol));
    if (!batch.cases) throw Error("native.probe: " + (batch.reason || "no inputs"));
    return {target,...span("ts.native.observe",()=>require("./native-agreement.cjs").probe({
      ts,before,file,symbol,cases:batch.cases,runNative,work:staged,exe,boundary:requested.boundary}))};
  }
  const sf = before.program.getSourceFile(logical(file));
  const spanOfSource = [requested.source.start,requested.source.end].flatMap(offset=>{
    const {line,character}=sf.getLineAndCharacterOfPosition(offset);
    return [line+1,character+1];
  });
  const decl = before.query.symbols.find(s=>s.file===file && s.kind===requested.source.kind && equal(s.span,spanOfSource));
  const provenance={...(parameters || {sites:[],reads:[]}),
    callers:before.query.facts.filter(f=>f.rel==="calls" && decl && f.dst===decl.id),
    unknownCalls:before.query.facts.filter(f=>f.rel==="calls" && f.reason).length};
  if (reading) return {target,definition:requested.text,...provenance,checked:editable,
    expressions:sites.map(({make,native,...site})=>({...site,candidatePaths:native}))};
  if (!editable) throw Error("native.unchecked " + file);
  const apply = cmd==="native-apply";
  const confirm = preview => {
    if (apply) {
      if (!o.receipt) throw Error("native-apply requires --receipt PREVIEW");
      requireSame(json(o.receipt),preview,"preview receipt, evidence or candidate changed");
    }
    return preview;
  };
  if (requested.equal) {
    if (Object.keys(plan.changes||{}).length) throw Error("unchanged definition declares behavior changes");
    const preview=confirm({target,changed:false,rev:stored.base});
    if (apply) span("ts.native.verify-noop",()=>verify(db,base));
    return preview;
  }
  if (!o.cases || !plan.changes || Array.isArray(plan.changes) || typeof plan.changes!=="object")
    throw Error("native edit requires --cases and declared outcome changes");
  const cases = read(o.cases), regression = o.regression ? json(o.regression) : undefined;
  const parameter = parameters && requested.paths && requested.delta?.length &&
    requested.delta.every(d=>d.kind==="var");
  const alternatives = span("ts.native.search",()=>parameter ?
    [inspect(ts,before,file,symbol,requested.paths).sites.filter(p=>p.from!==p.to)
      .sort((a,b)=>a.start-b.start).map(p=>({...p,token:[String(ts.SyntaxKind.Identifier),"word",p.value,""]}))] :
    expressions.plans(sites,requested.delta));
  count("ts.native.alternatives",alternatives.length);
  let match;
  for (const edits of alternatives) {
    const {expected,candidate} = span("ts.native.inverse",()=>expressions.write(before.files,texts,file,edits));
    let after;
    try { after=span("ts.native.compile",()=>project(tools,candidate)); }
    catch (e) {
      if (e.message.startsWith("project diagnostics:")) continue;
      throw e;
    }
    if (!equal(expected,after.files)) continue;
    const generated = span("ts.native.retranslate",()=>prepare(after,candidate));
    if (!equal(inventory(original.manifest,file),inventory(generated.manifest,file))) continue;
    const actual = span("ts.native.probe",()=>generated.invoke({probe:true}));
    if (actual.refused) continue;
    if (actual.program!==requested.program || !equal(actual.inventory,requested.inventory) ||
        actual.boundary!==requested.boundary) continue;
    if (match) throw Error("writer.typescript.lower.ambiguous " + key);
    match={edits,candidate,after,generated,actual};
  }
  if (!match) throw Error("writer.typescript.lower.unsupported " + key + ": no exact inverse" +
    (requested.delta?.some(d=>d.kind==="var") ? " for changed condition or unsupported binding" : ""));
  const {edits,candidate,after,generated,actual} = match;
  const site = edits[0];
  count("ts.native.terminals",edits.length);
  count("ts.native.objects",actual.objects);
  count("ts.native.unknown-calls",provenance.unknownCalls);
  if (parameter) {
    const again = inspect(ts,after,file,symbol,actual.paths);
    let shift=0;
    for (const p of edits) {
      const resolved = again.sites.find(s=>s.path===p.path);
      if (!resolved || resolved.from!==p.to || resolved.start!==p.start+shift || resolved.terminal!==p.terminal)
        throw Error("native.capture at " + file + ":" + p.start);
      shift+=p.value.length-p.old.length;
    }
  }
  span("ts.native.bindings",()=>reads.verify(ts,before,after,edits,parameter,file));
  if (edits.some(e=>e.reference)) {
    const reversed=expressions.candidates(ts,after,actual.source);
    for (const e of edits.filter(e=>e.reference)) {
      const back=reversed.find(s=>s.reference===e.reference && s.kind===e.kind);
      if (!back || back.type!==e.type || back.from!==e.to ||
          !back.choices.some(c=>c.value===e.fromName && c.to===e.from))
        throw Error("native.binding: no inverse at " + file + ":" + e.start);
    }
  }
  span("ts.native.declarations",()=>requireSame(expressions.surface(ts,before),
    expressions.surface(ts,after),"public TypeScript signatures"));
  const next = envelope(o.repo,stored.base,after,candidate,stored.snapshot);
  // Replay through the ordinary checked writer in a fresh store. Both the
  // source representation and the regenerated query objects are checked.
  span("ts.native.restore",()=>{
    const scratch = path.join(staged,"restore.db");
    const load = () => JSON.parse(native(exe,["project-read","--db",scratch,"--repo",o.repo]));
    const empty = load();
    native(exe,["project-commit","--db",scratch,"-"],
      JSON.stringify({...next,base:empty.base,snapshot:empty.snapshot})+"\n");
    const restored = load();
    const printed = new Map(restored.files.map(f=>[f.path,f.rendered]));
    requireSame(printed,candidate,"restored writer bytes");
    const fresh = project(tools,printed);
    requireSame(fresh.products,after.products,"compiler outputs");
    const check = envelope(o.repo,restored.base,fresh,printed,restored.snapshot);
    requireSame(check,{...next,base:restored.base,snapshot:restored.snapshot},"restored objects");
    verify(scratch,check);
  });
  const evidence = span("ts.native.agreement",()=>require("./native-agreement.cjs").verifyAgreement({
    ts,before,after,file,symbol,cases,changes:plan.changes,runNative,work:staged,exe,
    boundary:requested.boundary,regression,witness:plan.witness===true,related:plan.related?.map(r=>r.key)}));
  count("ts.native.cases",evidence.cases);
  const sourceLines = files => files.get(file).split(/\r\n|[\n\r\u2028\u2029]/);
  const a=sourceLines(texts),b=sourceLines(candidate);
  const diffs = [...new Set(edits.map(s=>s.line))].map(line=>({file,line,before:a[line-1],after:b[line-1]}));
  const preview = confirm(JSON.parse(JSON.stringify({target,changed:true,site,edits,delta:requested.delta,diff:diffs[0],diffs,
    callers:provenance.callers,unknownCalls:provenance.unknownCalls,definition:requested.text,related:plan.related,
    objects:actual.objects,outputs:after.products.size,files:after.files.length,
    intent:requested.intent,resultCompiler:hash(generated.manifest),
    evidence,receipt:hash([target,requested.intent,hash(actual.program),generated.manifest,hash(next),
      [...after.products],cases,regression,plan.changes,evidence])})));
  if (!apply) return preview;
  const publication = await spanAsync("ts.native.publish",async()=>{
    const finish = startCheckedEdit(exe,db,base,true);
    const [receipt,readback] = (await finish(next)).trimEnd().split("\n");
    const committed = JSON.parse(receipt);
    if (!equal(new Map(JSON.parse(readback).map(f=>[f.path,f.rendered])),candidate))
      throw Error("edit committed at revision " + committed.rev + "; persisted writer mismatch");
    return committed;
  });
  return {...preview,...publication};
}
module.exports = {run};
