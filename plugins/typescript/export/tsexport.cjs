"use strict";
// TypeScript checker export (WG-6541): the checked program of one tsconfig, written as a stable line format
// (`TSX1`, see plugins/typescript/TypeScriptPlugin/Export.lean). Runs under node with the typescript
// package of `--tslib DIR` (the directory holding typescript.js): the pinned one, or the version the repository declares,
// from the verified store of toolchain.cjs (WG-6726). Writes one file; nothing is downloaded here.
//
// usage: node tsexport.cjs --tslib DIR --project TSCONFIG --out FILE [--toolchain RESOLVED.json]
//        node tsexport.cjs --tslib DIR --project TSCONFIG --plan PLAN.json --unit N --out-dir DIR [--toolchain RESOLVED.json]
//        node tsexport.cjs --tslib DIR --project TSCONFIG --repo DIR --tracked FILES.txt --units-out UNITS.tsv
//   --toolchain: the file `toolchain.cjs resolve` wrote; a declared compiler is then recorded as a TOOLCHAIN line
//   --units-out: the build units of the project (WG-6725, WG-6733, WG-6772, WG-7273): the project's configuration, every tracked
//     tsconfig*.json under its directory (--tracked: the checkout's tracked paths, one per line, relative to --repo) and every
//     project reference, as the manifest `noema units plan`
//     reads: a unit (name, directory, fingerprint of its verdicts) and the files it includes. Which unit owns which file, and
//     in what order each is offered it (the most specific first, each passing on what it rejects), is decided there.
//   --plan/--unit: run unit N (or units N,M,... in order, sharing the parsed files with --share-sources) of the plan (docs/design/build-units.md): the configuration's program is created once, checks the
//     files offered to it (those of its programs that no earlier unit accepted, plus the files that have no owner in the
//     project) and exports `export-<program>.tsx1` in DIR for each program of the plan that is its own, with every path
//     relative to the project's directory.
//
// A file the checker rejects is refused by name (WG-6725): it is left out of the export and its errors are written to
// `<out>.refused.tsv` (path, line, column, code, message, and in a plan the configuration), with the program's own errors
// (no file) as path `-`. In a chain the files a configuration rejects go to `<out>.retry.tsv` for the next one, and
// only the last refuses. Every other file of the program is exported.
//
// Every text field is hex: lowercase hex of the UTF-16 code units, four digits per unit, so lone surrogates
// survive. Numbers are decimal. Ids are 1-based per record kind, assigned in traversal order, so exporting the
// same program twice gives identical bytes.
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");
// telemetry (WG-6711): `--telemetry=PATH [--telemetry-run=ID]`, see telemetry.cjs and docs/telemetry.md
const tel = require("./telemetry.cjs");
const T = tel.span;

const {memo} = require("./compute.cjs");
const hex = Array.from({length:256},(_,i)=>i.toString(16).padStart(2,"0"));
function encode(s) {
  // Preserve individual code units, including unpaired surrogates.
  if (s.length > 128) return Buffer.from(s,"utf16le").swap16().toString("hex");
  let r = "";
  for (let i=0; i<s.length; i++) {
    const c = s.charCodeAt(i);
    r += hex[c >>> 8] + hex[c & 255];
  }
  return r;
}

