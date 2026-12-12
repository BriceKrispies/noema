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
//   --plan-out: the programs of the project (WG-6725, WG-6733), as its build finds them: every tsconfig*.json in the
//     directory of a workspace package inside the project (pnpm-workspace.yaml, package.json `workspaces`) and every
//     project reference, the most specific first (the deeper directory, then the configuration with fewer files),
//     then the project's own tsconfig. Each source file belongs to the first program that names it as a root; the
//     project's own program takes every file of the project no other program claimed.
//   --plan/--program: export program N of a plan: its own files, with every path relative to the project's directory.
//
// A file the checker rejects is refused by name (WG-6725): it is left out of the export and its errors are written to
// `<out>.refused.tsv` (path, line, column, code, message), with the program's own errors (no file) as path `-`. Every
// other file of the program is exported.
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
  const addRefs = (file) => {
    const pc = readConfig(file);
    for (const r of (pc && pc.projectReferences) || []) {
      let f = path.resolve(r.path);
      if (fs.existsSync(f) && fs.statSync(f).isDirectory()) f = path.join(f, "tsconfig.json");
      if (fs.existsSync(f) && !seen.has(key(f)) && key(f) !== key(rootProject)) { seen.add(key(f)); configs.push(f); addRefs(f); }
    }
  };
  // every tsconfig*.json of a workspace package's directory is a candidate program (WG-6733): a package commonly
  // builds its sources and its tests with different configurations
  for (const d of workspaceDirs(repo)) {
    for (const n of fs.readdirSync(d).filter((n) => /^tsconfig.*\.json$/i.test(n)).sort()) {
      const f = path.join(d, n);
      if (inBase(f) && fs.statSync(f).isFile() && key(f) !== key(rootProject) && !seen.has(key(f))) { seen.add(key(f)); configs.push(f); addRefs(f); }
    }
  }
  addRefs(rootProject);
  // the most specific program first: a deeper directory claims its files before an enclosing one, and in one
  // directory the configuration that includes fewer files claims them before a broader one
  const size = new Map(configs.map((f) => { const pc = readConfig(f); return [f, pc ? pc.fileNames.length : 0]; }));
  configs.sort((a, b) => path.dirname(b).split(path.sep).length - path.dirname(a).split(path.sep).length
    || size.get(a) - size.get(b) || (a < b ? -1 : a > b ? 1 : 0));
  configs.push(rootProject);
  const claimed = new Set();
  const all = configs.map((f, i) => {
    const pc = readConfig(f);
    const mine = [];
    if (i < configs.length - 1) {
      for (const r of (pc && pc.fileNames) || []) {
        const abs = path.resolve(r);
        if (inBase(abs) && !claimed.has(key(abs))) { claimed.add(key(abs)); mine.push(path.relative(baseDir, abs).split(path.sep).join("/")); }
      }
    }
    return { tsconfig: path.relative(baseDir, f).split(path.sep).join("/"), files: i < configs.length - 1 ? mine.sort() : null };
  });
  // a configuration whose files were all claimed by more specific ones is no program of its own
  const programs = all.filter((p) => p.files === null || p.files.length > 0);
  fs.writeFileSync(outFile, JSON.stringify({ base: ".", programs }, null, 1) + "\n");
  process.stdout.write(programs.map((p, i) => `PROGRAM ${i} ${p.tsconfig} ${p.files ? p.files.length + " files" : "the rest"}`).join("\n") + "\n");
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
/** Is `abs` a file this run exports?  Without a plan, every project file; with one, the program's own files, or for the
 * last program (the project's tsconfig) every project file no earlier program claimed. */
const exportsFile = (() => {
  if (!planDoc) return () => true;
  const progs = planDoc.programs;
  if (progs[programNo].files) {
    const own = new Set(progs[programNo].files.map((f) => key(path.join(baseDir, f))));
    return (abs) => own.has(key(abs));
  }
  const other = new Set(progs.flatMap((p) => (p.files || []).map((f) => key(path.join(baseDir, f)))));
  return (abs) => !other.has(key(abs));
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
tel.attr("root_files", parsed.fileNames.length);
// createProgram reads and parses every file the roots reach (module resolution included)
const program = T("ts.program", () => {
  const p = ts.createProgram({ rootNames: parsed.fileNames, options });
  tel.attr("source_files", p.getSourceFiles().length);
  return p;
}, true);
const checker = T("ts.checker", () => program.getTypeChecker(), true);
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
const diags = T("ts.diagnostics", () => ts.getPreEmitDiagnostics(program), true);

// a file the checker rejects is refused by name (WG-6725): its errors go to `<out>.refused.tsv`, and the file is left
// out of the export; the program's own errors (an option, a missing type library: no file) are written there too
const errors = diags.filter((d) => d.category === ts.DiagnosticCategory.Error);
if (tel.on) {
  // the errors by code, and the modules that do not resolve (TS2307), as counters: what the program lacks
  for (const d of errors) {
    if (d.file && !exportsFile(path.resolve(d.file.fileName))) continue;
    tel.count("ts.error TS" + d.code, 1);
    if (d.code === 2307) {
      const m = /'([^']+)'/.exec(ts.flattenDiagnosticMessageText(d.messageText, "\n"));
      if (m) tel.count("ts.missing-module " + m[1], 1);
    }
  }
}
const refused = new Set();
{
  const rows = [];
  for (const e of errors) {
    if (e.file && !exportsFile(path.resolve(e.file.fileName))) continue;
    let where = "-\t0\t0";
    if (e.file) {
      refused.add(e.file);
      const lc = e.start !== undefined ? e.file.getLineAndCharacterOfPosition(e.start) : { line: -1, character: -1 };
      where = `${relPath(e.file.fileName)}\t${lc.line + 1}\t${lc.character + 1}`;
    }
    rows.push(`${where}\tTS${e.code}\t${ts.flattenDiagnosticMessageText(e.messageText, " ").replace(/[\t\r\n]+/g, " ")}`);
  }
  if (rows.length > 0 || fs.existsSync(out + ".refused.tsv")) fs.writeFileSync(out + ".refused.tsv", rows.length ? rows.join("\n") + "\n" : "");
  tel.attr("refused_files", refused.size);
  tel.attr("program_errors", errors.filter((e) => !e.file).length);
  if (tel.on) for (const sf of refused) {
    const first = errors.find((e) => e.file === sf);
    tel.count("ts.refused-file TS" + first.code, 1);
  }
}

// the files of the project: its own sources (not the default library, not node_modules, not declarations
// of another package)
const files = program
  .getSourceFiles()
  .filter((sf) => !program.isSourceFileDefaultLibrary(sf) && !program.isSourceFileFromExternalLibrary(sf))
  .filter((sf) => {
    const abs = path.resolve(sf.fileName);
    return inBase(abs) && exportsFile(abs) && !refused.has(sf);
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
const diagLines = [];
for (const d of diags) {
  // the diagnostics of the exported files and of the program; a refused or another program's file is not exported
  if (d.file && !fileIndex.has(d.file) && inBase(path.resolve(d.file.fileName))) continue;
  const fi = d.file ? fileIndex.get(d.file) || 0 : 0;
  const pos = d.start === undefined ? 0 : d.start;
  diagLines.push(`DIAG ${fi} ${d.code} ${pos} ${d.category} ${u16(ts.flattenDiagnosticMessageText(d.messageText, "\n"))}`);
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
