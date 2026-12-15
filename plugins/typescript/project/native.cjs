"use strict";
const fs = require("node:fs");
const path = require("node:path");
const {createHash} = require("node:crypto");
const {isDeepStrictEqual:equal} = require("node:util");
const {span,spanAsync} = require("../export/telemetry.cjs");
const {project} = require("./compiler.cjs");
const {exportProgram} = require("../export/tsexport.cjs");
const {inspect,bindings,lower} = require("./native-paths.cjs");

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
  const reading = cmd==="native-read";
  if (!reading && !o.plan) throw Error("native edit requires --plan");
  const plan = reading ? null : json(o.plan);
  const {file,symbol} = reading ? o : plan.target;
  if (!file || !symbol || typeof file!=="string" || typeof symbol!=="string")
    throw Error("native definition requires a file and symbol");
  const key = file + ":" + symbol;
  const verify = (database,payload) => native(exe,["project-verify","--db",database,"-"],JSON.stringify(payload)+"\n");
  const base = envelope(o.repo,stored.base,before,texts,stored.snapshot);
  span("ts.native.verify-base",()=>verify(db,base));
  function prepare(model,files) {
    const {text,manifest} = exportProgram(tools,model);
    const source = manifest.files.find(f=>f.path===file);
    if (!source?.checked || source.suppressed) throw Error("native.unchecked " + file);
    const input = {key,export:text,sources:Object.fromEntries(files)};
    return {manifest,invoke(extra={}) {
      const response = native(exe,["project-native-view"],JSON.stringify({...input,...extra})+"\n");
      return JSON.parse(response);
    }};
  }
  const original = span("ts.native.translate-base",()=>prepare(before,texts));
  const revision = {repo:o.repo,store:fs.realpathSync(db),base:stored.base,snapshot:stored.snapshot,file,symbol,
    compiler:hash(original.manifest),rules:createHash("sha256").update(fs.readFileSync(exe)).digest("hex")};
  if (!reading) {
    if (typeof plan.definition !== "string" || !plan.definition.trim() ||
        Object.keys(plan).some(k=>!["target","definition","changes"].includes(k)))
      throw Error("expected target, definition and changes");
    requireSame({...plan.target,content:undefined},{...revision,content:undefined},"stale revision or toolchain");
  }
  const intent = reading ? {} : {replacement:plan.definition};
  const requested = span("ts.native.intent",()=>original.invoke(intent));
  const target = {...revision,content:requested.base};
  if (!reading) requireSame(plan.target,target,"wrong base definition");
  const provenance = span("ts.native.origins",()=>inspect(ts,before,file,symbol,requested.paths));
  if (reading) return {target,definition:requested.text,...provenance};
  const changed = provenance.sites.filter(p=>p.from!==p.to);
  if (changed.length !== (requested.equal ? 0 : 1))
    throw Error("writer.typescript.lower.unsupported: expected exactly one result read");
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
  const site = changed[0];
  const {expected,candidate} = span("ts.native.inverse",()=>lower(ts,before.files,texts,file,site));
  const after = span("ts.native.compile",()=>project(tools,candidate));
  requireSame(expected,after.files,"writer.reingest.mismatch concrete nodes or trivia");
  const generated = span("ts.native.retranslate",()=>prepare(after,candidate));
  requireSame(inventory(original.manifest,file),inventory(generated.manifest,file),"compiler environment");
  const actual = generated.invoke();
  requireSame(actual.inventory,requested.inventory,"translation inventory");
  requireSame(actual.boundary,requested.boundary,"host boundary");
  requireSame(actual.program,requested.program,"retranslated program differs from native intent");
  const again = inspect(ts,after,file,symbol,actual.paths);
  const resolved = again.sites.find(s=>s.path===site.path);
  if (!resolved || resolved.from!==site.to || resolved.start!==site.start)
    throw Error("native.capture at " + file + ":" + site.start);
  const oldLinks = bindings(ts,before), newLinks = bindings(ts,after);
  if (oldLinks.length!==newLinks.length ||
      oldLinks.filter((r,i)=>!equal(r,newLinks[i])).length!==1)
    throw Error("native.binding: unrelated reference changes");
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
  const runNative = (side,raw) => original.invoke({...(side==="after" ? intent : {}),cases:raw})
    .map(row=>JSON.stringify(row)).join("\n")+"\n";
  const evidence = span("ts.native.agreement",()=>require("./native-agreement.cjs").verifyAgreement({
    ts,before,after,file,symbol,cases,changes:plan.changes,runNative,work:staged,exe,
    boundary:requested.boundary,regression}));
  const sourceLine = files => files.get(file).split(/\r\n|[\n\r\u2028\u2029]/)[site.line-1];
  const diff = {file,line:site.line,before:sourceLine(texts),after:sourceLine(candidate)};
  const preview = confirm(JSON.parse(JSON.stringify({target,changed:true,site,diff,
    callers:provenance.callers,unknownCalls:provenance.unknownCalls,definition:requested.text,
    objects:actual.objects,outputs:after.products.size,files:after.files.length,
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
