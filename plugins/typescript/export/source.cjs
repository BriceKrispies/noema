"use strict";
// Called only after the launcher verifies this compiler package. All paths
// visible to its CompilerHost are virtual. Neither checking nor emit loads a
// project module as JavaScript.
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");
const vm = require("node:vm");
const {wrap} = require("node:module");
const libDir = process.argv[1];
const hash = text => crypto.createHash("sha256").update(text).digest("hex");
const utf16 = text => Buffer.from(text, "utf16le").toString("hex");
const compiler = path.join(libDir, "typescript.js");
if (hash(fs.readFileSync(compiler)) !== "a7c60341ad521ea4212d623efa39e6bf3650dd6cf9626693d317a08abee1e23a")
  throw Error("unexpected compiler content");
const ts = require(compiler);
// The launcher embeds the same TSX1 writer as the project CLI. The host
// supplies data only. Output and module resolution never touch disk here.
const writeExport = checkedWriter({crypto, path, T: (_name, f) => f(), tel: {attr() {}},
  u16(s) {
    let out = "";
    for (let i = 0; i < s.length; i++) out += s.charCodeAt(i).toString(16).padStart(4, "0");
    return out;
  }});
if (ts.version !== "5.0.2" || process.versions.node !== "24.15.0") throw Error("wrong toolchain");
const standard = new Map();
let manifest = "";
for (const name of fs.readdirSync(libDir).filter(n => /^lib(?:\.[a-z0-9.]+)?\.d\.ts$/.test(n)).sort()) {
  const raw = fs.readFileSync(path.join(libDir, name));
  manifest += name + " " + hash(raw) + "\n";
  standard.set("/tslib/" + name, raw.toString("utf8"));
}
if (hash(manifest) !== "7308828cb3f766ff38da179274ffd579ddf5e365b3fa4f4f7ca6a29bb7eb9a80")
  throw Error("unexpected standard library");
const spelling = Object.create(null);
const kindName = kind => String(kind);
for (let k = 0; k <= ts.SyntaxKind.LastToken; k++) {
  const s = ts.tokenToString(k);
  if (typeof s === "string") spelling[kindName(k)] = s;
}

function tokenFacts(sf) {
  const out = [];
  let cursor = 0;
  function trivia(stop) {
    if (stop === cursor) return;
    if (stop < cursor) throw Error("overlapping syntax tokens");
    const text = sf.text.slice(cursor, stop);
    const scan = ts.createScanner(ts.ScriptTarget.Latest, false, ts.LanguageVariant.Standard, text);
    for (let k = scan.scan(); k !== ts.SyntaxKind.EndOfFileToken; k = scan.scan()) {
      const raw = scan.getTokenText();
      const kind = kindName(k);
      switch (k) {
        case ts.SyntaxKind.WhitespaceTrivia:
        case ts.SyntaxKind.NewLineTrivia:
          out.push([kind, "space", raw]); break;
        case ts.SyntaxKind.SingleLineCommentTrivia:
          out.push([kind, "comment", raw.slice(2)]); break;
        case ts.SyntaxKind.MultiLineCommentTrivia:
          if (!raw.endsWith("*/")) throw Error("unterminated block comment");
          out.push([kind, "block", raw.slice(2, -2)]); break;
        case ts.SyntaxKind.ShebangTrivia:
          out.push([kind, "shebang", raw.slice(2)]); break;
        default: throw Error("unexpected source between syntax tokens: " + ts.SyntaxKind[k]);
      }
    }
    cursor = stop;
  }
  function walk(node) {
    if (node.kind === ts.SyntaxKind.EndOfFileToken ||
        (node.kind >= ts.SyntaxKind.FirstJSDocNode && node.kind <= ts.SyntaxKind.LastJSDocNode)) return;
    if (node.kind > ts.SyntaxKind.LastToken) {
      for (const child of node.getChildren(sf)) walk(child);
      return;
    }
    const begin = node.getStart(sf, false);
    if (node.end <= begin) return;
    trivia(begin);
    const k = kindName(node.kind);
    const raw = sf.text.slice(begin, node.end);
    const fixed = spelling[k];
    if (fixed === raw) out.push([k, "fixed"]);
    else if (node.kind === ts.SyntaxKind.StringLiteral) {
      const q = raw[0];
      if (!["'", '"'].includes(q) || !raw.endsWith(q)) throw Error("unterminated string token");
      const inner = raw.slice(1, -1);
      const qname = q === "'" ? "single" : "double";
      out.push(inner === node.text ? [k, qname, node.text] : [k, qname + "Esc", utf16(node.text), inner]);
    } else {
      const semantic = typeof node.text === "string" ? node.text : fixed;
      if (typeof semantic !== "string") throw Error("missing decoded token " + ts.SyntaxKind[node.kind]);
      out.push(semantic === raw ? [k, "value", semantic] : [k, "spelled", utf16(semantic), raw]);
    }
    cursor = node.end;
  }
  walk(sf);
  trivia(sf.text.length);
  return out;
}

