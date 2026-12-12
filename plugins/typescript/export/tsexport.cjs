"use strict";
// TypeScript checker export (WG-6541): the checked program of one tsconfig, written as a stable line format
// (`TSX1`, see plugins/typescript/TypeScriptPlugin/Export.lean). Runs under node with the typescript
// package of `--tslib DIR` (the directory holding typescript.js): the pinned one, or the version the repository declares,
// from the verified store of toolchain.cjs (WG-6726). Writes one file; nothing is downloaded here.
//
// usage: node tsexport.cjs --tslib DIR --project TSCONFIG --out FILE [--toolchain RESOLVED.json]
//                           [--plan PLAN.json --program N]
//        node tsexport.cjs --tslib DIR --project TSCONFIG --repo DIR --plan-out PLAN.json
//   --toolchain: the file `toolchain.cjs resolve` wrote; a declared compiler is then recorded as a TOOLCHAIN line
//   --plan-out: the programs of the project (WG-6725, WG-6733), as its build finds them: every tsconfig*.json of the
//     project's directory and of each workspace package's directory inside it (pnpm-workspace.yaml, package.json
//     `workspaces`), and every project reference. Each file is tried with the configurations that include it, the most
//     specific first (the deepest directory, then the fewest files, then name order), each passing on what it rejects.
//   --plan/--program [--prior RETRY.tsv]: export program N of a plan: its own files, with every path relative to the
//     project's directory; a later configuration of a tie group checks only the files in the previous one's retry list.
//
// A file the checker rejects is refused by name (WG-6725): it is left out of the export and its errors are written to
// `<out>.refused.tsv` (path, line, column, code, message, and in a plan the configuration), with the program's own errors
// (no file) as path `-`. In a tie group the files a configuration rejects go to `<out>.retry.tsv` for the next one, and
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
  const info = configs.map((f) => {
    const pc = readConfig(f);
    const files = ((pc && pc.fileNames) || []).map((x) => path.resolve(x)).filter(inBase);
    return { f, name: rel(f), depth: path.dirname(f).split(path.sep).length, count: files.length, files };
  });
  // each file is tried with the configurations that include it, the most specific first: the deepest directory, then
  // the fewest files, then (a tie) name order. A file a configuration rejects is passed to the next one, through the less
  // specific levels up to the project's directory; the files with the same chain form a group
  const specific = (x, y) => y.depth - x.depth || x.count - y.count || (x.name < y.name ? -1 : x.name > y.name ? 1 : 0);
  const byFile = new Map();
  for (const c of info) for (const abs of c.files) {
    const k = key(abs);
    if (!byFile.has(k)) byFile.set(k, { rel: rel(abs), best: [] });
    byFile.get(k).best.push(c);
  }
  const groups = new Map();
  for (const e of byFile.values()) {
    const tie = e.best.slice().sort(specific);
    const g = tie.map((c) => c.name).join("\n");
    if (!groups.has(g)) groups.set(g, { tie, files: [] });
    groups.get(g).files.push(e.rel);
  }
  const order = [...groups.entries()].sort(([ka, a], [kb, b]) => b.tie[0].depth - a.tie[0].depth
    || a.tie[0].count - b.tie[0].count || (ka < kb ? -1 : ka > kb ? 1 : 0));
  const programs = order.flatMap(([, g], gi) => g.tie.map((c, r) =>
    ({ tsconfig: c.name, group: gi, rank: r, ranks: g.tie.length, files: g.files.sort() })));
  fs.writeFileSync(outFile, JSON.stringify({ base: ".", programs }, null, 1) + "\n");
  process.stdout.write(programs.map((p, i) => `PROGRAM ${i} ${p.tsconfig} ${p.files.length} files rank ${p.rank}/${p.ranks}`).join("\n") + "\n");
}
if (opt("--plan-out")) {
  T("ts.plan", () => plan(path.resolve(flag("--repo")), path.resolve(opt("--plan-out"))), true);
  tel.end(root);
  process.exit(0);
}

