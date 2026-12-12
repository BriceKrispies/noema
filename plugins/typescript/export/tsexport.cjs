"use strict";
// TypeScript checker export (WG-6541): the checked program of one tsconfig, written as a stable line format
// (`TSX1`, see plugins/typescript/TypeScriptPlugin/Export.lean). Runs under node with the pinned typescript
// package (`--tslib DIR`, the directory holding typescript.js) and writes one file. Nothing is downloaded.
//
// usage: node tsexport.cjs --tslib DIR --project TSCONFIG --out FILE [--deps FILE]
//
// --deps FILE also writes `sha256 TAB path` for every input of the checked program outside node_modules and the
// default library (its source files, the tsconfig and the configs it extends or references), paths relative to the
// project directory: what an incremental ingest compares to decide whether the project must be exported again.
//
// Every text field is hex: lowercase hex of the UTF-16 code units, four digits per unit, so lone surrogates
// survive. Numbers are decimal. Ids are 1-based per record kind, assigned in traversal order, so exporting the
// same program twice gives identical bytes.
const fs = require("fs");
const path = require("path");
const crypto = require("crypto");

function flag(name) {
  const i = process.argv.indexOf(name);
  if (i < 0 || i + 1 >= process.argv.length) throw new Error("missing " + name);
  return process.argv[i + 1];
}

const tslib = path.resolve(flag("--tslib"));
const project = path.resolve(flag("--project"));
const out = path.resolve(flag("--out"));
const ts = require(path.join(tslib, "typescript.js"));
const depsIdx = process.argv.indexOf("--deps");
const depsOut = depsIdx >= 0 ? path.resolve(flag("--deps")) : null;

function u16(s) {
  let r = "";
  for (let i = 0; i < s.length; i++) r += s.charCodeAt(i).toString(16).padStart(4, "0");
  return r;
}
function relPath(abs) {
  return path.relative(path.dirname(project), abs).split(path.sep).join("/");
}

// ---- program -------------------------------------------------------------------------------------------
const fatal = (d) => { throw new Error("tsconfig: " + ts.flattenDiagnosticMessageText(d.messageText, "\n")); };
const parsed = ts.getParsedCommandLineOfConfigFile(project, {}, {
  ...ts.sys, onUnRecoverableConfigFileDiagnostic: fatal,
});
if (!parsed) throw new Error("tsconfig did not parse");
// nothing is emitted, so the emit layout of a project-reference build (rootDir, composite) must not make errors
const options = { ...parsed.options, rootDir: undefined, composite: false, incremental: false, tsBuildInfoFile: undefined };
// a referenced project's sources are checked here, not its built .d.ts, so the ambient declarations of a referenced
// project whose sources the program pulls in (e.g. `declare module "*.css?inline"`) must be in it, as they are when
// `tsc -b` checks that project; the ambients of projects the program does not reach stay out (they may clash)
function referencedProjects(cmd, seen) {
  const outs = [];
  for (const ref of cmd.projectReferences || []) {
    const cfg = ts.resolveProjectReferencePath(ref);
    if (seen.has(cfg) || !fs.existsSync(cfg)) continue;
    seen.add(cfg);
    const sub = ts.getParsedCommandLineOfConfigFile(cfg, {}, { ...ts.sys, onUnRecoverableConfigFileDiagnostic: fatal });
    if (!sub) continue;
    outs.push(sub, ...referencedProjects(sub, seen));
  }
  return outs;
}
const ownRoots = new Set(parsed.fileNames.map((f) => path.resolve(f)));
const program0 = ts.createProgram({ rootNames: [...ownRoots], options });
const reached = new Set(program0.getSourceFiles().map((sf) => path.resolve(sf.fileName)));
const ambientRoots = new Set();
for (const sub of referencedProjects(parsed, new Set([project]))) {
  const files = sub.fileNames.map((f) => path.resolve(f));
  if (!files.some((f) => !f.endsWith(".d.ts") && reached.has(f))) continue;
  for (const f of files) if (f.endsWith(".d.ts") && !ownRoots.has(f)) ambientRoots.add(f);
}
const program = ambientRoots.size === 0 ? program0
  : ts.createProgram({ rootNames: [...ownRoots, ...ambientRoots], options, oldProgram: program0 });
const checker = program.getTypeChecker();
const projectDir = path.dirname(project);
const diags = ts.getPreEmitDiagnostics(program);