function print(tokens) {
  return tokens.map(([kind, tag, value, variant]) => {
    switch (tag) {
      case "fixed": return spelling[kind];
      case "space": case "value": return value;
      case "comment": return "//" + value;
      case "block": return "/*" + value + "*/";
      case "shebang": return "#!" + value;
      case "single": return "'" + value + "'";
      case "double": return '"' + value + '"';
      case "singleEsc": return "'" + variant + "'";
      case "doubleEsc": return '"' + variant + '"';
      case "spelled": return variant;
      default: throw Error("unknown token form " + tag);
    }
  }).join("");
}

function treeDigest(sf) {
  const h = crypto.createHash("sha256");
  function walk(n) {
    h.update(n.kind + ":" + n.pos + ":" + n.end + "(");
    ts.forEachChild(n, walk);
    h.update(")");
  }
  walk(sf);
  return h.digest("hex");
}
function diagnostic(d) {
  return [d.file?.fileName ?? "", d.start ?? -1, d.length ?? 0, d.category, d.code,
    ts.flattenDiagnosticMessageText(d.messageText, "\n")];
}
const libNodes = new Map();
function programFor(files) {
  const all = new Map([...standard, ...files]);
  const dirs = new Set(["/"]);
  for (const f of all.keys()) {
    let p = path.posix.dirname(f);
    while (!dirs.has(p)) { dirs.add(p); p = path.posix.dirname(p); }
  }
  const contents = p => ({
    files: [...all.keys()].filter(f => path.posix.dirname(f) === p).map(f => path.posix.basename(f)),
    directories: [...dirs].filter(d => d !== p && path.posix.dirname(d) === p).map(d => path.posix.basename(d))
  });
  const p = s => path.posix.resolve("/project", s);
  const exists = s => all.has(p(s));
  const read = s => all.get(p(s));
  const config = ts.readConfigFile("/project/tsconfig.json", read);
  if (config.error) throw Error(JSON.stringify(diagnostic(config.error)));
  const parsed = ts.parseJsonConfigFileContent(config.config, {
    useCaseSensitiveFileNames: true, fileExists: exists, readFile: read,
    readDirectory: (dir, extensions, excludes, includes, depth) =>
      ts.matchFiles(p(dir), extensions, excludes, includes, true, "/project", depth, contents, p)
  }, "/project", undefined, "/project/tsconfig.json");
  if (parsed.errors.length) throw Error("configuration: " + JSON.stringify(parsed.errors.map(diagnostic)));
  if (parsed.projectReferences?.length) throw Error("project references need another input project");
  const host = {
    getSourceFile: (name, target) => {
      const text = read(name);
      if (text === undefined) return undefined;
      const lib = standard.has(name);
      const key = name + ":" + JSON.stringify(target, (k,v) => typeof v === "function" ? undefined : v);
      if (lib && libNodes.has(key)) return libNodes.get(key);
      const sf = ts.createSourceFile(name, text, target, true);
      if (lib) libNodes.set(key, sf);
      return sf;
    },
    getDefaultLibFileName: options => "/tslib/" + ts.getDefaultLibFileName(options),
    getDefaultLibLocation: () => "/tslib", writeFile: () => {},
    getCurrentDirectory: () => "/project", getCanonicalFileName: p,
    useCaseSensitiveFileNames: () => true, getNewLine: () => "\n",
    fileExists: exists, readFile: read, directoryExists: s => dirs.has(p(s)),
    getDirectories: s => contents(p(s)).directories, realpath: p
  };
  const program = ts.createProgram({rootNames: parsed.fileNames, options: parsed.options, host});
  const globals = [...program.getOptionsDiagnostics(), ...program.getGlobalDiagnostics()].map(diagnostic);
  const options = parsed.options;
  const settings = {
    target: ts.ScriptTarget[options.target], module: ts.ModuleKind[options.module],
    moduleResolution: ts.ModuleResolutionKind[options.moduleResolution],
    strict: options.strict, skipLibCheck: options.skipLibCheck,
    rootDir: options.rootDir, outDir: options.outDir, lib: options.lib, types: options.types
  };
  return {program, globals, configuration: {settings, roots: [...program.getRootFileNames()].sort()}};
}
function checked(p, name, replay) {
  const sf = p.program.getSourceFile(name);
  if (!sf) throw Error("config omits " + name);
  const diagnostics = [...p.globals, ...p.program.getSyntacticDiagnostics(sf).map(diagnostic),
    ...p.program.getSemanticDiagnostics(sf).map(diagnostic)];
  const emitted = [];
  const js = [];
  const result = p.program.emit(sf, (file, source) => {
    emitted.push([file, hash(source)]);
    if (/\.m?js$/.test(file)) js.push(source);
  });
  diagnostics.push(...result.diagnostics.map(diagnostic));
  const checker = p.program.getTypeChecker();
  const bindings = [];
  function visit(n) {
    if (ts.isIdentifier(n)) {
      const sym = checker.getSymbolAtLocation(n);
      if (sym) {
        const target = sym.flags & ts.SymbolFlags.Alias ? checker.getAliasedSymbol(sym) : sym;
        const decl = target.declarations?.[0];
        bindings.push([n.text, n.getStart(sf), n.end, checker.typeToString(checker.getTypeAtLocation(n)),
          decl?.getSourceFile().fileName ?? "", decl?.getStart() ?? -1]);
      }
    }
    ts.forEachChild(n, visit);
  }
  visit(sf);
  const report = {bindings, mode: "project", parser: "typescript:5.0.2", tree: treeDigest(sf), diagnostics, emitted, skipped: result.emitSkipped};
  if (replay && !diagnostics.length && !result.emitSkipped && js.length === 1 && ts.isExternalModule(sf) &&
      sf.statements.every(s => ts.isFunctionDeclaration(s) || ts.isInterfaceDeclaration(s) || ts.isTypeAliasDeclaration(s)) &&
      sf.statements.some(s => ts.isFunctionDeclaration(s) && s.body)) {
    // Only closed modules. No execution of project initializers, resolution
    // of target imports, or loading project code in the compiler process.
    const out = ts.createSourceFile("unit.mjs", js[0], ts.ScriptTarget.Latest, true, ts.ScriptKind.JS);
    if (!out.parseDiagnostics.length && out.statements.every(s => ts.isFunctionDeclaration(s) &&
        s.name && s.modifiers?.some(m => m.kind === ts.SyntaxKind.ExportKeyword) &&
        !s.modifiers.some(m => m.kind === ts.SyntaxKind.DefaultKeyword))) {
      report.tsx = writeExport({ts, program: p.program, checker, options: p.program.getCompilerOptions(), files: [sf],
        relPath: f => f.slice(9), bytesOf: f => Buffer.from(f.text), resolve: () => undefined,
        diagnostics: () => []}).text;
      report.js = js[0];
    }
  }
  return report;
}