function main(reference = null) {
const root = tel.begin("node.export");

function flag(name) {
  const i = process.argv.indexOf(name);
  if (i < 0 || i + 1 >= process.argv.length) throw new Error("missing " + name);
  return process.argv[i + 1];
}

function opt(name) {
  const i = process.argv.indexOf(name);
  return i >= 0 && i + 1 < process.argv.length ? process.argv[i + 1] : null;
}

const tslib = path.resolve(flag("--tslib"));
const rootProject = path.resolve(flag("--project"));
const baseDir = path.dirname(rootProject);
const ts = T("ts.load", () => require(path.join(tslib, "typescript.js")), true);
const key = (f) => path.resolve(f).toLowerCase();
const inBase = (abs) => abs.startsWith(baseDir + path.sep) && !abs.includes(`${path.sep}node_modules${path.sep}`);

// ---- the programs of a project (WG-6725) ---------------------------------------------------------------------
const fatal = (d) => { throw new Error("tsconfig: " + ts.flattenDiagnosticMessageText(d.messageText, "\n")); };
// nothing is emitted, so the emit layout of a project-reference build (rootDir, composite) must not make errors
const effectiveOptions = (parsed) => ({ ...parsed.options, rootDir: undefined, composite: false, incremental: false, tsBuildInfoFile: undefined });
// a referenced project's sources are checked here, not its built .d.ts, so its ambient declarations
// (e.g. `declare module "*.css?inline"`) must be in the program as a `tsc -b` build has them
function referencedAmbients(cmd, seen, system) {
  const outs = [];
  for (const ref of cmd.projectReferences || []) {
    const cfg = ts.resolveProjectReferencePath(ref);
    if (seen.has(cfg) || !system.fileExists(cfg)) continue;
    seen.add(cfg);
    const sub = ts.getParsedCommandLineOfConfigFile(cfg, {}, { ...system, onUnRecoverableConfigFileDiagnostic: fatal });
    if (!sub) continue;
    outs.push(...sub.fileNames.filter((f) => f.endsWith(".d.ts")), ...referencedAmbients(sub, seen, system));
  }
  return outs;
}
const rootNamesOf = (parsed, project, system = ts.sys) => [...new Set([...parsed.fileNames, ...referencedAmbients(parsed, new Set([project]), system)])];
// A digest is a planning hint only. Declaration order and the directory
// used to discover ambient type roots can both change diagnostics.
const identityOf = (parsed, project, roots) => JSON.stringify({
  roots, directory:path.dirname(project),
  options: Object.fromEntries(Object.entries(effectiveOptions(parsed)).filter(([k]) => k !== "configFilePath").sort(([a], [b]) => (a < b ? -1 : 1))),
  parseErrors: (parsed.errors || []).map((d) => d.code + ":" + ts.flattenDiagnosticMessageText(d.messageText, "\n")),
  references: (parsed.projectReferences || []).map((r) => r.path),
});
const fingerprintOf = (parsed, project) => crypto.createHash("sha256")
  .update(identityOf(parsed,project,rootNamesOf(parsed,project))).digest("hex");

function readConfig(file) {
  return ts.getParsedCommandLineOfConfigFile(file, {}, { ...ts.sys, onUnRecoverableConfigFileDiagnostic: () => {} });
}
/** The tracked configurations under the project's directory: every `tsconfig*.json` the tracked-files list names (one path
 * per line, relative to the checkout root, as `git ls-files` writes it), outside `node_modules`, in path order. */
function trackedConfigs(repo, listFile) {
  return fs.readFileSync(listFile, "utf8").split(/\r?\n/).filter((l) => /(^|\/)tsconfig[^/]*\.json$/i.test(l))
    .map((l) => path.resolve(repo, l)).filter(inBase).sort();
}
function plan(repo, listFile, outFile) {
  const configs = [];
  const seen = new Set();
  const add = (f, required = false) => {
    if (seen.has(key(f))) return;
    if (!(inBase(f) || path.dirname(path.resolve(f)) === baseDir)) return;
    if (!fs.existsSync(f) || !fs.statSync(f).isFile()) {
      if (required) throw new Error("missing project configuration: " + f);
      return;
    }
    const pc = readConfig(f);
    if (!pc) throw new Error("unreadable project configuration: " + f);
    seen.add(key(f)); configs.push([path.resolve(f), pc]);
    for (const r of pc.projectReferences || []) {
      let g = path.resolve(r.path);
      if (fs.existsSync(g) && fs.statSync(g).isDirectory()) g = path.join(g, "tsconfig.json");
      add(g);
    }
  };
  // Keep the explicit root and recursive references. Discover additional configurations only from the tracked list.
  add(rootProject, true);
  for (const f of trackedConfigs(repo, listFile)) add(f, true);
  const rel = (f) => path.relative(baseDir, f).split(path.sep).join("/");
  // the units manifest of `noema units plan` (WG-6772, docs/design/build-units.md): this plugin reports its units (a
  // configuration, the directory it lives in, the fingerprint of its verdicts) and the files each includes; which unit owns
  // which file is decided there, for every language
  const spelled = new Map();
  const lines = [];
  for (const [f, pc] of configs) {
    const files = pc.fileNames.map((x) => path.resolve(x)).filter(inBase);
    lines.push(["unit", rel(f), rel(path.dirname(f)), fingerprintOf(pc, f)].join("\t"));
    for (const abs of files) {
      const k = key(abs);
      if (!spelled.has(k)) spelled.set(k, rel(abs));
      lines.push("file\t" + spelled.get(k));
    }
  }
  fs.writeFileSync(outFile, lines.join("\n") + "\n");
  process.stdout.write(`${configs.length} units\n`);
}
if (opt("--units-out")) {
  T("ts.plan", () => plan(path.resolve(flag("--repo")), path.resolve(flag("--tracked")), path.resolve(opt("--units-out"))), true);
  tel.end(root);
  process.exit(0);
}

// the programs this run exports (WG-6772): the project's tsconfig alone, or one unit of a plan. A unit is a configuration
// once: its program is created once and checks the files offered to it, whichever programs of the plan (a unit stands in
// the chain of every group that includes its files) they belong to; every program of the plan that is the unit's own gets
// its own export. A program offered no file (a later configuration of a chain whose earlier ones accepted all) is neither
// built nor exported.
const planFile = opt("--plan");
const planText = planFile ? fs.readFileSync(planFile,"utf8") : null;
const planDoc = planFile ? JSON.parse(planText) : null;
// the units this process runs, in order (`--unit 3` or `--unit 3,4,5`): one process per compiler, so that the files the units
// share are parsed once (`--share-sources`, WG-6772)
const unitNos = planDoc ? flag("--unit").split(",").map(Number) : [0];
// Only the compiler's synchronous input loaders see the read view. The
// compiler, checker, diagnostics, byte hashes and toolchain checks still run.
const outDir = planDoc ? path.resolve(flag("--out-dir")) : null;
const validate = !reference && planDoc && (process.env.NOEMA_VALIDATE_REUSE === "1" || process.argv.includes("--validate-reuse"));
const useInputs = !reference && unitNos.length > 1 && process.env.NOEMA_INPUTS !== "off";
const io = useInputs || validate ? require("../../../runtime/inputs/node.cjs") : null;
const inputs = io && io.batch(tel,useInputs ? {} : {entries:0});
if (inputs && inputs.read(path.resolve(planFile),"utf8") !== planText)
  throw new Error("input changed during batch: "+planFile);
const pending = reference || (io && io.outputs(outDir));
const checks = new Map();
function observeHost(host) {
  if (inputs) for (const name of ["fileExists","directoryExists","getDirectories","readDirectory","realpath"]) {
    if (!host[name]) continue;
    const lookup = host[name].bind(host);
    // The wrapper belongs to this host alone. Directory enumerations and
    // realpath retain their full arguments and individual replay checks.
    host[name] = enabled && (name === "fileExists" || name === "directoryExists")
      ? inputs.pathPredicate(name,lookup)
      : (...args) => inputs.observe(name+" "+args[0],()=>lookup(...args));
  }
  return host;
}
const load = f => inputs ? inputs.wrap(f)() : f();
const output = name => pending ? pending.output(name) : path.join(outDir,name);
const visible = file => pending ? pending.visible(file) : file;
// Parser inputs are scoped to this compiler and batch. Always read the text
// through the host, so even a hit participates in input revalidation.
const enabled = !reference && process.env.NOEMA_COMPUTE !== "off" && !process.argv.includes("--no-compute");
const shareSources = enabled && useInputs && process.argv.includes("--share-sources");
const registry = ts.createDocumentRegistry();
// The registry key serializes some options as text ("undefined" can
// collide with absence). Keep the compiler's key and its typed inputs.
// Cached SourceFiles also carry synthetic imports, which reflect isolation
// and JSX settings even in compilers that omit them from the registry.
const sourceOptions = ts.sourceFileAffectingCompilerOptions ||
  ts.optionDeclarations?.filter(o=>o.affectsSourceFile || o.affectsBindDiagnostics);
function sourceSettings(options) {
  if (!sourceOptions?.length) return null;
  const keys = new Set(["pathsBasePath","target","module","moduleDetection","moduleResolution",
    "jsx","jsxImportSource","isolatedModules","verbatimModuleSyntax","importHelpers","strict"]);
  for (const option of sourceOptions) keys.add(option.name);
  const settings = [registry.getKeyForCompilationSettings(options)];
  for (const key of keys) {
    const value = options[key];
    // Do not key on mutable compiler-owned structures.
    if (value !== null && (typeof value === "object" || typeof value === "function")) return null;
    settings.push(value);
  }
  return settings;
}
// Keep the compiler's mutable binding and resolution state out of identity.
// A redirect or a tree whose parser-owned root changed must be parsed again.
const parserFields = ["languageVersion","impliedNodeFormat","jsDocParsingMode","scriptKind",
  "isDeclarationFile","statements","endOfFileToken","externalModuleIndicator","nodeCount"];
const sourceArguments = new Set(["languageVersion","impliedNodeFormat","jsDocParsingMode",
  "setExternalModuleIndicator","packageJsonLocations","packageJsonScope"]);
const parsedFiles = memo(tel,"ts.parse",{
  maxEntries:6000,maxWeight:24*1024*1024,maxVariants:2,
  // Rank by syntax work per retained character. A fixed allowance models
  // per-file setup. Quantize scores so similar inputs keep a stable order.
  priority:({sf},chars)=>Math.floor(4*Math.log2(((sf.nodeCount || 0)+128)/Math.max(1,chars))),
  reusable:({sf,fields,statements},name,deps)=>!sf.redirectInfo && sf.fileName===name &&
    sf.text===deps.at(-1) && parserFields.every((key,i)=>Object.is(sf[key],fields[i])) &&
    sf.statements.length===statements.length && statements.every((stmt,i)=>sf.statements[i]===stmt)
});
let sharedNodes = 0, parsedNodes = 0;
const strings = memo(tel,"utf16",{enabled,validate,maxEntries:16384,maxWeight:4*1024*1024});
const empty = [];
const u16 = s => strings.get(s,empty,()=>encode(s),s.length*4);
let unitSeq = 0;
const shareWindow = process.argv.includes("--share-window") ? Number(flag("--share-window")) : 2;
const sharedHost = options => {
  const host = observeHost(ts.createCompilerHost(options));
  if (!shareSources) return host;
  const settings = sourceSettings(options);
  if (settings) parsedFiles.focus(settings);
  const original = host.getSourceFile.bind(host);
  host.getSourceFile = (fileName, langOrOpts, onError, shouldCreate) => {
    const o = typeof langOrOpts === "object" ? langOrOpts : {languageVersion:langOrOpts};
    if (shouldCreate || !settings || Object.keys(o).some(key=>!sourceArguments.has(key))) {
      parsedFiles.invalidate(fileName);
      tel.count("ts.source.forced",1);
      return original(fileName,langOrOpts,onError,shouldCreate);
    }
    let text;
    try { text = host.readFile(fileName); }
    catch (e) {
      if (onError) onError(e.message);
      return ts.createSourceFile(fileName,"",langOrOpts,false);
    }
    if (text === undefined) return undefined;
    const deps = [...settings, o.languageVersion, o.impliedNodeFormat, o.jsDocParsingMode, text];
    let hit = true;
    const {sf} = parsedFiles.get(fileName,deps,()=>{
      hit = false;
      const sf = ts.createSourceFile(fileName,text,langOrOpts,false);
      // A statement list can be edited in place without replacing the root.
      return {sf,fields:parserFields.map(key=>sf[key]),statements:sf.statements.slice()};
    },text.length,unitSeq);
    if (hit) sharedNodes += sf.nodeCount || 0;
    else parsedNodes += sf.nodeCount || 0;
    tel.count(hit ? "ts.source.shared" : "ts.source.parsed",1);
    return sf;
  };
  return host;
};
function runUnit(unitNo) {
if (planDoc && !(unitNo >= 0 && unitNo < planDoc.units.length)) throw new Error("no unit " + unitNo + " in the plan");
const unitDoc = planDoc ? planDoc.units[unitNo] : null;
const project = planDoc ? path.resolve(baseDir, unitDoc.name) : rootProject;
const outFor = (idx) => (planDoc ? output("export-" + idx + ".tsx1") : path.resolve(flag("--out")));
const runs = [];
if (!planDoc) runs.push({ idx: null, prog: null, out: outFor(null), own: null, priorRows: null, exportsFile: () => true });
else for (const idx of unitDoc.programs) {
  const prog = planDoc.programs[idx];
  let own = prog.files, priorRows = null;
  // a later configuration of a chain is offered only the files the earlier ones rejected (the previous program's
  // `<out>.retry.tsv`), and carries their diagnostics on
  if (prog.rank > 0) {
    const f = visible(outFor(idx - 1) + ".retry.tsv");
    // Replay only the path lookup. A closure created here would keep the
    // whole runUnit lexical environment (including the checker) until finish.
    const exists = inputs ? inputs.observe(f,fs.existsSync.bind(fs,f)) : fs.existsSync(f);
    priorRows = exists ? load(()=>fs.readFileSync(f,"utf8")).split("\n").filter(l=>l!=="") : [];
    const offered = new Set(priorRows.map((l) => l.split("\t")[0]));
    own = own.filter((x) => offered.has(x));
  }
  if (own.length === 0) {
    // Skipped programs must never inherit results from an earlier invocation.
    const base = path.join(outDir,"export-"+idx+".tsx1");
    if (["",".retry.tsv",".refused.tsv"].some(s=>fs.existsSync(base+s)))
      throw new Error("stale output for skipped program "+idx+"; use a fresh output directory");
    continue;
  }
  const set = new Set(own.map((x) => key(path.join(baseDir, x))));
  runs.push({ idx, prog, out: outFor(idx), own: set, priorRows, exportsFile: (abs) => set.has(key(abs)) });
}
tel.attr("unit", path.relative(baseDir, project).split(path.sep).join("/"));
if (runs.length === 0) {
  if (!reference) process.stdout.write(`unit ${unitNo}: offered no file, nothing built\n`);
  return;
}
// the files this unit checks: those offered to it by any of its programs, and every file that has no owner in the project
// (the default library, declarations of other packages): their diagnostics are the program's own
// `--check-all` checks every file the program loads (the pipeline before WG-6772): for comparing the two, never for ingest
const scope = process.argv.includes("--check-all") || runs.some((r) => r.own === null) ? null : new Set(runs.flatMap((r) => [...r.own]));
const inScope = (sf) => { const abs = path.resolve(sf.fileName); return scope === null || !inBase(abs) || scope.has(key(abs)); };
tel.attr("programs", runs.length);
tel.attr("offered_files", scope === null ? -1 : scope.size);

function relPath(abs) {
  return path.relative(baseDir, abs).split(path.sep).join("/");
}


// ---- program -------------------------------------------------------------------------------------------
const system = observeHost({...ts.sys, onUnRecoverableConfigFileDiagnostic:fatal});
const parsed = T("ts.config", () => load(()=>ts.getParsedCommandLineOfConfigFile(project, {}, system)));
if (!parsed) throw new Error("tsconfig did not parse");
const options = effectiveOptions(parsed);
const rootNames = load(()=>rootNamesOf(parsed, project, system));
const identity = identityOf(parsed,project,rootNames);
tel.attr("root_files", rootNames.length);
// Share only within this checked batch. Neither a stale plan nor a previous
// invocation's check-u file can establish this program's dependencies.
const sharedFor = (R) => {
  if (!R.prog || R.prog.aliasOf === null || R.prog.aliasOf === undefined) return null;
  if (!enabled || !useInputs) return null;
  const prior = checks.get(planDoc.programs[R.prog.aliasOf].unitIndex);
  if (!prior || prior.identity !== identity) return null;
  const c = prior.check;
  if (c.version !== ts.version || c.tslib !== tslib || !c.shareable) return null;
  const rejectedKeys = new Set(c.errors.filter((e) => e.file !== null).map((e) => key(path.resolve(baseDir, e.file))));
  for (const k of R.own) if (!rejectedKeys.has(k)) return null;
  return c;
};
const shares = runs.map(sharedFor);
let program, checker, diags = [], entriesAll = null;
if (!shares.every((c) => c)) {
  // createProgram reads and parses every file the roots reach (module resolution included)
  program = T("ts.program", () => {
    const p = load(() => ts.createProgram({ rootNames, options, host: inputs ? sharedHost(options) : undefined }));
    tel.attr("source_files", p.getSourceFiles().length);
    return p;
  }, true);
  checker = T("ts.checker", () => program.getTypeChecker(), true);
  // the checker, file by file, over the files of the scope only (a file another unit owns is loaded, not checked): the
  // syntactic and semantic diagnostics are cached by the program, and each file's check is timed
  const scoped = program.getSourceFiles().filter(inScope);
  T("ts.check", () => {
    for (const sf of process.argv.includes("--check-reverse") ? scoped.slice().reverse() : scoped) {
      T(inBase(path.resolve(sf.fileName)) ? "ts.check.file" : "ts.check.external", () => {
        tel.attr("path", sf.fileName);
        tel.attr("chars", sf.text.length);
        program.getSyntacticDiagnostics(sf);
        program.getSemanticDiagnostics(sf);
      });
    }
  }, true);
  // what `ts.getPreEmitDiagnostics(program)` returns, over the files of the scope
  diags = T("ts.diagnostics", () => {
    let d = [...program.getConfigFileParsingDiagnostics(), ...program.getOptionsDiagnostics()];
    for (const sf of scoped) d.push(...program.getSyntacticDiagnostics(sf));
    d.push(...program.getGlobalDiagnostics());
    for (const sf of scoped) d.push(...program.getSemanticDiagnostics(sf));
    if (options.declaration || options.composite) for (const sf of scoped) d.push(...program.getDeclarationDiagnostics(sf));
    return ts.sortAndDeduplicateDiagnostics(d);
  }, true);
  const errors = diags.filter((d) => d.category === ts.DiagnosticCategory.Error);
  // every error of the unit, whoever's file it is; each program keeps those of the files it exports
  entriesAll = errors.map((e) => {
    let where = "-\t0\t0";
    if (e.file) {
      const lc = e.start !== undefined ? e.file.getLineAndCharacterOfPosition(e.start) : { line: -1, character: -1 };
      where = `${relPath(e.file.fileName)}\t${lc.line + 1}\t${lc.character + 1}`;
    }
    return { file: e.file ? relPath(e.file.fileName) : null, code: e.code, text: ts.flattenDiagnosticMessageText(e.messageText, "\n"),
      row: `${where}\tTS${e.code}\t${ts.flattenDiagnosticMessageText(e.messageText, " ").replace(/[\t\r\n]+/g, " ")}` };
  });
}
const diagLine = (d, fi) => {
  const pos = d.start === undefined ? 0 : d.start;
  return `DIAG ${fi} ${d.code} ${pos} ${d.category} ${u16(ts.flattenDiagnosticMessageText(d.messageText, "\n"))}`;
};
// what a program that is an alias of this unit's reads: the unit's errors, and the diagnostic lines of the program and of
// the files without an owner. A diagnostic of a configuration file is not shared: it names the file.
if (planDoc && entriesAll && planDoc.programs.some((q) => q.aliasOf !== null && q.aliasOf !== undefined && planDoc.programs[q.aliasOf].unitIndex === unitNo)) {
  const check = { version: ts.version, tslib,
    shareable: !entriesAll.some((e) => e.file !== null && e.file.endsWith(".json")), errors: entriesAll,
    diags: diags.filter((d) => !d.file || !inBase(path.resolve(d.file.fileName))).map((d) => diagLine(d, 0)) };
  checks.set(unitNo,{identity,check});
  fs.writeFileSync(output("check-u" + unitNo + ".json"),JSON.stringify(check)+"\n");
}

// A type object is meaningful only within its owning checker. Never reuse
// numbering or file indices across exports, even for identical source text.
const rendered = enabled && runs.length > 1
  ? memo(tel,"ts.render",{validate,maxEntries:32768,maxWeight:8*1024*1024}) : null;
runs.forEach((R, i) => T("ts.export.program", () => emitProgram(R, shares[i])));
if (rendered) rendered.flush();

function emitProgram(R, shared) {
  const { prog, priorRows, out, exportsFile } = R;
  const savedDiags = shared ? shared.diags : null;
  const entries = shared ? shared.errors : entriesAll;
  tel.attr("program", prog ? prog.unit : "-");
  if (shared) tel.attr("shared_check", 1);
  const mine0 = entries.filter((e) => e.file === null || exportsFile(path.resolve(baseDir, e.file)));
  if (tel.on) {
    // the errors by code, and the modules that do not resolve (TS2307), as counters: what the program lacks
    for (const e of mine0) {
      tel.count("ts.error TS" + e.code, 1);
      if (e.code === 2307) {
        const m = /'([^']+)'/.exec(e.text);
        if (m) tel.count("ts.missing-module " + m[1], 1);
      }
    }
  }
  const refusedRel = new Set();
  {
    const rows = [];
    for (const e of mine0) {
      if (e.file !== null) refusedRel.add(e.file);
      rows.push(e.row);
    }
    // in a plan every row names the configuration that rejected the file; a file rejected by an earlier configuration of
    // its tie group carries those rows too. A configuration with a later one in its group passes its rejected files on
    // (`<out>.retry.tsv`); the last one refuses them (`<out>.refused.tsv`)
    let outRows = rows;
    const side = suffix => pending ? output(path.basename(out) + suffix) : out + suffix;
    let sink = side(".refused.tsv");
    if (prog) {
      const mine = rows.map((r) => r + "\t" + prog.unit);
      const rejected = refusedRel;
      outRows = (priorRows || []).filter((l) => rejected.has(l.split("\t")[0])).concat(mine.filter((l) => !l.startsWith("-\t")));
      // the program's own errors (no file) are this configuration's, not a file's: they stay in its refusals and are
      // not passed on (a later configuration has no file to check for them)
      const own = mine.filter((l) => l.startsWith("-\t"));
      if (prog.rank + 1 < prog.ranks) {
        if (own.length > 0) fs.writeFileSync(side(".refused.tsv"), own.join("\n") + "\n");
        sink = side(".retry.tsv");
      } else outRows = outRows.concat(own);
    }
    if (outRows.length > 0 || fs.existsSync(visible(sink))) fs.writeFileSync(sink, outRows.length ? outRows.join("\n") + "\n" : "");
    tel.attr("refused_files", refusedRel.size);
    // the files a configuration rejected that a later one of its chain is offered: a second check, by design
    if (prog && prog.rank + 1 < prog.ranks) tel.count("ts.fallthrough", refusedRel.size);
    tel.attr("program_errors", mine0.filter((e) => e.file === null).length);
    if (tel.on) for (const rel of refusedRel) {
      const first = mine0.find((e) => e.file === rel);
      tel.count("ts.refused-file TS" + first.code, 1);
    }
  }

  // the files of the project: its own sources (not the default library, not node_modules, not declarations
  // of another package)
  const files = (shared || !program ? [] : program.getSourceFiles())
    .filter((sf) => !program.isSourceFileDefaultLibrary(sf) && !program.isSourceFileFromExternalLibrary(sf))
    .filter((sf) => {
      const abs = path.resolve(sf.fileName);
      return inBase(abs) && exportsFile(abs) && !refusedRel.has(relPath(sf.fileName));
    })
    .sort((a, b) => (relPath(a.fileName) < relPath(b.fileName) ? -1 : relPath(a.fileName) > relPath(b.fileName) ? 1 : 0));

  // the declared compiler's provenance (WG-6726): where the version was declared, its integrity and its tarball. The
  // pinned compiler writes no such line, so the exports it makes stay as they were.
  let toolchain;
  {
    const d = process.argv.indexOf("--toolchain-dir");
    const i = process.argv.indexOf("--toolchain");
    const tcFile = d >= 0 ? path.join(process.argv[d + 1], "toolchain-u" + unitNo + ".json") : i >= 0 ? process.argv[i + 1] : null;
    const tc = tcFile ? JSON.parse(load(()=>fs.readFileSync(tcFile, "utf8"))) : null;
    if (tc && tc.source !== "pinned") {
      if (tc.version !== ts.version) throw new Error(`toolchain: resolved ${tc.version} but loaded ${ts.version}`);
      toolchain = tc;
    }
  }
  const {nodeCount, types, symbols} = writeExport({
    ts, program, checker, options, files, relPath, prog, toolchain, out, u16, rendered, compact:enabled,
    bytesOf: sf => inputs ? inputs.fresh(sf.fileName) : fs.readFileSync(sf.fileName),
    resolve: (sf, literal) => load(()=>ts.resolveModuleName(literal.text, sf.fileName, options, system)).resolvedModule,
    diagnostics(fileIndex) {
      if (savedDiags) return savedDiags;
      // A refused file or another program's file is not exported.
      return diags.filter(d => !d.file || fileIndex.has(d.file) || !inBase(path.resolve(d.file.fileName)))
        .map(d => diagLine(d, d.file ? fileIndex.get(d.file) || 0 : 0));
    },
  });
  if (!reference) process.stdout.write(`${prog ? "program " + R.idx + ": " : ""}exported ${files.length} files, ${nodeCount} nodes, ${types} types, ${symbols} symbols\n`);
}
}
// the heap each unit leaves behind (after a collection when node runs with --expose-gc): a unit's program and checker are
// out of reach once it returns, so what stays is the shared trees; heap growing unit over unit beyond them is a leak to fix
const heapMb = () => { if (global.gc) global.gc(); return Math.round(process.memoryUsage().heapUsed / 1048576); };
for (const u of unitNos) {
  unitSeq += 1;
  T("ts.unit", () => runUnit(u));
  if (shareWindow > 0) parsedFiles.expire(unitSeq-shareWindow);
  parsedFiles.flush();
  if (shareSources) {
    tel.count("ts.source.shared_nodes",sharedNodes);
    tel.count("ts.source.parsed_nodes",parsedNodes);
    tel.count("ts.source.retained_chars",parsedFiles.weight);
    sharedNodes = parsedNodes = 0;
  }
  strings.flush();
  tel.count("heap.after-unit-" + u + " MiB", heapMb());
  tel.count("heap.shared-trees after-unit-" + u, parsedFiles.size);
}
if (validate) {
  const cold = io.outputs(outDir);
  try {
    T("compute.reference.ts.export",()=>main(cold));
    pending.compare(cold);
    tel.count("compute.validated.ts.export",1);
  } catch (err) {
    tel.count("compute.validation_failed.ts.export",1);
    throw err;
  } finally { fs.rmSync(cold.dir,{recursive:true,force:true}); }
}
if (pending && !reference) pending.publish(inputs);
tel.end(root);
}

const writeExport = require("./checked.cjs")({crypto, path, fs, tel, T});

/** Export the project compiler's already checked Program. No CLI flags, staging
 * directory or second compiler invocation participate in this path. */
function exportProgram(tools, result, outPath) {
  return T("ts.export.program", () => {
    const {program, files, manifest, relPath, resolve} = result.checkedExport(tools);
    const {text} = writeExport({
      ts:tools.ts, u16:encode, program, checker:program.getTypeChecker(), options:program.getCompilerOptions(),
      files, relPath, resolve, out:outPath, bytesOf:sf => Buffer.from(sf.text), diagnostics:() => [],
    });
    return {text, manifest};
  });
}

module.exports = {exportProgram};
if (require.main === module) main();
