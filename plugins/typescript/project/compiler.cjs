"use strict";
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");
const {span} = require("../export/telemetry.cjs");
const hash = x => crypto.createHash("sha256").update(x).digest("hex");
const {model} = require("./syntax.cjs");
const {facts} = require("./symbols.cjs");
const posix = path.posix;
const logical = name => posix.resolve("/project",name);

function toolchain(libDir) {
  const dir = fs.realpathSync(libDir);
  const pins = require("../pins.json").typescript;
  const compiler = path.join(dir,"typescript.js");
  if (hash(fs.readFileSync(compiler)) !== pins.files["lib/typescript.js"]) throw Error("TypeScript compiler pin differs");
  const standard = new Map();
  let manifest = "";
  for (const file of fs.readdirSync(dir).filter(f => /^lib(?:\.[a-z0-9.]+)?\.d\.ts$/.test(f)).sort()) {
    const buf = fs.readFileSync(path.join(dir,file));
    manifest += file + " " + hash(buf) + "\n";
    standard.set("/tslib/" + file,buf.toString("utf8"));
  }
  if (hash(manifest) !== "7308828cb3f766ff38da179274ffd579ddf5e365b3fa4f4f7ca6a29bb7eb9a80")
    throw Error("TypeScript standard library declarations differ from the pin");
  const ts = require(compiler);
  const registry = ts.createDocumentRegistry(true,"/project");
  const pinnedTrees = new WeakSet();
  function librarySource(file,text,options,target) {
    // The registry keys by path, parse-affecting options and implied module format.
    // Keep one reference per pinned tree when programs and rename services share it.
    const sf = registry.acquireDocument(file,options,ts.ScriptSnapshot.fromString(text),"pinned",ts.ScriptKind.TS,target);
    if (pinnedTrees.has(sf)) registry.releaseDocument(file,options,sf.scriptKind,sf.impliedNodeFormat);
    else pinnedTrees.add(sf);
    return sf;
  }
  return {ts,standard,registry,librarySource};
}

function readDirectory(root) {
  const paths = new Map();
  const cache = new Map();
  function walk(dir) {
    for (const e of fs.readdirSync(dir,{withFileTypes:true})) {
      const p = path.join(dir,e.name);
      if (e.isDirectory() && e.name !== ".git") walk(p);
      else if (e.isFile() && /\.(?:[cm]?[jt]sx?|json)$/i.test(e.name)) {
        paths.set(path.relative(root,p).split(path.sep).join("/"),p);
      }
    }
  }
  walk(root);
  return {
    keys: () => paths.keys(),
    get(name) {
      if (!paths.has(name)) return undefined;
      if (cache.has(name)) return cache.get(name);
      const bytes = fs.readFileSync(paths.get(name));
      const text = bytes.toString("utf8");
      if (!Buffer.from(text).equals(bytes)) throw Error("unsupported source encoding: " + name);
      cache.set(name,text);
      return text;
    }
  };
}