// the program this run exports: the project's tsconfig, or program N of a plan, and the files it exports
const planFile = opt("--plan");
const planDoc = planFile ? JSON.parse(fs.readFileSync(planFile, "utf8")) : null;
const programNo = planDoc ? Number(flag("--program")) : 0;
if (planDoc && !(programNo >= 0 && programNo < planDoc.programs.length)) throw new Error("no program " + programNo + " in the plan");
const project = planDoc ? path.resolve(baseDir, planDoc.programs[programNo].tsconfig) : rootProject;
const prog = planDoc ? planDoc.programs[programNo] : null;
// a later configuration of a tie group checks only the files the earlier ones rejected (`--prior`: the previous one's
// `<out>.retry.tsv`), and carries their diagnostics on
const priorRows = (() => {
  if (!prog || prog.rank === 0) return null;
  const f = opt("--prior");
  if (!f) throw new Error("program " + programNo + " is a later configuration of a tie group: --prior is required");
  return fs.existsSync(f) ? fs.readFileSync(f, "utf8").split("\n").filter((l) => l !== "") : [];
})();
/** Is `abs` a file this run exports?  Without a plan, every project file; with one, the program's own files (in a later
 * configuration of a tie group, those the earlier ones rejected). */
let ownKeys = null;
const exportsFile = (() => {
  if (!prog) return () => true;
  let own = prog.files;
  if (priorRows) { const p = new Set(priorRows.map((l) => l.split("\t")[0])); own = own.filter((f) => p.has(f)); }
  const set = new Set(own.map((f) => key(path.join(baseDir, f))));
  ownKeys = set;
  return (abs) => set.has(key(abs));
})();
const out = path.resolve(flag("--out"));
tel.attr("program", path.relative(baseDir, project).split(path.sep).join("/"));

function u16(s) {
  let r = "";
  for (let i = 0; i < s.length; i++) r += s.charCodeAt(i).toString(16).padStart(4, "0");
  return r;
}
function relPath(abs) {
  return path.relative(baseDir, abs).split(path.sep).join("/");
}

// ---- program -------------------------------------------------------------------------------------------
const fatal = (d) => { throw new Error("tsconfig: " + ts.flattenDiagnosticMessageText(d.messageText, "\n")); };
const parsed = T("ts.config", () => ts.getParsedCommandLineOfConfigFile(project, {}, {
  ...ts.sys, onUnRecoverableConfigFileDiagnostic: fatal,
}));
if (!parsed) throw new Error("tsconfig did not parse");
// nothing is emitted, so the emit layout of a project-reference build (rootDir, composite) must not make errors
const options = { ...parsed.options, rootDir: undefined, composite: false, incremental: false, tsBuildInfoFile: undefined };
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
const rootNames = [...new Set([...parsed.fileNames, ...referencedAmbients(parsed, new Set([project]))])];
tel.attr("root_files", rootNames.length);
// WG-6761: a program whose roots and options are those of one this ingest has already checked (the same configuration in
// another group of the plan, or one that differs from it in name only) is the same program, and it rejects the same files
// with the same errors. Each checked program leaves its signature, every error it found and the diagnostics of its
// program-level and external files in `check-<signature>.json` beside the export; a program whose files were all rejected
// there exports nothing, so it reads that file instead of reading, parsing and checking the whole program again. A program
// with a file the earlier check accepted still checks, as before.
const sigOf = () => crypto.createHash("sha256").update(JSON.stringify({
  ts: ts.version, lib: tslib, roots: rootNames.slice().sort(),
  options: Object.fromEntries(Object.entries(options).filter(([k]) => k !== "configFilePath").sort(([a], [b]) => (a < b ? -1 : 1))),
  parseErrors: (parsed.errors || []).map((d) => d.code + ":" + ts.flattenDiagnosticMessageText(d.messageText, "\n")),
  references: (parsed.projectReferences || []).map((r) => r.path),
})).digest("hex");
const signature = sigOf();
const checkFile = path.join(path.dirname(out), "check-" + signature.slice(0, 32) + ".json");
const sharedCheck = (() => {
  if (!prog || !ownKeys || ownKeys.size === 0 || !fs.existsSync(checkFile)) return null;
  const c = JSON.parse(fs.readFileSync(checkFile, "utf8"));
  if (c.signature !== signature || !c.shareable) return null;
  const rejectedKeys = new Set(c.errors.filter((e) => e.file !== null).map((e) => key(path.resolve(baseDir, e.file))));
  for (const k of ownKeys) if (!rejectedKeys.has(k)) return null;
  return c;
})();
let program, checker, errors, diags, savedErrors = null, savedDiags = null;
if (sharedCheck) {
  tel.attr("shared_check", 1);
  savedErrors = sharedCheck.errors; savedDiags = sharedCheck.diags;
  // every file this run is asked to check was rejected by the identical program before: its errors are those rows
  errors = [];
  diags = [];
} else {
// createProgram reads and parses every file the roots reach (module resolution included)
program = T("ts.program", () => {
  const p = ts.createProgram({ rootNames, options });
  tel.attr("source_files", p.getSourceFiles().length);
  return p;
}, true);
checker = T("ts.checker", () => program.getTypeChecker(), true);
// the checker, file by file: the syntactic and semantic diagnostics are cached by the program, so the pre-emit
// diagnostics below answer from that cache (the same diagnostics, in the same order) and each file's check is timed
T("ts.check", () => {
  for (const sf of program.getSourceFiles()) {
    if (program.isSourceFileDefaultLibrary(sf)) continue;
    T("ts.check.file", () => {
      tel.attr("path", sf.fileName);
      tel.attr("chars", sf.text.length);
      program.getSyntacticDiagnostics(sf);
      program.getSemanticDiagnostics(sf);
    });
  }
}, true);
diags = T("ts.diagnostics", () => ts.getPreEmitDiagnostics(program), true);
errors = diags.filter((d) => d.category === ts.DiagnosticCategory.Error);
}
// the files of the project: its own sources (not the default library, not node_modules, not declarations
// o
// a file the checker rejects is refused by name (WG-6725): its errors go to `<out>.refused.tsv`, and the file is left
// out of the export; the program's own errors (an option, a missing type library: no file) are written there too.
// `entries` is every error of the program, whoever's file it is; this run keeps those of the files it exports
const entries = savedErrors || errors.map((e) => {
  let where = "-\t0\t0";
  if (e.file) {
    const lc = e.start !== undefined ? e.file.getLineAndCharacterOfPosition(e.start) : { line: -1, character: -1 };
    where = `${relPath(e.file.fileName)}\t${lc.line + 1}\t${lc.character + 1}`;
  }
  return { file: e.file ? relPath(e.file.fileName) : null, code: e.code, text: ts.flattenDiagnosticMessageText(e.messageText, "\n"),
    row: `${where}\tTS${e.code}\t${ts.flattenDiagnosticMessageText(e.messageText, " ").replace(/[\t\r\n]+/g, " ")}` };
});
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
    const mine = rows.map((r) => r + "\t" + prog.tsconfig);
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
  tel.attr("program_errors", mine0.filter((e) => e.file === null).length);
  if (tel.on) for (const rel of refusedRel) {
    const first = mine0.find((e) => e.file === rel);
    tel.count("ts.refused-file TS" + first.code, 1);
  }
}

