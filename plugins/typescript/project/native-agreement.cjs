"use strict";
// WG-7066. Compare fresh, independent executions. The only project code this
// module runs is emitted JavaScript inside the pinned Node AppContainer.
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");
const {spawnSync} = require("node:child_process");
const {span} = require("../export/telemetry.cjs");
const {parseTagged} = require("./native-direct.mjs");
const hash = data => crypto.createHash("sha256").update(data).digest("hex");
const pin = require("../pins.json").node.files["node.exe"];

function check(ok, reason) {
  if (!ok) throw Error("native agreement: " + reason);
}
function lines(text) {
  check(typeof text === "string", "missing evidence text");
  const rows = text.replace(/\r\n/g,"\n").split("\n");
  if (rows.at(-1) === "") rows.pop();
  check(!rows.some(s => !s || /[\r\0]/.test(s)), "malformed evidence row");
  return rows;
}
const tsv = rows => rows.map(c => c.line + "\n").join("");
function tagged(s, mode, id) {
  try { return parseTagged(s,mode); }
  catch (e) { throw Error("native agreement: " + id + ": " + e.message); }
}
function readCases(text, seen = new Set()) {
  return lines(text).map(line => {
    const [id,key,...args] = line.split("\t");
    check(/^[!-~]+$/.test(id) && key && !seen.has(id), "duplicate or invalid case id " + id);
    seen.add(id);
    const tape = args.at(-1)?.startsWith("host:") ? args.pop().slice(5).split("|") : [];
    const turns = args.at(-1) === "turns";
    if (turns) args.pop();
    check(!args.some(a => !a || a.startsWith("host:") || a === "turns") &&
      !tape.includes("") && (!turns || tape.length), "ambiguous host fields for " + id);
    const constructors = [];
    for (const a of args) {
      tagged(a,key.startsWith("lib:") ? "library" : "argument",id);
      if (a.startsWith("new:")) {
        const cls = Buffer.from(a.slice(4,a.indexOf("(")),"hex").swap16().toString("utf16le");
        constructors.push("new:" + cls);
      }
    }
    for (const a of tape) {
      check(turns || !a.startsWith("event:"), "host event outside turns for " + id);
      tagged(a,"answer",id);
    }
    return {line,id,key,args,turns,tape,constructors};
  });
}

function validateOutcome(c, output, trace) {
  if (output !== "nohost") tagged(output,"outcome",c.id);
  const log = trace === undefined ? [] : trace.split(";");
  const stop = output === "nohost";
  check(stop ? log.length === c.tape.length + 1 : log.length === c.tape.length,
    "host trace does not match tape for " + c.id);
  for (const [i,request] of log.entries()) {
    const op = tagged(request,"trace",c.id);
    if (i < c.tape.length) check((op === "promiseWait") === c.tape[i].startsWith("event:"),
      "host event out of order for " + c.id);
  }
}

// Check count, all IDs, ordering and native entry keys before any lookup.
function results(rows, text, label, native = false) {
  const data = lines(text);
  check(data.length === rows.length, label + " expected " + rows.length + " rows, saw " + data.length);
  return data.map((line,i) => {
    const c = rows[i];
    if (native) {
      const row = JSON.parse(line);
      check(row?.id === c.id && row.key === c.key && typeof row.outcome === "string" &&
        Object.keys(row).length === 3 && JSON.stringify(row) === line, label + " invalid or refused row for " + c.id);
      return row.outcome;
    }
    const [id,output,trace,...extra] = line.split("\t");
    check(id === c.id && output && trace !== "" && !extra.length, label + " invalid result for " + c.id);
    validateOutcome(c,output,trace);
    return trace === undefined ? output : output + "\t" + trace;
  });
}

