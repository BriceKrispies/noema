"use strict";
// TypeScript checker export (WG-6541): the checked program of one tsconfig, written as a stable line format
// (`TSX1`, see plugins/typescript/TypeScriptPlugin/Export.lean). Runs under node with the typescript
// package of `--tslib DIR` (the directory holding typescript.js): the pinned one, or the version the repository declares,
// from the verified store of toolchain.cjs (WG-6726). Writes one file; nothing is downloaded here.
//
// usage: node tsexport.cjs --tslib DIR --project TSCONFIG --out FILE [--toolchain RESOLVED.json]
//        node tsexport.cjs --tslib DIR --project TSCONFIG --plan PLAN.json --unit N --out-dir DIR [--toolchain RESOLVED.json]
//        node tsexport.cjs --tslib DIR --project TSCONFIG --repo DIR --units-out UNITS.tsv
//   --toolchain: the file `toolchain.cjs resolve` wrote; a declared compiler is then recorded as a TOOLCHAIN line
//   --units-out: the build units of the project (WG-6725, WG-6733, WG-6772): every tsconfig*.json of the project's directory
//     and of each workspace package's directory inside it, and every project reference, as the manifest `noema units plan`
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

function u16(s) {
  let r = "";
  for (let i = 0; i < s.length; i++) r += s.charCodeAt(i).toString(16).padStart(4, "0");
  return r;
}