// the files of the project: its own sources (not the default library, not node_modules, not declarations
// of another package)
const files = (program ? program.getSourceFiles() : [])
  .filter((sf) => !program.isSourceFileDefaultLibrary(sf) && !program.isSourceFileFromExternalLibrary(sf))
  .filter((sf) => {
    const abs = path.resolve(sf.fileName);
    return inBase(abs) && exportsFile(abs) && !refusedRel.has(relPath(sf.fileName));
  })
  .sort((a, b) => (relPath(a.fileName) < relPath(b.fileName) ? -1 : relPath(a.fileName) > relPath(b.fileName) ? 1 : 0));

const fileIndex = new Map();
files.forEach((sf, i) => fileIndex.set(sf, i + 1));

const lines = [];
lines.push("TSX1");
lines.push(`TOOL typescript ${u16(ts.version)}`);
// the declared compiler's provenance (WG-6726): where the version was declared, its integrity and its tarball. The
// pinned compiler writes no such line, so the exports it makes stay as they were.
{
  const i = process.argv.indexOf("--toolchain");
  const tc = i >= 0 ? JSON.parse(fs.readFileSync(process.argv[i + 1], "utf8")) : null;
  if (tc && tc.source !== "pinned") {
    if (tc.version !== ts.version) throw new Error(`toolchain: resolved ${tc.version} but loaded ${ts.version}`);
    lines.push(`TOOLCHAIN ${u16(tc.source)} ${tc.integrity} ${u16(tc.tarball)}`);
  }
}
lines.push(`HOST node ${u16(process.version)}`);
// the configuration that checked and accepted every file of this export (WG-6733); an export without a plan has none
if (prog) lines.push(`PROGRAM ${u16(prog.tsconfig)} ${prog.rank} ${prog.ranks}`);
// the options that decide what the program means; paths are left out (they are machine-local)
const optionKeys = ["target", "module", "moduleResolution", "strict", "allowJs", "checkJs", "skipLibCheck", "lib", "types", "jsx"];
lines.push(`OPTIONS ${u16(JSON.stringify(optionKeys.filter((k) => k in options).map((k) => [k, options[k]])))}`);