function plan(cases, changes, key, regression, witness) {
  check(typeof witness === "boolean", "witness must be a boolean");
  check(!witness || regression, "witness mode requires a regression bundle");
  check(!regression || typeof regression.importMap === "string", "missing regression import map");
  const seen = new Set();
  const rows = readCases(cases,seen);
  const oracle = regression ? readCases(regression.cases) : [];
  check(oracle.every((r,i) => r.line === rows[i]?.line), "regression inputs changed or missing");
  check(!witness || (oracle.length && rows.length === oracle.length), "witness requires recorded project cases only");
  const baseline = regression ? results(oracle,regression.baseline,"recording") : [];
  const stops = oracle.filter((_,i) => baseline[i].startsWith("nohost\t"));
  const extra = readCases(regression?.supplemental ?? "",seen);
  check(stops.length === extra.length, "each recorded host stop needs one completed replay");
  for (const [i,c] of stops.entries()) {
    const x = extra[i];
    check(x.id === c.id + ".complete" && x.key === c.key && x.turns === c.turns &&
      JSON.stringify(x.args) === JSON.stringify(c.args) && x.tape.length > c.tape.length &&
      c.tape.every((a,j) => x.tape[j] === a), "invalid completion for " + c.id);
  }
  check(rows.slice(oracle.length).every(c => c.key === key), "non-target case without regression recording");
  const direct = witness ? [] : rows.filter(c => c.key === key);
  check(direct.every(c => !c.tape.length && !c.turns), "target must be directly callable without host replay");
  check(changes && typeof changes === "object" && !Array.isArray(changes), "invalid declared changes");
  const declared = new Map(Object.entries(changes));
  for (const [id,pair] of declared) {
    check(rows.some(c => c.id === id) && Array.isArray(pair) && pair.length === 2 &&
      pair.every(s => typeof s === "string" && s.length > 0) && pair[0] !== pair[1],
      "unknown or invalid declared change " + id);
  }
  const complete = witness ? oracle.filter(c => !c.key.startsWith("lib:") && !stops.includes(c)) : direct;
  const controls = complete.filter(c => !declared.has(c.id));
  const changed = complete.filter(c => declared.has(c.id));
  if (witness) check(changed.every(c => controls.some(k => k.key === c.key)),
    "each changed project entry requires an unchanged control at that entry");
  check(controls.length && changed.length, witness ?
    "need changed and unchanged completed project observations" : "need a changed target and an unchanged target control");
  return {rows,all:rows.concat(extra),replay:oracle.concat(extra),baseline,direct,declared,controls,stops,changed};
}

function sandboxRun(launcher, dir, args, writable) {
  const grants = ["--grant-r",dir];
  if (writable) grants.push("--grant-w",writable);
  const r = spawnSync(launcher,[process.execPath,"--env","TZ=UTC",...grants,
    "--mem","8000000000","--cpu","600000","--wall","300000","--",
    "--preserve-symlinks","--preserve-symlinks-main",...args],{
    windowsHide:true,encoding:"utf8",maxBuffer:128*1024*1024
  });
  if (r.error) throw r.error;
  check(!r.status && !r.signal && !r.stderr, "sandbox launch or Node failure: " + (r.stderr || r.signal || r.status));
  const output = lines(r.stdout), exit = output.pop();
  check(/^EXIT 0 timedOut=false mem=false cpu=false userMs=[\d?]+ kernelMs=[\d?]+ peakMemBytes=[\d?]+ wallMs=[\d?]+$/.test(exit),
    "sandbox run failed: " + exit);
  return output.join("\n");
}

function write(dir, name, contents) {
  const file = path.join(dir,name);
  fs.mkdirSync(path.dirname(file),{recursive:true});
  fs.writeFileSync(file,contents,{flag:"wx"});
  return file;
}

