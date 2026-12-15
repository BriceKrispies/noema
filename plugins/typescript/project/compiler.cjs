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
const libraryPin = "7308828cb3f766ff38da179274ffd579ddf5e365b3fa4f4f7ca6a29bb7eb9a80";
const directories = new WeakSet();
const compilerIdentities = new WeakMap();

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
  if (hash(manifest) !== libraryPin)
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
  // Keep the declarations witnessing the pin private. A caller cannot add a
  // file to /tslib or swap its text between checking and exporting.
  const libraries = Object.freeze({keys:() => standard.keys(), has:p => standard.has(p), get:p => standard.get(p)});
  const tools = Object.freeze({ts,standard:libraries,registry,librarySource});
  compilerIdentities.set(tools,Object.freeze({version:ts.version,sha256:pins.files["lib/typescript.js"],libraryPin}));
  return tools;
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
  const directory = {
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
  // A discovery directory may contain files excluded by tsconfig. A writer
  // snapshot, in contrast, supplies exactly the files of one checked unit.
  directories.add(directory);
  return directory;
}

function project(tools,files,configName = "tsconfig.json") {
  const {ts,standard} = tools;
  const all = new Set(standard.keys());
  const consumed = new Map();
  const inputs = [];
  for (const p of files.keys()) {
    if (p.split("/").some(part => !part || part === "." || part === "..") || /[:\\]/.test(p))
      throw Error("invalid project path: " + p);
    all.add(logical(p));
    inputs.push(p);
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
    if (!consumed.has(relative)) {
      const text = files.get(relative);
      if (typeof text !== "string") throw Error("missing project input: " + relative);
      consumed.set(relative,text);
    }
    return consumed.get(relative);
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
  for (const n of [...consumed.keys()].sort()) {
    if (n.endsWith(".json") && !fileRows.some(f => f.path === n))
      fileRows.push(model(ts,ts.parseJsonText(logical(n),consumed.get(n)),n));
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
  const result = {program,checked,files:fileRows,query,products,options:parsed.options,languageService,checkedExport};
  const originalOptions = JSON.stringify(parsed.options);
  const roots = [...program.getRootFileNames()];
  const offered = directories.has(files) ? [...consumed.keys()] : inputs;

  function checkedExport(using) {
    const compiler = compilerIdentities.get(using);
    if (!compiler || using !== tools || this !== result || result.program !== program || result.options !== parsed.options ||
        program.getCurrentDirectory() !== "/project" || JSON.stringify(program.getCompilerOptions()) !== originalOptions ||
        JSON.stringify(program.getRootFileNames()) !== JSON.stringify(roots))
      throw Error("checked export: compiler or program inputs changed");
    const relPath = name => posix.relative("/project",name);
    const source = new Map(), libraries = [], modules = [];
    for (const sf of program.getSourceFiles()) {
      const name = sf.fileName;
      if (standard.has(name)) {
        if (sf.text !== standard.get(name)) throw Error("checked export: library differs: " + name);
        libraries.push({path:name,sha256:hash(sf.text)});
        continue;
      }
      const file = relPath(name);
      if (!name.startsWith("/project/") || logical(file) !== name || source.has(file) ||
          sf.text !== consumed.get(file) || program.isSourceFileFromExternalLibrary(sf) ||
          program.isSourceFileDefaultLibrary(sf) || file.split("/").includes("node_modules"))
        throw Error("checked export: external, duplicate or changed source: " + name);
      source.set(file,sf);
    }
    for (const root of roots)
      if (!source.has(relPath(root))) throw Error("checked export: missing root: " + root);
    const members = [...source.values()];
    if (!members.length || result.checked.length !== members.length ||
        result.checked.some((sf,i) => sf !== members[i]))
      throw Error("checked export: program coverage differs");

    const paths = result.files.map(f => f.path);
    const present = new Set(paths);
    if (present.size !== paths.length || new Set(paths.map(p => p.toLowerCase())).size !== paths.length)
      throw Error("checked export: colliding writer paths");
    for (const p of [...offered,...consumed.keys()])
      if (!present.has(p)) throw Error("checked export: skipped input: " + p);
    const identities = paths.map(p => {
      const sf = source.get(p), text = consumed.get(p);
      if (text === undefined || (!sf && !p.endsWith(".json")) || Buffer.from(text).toString() !== text)
        throw Error("checked export: missing or unrepresentable input: " + p);
      const checked = !!sf && sf.scriptKind !== ts.ScriptKind.JSON && !ts.skipTypeChecking(sf,parsed.options,program) &&
        sf.checkJsDirective?.enabled !== false && (!ts.isInJSFile(sf) || !!ts.isCheckJsEnabledForFile(sf,parsed.options));
      const suppressed = !!sf?.commentDirectives?.length || sf?.checkJsDirective?.enabled === false;
      return {path:p,sha256:hash(text),bytes:Buffer.byteLength(text),checked,suppressed};
    });

    // TypeScript 5.0 records the final resolution by specifier and resolution
    // mode on each SourceFile. These include type-only imports and require()
    // calls as well as the imports TSX1 represents. An ambient declaration
    // (e.g. Quarry's "three") can satisfy a name without a resolved file.
    const ordered = [...source.keys()].sort().map(p => source.get(p));
    for (const sf of ordered) {
      sf.resolvedModules?.forEach(({resolvedModule:r},specifier,mode) => {
        const target = r?.resolvedFileName;
        if (target && (!source.has(relPath(target)) || r.isExternalLibraryImport))
          throw Error("checked export: module outside checked inputs: " + target);
        modules.push({from:relPath(sf.fileName),specifier,mode:mode ?? null,target:target ? relPath(target) : null});
      });
    }
    const resolve = (sf,literal) => ts.getResolvedModule(sf,literal.text,ts.getModeForUsageLocation(sf,literal));
    const manifest = {compiler,node:process.version,options:JSON.parse(originalOptions),roots:roots.map(relPath),
      files:identities,libraries,modules,diagnostics:[...diagnostics]};
    return {program,files:ordered,manifest,relPath,resolve};
  }
  return result;
}
module.exports = {readDirectory,project,toolchain,logical};
