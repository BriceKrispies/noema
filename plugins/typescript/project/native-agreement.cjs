"use strict";
// WG-7066. Compare fresh, independent executions. The only project code this
// module runs is emitted JavaScript inside the pinned Node AppContainer.
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");
const {spawnSync} = require("node:child_process");
const {span} = require("../export/telemetry.cjs");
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
    return {line,id,key,args,turns,tape};
  });
}

// Check count, all IDs, ordering and native entry keys before any lookup.
function results(rows, text, label, native = false) {
  const data = lines(text);
  check(data.length === rows.length, label + " expected " + rows.length + " rows, saw " + data.length);
  return data.map((line,i) => {
    const c = rows[i];
    if (native) {
      const row = JSON.parse(line);
      check(row.id === c.id && row.key === c.key && typeof row.outcome === "string" &&
        !Object.hasOwn(row,"refusal"), label + " invalid or refused row for " + c.id);
      return row.outcome;
    }
    const [id,output,trace,...extra] = line.split("\t");
    check(id === c.id && output && trace !== "" && !extra.length, label + " invalid result for " + c.id);
    return trace === undefined ? output : output + "\t" + trace;
  });
}

function plan(cases, changes, key, regression) {
  const seen = new Set();
  const rows = readCases(cases,seen);
  const oracle = regression ? readCases(regression.cases) : [];
  check(oracle.every((r,i) => r.line === rows[i]?.line), "regression inputs changed or missing");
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
  const direct = rows.filter(c => c.key === key);
  check(direct.every(c => !c.tape.length && !c.turns), "target must be directly callable without host replay");
  check(changes && typeof changes === "object" && !Array.isArray(changes), "invalid declared changes");
  const declared = new Map(Object.entries(changes));
  for (const [id,pair] of declared) {
    check(rows.some(c => c.id === id) && Array.isArray(pair) && pair.length === 2 &&
      pair.every(s => typeof s === "string" && s.length > 0) && pair[0] !== pair[1],
      "unknown or invalid declared change " + id);
  }
  const controls = direct.filter(c => !declared.has(c.id));
  check(controls.length && direct.some(c => declared.has(c.id)), "need a changed target and an unchanged target control");
  return {rows,all:rows.concat(extra),replay:oracle.concat(extra),baseline,direct,declared,controls,stops};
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

function emit(ts, project, file, symbol, dir) {
  const {program,products} = project;
  const source = program.getSourceFile("/project/" + file);
  const checker = program.getTypeChecker();
  const mod = source && checker.getSymbolAtLocation(source);
  const member = mod && checker.getExportsOfModule(mod).find(x => x.name === symbol);
  const fn = member?.valueDeclaration;
  check(fn && ts.isFunctionDeclaration(fn) && fn.parent === source && fn.name?.text === symbol &&
    fn.modifiers?.some(x => x.kind === ts.SyntaxKind.ExportKeyword) &&
    !fn.modifiers.some(x => x.kind === ts.SyntaxKind.DefaultKeyword), "expected direct named export " + file + ":" + symbol);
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

function verifyAgreement({ts,before,after,file,symbol,cases,changes,runNative,work,exe,boundary,regression}) {
  const key = file + ":" + symbol;
  const {rows,all,direct,replay,declared,baseline,controls,stops} = plan(cases,changes,key,regression);
  const launcher = path.join(path.dirname(exe),"noema-sandbox-demo.exe");
  check(hash(fs.readFileSync(process.execPath)) === pin, "Node executable differs from pin");
  const directSrc = fs.readFileSync(path.join(__dirname,"native-direct.mjs"));
  const driverSrc = fs.readFileSync(path.resolve(__dirname,"../agreement/driver.mjs"));
  const negative = new Set(stops.map(c => c.id));
  const inputs = tsv(all);

  function observe(side,project) {
    const dir = fs.mkdtempSync(path.join(work,"agreement-"));
    const dist = path.join(dir,"dist");
    const {mapping,entry,output} = emit(ts,project,file,symbol,dist);
    const run = (args,writable) => sandboxRun(launcher,dir,args,writable);
    const native = results(all,runNative(side,inputs),side + " native",true);
    const calls = write(dir,"direct.json",JSON.stringify({entry:path.join(dist,entry),name:symbol,
      files:[...mapping.values()].map(f => path.join(dist,f)),calls:direct.map(({id,args}) => ({id,args}))}));
    const plain = results(direct,run([write(dir,"direct.mjs",directSrc),calls]),side + " direct");
    const observed = new Map(direct.map((c,i) => [c.id,plain[i]]));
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
      else check(/^(?:undef$|null$|bool:|num:|big:|str:|arr:|set:|rec:|err:|throw:|hostfn:)/.test(outcome.split("\t")[0]) &&
        !outcome.includes("?") && !outcome.includes("fail:"), "invalid execution at " + id + ": " + outcome.slice(0,100));
    });
    return {native,evidence:{module:path.posix.join(output,entry),symbol,emitted:hash(fs.readFileSync(path.join(dist,entry))),
      mapping:hash(JSON.stringify([...mapping])),instrumented,outcomes:hash(JSON.stringify(native))}};
  }
  const a = span("ts.native.agreement.before",()=>observe("before",before));
  const b = span("ts.native.agreement.after",()=>observe("after",after));
  check(a.evidence.mapping === b.evidence.mapping && a.evidence.module === b.evidence.module, "emit mapping changed");
  check([a,b].some(side => baseline.every((r,i) => r === side.native[i])), "neither side matches the recorded baseline");
  all.forEach(({id},i) => {
    const pair = declared.get(id);
    check(pair ? a.native[i] === pair[0] && b.native[i] === pair[1] : a.native[i] === b.native[i],
      (pair ? "incorrect declared change " : "undeclared change ") + id);
  });
  return {cases:rows.length,changed:[...declared.keys()],direct:direct.length,controls:controls.length,
    hostReplay:all.filter((c,i) => !negative.has(c.id) && a.native[i].includes("\t")).length,
    boundaryStops:[...negative],supplemental:all.length-rows.length,
    node:pin,directDriver:hash(directSrc),regressionDriver:hash(driverSrc),sandbox:hash(fs.readFileSync(launcher)),
    inputs:hash(inputs),boundary:hash(boundary),before:a.evidence,after:b.evidence};
}
module.exports = {verifyAgreement};