function main() {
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
function referencedAmbients(cmd, seen) {
  const outs = [];
  for (const ref of cmd.projectReferences || []) {
    const cfg = ts.resolveProjectReferencePath(ref);
    if (seen.has(cfg) || !fs.existsSync(cfg)) continue;
    seen.add(cfg);
    const sub = ts.getParsedCommandLineOfConfigFile(cfg, {}, { ...ts.sys, onUnRecoverableConfigFileDiagnostic: fatal });
    if (!sub) continue;
    outs.push(...sub.fileNames.filter((f) => f.endsWith(".d.ts")), ...referencedAmbients(sub, seen));
  }
  return outs;
}
const rootNamesOf = (parsed, project) => [...new Set([...parsed.fileNames, ...referencedAmbients(parsed, new Set([project]))])];
/** The fingerprint of a configuration's verdicts (WG-6772): the digest of the roots, the options, the configuration's own
 * errors and its references, which is everything that decides what its program rejects. Two configurations with the same
 * fingerprint, in one chain, give the same verdict on every file (the compiler is checked again when the unit runs). */
const fingerprintOf = (parsed, project) => crypto.createHash("sha256").update(JSON.stringify({
  roots: rootNamesOf(parsed, project).sort(),
  options: Object.fromEntries(Object.entries(effectiveOptions(parsed)).filter(([k]) => k !== "configFilePath").sort(([a], [b]) => (a < b ? -1 : 1))),
  parseErrors: (parsed.errors || []).map((d) => d.code + ":" + ts.flattenDiagnosticMessageText(d.messageText, "\n")),
  references: (parsed.projectReferences || []).map((r) => r.path),
})).digest("hex");

function readConfig(file) {
  return ts.getParsedCommandLineOfConfigFile(file, {}, { ...ts.sys, onUnRecoverableConfigFileDiagnostic: () => {} });
}
/** Workspace package directories declared at the repository root: pnpm-workspace.yaml `packages:` and package.json
 * `workspaces` (an array, or `{ packages }`). A pattern is a path with `*` (one directory level) and `**` (any depth)
 * segments; a leading `!` excludes. */
function workspaceDirs(repo) {
  const pats = [];
  const pw = path.join(repo, "pnpm-workspace.yaml");
  if (fs.existsSync(pw)) {
    let inPk = false;
    for (const l of fs.readFileSync(pw, "utf8").split(/\r?\n/)) {
      if (/^packages:\s*$/.test(l)) { inPk = true; continue; }
      if (inPk && /^\S/.test(l)) inPk = false;
      const m = inPk && /^\s+-\s+['"]?([^'"#]+?)['"]?\s*(#.*)?$/.exec(l);
      if (m) pats.push(m[1].trim());
    }
  }
  const pj = path.join(repo, "package.json");
  if (fs.existsSync(pj)) {
    const w = JSON.parse(fs.readFileSync(pj, "utf8")).workspaces;
    for (const x of Array.isArray(w) ? w : w && Array.isArray(w.packages) ? w.packages : []) pats.push(x);
  }
  const expand = (dir, segs) => {
    if (segs.length === 0) return [dir];
    const [s, ...rest] = segs;
    if (s === "**") {
      const outD = expand(dir, rest);
      for (const e of fs.existsSync(dir) ? fs.readdirSync(dir, { withFileTypes: true }) : [])
        if (e.isDirectory() && e.name !== "node_modules" && !e.name.startsWith(".")) outD.push(...expand(path.join(dir, e.name), segs));
      return outD;
    }
    if (s.includes("*")) {
      const re = new RegExp("^" + s.split("*").map((x) => x.replace(/[.+?^${}()|[\]\\]/g, "\\$&")).join("[^/]*") + "$");
      return (fs.existsSync(dir) ? fs.readdirSync(dir, { withFileTypes: true }) : [])
        .filter((e) => e.isDirectory() && e.name !== "node_modules" && re.test(e.name))
        .flatMap((e) => expand(path.join(dir, e.name), rest));
    }
    return expand(path.join(dir, s), rest);
  };
  const inc = new Set(), exc = new Set();
  for (const p of pats) {
    const neg = p.startsWith("!");
    const segs = p.replace(/^!/, "").split("/").filter((x) => x !== "" && x !== ".");
    for (const d of expand(repo, segs)) (neg ? exc : inc).add(path.resolve(d));
  }
  return [...inc].filter((d) => !exc.has(d) && fs.existsSync(d));
}
function plan(repo, outFile) {
  const configs = [];
  const seen = new Set();
  const add = (f) => {
    if (seen.has(key(f)) || !fs.existsSync(f) || !fs.statSync(f).isFile()) return;
    if (!(inBase(f) || path.dirname(path.resolve(f)) === baseDir)) return;
    seen.add(key(f)); configs.push(path.resolve(f));
    const pc = readConfig(f);
    for (const r of (pc && pc.projectReferences) || []) {
      let g = path.resolve(r.path);
      if (fs.existsSync(g) && fs.statSync(g).isDirectory()) g = path.join(g, "tsconfig.json");
      add(g);
    }
  };
  const tsconfigsOf = (d) => fs.readdirSync(d).filter((n) => /^tsconfig.*\.json$/i.test(n)).sort().map((n) => path.join(d, n));
  // the candidates (WG-6733): every tsconfig*.json of the project's own directory and of each workspace package's
  // directory inside it, and every project reference; a package commonly builds its sources and its tests with
  // different configurations, and a project may keep the test configuration of all its packages beside its own
  add(rootProject);
  for (const f of tsconfigsOf(baseDir)) add(f);
  for (const d of workspaceDirs(repo)) if (inBase(path.join(d, "x"))) for (const f of tsconfigsOf(d)) add(f);
  const rel = (f) => path.relative(baseDir, f).split(path.sep).join("/");
  // the units manifest of `noema units plan` (WG-6772, docs/design/build-units.md): this plugin reports its units (a
  // configuration, the directory it lives in, the fingerprint of its verdicts) and the files each includes; which unit owns
  // which file is decided there, for every language
  const spelled = new Map();
  const lines = [];
  for (const f of configs) {
    const pc = readConfig(f);
    const files = ((pc && pc.fileNames) || []).map((x) => path.resolve(x)).filter(inBase);
    lines.push(["unit", rel(f), rel(path.dirname(f)), pc ? fingerprintOf(pc, f) : ""].join("\t"));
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
  T("ts.plan", () => plan(path.resolve(flag("--repo")), path.resolve(opt("--units-out"))), true);
  tel.end(root);
  process.exit(0);
}

// the programs this run exports (WG-6772): the project's tsconfig alone, or one unit of a plan. A unit is a configuration
// once: its program is created once and checks the files offered to it, whichever programs of the plan (a unit stands in
// the chain of every group that includes its files) they belong to; every program of the plan that is the unit's own gets
// its own export. A program offered no file (a later configuration of a chain whose earlier ones accepted all) is neither
// built nor exported.
const planFile = opt("--plan");
const planDoc = planFile ? JSON.parse(fs.readFileSync(planFile, "utf8")) : null;
// the units this process runs, in order (`--unit 3` or `--unit 3,4,5`): one process per compiler, so that the files the units
// share are parsed once (`--share-sources`, WG-6772)
const unitNos = planDoc ? flag("--unit").split(",").map(Number) : [0];
// the parsed files of this process, shared by the units whose options parse a file the same way: a unit's program takes a
// file's syntax tree from here instead of reading and parsing the file again. A file's tree depends on the language version,
// the module format it implies and the options that affect a source file or its binding; the document registry's key for
// the compilation settings names exactly those, so two programs under one key get one tree.
const registry = ts.createDocumentRegistry();
const parsedFiles = new Map();
// A tree is kept while the last `--share-window N` units (default 2) have used it, then released: which files a unit loads
// is known only when its program has been created (module resolution), so the last unit to use a tree cannot be named ahead,
// and a released tree is simply parsed again by a later unit. 0 keeps every tree to the end of the process.
let unitSeq = 0;
const releasedKeys = new Set();
const shareWindow = process.argv.includes("--share-window") ? Number(flag("--share-window")) : 2;
const sharedHost = (options) => {
  const host = ts.createCompilerHost(options);
  const settingsKey = registry.getKeyForCompilationSettings(options);
  const original = host.getSourceFile.bind(host);
  host.getSourceFile = (fileName, langOrOpts, onError, shouldCreate) => {
    const o = typeof langOrOpts === "object" ? langOrOpts : { languageVersion: langOrOpts };
    const k = [fileName, settingsKey, o.languageVersion, o.impliedNodeFormat, o.jsDocParsingMode].join("\0");
    const e = parsedFiles.get(k);
    if (e === undefined) {
      const sf = original(fileName, langOrOpts, onError, shouldCreate);
      if (sf !== undefined) parsedFiles.set(k, { sf, seq: unitSeq });
      tel.count("ts.source.parsed", 1);
      if (releasedKeys.has(k)) tel.count("ts.source.reparsed", 1);
      return sf;
    }
    e.seq = unitSeq;
    tel.count("ts.source.shared", 1);
    return e.sf;
  };
  return host;
};
const shareSources = process.argv.includes("--share-sources");
function runUnit(unitNo) {
if (planDoc && !(unitNo >= 0 && unitNo < planDoc.units.length)) throw new Error("no unit " + unitNo + " in the plan");
const unitDoc = planDoc ? planDoc.units[unitNo] : null;
const project = planDoc ? path.resolve(baseDir, unitDoc.name) : rootProject;
const outDir = planDoc ? path.resolve(flag("--out-dir")) : null;
const outFor = (idx) => (planDoc ? path.join(outDir, "export-" + idx + ".tsx1") : path.resolve(flag("--out")));
const runs = [];
if (!planDoc) runs.push({ idx: null, prog: null, out: outFor(null), own: null, priorRows: null, exportsFile: () => true });
else for (const idx of unitDoc.programs) {
  const prog = planDoc.programs[idx];
  let own = prog.files, priorRows = null;
  // a later configuration of a chain is offered only the files the earlier ones rejected (the previous program's
  // `<out>.retry.tsv`), and carries their diagnostics on
  if (prog.rank > 0) {
    const f = outFor(idx - 1) + ".retry.tsv";
    priorRows = fs.existsSync(f) ? fs.readFileSync(f, "utf8").split("\n").filter((l) => l !== "") : [];
    const offered = new Set(priorRows.map((l) => l.split("\t")[0]));
    own = own.filter((x) => offered.has(x));
  }
  if (own.length === 0) continue;
  const set = new Set(own.map((x) => key(path.join(baseDir, x))));
  runs.push({ idx, prog, out: outFor(idx), own: set, priorRows, exportsFile: (abs) => set.has(key(abs)) });
}
tel.attr("unit", path.relative(baseDir, project).split(path.sep).join("/"));
if (runs.length === 0) {
  process.stdout.write(`unit ${unitNo}: offered no file, nothing built\n`);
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
const parsed = T("ts.config", () => ts.getParsedCommandLineOfConfigFile(project, {}, {
  ...ts.sys, onUnRecoverableConfigFileDiagnostic: fatal,
}));
if (!parsed) throw new Error("tsconfig did not parse");
const options = effectiveOptions(parsed);
const rootNames = rootNamesOf(parsed, project);
tel.attr("root_files", rootNames.length);
// A program the plan names as an alias of an earlier one of its chain (same fingerprint: the same roots and options,
// WG-6772) rejects every file offered to it, with the same errors: it reads the earlier unit's check
// (`check-u<unit>.json`, written for the plan's aliases) and builds nothing. Another compiler, or errors that name the
// configuration file, make it a program of its own.
const sharedFor = (R) => {
  if (!R.prog || R.prog.aliasOf === null || R.prog.aliasOf === undefined) return null;
  const f = path.join(outDir, "check-u" + planDoc.programs[R.prog.aliasOf].unitIndex + ".json");
  if (!fs.existsSync(f)) return null;
  const c = JSON.parse(fs.readFileSync(f, "utf8"));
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
    const p = ts.createProgram({ rootNames, options, host: shareSources ? sharedHost(options) : undefined });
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
  fs.writeFileSync(path.join(outDir, "check-u" + unitNo + ".json"), JSON.stringify({ version: ts.version, tslib,
    shareable: !entriesAll.some((e) => e.file !== null && e.file.endsWith(".json")), errors: entriesAll,
    diags: diags.filter((d) => !d.file || !inBase(path.resolve(d.file.fileName))).map((d) => diagLine(d, 0)) }) + "\n");
}

runs.forEach((R, i) => T("ts.export.program", () => emitProgram(R, shares[i])));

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
    let sink = out + ".refused.tsv";
    if (prog) {
      const mine = rows.map((r) => r + "\t" + prog.unit);
      const rejected = refusedRel;
      outRows = (priorRows || []).filter((l) => rejected.has(l.split("\t")[0])).concat(mine.filter((l) => !l.startsWith("-\t")));
      // the program's own errors (no file) are this configuration's, not a file's: they stay in its refusals and are
      // not passed on (a later configuration has no file to check for them)
      const own = mine.filter((l) => l.startsWith("-\t"));
      if (prog.rank + 1 < prog.ranks) {
        if (own.length > 0) fs.writeFileSync(out + ".refused.tsv", own.join("\n") + "\n");
        sink = out + ".retry.tsv";
      } else outRows = outRows.concat(own);
    }
    if (outRows.length > 0 || fs.existsSync(sink)) fs.writeFileSync(sink, outRows.length ? outRows.join("\n") + "\n" : "");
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
    const tc = tcFile ? JSON.parse(fs.readFileSync(tcFile, "utf8")) : null;
    if (tc && tc.source !== "pinned") {
      if (tc.version !== ts.version) throw new Error(`toolchain: resolved ${tc.version} but loaded ${ts.version}`);
      toolchain = tc;
    }
  }
  const {nodeCount, types, symbols} = writeExport({
    ts, program, checker, options, files, relPath, prog, toolchain, out,
    bytesOf: sf => fs.readFileSync(sf.fileName),
    resolve: (sf, literal) => ts.resolveModuleName(literal.text, sf.fileName, options, ts.sys).resolvedModule,
    diagnostics(fileIndex) {
      if (savedDiags) return savedDiags;
      // A refused file or another program's file is not exported.
      return diags.filter(d => !d.file || fileIndex.has(d.file) || !inBase(path.resolve(d.file.fileName)))
        .map(d => diagLine(d, d.file ? fileIndex.get(d.file) || 0 : 0));
    },
  });
  process.stdout.write(`${prog ? "program " + R.idx + ": " : ""}exported ${files.length} files, ${nodeCount} nodes, ${types} types, ${symbols} symbols\n`);
}
}
// the heap each unit leaves behind (after a collection when node runs with --expose-gc): a unit's program and checker are
// out of reach once it returns, so what stays is the shared trees; heap growing unit over unit beyond them is a leak to fix
const heapMb = () => { if (global.gc) global.gc(); return Math.round(process.memoryUsage().heapUsed / 1048576); };
for (const u of unitNos) {
  unitSeq += 1;
  T("ts.unit", () => runUnit(u));
  if (shareWindow > 0) for (const [k, e] of parsedFiles) if (e.seq <= unitSeq - shareWindow) { parsedFiles.delete(k); releasedKeys.add(k); }
  tel.count("heap.after-unit-" + u + " MiB", heapMb());
  tel.count("heap.shared-trees after-unit-" + u, parsedFiles.size);
}
tel.end(root);
}

// A checked project and a CLI unit share the complete TSX1 encoding. Only the CLI
// reads source bytes from disk or resolves modules through the ambient filesystem.
function writeExport({ts, program, checker, options, files, relPath, prog, toolchain, out,
                      bytesOf, resolve, diagnostics}) {
  const fileIndex = new Map();
  files.forEach((sf, i) => fileIndex.set(sf, i + 1));
  const lines = ["TSX1", `TOOL typescript ${u16(ts.version)}`];
  if (toolchain) lines.push(`TOOLCHAIN ${u16(toolchain.source)} ${toolchain.integrity} ${u16(toolchain.tarball)}`);
  lines.push(`HOST node ${u16(process.version)}`);
  // the configuration that checked and accepted every file of this export (WG-6733); an export without a plan has none
  if (prog) lines.push(`PROGRAM ${u16(prog.unit)} ${prog.rank} ${prog.ranks}`);
  // the options that decide what the program means; paths are left out (they are machine-local)
  const optionKeys = ["target", "module", "moduleResolution", "strict", "allowJs", "checkJs", "skipLibCheck", "lib", "types", "jsx"];
  lines.push(`OPTIONS ${u16(JSON.stringify(optionKeys.filter((k) => k in options).map((k) => [k, options[k]])))}`);

  for (const sf of files) {
    const bytes = bytesOf(sf);
    const sha = crypto.createHash("sha256").update(bytes).digest("hex");
    lines.push(`FILE ${fileIndex.get(sf)} ${u16(relPath(sf.fileName))} ${sha} ${bytes.length}`);
  }

  // ---- types and symbols: interned in first-occurrence order -----------------------------------------------
  const typeIds = new Map();
  const typeLines = [];
  function typeId(t) {
    if (!t) return 0;
    let id = typeIds.get(t);
    if (id === undefined) {
      id = typeIds.size + 1;
      typeIds.set(t, id);
      const text = checker.typeToString(t, undefined, ts.TypeFormatFlags.NoTruncation | ts.TypeFormatFlags.InTypeAlias);
      typeLines.push(`TYPE ${id} ${u16(text)} ${t.flags}`);
    }
    return id;
  }
  // A symbol is exported by what it is, never by which checker object stands for it. The checker answers a property access
  // with the declared member or with an instantiated copy of it (the `Transient` flag), depending on which files it has
  // checked and in what order, and the copy has the same name and declaration: one SYM row per name, flags (without the
  // Transient bit) and declaration, so the export does not change with the order of the checks. The instantiation itself is
  // carried by the TYPE of each node, which does not depend on it.
  const symIds = new Map();
  const symByKey = new Map();
  const symLines = [];
  let symNoDecl = 0;
  function symbolId(s) {
    if (!s) return 0;
    let id = symIds.get(s);
    if (id === undefined) {
      const decl = s.valueDeclaration || (s.declarations && s.declarations[0]);
      const flags = s.flags & ~ts.SymbolFlags.Transient;
      const dsf = decl ? decl.getSourceFile() : null;
      const k = decl ? [s.getName(), flags, dsf.fileName, decl.getStart(dsf)].join("\0") : null;
      if (k !== null && symByKey.has(k)) { id = symByKey.get(k); symIds.set(s, id); return id; }
      id = symByKey.size + symNoDecl + 1;
      if (k !== null) symByKey.set(k, id); else symNoDecl += 1;
      symIds.set(s, id);
      const df = decl ? fileIndex.get(dsf) || 0 : 0;
      const dpos = decl ? decl.getStart(dsf) : 0;
      symLines.push(`SYM ${id} ${u16(s.getName())} ${flags} ${df} ${dpos}`);
      // the declaration file of a symbol declared outside the project's own files (WG-6643): a default library file
      // (`lib/<name>`), a file of an external package (`pkg/<path under node_modules>`), or another file (`file/<name>`)
      if (decl && df === 0) {
        const sf = decl.getSourceFile();
        const abs = path.posix.isAbsolute(sf.fileName) ? sf.fileName : path.resolve(sf.fileName).split(path.sep).join("/");
        const nm = abs.lastIndexOf("/node_modules/");
        const origin = program.isSourceFileDefaultLibrary(sf) ? "lib/" + path.basename(sf.fileName)
          : nm >= 0 ? "pkg/" + abs.slice(nm + "/node_modules/".length)
          : "file/" + path.basename(sf.fileName);
        symLines.push(`ORIGIN ${id} ${u16(origin)}`);
      }
    }
    return id;
  }

  // ---- nodes: pre-order, per file ------------------------------------------------------------------------
  // node flags the checker sets while it works (`TypeCached`: the node has a cached type) say what has been checked so far, not what
  // the node is: they are left out, so the export does not depend on the order of the checks or on a unit that shared the tree
  const checkerFlags = ts.NodeFlags.TypeCached || 0;
  const nodeLines = [];
  const importLines = [];
  let nodeCount = 0;
  // the canonical name of each kind: the enum has range aliases (FirstStatement, LastTemplateToken, ...) that share a
  // value with the real kind, so the alias names are skipped
  const kindNameOf = new Map();
  for (const name of Object.keys(ts.SyntaxKind)) {
    const v = ts.SyntaxKind[name];
    if (typeof v !== "number") continue;
    const alias = /^(First|Last)/.test(name);
    const cur = kindNameOf.get(v);
    if (cur === undefined || (cur.alias && !alias)) kindNameOf.set(v, { name, alias });
  }
  const kindName = (k) => kindNameOf.get(k).name;

  function visit(sf, fi, n, parent) {
    nodeCount += 1;
    const id = nodeCount;
    const start = n.getStart(sf);
    const end = n.getEnd();
    const lc = sf.getLineAndCharacterOfPosition(start);
    let sym = 0;
    let typ = 0;
    if (ts.isIdentifier(n)) sym = symbolId(checker.getSymbolAtLocation(n));
    // The name child retains the object's property symbol. Its parent records the
    // separate lexical binding read by {x} or written by ({x} = source).
    if (ts.isShorthandPropertyAssignment(n)) {
      sym = symbolId(checker.getShorthandAssignmentValueSymbol(n) || checker.getSymbolAtLocation(n.name));
    }
    if (ts.isExpression(n) || ts.isIdentifier(n)) typ = typeId(checker.getTypeAtLocation(n));
    nodeLines.push(
      `NODE ${fi} ${id} ${parent} ${kindName(n.kind)} ${start} ${end} ${lc.line + 1} ${lc.character + 1} ${n.flags & ~checkerFlags} ${sym} ${typ}`
    );
    if (ts.isStringLiteral(n) || ts.isNumericLiteral(n) || ts.isBigIntLiteral(n) || ts.isNoSubstitutionTemplateLiteral(n) || ts.isRegularExpressionLiteral(n) ||
        ts.isTemplateHead(n) || ts.isTemplateMiddle(n) || ts.isTemplateTail(n)) {
      nodeLines.push(`TEXT ${id} ${u16(n.text)} ${u16(n.getText(sf))}`);
    }
    // module references: an import, an export from, a require call or a dynamic import of a literal
    let literal;
    if ((ts.isImportDeclaration(n) || ts.isExportDeclaration(n)) && n.moduleSpecifier && ts.isStringLiteral(n.moduleSpecifier)) {
      literal = n.moduleSpecifier;
    } else if (ts.isCallExpression(n) && n.expression.kind === ts.SyntaxKind.ImportKeyword && n.arguments.length === 1 && ts.isStringLiteralLike(n.arguments[0])) {
      literal = n.arguments[0];
    }
    if (literal) {
      const spec = literal.text;
      const r = resolve(sf, literal);
      let target = "-";
      if (r && !r.isExternalLibraryImport && r.resolvedFileName) {
        const tf = program.getSourceFile(r.resolvedFileName);
        const ti = tf ? fileIndex.get(tf) : undefined;
        target = ti !== undefined ? `F${ti}` : `E${u16(path.basename(r.resolvedFileName))}`;
      } else if (r && r.isExternalLibraryImport) {
        target = `X${u16(spec)}`;
      } else {
        target = `U${u16(spec)}`;
      }
      importLines.push(`IMPORT ${fi} ${id} ${u16(spec)} ${target}`);
    }
    ts.forEachChild(n, (c) => visit(sf, fi, c, id));
  }

  T("ts.export.nodes", () => {
    for (const sf of files) {
      T("ts.export.file", () => {
        const before = nodeCount;
        tel.attr("path", relPath(sf.fileName));
        visit(sf, fileIndex.get(sf), sf, 0);
        tel.attr("nodes", nodeCount - before);
      });
    }
  }, true);

  // ---- diagnostics the checker still reports as warnings or suggestions ----------------------------------
  const diagLines = diagnostics(fileIndex);
  for (const part of [typeLines, symLines, nodeLines, importLines, diagLines]) for (const l of part) lines.push(l);
  lines.push("END");
  // a large program's export exceeds V8's maximum string length: write it in chunks
  const text = T("ts.export.write", () => {
    tel.attr("lines", lines.length);
    tel.attr("files", files.length);
    if (out === undefined) return lines.join("\n") + "\n";
    const fd = fs.openSync(out, "w");
    try {
      let buf = [], size = 0;
      for (const l of lines) {
        buf.push(l); size += l.length + 1;
        if (size > 1 << 24) { fs.writeSync(fd, buf.join("\n") + "\n"); buf = []; size = 0; }
      }
      if (buf.length) fs.writeSync(fd, buf.join("\n") + "\n");
    } finally { fs.closeSync(fd); }
  });
  return {text, nodeCount, types:typeLines.length, symbols:symLines.length};
}

/** Export the project compiler's already checked Program. No CLI flags, staging
 * directory or second compiler invocation participate in this path. */
function exportProgram(tools, result, outPath) {
  return T("ts.export.program", () => {
    const {program, files, manifest, relPath, resolve} = result.checkedExport(tools);
    const {text} = writeExport({
      ts:tools.ts, program, checker:program.getTypeChecker(), options:program.getCompilerOptions(),
      files, relPath, resolve, out:outPath, bytesOf:sf => Buffer.from(sf.text), diagnostics:() => [],
    });
    return {text, manifest};
  });
}

module.exports = {exportProgram};
if (require.main === module) main();