// the checked program must be clean: a file with errors is not an export of a program that builds
const errors = diags.filter((d) => d.category === ts.DiagnosticCategory.Error);
if (errors.length > 0) {
  const d = errors[0];
  let at = "";
  if (d.file && d.start !== undefined) {
    const { line, character } = d.file.getLineAndCharacterOfPosition(d.start);
    at = ` at ${path.relative(path.dirname(project), d.file.fileName).split(path.sep).join("/")}:${line + 1}:${character + 1}`;
  }
  throw new Error(`checker reports ${errors.length} error(s); first${at}: ${ts.flattenDiagnosticMessageText(d.messageText, "\n")}`);
}

if (depsOut) {
  const configs = [project];
  const addConfig = (cmd) => {
    const cf = cmd.options.configFile;
    for (const e of (cf && cf.extendedSourceFiles) || []) configs.push(path.resolve(e));
  };
  addConfig(parsed);
  const seenRefs = new Set([project]);
  const walkRefs = (cmd) => {
    for (const ref of cmd.projectReferences || []) {
      const cfg = ts.resolveProjectReferencePath(ref);
      if (seenRefs.has(cfg) || !fs.existsSync(cfg)) continue;
      seenRefs.add(cfg);
      configs.push(cfg);
      const sub = ts.getParsedCommandLineOfConfigFile(cfg, {}, { ...ts.sys, onUnRecoverableConfigFileDiagnostic: fatal });
      if (sub) { addConfig(sub); walkRefs(sub); }
    }
  };
  walkRefs(parsed);
  const inputs = [...new Set([
    ...program.getSourceFiles().filter((sf) => !program.isSourceFileDefaultLibrary(sf)).map((sf) => path.resolve(sf.fileName)),
    ...configs.map((c) => path.resolve(c)),
  ])].filter((abs) => !abs.includes(`${path.sep}node_modules${path.sep}`) && fs.existsSync(abs));
  const rows = inputs
    .map((abs) => `${crypto.createHash("sha256").update(fs.readFileSync(abs)).digest("hex")}\t${relPath(abs)}`)
    .sort();
  fs.writeFileSync(depsOut, rows.map((r) => r + "\n").join(""));
}

// the files of the project: its own sources (not the default library, not node_modules, not declarations
// of another package)
const files = program
  .getSourceFiles()
  .filter((sf) => !program.isSourceFileDefaultLibrary(sf) && !program.isSourceFileFromExternalLibrary(sf))
  .filter((sf) => {
    const abs = path.resolve(sf.fileName);
    // a referenced project's ambient declarations are checked with the program but are that project's files
    return abs.startsWith(projectDir + path.sep) && !abs.includes(`${path.sep}node_modules${path.sep}`) && !ambientRoots.has(abs);
  })
  .sort((a, b) => (relPath(a.fileName) < relPath(b.fileName) ? -1 : relPath(a.fileName) > relPath(b.fileName) ? 1 : 0));

const fileIndex = new Map();
files.forEach((sf, i) => fileIndex.set(sf, i + 1));

const lines = [];
lines.push("TSX1");
lines.push(`TOOL typescript ${u16(ts.version)}`);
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

for (const sf of files) visit(sf, fileIndex.get(sf), sf, 0);

// ---- diagnostics the checker still reports as warnings or suggestions ----------------------------------
const diagLines = [];
for (const d of diags) {
  const fi = d.file ? fileIndex.get(d.file) || 0 : 0;
  const pos = d.start === undefined ? 0 : d.start;
  diagLines.push(`DIAG ${fi} ${d.code} ${pos} ${d.category} ${u16(ts.flattenDiagnosticMessageText(d.messageText, "\n"))}`);
}

for (const part of [typeLines, symLines, nodeLines, importLines, diagLines]) for (const l of part) lines.push(l);
lines.push("END");
// a large program's export exceeds V8's maximum string length: write it in chunks
const fd = fs.openSync(out, "w");
let buf = [], size = 0;
for (const l of lines) {
  buf.push(l); size += l.length + 1;
  if (size > 1 << 24) { fs.writeSync(fd, buf.join("\n") + "\n"); buf = []; size = 0; }
}
if (buf.length) fs.writeSync(fd, buf.join("\n") + "\n");
fs.closeSync(fd);
process.stdout.write(`exported ${files.length} files, ${nodeCount} nodes, ${typeLines.length} types, ${symLines.length} symbols\n`);
