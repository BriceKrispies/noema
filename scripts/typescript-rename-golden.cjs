// Independent reference, using only the pinned TypeScript language service and public compiler API.
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");

const [mode, project, compiler] = process.argv.slice(2);
const pin = require("../plugins/typescript/pins.json").typescript;
if (crypto.createHash("sha256").update(fs.readFileSync(compiler)).digest("hex") !== pin.files["lib/typescript.js"])
  throw Error("Compiler differs from the project pin");
const ts = require(compiler);
const root = path.resolve(project);
const rel = f => path.relative(root, f).split(path.sep).join("/");
const settings = path.join(root, "src/settings.ts");
const config = ts.readConfigFile(path.join(root, "tsconfig.json"), ts.sys.readFile);
if (config.error) throw Error(ts.flattenDiagnosticMessageText(config.error.messageText, "\n"));
const {fileNames, options, errors} = ts.parseJsonConfigFileContent(config.config, ts.sys, root);
if (errors.length) throw Error("Invalid project configuration");
const original = "weekendDays";
const renamed = "parseWeekendDays";
function declaration(file, name) {
  return file.statements.find(n => ts.isFunctionDeclaration(n) && n.name?.text === name).name;
}
function rename() {
  const host = {
    ...ts.sys, getCompilationSettings: () => options, getScriptFileNames: () => fileNames,
    getScriptVersion: () => "0", getCurrentDirectory: () => root,
    getDefaultLibFileName: ts.getDefaultLibFilePath,
    getScriptSnapshot(file) {
      const content = ts.sys.readFile(file);
      return content === undefined ? undefined : ts.ScriptSnapshot.fromString(content);
    }
  };
  const service = ts.createLanguageService(host);
  const before = service.getProgram().getSourceFile(settings);
  const pos = declaration(before, original).getStart(before);
  if (!service.getRenameInfo(settings, pos).canRename) throw Error("Rename refused");
  const locations = service.findRenameLocations(settings, pos, false, false, false);
  if (!locations?.length) throw Error("Missing reference edits");
  const byFile = new Map();
  for (const loc of locations) {
    if (!byFile.has(loc.fileName)) byFile.set(loc.fileName, []);
    byFile.get(loc.fileName).push(loc);
  }
  for (const [name, edits] of byFile) {
    let content = fs.readFileSync(name, "utf8");
    const bom = content.startsWith("\uFEFF") ? "\uFEFF" : "";
    content = content.slice(bom.length);
    for (const loc of edits.sort((a, b) => b.textSpan.start - a.textSpan.start)) {
      const { start, length } = loc.textSpan;
      if (content.slice(start, start + length) !== original) throw Error("Unexpected source span");
      content = content.slice(0, start) + (loc.prefixText ?? "") + renamed + (loc.suffixText ?? "") + content.slice(start + length);
    }
    fs.writeFileSync(name, bom + content);
  }
  service.dispose();
  return {locations: locations.length, changedFiles: byFile.size};
}
function snapshot() {
  const program = ts.createProgram(fileNames, options);
  const checker = program.getTypeChecker();
  const target = checker.getSymbolAtLocation(declaration(program.getSourceFile(settings), renamed));
  const calls = [];
  for (const file of program.getSourceFiles()) {
    if (file.isDeclarationFile || !rel(file.fileName).startsWith("src/")) continue;
    function visit(node) {
      if (ts.isCallExpression(node) && ts.isIdentifier(node.expression)) {
        const id = node.expression;
        const raw = checker.getSymbolAtLocation(id);
        const resolved = raw && (raw.flags & ts.SymbolFlags.Alias ? checker.getAliasedSymbol(raw) : raw);
        if (resolved === target || (resolved?.declarations?.length && id.text.startsWith("weekendDay"))) {
          const p = file.getLineAndCharacterOfPosition(id.getStart(file));
          calls.push([rel(file.fileName), p.line + 1, p.character + 1, id.text, resolved === target ? "target" : "other"]);
        }
      }
      ts.forEachChild(node, visit);
    }
    visit(file);
  }
  const emitted = {};
  const emit = program.emit(undefined, (name, content, bom) => {
    emitted[rel(name)] = crypto.createHash("sha256").update((bom ? "\uFEFF" : "") + content).digest("hex");
  });
  const diagnostics = [...ts.getPreEmitDiagnostics(program), ...emit.diagnostics].map(d => [
    d.code, d.category, d.file && rel(d.file.fileName), d.start, d.length, ts.flattenDiagnosticMessageText(d.messageText, "\n")
  ]);
  return {compiler: ts.version, roots: fileNames.map(rel).sort(), calls: calls.sort(), diagnostics, emitted, emitSkipped: emit.emitSkipped};
}
if (mode === "rename") {
  const edit = rename();
  console.log(JSON.stringify({edit, snapshot: snapshot()}));
} else if (mode === "snapshot") {
  console.log(JSON.stringify(snapshot()));
} else throw Error("Expected rename or snapshot");