function moduleMode(name, packages) {
  if (name.endsWith(".mjs")) return "module";
  if (name.endsWith(".cjs")) return "commonjs";
  let dir = path.posix.dirname(name);
  while (true) {
    const pj = packages.get(path.posix.join(dir, "package.json"));
    if (pj !== undefined) {
      const type = JSON.parse(pj).type;
      if (type === "module" || type === "commonjs") return type;
      break;
    }
    if (dir === ".") break;
    dir = path.posix.dirname(dir);
  }
  return "detect";
}
function checkScript(name, text, mode, sf) {
  const cjs = () => new vm.Script(wrap(text.replace(/^#![^\r\n]*/, "")), {filename: name});
  const esm = () => new vm.SourceTextModule(text, {identifier: name});
  let parser;
  try {
    if (mode === "module") { esm(); parser = "V8 Module"; }
    else if (mode === "commonjs") { cjs(); parser = "V8 CommonJS"; }
    else {
      try { cjs(); parser = "V8 CommonJS"; }
      catch { esm(); parser = "V8 Module"; }
    }
  } catch (e) { throw Error("V8 parser: " + e.message); }
  const lowered = ts.transpileModule(text, {
    fileName: name, reportDiagnostics: true, compilerOptions: {
      allowJs: true, target: ts.ScriptTarget.ES2022,
      module: mode === "commonjs" ? ts.ModuleKind.CommonJS : ts.ModuleKind.ESNext
    }
  });
  return {bindings: [], tree: treeDigest(sf), mode: "standalone:" + mode, parser,
    diagnostics: [...sf.parseDiagnostics, ...lowered.diagnostics].map(diagnostic),
    emitted: [[name, hash(lowered.outputText)]], skipped: false};
}

// One request per project. Files are virtual and never loaded by Node.
function checkProject(input) {
  const packages = new Map(input.packages);
  for (const [, text] of packages) {
    const pkg = JSON.parse(text);
    const v = pkg.devDependencies?.typescript ?? pkg.dependencies?.typescript;
    if (v !== undefined && v !== ts.version) throw Error("unsupported compiler declaration " + v);
  }
  if (input.script) {
    const [[name, text]] = input.files;
    const mode = moduleMode(name, packages);
    const parse = t => ts.createSourceFile(name, t, ts.ScriptTarget.Latest, true, ts.ScriptKind.JS);
    const sf = parse(text);
    const rebuilt = print(tokenFacts(sf));
    if (rebuilt !== text) throw Error("JavaScript token round trip failed");
    const check = checkScript(name, text, mode, sf);
    if (JSON.stringify(check) !== JSON.stringify(checkScript(name, rebuilt, mode, parse(rebuilt))))
      throw Error("JavaScript compiler results differ");
    return [[name, check]];
  }
  const files = new Map(input.files.map(([name, text]) => ["/project/" + name, text]));
  if (input.inferred) {
    files.set("/project/tsconfig.json", JSON.stringify({
      compilerOptions: {target: "es2022", module: "es2022", strict: true, types: [], skipLibCheck: true},
      include: ["*.ts", "*.mts", "*.cts", "*.tsx"]
    }));
  }
  const first = programFor(files);
  const rewritten = new Map(files);
  const results = [];
  for (const [name, text] of files) {
    if (!/\.(?:[cm]?ts|tsx)$/.test(name)) continue;
    const sf = first.program.getSourceFile(name);
    if (!sf) continue;
    const rebuilt = print(tokenFacts(sf));
    if (rebuilt !== text) throw Error("TypeScript token round trip failed for " + name);
    rewritten.set(name, rebuilt);
    results.push([name, checked(first, name, input.replay)]);
  }
  const second = programFor(rewritten);
  for (const [name, check] of results) {
    if (JSON.stringify(checked(second, name, input.replay)) !== JSON.stringify(check))
      throw Error("TypeScript compiler results differ for " + name);
    if (input.inferred) check.mode = "inferred";
  }
  return results.map(([name, check]) => [name.slice(9), check]);
}

require("node:readline").createInterface({input: process.stdin, crlfDelay: Infinity}).on("line", line => {
  try {
    process.stdout.write(JSON.stringify({files: checkProject(JSON.parse(line))}) + "\n");
  } catch (e) {
    process.stdout.write(JSON.stringify({error: String(e.message).slice(0, 800)}) + "\n");
  }
});