// The emitted path alone does not identify a binding. Reject aliases, merged
// declarations and inherited members. Only the regression driver adds exports
// for top-level internal functions and classes.
function checkEntry(ts, program, key, direct) {
  const construct = key.startsWith("new:");
  const parts = (construct ? key.slice(4) : key).split(":");
  const source = program.getSourceFile("/project/" + parts[0]);
  check(parts.length === 2 && source?.fileName === "/project/" + parts[0], "missing entry source " + key);
  const checker = program.getTypeChecker();
  let container = source, mod = checker.getSymbolAtLocation(source);
  const names = parts[1].split(".");
  const fail = (direct ? "expected direct named export " : "ambiguous regression entry ") + key;
  for (const [i,name] of names.entries()) {
    const exports = mod ? checker.getExportsOfModule(mod) : [];
    check(i || !exports.some(x => x.name === "then"), "thenable module namespace " + key);
    const member = exports.find(x => x.name === name);
    let decl = member?.valueDeclaration;
    if (!direct && !member && names.length === 1) {
      const internal = source.statements.filter(d => (ts.isFunctionDeclaration(d) || ts.isClassDeclaration(d)) &&
        d.name?.text === name && !d.modifiers?.some(m => m.kind === ts.SyntaxKind.DefaultKeyword));
      check(internal.length === 1,fail);
      decl = internal[0];
    } else {
      check(decl && member.declarations?.length === 1 && decl.name?.text === name,fail);
      const stmt = ts.isVariableDeclaration(decl) ? decl.parent.parent : decl;
      check(stmt.parent === container && stmt.modifiers?.some(x => x.kind === ts.SyntaxKind.ExportKeyword) &&
        !stmt.modifiers.some(x => x.kind === ts.SyntaxKind.DefaultKeyword),fail);
    }
    if (i+1 < names.length) {
      check(ts.isModuleDeclaration(decl) && decl.body && ts.isModuleBlock(decl.body),fail);
      container = decl.body;
      mod = member;
    } else if (construct) check(!direct && ts.isClassDeclaration(decl),fail);
    else check((ts.isFunctionDeclaration(decl) && decl.body) ||
      (ts.isVariableDeclaration(decl) && (decl.parent.flags & ts.NodeFlags.Const) && decl.initializer &&
        (ts.isArrowFunction(decl.initializer) || ts.isFunctionExpression(decl.initializer))),fail);
    if (i+1 === names.length) return member;
  }
}