function project(tools,files,configName = "tsconfig.json") {
  const {ts,standard} = tools;
  const all = new Set(standard.keys());
  const consumed = new Set();
  for (const p of files.keys()) {
    if (p.split("/").some(part => !part || part === "." || part === "..") || /[:\\]/.test(p))
      throw Error("invalid project path: " + p);
    all.add(logical(p));
  }
  const dirs = new Map();
  function addDir(p) {
    if (dirs.has(p)) return;
    dirs.set(p,{files:[],directories:[]});
    if (p !== "/") {
      addDir(posix.dirname(p));
      dirs.get(posix.dirname(p)).directories.push(posix.basename(p));
    }
  }
  for (const p of all.keys()) {
    const dir = posix.dirname(p); addDir(dir);
    dirs.get(dir).files.push(posix.basename(p));
  }
  function readFile(name) {
    const p = logical(name);
    if (!all.has(p)) return undefined;
    if (standard.has(p)) return standard.get(p);
    const relative = p.slice("/project/".length);
    consumed.add(relative);
    return files.get(relative);
  }
  const entries = p => dirs.get(logical(p)) || {files:[],directories:[]};
  const host = {
    useCaseSensitiveFileNames:true, fileExists:p => all.has(logical(p)), readFile,
    readDirectory:(d,ext,ex,inc,depth) => ts.matchFiles(logical(d),ext,ex,inc,true,"/project",depth,entries,logical)
  };
  const configPath = logical(configName);
  const config = ts.readConfigFile(configPath,readFile);
  const message = d => ts.flattenDiagnosticMessageText(d.messageText,"\n");
  if (config.error) throw Error(message(config.error));
  const parsed = ts.parseJsonConfigFileContent(config.config,host,posix.dirname(configPath),undefined,configPath);
  if (parsed.errors.length) throw Error(parsed.errors.map(message).join("\n"));
  if (parsed.projectReferences?.length) throw Error("project references require a separately ingested build unit");
  const compilerHost = {...host,useCaseSensitiveFileNames:() => true,
    getSourceFile:(p,target) => {
      const file = logical(p);
      const s = readFile(file);
      if (s === undefined) return undefined;
      return standard.has(file) ? tools.librarySource(file,s,parsed.options,target) : ts.createSourceFile(file,s,target,true);
    },getCurrentDirectory:() => "/project",getCanonicalFileName:logical,
    getDefaultLibFileName:opts => "/tslib/" + ts.getDefaultLibFileName(opts),
    getDefaultLibLocation:() => "/tslib", getNewLine:() => ts.getNewLineCharacter(parsed.options),realpath:logical,
    directoryExists:p => dirs.has(logical(p)),getDirectories:p => entries(p).directories,
    writeFile:() => {}
  };
  const program = span("ts.compiler.create-program", () =>
    ts.createProgram({rootNames:parsed.fileNames,options:parsed.options,host:compilerHost}));
  const diagnostics = span("ts.compiler.diagnostics", () => ts.getPreEmitDiagnostics(program)).map(d => ({
    file:d.file?.fileName, start:d.start, length:d.length, code:d.code, message:message(d)
  }));
  if (diagnostics.length) throw Error("project diagnostics: " + JSON.stringify(diagnostics));
  const checked = program.getSourceFiles().filter(sf => sf.fileName.startsWith("/project/"));
  const products = new Map();
  const emitted = span("ts.compiler.emit", () =>
    program.emit(undefined,(p,s,bom) => products.set(p,hash((bom ? "\ufeff" : "") + s))));
  if (emitted.emitSkipped || emitted.diagnostics.length) throw Error("TypeScript could not emit the project");
  const fileRows = span("ts.compiler.source-models", () => checked.map(sf => model(ts,sf,sf.fileName.slice(9))));
  for (const n of [...consumed].sort()) {
    if (n.endsWith(".json") && !fileRows.some(f => f.path === n))
      fileRows.push(model(ts,ts.parseJsonText(logical(n),files.get(n)),n));
  }
  fileRows.sort((a,b) => a.path < b.path ? -1 : a.path > b.path ? 1 : 0);
  function languageService() {
    return ts.createLanguageService({...compilerHost,
      getCompilationSettings:()=>parsed.options,getScriptFileNames:()=>parsed.fileNames,
      // Project snapshots are in memory. Their text is an exact version even for UTF-16 surrogates.
      getScriptVersion:p=>standard.has(logical(p)) ? "pinned" : readFile(p) ?? "",getScriptSnapshot:p=>{
        const s=readFile(p); return s===undefined ? undefined : ts.ScriptSnapshot.fromString(s);
      }},tools.registry);
  }
  const query = span("ts.compiler.query-facts", () => facts(ts,program,checked));
  return {program,checked,files:fileRows,query,products,options:parsed.options,languageService};
}
module.exports = {readDirectory,project,toolchain,logical};