for (const sf of files) {
  const bytes = fs.readFileSync(sf.fileName);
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
const symIds = new Map();
const symLines = [];
function symbolId(s) {
  if (!s) return 0;
  let id = symIds.get(s);
  if (id === undefined) {
    id = symIds.size + 1;
    symIds.set(s, id);
    const decl = s.valueDeclaration || (s.declarations && s.declarations[0]);
    const df = decl ? fileIndex.get(decl.getSourceFile()) || 0 : 0;
    const dpos = decl ? decl.getStart(decl.getSourceFile()) : 0;
    symLines.push(`SYM ${id} ${u16(s.getName())} ${s.flags} ${df} ${dpos}`);
    // the declaration file of a symbol declared outside the project's own files (WG-6643): a default library file
    // (`lib/<name>`), a file of an external package (`pkg/<path under node_modules>`), or another file (`file/<name>`)
    if (decl && df === 0) {
      const sf = decl.getSourceFile();
      const abs = path.resolve(sf.fileName).split(path.sep).join("/");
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
  if (ts.isExpression(n) || ts.isIdentifier(n)) typ = typeId(checker.getTypeAtLocation(n));
  nodeLines.push(
    `NODE ${fi} ${id} ${parent} ${kindName(n.kind)} ${start} ${end} ${lc.line + 1} ${lc.character + 1} ${n.flags} ${sym} ${typ}`
  );
  if (ts.isStringLiteral(n) || ts.isNumericLiteral(n) || ts.isBigIntLiteral(n) || ts.isNoSubstitutionTemplateLiteral(n) || ts.isRegularExpressionLiteral(n) ||
      ts.isTemplateHead(n) || ts.isTemplateMiddle(n) || ts.isTemplateTail(n)) {
    nodeLines.push(`TEXT ${id} ${u16(n.text)} ${u16(n.getText(sf))}`);
  }
  // module references: an import, an export from, a require call or a dynamic import of a literal
  let spec = null;
  if ((ts.isImportDeclaration(n) || ts.isExportDeclaration(n)) && n.moduleSpecifier && ts.isStringLiteral(n.moduleSpecifier)) {
    spec = n.moduleSpecifier.text;
  } else if (ts.isCallExpression(n) && n.expression.kind === ts.SyntaxKind.ImportKeyword && n.arguments.length === 1 && ts.isStringLiteralLike(n.arguments[0])) {
    spec = n.arguments[0].text;
  }
  if (spec !== null) {
    const r = ts.resolveModuleName(spec, sf.fileName, options, ts.sys).resolvedModule;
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
const diagLine = (d, fi) => {
  const pos = d.start === undefined ? 0 : d.start;
  return `DIAG ${fi} ${d.code} ${pos} ${d.category} ${u16(ts.flattenDiagnosticMessageText(d.messageText, "\n"))}`;
};
const diagLines = [];
for (const d of diags) {
  // the diagnostics of the exported files and of the program; a refused or another program's file is not exported
  if (d.file && !fileIndex.has(d.file) && inBase(path.resolve(d.file.fileName))) continue;
  diagLines.push(diagLine(d, d.file ? fileIndex.get(d.file) || 0 : 0));
}
if (savedDiags) for (const l of savedDiags) diagLines.push(l);
// what a later configuration with the same roots and options reads (WG-6761): the program's errors, and the diagnostic
// lines an export of none of its files has. A diagnostic of a configuration file is not shared: it names the file.
if (prog) {
  const own = savedDiags || diags.filter((d) => !d.file || !inBase(path.resolve(d.file.fileName))).map((d) => diagLine(d, 0));
  if (!sharedCheck) fs.writeFileSync(checkFile, JSON.stringify({ signature, shareable: !entries.some((e) => e.file !== null && e.file.endsWith(".json")),
    errors: entries, diags: own }) + "\n");
}

for (const part of [typeLines, symLines, nodeLines, importLines, diagLines]) for (const l of part) lines.push(l);
lines.push("END");
// a large program's export exceeds V8's maximum string length: write it in chunks
const wspan = tel.begin("ts.export.write");
const fd = fs.openSync(out, "w");
let buf = [], size = 0;
for (const l of lines) {
  buf.push(l); size += l.length + 1;
  if (size > 1 << 24) { fs.writeSync(fd, buf.join("\n") + "\n"); buf = []; size = 0; }
}
if (buf.length) fs.writeSync(fd, buf.join("\n") + "\n");
fs.closeSync(fd);
tel.attr("lines", lines.length);
tel.attr("files", files.length);
tel.end(wspan);
tel.end(root);
process.stdout.write(`exported ${files.length} files, ${nodeCount} nodes, ${typeLines.length} types, ${symLines.length} symbols\n`);