function emit(ts, project, file, dir, direct, replay) {
  const {program,products} = project;
  for (const key of new Set(direct.map(c=>c.key))) checkEntry(ts,program,key,true);
  for (const key of new Set(replay.flatMap(c => [c.key,...c.constructors]))) {
    if (key.startsWith("lib:")) {
      check(/^lib:[A-Za-z]\w*$/.test(key) && !Object.hasOwn(Object.prototype,key.slice(4)),
        "invalid library entry " + key);
    } else checkEntry(ts,program,key,false);
  }
  const mapping = new Map(), paths = new Set();
  const output = program.getCompilerOptions().outDir ?? "/project";
  const done = program.emit(undefined,(p,s,bom,_onError,inputs) => {
    const body = (bom ? "\ufeff" : "") + s;
    check(!paths.has(p) && products.get(p) === hash(body), "emit drift or collision at " + p);
    paths.add(p);
    if (!/\.[cm]?js$/.test(p)) return;
    const relative = path.posix.relative(output,p);
    check(p.startsWith("/project/") && relative.split("/").every(part =>
      part && !/[:\\<>|?*"\x00-\x1f]|[. ]$|^(?:aux|prn|con|nul|com\d|lpt\d)(?:\.|$)/i.test(part)),
      "unsafe runtime output " + p);
    check(inputs?.length === 1 && inputs[0].fileName.startsWith("/project/"), "ambiguous emit provenance " + p);
    const name = inputs[0].fileName.slice(9);
    check(!mapping.has(name), "multiple runtime products for " + name);
    mapping.set(name,relative);
    write(dir,relative,body);
  });
  check(!done.emitSkipped && !done.diagnostics.length && paths.size === products.size && mapping.has(file),
    "missing compiler output for " + file);
  write(dir,"package.json",'{"type":"module"}\n');
  return {mapping,entry:mapping.get(file),output};
}

function inventory(root, prefix = "") {
  const files = [];
  for (const entry of fs.readdirSync(root,{withFileTypes:true}).sort((a,b) => a.name.localeCompare(b.name))) {
    const file = path.join(root,entry.name);
    if (entry.isDirectory()) files.push(...inventory(file,prefix + entry.name + "/"));
    else {
      check(entry.isFile(),"unexpected runtime filesystem entry");
      files.push([prefix + entry.name,hash(fs.readFileSync(file))]);
    }
  }
  return files;
}

function verifyAgreement({ts,before,after,file,symbol,cases,changes,runNative,work,exe,boundary,regression,witness=false,related=[]}) {
  const key = file + ":" + symbol;
  const {rows,all,direct,replay,declared,baseline,controls,stops,changed} = plan(cases,changes,key,regression,witness);
  for (const target of [...(witness ? [key] : []),...related]) {
    const [pathName,member]=target.split(":");
    const sf=before.program.getSourceFile("/project/" + pathName);
    if (!sf) continue;
    const checker=before.program.getTypeChecker(), mod=checker.getSymbolAtLocation(sf);
    const named=mod && checker.getExportsOfModule(mod).find(s=>s.name===member.split(".")[0]);
    if (named && (named.flags & (ts.SymbolFlags.Function | ts.SymbolFlags.NamespaceModule |
        ts.SymbolFlags.ValueModule) || ts.isArrowFunction(named.valueDeclaration?.initializer ?? sf) ||
        ts.isFunctionExpression(named.valueDeclaration?.initializer ?? sf))) {
      const calls=rows.filter(c=>c.key===target && !stops.some(x=>x.id===c.id));
      check(calls.some(c=>declared.has(c.id)) && calls.some(c=>!declared.has(c.id)),
        "direct export requires changed and unchanged evidence at " + target);
      direct.push(...calls.filter(c=>!c.tape.length));
    }
  }
  const {observe,launcher,directSrc,driverSrc,inputs} = observer(
    {ts,file,symbol,runNative,work,exe,boundary,regression},{all,rows,direct,replay,stops,baseline});
  const a = span("ts.native.agreement.before",()=>observe("before",before));
  const b = span("ts.native.agreement.after",()=>observe("after",after));
  check(a.evidence.mapping === b.evidence.mapping && a.evidence.module === b.evidence.module, "emit mapping changed");
  check([a,b].some(side => baseline.every((r,i) => r === side.native[i])), "neither side matches the recorded baseline");
  all.forEach(({id},i) => {
    const pair = declared.get(id);
    check(pair ? a.native[i] === pair[0] && b.native[i] === pair[1] : a.native[i] === b.native[i],
      (pair ? "incorrect declared change " : "undeclared change ") + id);
  });
  const directEntries = [...new Set(direct.map(c=>c.key))];
  const typed = span("ts.native.agreement.typed",()=>{
    if (!direct.length) return [];
    const {eligible} = require("./native-typed.cjs");
    const end = new Set(eligible(ts,after,direct));
    return eligible(ts,before,direct).filter(id=>end.has(id));
  });
  for (const entry of directEntries) {
    const calls=direct.filter(c=>c.key===entry && typed.includes(c.id));
    check(calls.some(c=>declared.has(c.id) && calls.some(k=>!declared.has(k.id) &&
      JSON.stringify(c.args)!==JSON.stringify(k.args))), "need typed changed and unchanged calls at " + entry);
  }
  const negative = new Set(stops.map(c => c.id));
  return {mode:witness ? "witness" : "direct",cases:rows.length,changed:[...declared.keys()],
    witnesses:witness ? changed.map(({id,key}) => ({id,key})) : [],direct:direct.length,
    directEntries,typed,controls:controls.length,
    hostReplay:all.filter((c,i) => !negative.has(c.id) && a.native[i].includes("\t")).length,
    boundaryStops:[...negative],supplemental:all.length-rows.length,
    node:pin,directDriver:hash(directSrc),regressionDriver:hash(driverSrc),sandbox:hash(fs.readFileSync(launcher)),
    inputs:hash(inputs),boundary:hash(boundary),before:a.evidence,after:b.evidence};
}

// Observation alone never produces an edit receipt. Return the pinned JS
// answers only after checking every call against the stored native program.
function probe(options) {
  const {ts,before,file,symbol,cases} = options;
  const rows = readCases(cases);
  check(rows.length && rows.every(c=>c.key===file+":"+symbol && !c.tape.length && !c.constructors.length),
    "expected direct calls to a single named export");
  const eligible = new Set(require("./native-typed.cjs").eligible(ts,before,rows));
  for (const c of rows) check(eligible.has(c.id),"invalid typed input " + c.id);
  const {observe,inputs} = observer(options,{all:rows,rows,direct:rows,replay:[],stops:[],baseline:[]});
  const {observed,evidence} = observe("before",before);
  return {cases:inputs,baseline:rows.map(c=>c.id+"\t"+observed.get(c.id)+"\n").join(""),evidence};
}

function observer({ts,file,symbol,runNative,work,exe,boundary,regression},{all,rows,direct,replay,stops,baseline}) {
  const launcher = path.join(path.dirname(exe),"noema-sandbox-demo.exe");
  check(hash(fs.readFileSync(process.execPath)) === pin, "Node executable differs from pin");
  const directSrc = fs.readFileSync(path.join(__dirname,"native-direct.mjs"));
  const driverSrc = fs.readFileSync(path.resolve(__dirname,"../agreement/driver.mjs"));
  const negative = new Set(stops.map(c => c.id));
  const inputs = tsv(all);

  function observe(side,project) {
    const dir = fs.mkdtempSync(path.join(work,"agreement-"));
    const dist = path.join(dir,"dist");
    const {mapping,entry,output} = emit(ts,project,file,dist,direct,replay);
    const run = (args,writable) => sandboxRun(launcher,dir,args,writable);
    const native = results(all,runNative(side,inputs),side + " native",true);
    for (let i=0;i<all.length;i++) {
      if (!negative.has(all[i].id)) check(!native[i].startsWith("nohost\t"), "incomplete execution at " + all[i].id);
    }
    const observed = new Map();
    const driverPath = direct.length && write(dir,"direct.mjs",directSrc);
    for (const [index,target] of [...new Set(direct.map(c=>c.key))].entries()) {
      const [source,name]=target.split(":"), group=direct.filter(c=>c.key===target);
      const calls = write(dir,"direct-"+index+".json",JSON.stringify({entry:path.join(dist,mapping.get(source)),name,
        files:[...mapping.values()].map(f => path.join(dist,f)),calls:group.map(({id,args}) => ({id,args}))}));
      const plain = results(group,run([driverPath,calls]),side + " direct");
      group.forEach((c,i) => observed.set(c.id,plain[i]));
    }
    let instrumented;
    if (replay.length) {
      const driver = write(dir,"driver.mjs",driverSrc);
      const host = write(dir,"host.txt",boundary);
      const map = write(dir,"emit.json",JSON.stringify([...mapping]));
      const batch = write(dir,"regression.tsv",tsv(replay));
      const projectDir = path.join(dir,"imports");
      write(projectDir,"index.html",regression.importMap);
      const out = path.join(dir,"out"), inst = path.join(out,"inst");
      fs.mkdirSync(out);
      run([driver,"instrument",dist,inst,projectDir,host,"--sealed"],out);
      instrumented = hash(JSON.stringify(inventory(inst)));
      const replayed = results(replay,run([driver,"call",inst,batch,host,map]),side + " regression");
      replay.forEach((c,i) => {
        if (observed.has(c.id)) check(observed.get(c.id) === replayed[i], "direct and instrumented disagree at " + c.id);
        observed.set(c.id,replayed[i]);
      });
    }
    all.forEach(({id},i) => {
      const outcome = native[i];
      check(observed.get(id) === outcome, side + " Node and native disagree at " + id);
      if (negative.has(id)) check(outcome === baseline[i], "changed host boundary stop at " + id);
      else check(!outcome.startsWith("nohost\t"), "incomplete execution at " + id);
    });
    for (const c of stops) {
      const prefix = observed.get(c.id).split("\t")[1];
      const completed = observed.get(c.id + ".complete").split("\t")[1];
      check(completed === prefix || completed?.startsWith(prefix + ";"), "completion changed host trace at " + c.id);
    }
    return {native,observed,evidence:{source:file,module:path.posix.join(output,entry),symbol,emitted:hash(fs.readFileSync(path.join(dist,entry))),
      mapping:hash(JSON.stringify([...mapping])),instrumented,outcomes:hash(JSON.stringify(native)),
      recordedOutcomes:hash(JSON.stringify(native.slice(0,rows.length)))}};
  }
  return {observe,launcher,directSrc,driverSrc,inputs};
}
module.exports = {verifyAgreement,checkEntry,probe};
