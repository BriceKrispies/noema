"use strict";
// WG-7327. A checked owner and a consumer need not be the same Program.
// Re-export a closed runtime view from the *consumer's* checker. Never splice
// numeric AST/type/symbol ids from unrelated compiler instances together.
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");
const hash = () => crypto.createHash("sha256");
function capture({ts,program,checker,options,files,relPath,inBase,toolchain,index,errors}) {
  const owned = new Set(files), sources = [], requests = [], seen = new Set(), providers = [];
  const eligible = new Set();
  const moduleKind = ts.getEmitModuleKind(options);
  const esm = [ts.ModuleKind.ES2015,ts.ModuleKind.ES2020,ts.ModuleKind.ES2022,ts.ModuleKind.ESNext].includes(moduleKind);
  // The runtime is a source-relative ESM image. No path mapping, package
  // loader, rootDirs overlay, directory index or extension search is implied.
  const environment = JSON.stringify([ts.version,toolchain?.integrity,moduleKind,
    ts.getEmitScriptTarget(options),options.moduleResolution,ts.getUseDefineForClassFields(options),
    ...["experimentalDecorators","emitDecoratorMetadata","importHelpers","noEmitHelpers",
        "verbatimModuleSyntax","preserveConstEnums","rewriteRelativeImportExtensions",
        "esModuleInterop","isolatedModules","alwaysStrict","strict"].map(k=>!!options[k]),
    options.importsNotUsedAsValues,options.preserveValueImports,options.jsx]);
  function resolution(sf,literal) {
    // Use the Program's actual per-usage result, including mode. No fallback
    // to a new filesystem search when a checker lacks the relevant API.
    const mode = program.getModeForUsageLocation?.(sf,literal) ??
      ts.getModeForUsageLocation?.(sf,literal,options);
    const record = program.getResolvedModuleFromModuleSpecifier ?
      program.getResolvedModuleFromModuleSpecifier(literal,sf) : sf.resolvedModules?.get(literal.text,mode);
    const r = record?.resolvedModule;
    if (!r || r.isExternalLibraryImport) return;
    return program.getSourceFile(r.resolvedFileName);
  }
  function direct(sf,literal,tf) {
    const spec = literal.text;
    if (!esm || !tf || tf.isDeclarationFile || !ts.isExternalModule(tf) ||
        !/^\.\.?\/[^\\?#%:]+\.m?js$/.test(spec) || !inBase(path.resolve(tf.fileName))) return false;
    const target = relPath(tf.fileName);
    if (!/\.(ts|mts)$/.test(target) || !/\.(ts|mts)$/.test(relPath(sf.fileName))) return false;
    return path.posix.join(path.posix.dirname(relPath(sf.fileName)),spec) ===
      target.replace(/\.mts$/, ".mjs").replace(/\.ts$/, ".js");
  }
  function emittedNames(s) {
    const names = [];
    if (s.importClause?.name) names.push("default");
    const list = s.importClause?.namedBindings || s.exportClause;
    for (const item of list?.elements || []) names.push((item.propertyName || item.name).text);
    return names;
  }
  function values(tf,names) {
    if (!names.length) return true;
    const sym = checker.getSymbolAtLocation(tf);
    if (!sym) return false;
    const exports = new Map(checker.getExportsOfModule(sym).map(x=>[x.getName(),x]));
    return names.every(name=>{
      let s = exports.get(name);
      if (s && (s.flags & ts.SymbolFlags.Alias)) s = checker.getAliasedSymbol(s);
      const d = s?.valueDeclaration;
      return d && !d.getSourceFile().isDeclarationFile && !(d.flags & ts.NodeFlags.Ambient) &&
        !(s.flags & ts.SymbolFlags.ConstEnum);
    });
  }
  function describe(sf,node,emitted) {
    const literal = node.moduleSpecifier, tf = resolution(sf,literal);
    const names = emittedNames(emitted);
    const reason = !tf ? "external-or-unresolved" : tf.isDeclarationFile ? "declaration-only" :
      node.attributes || node.assertClause ? "import-attributes" :
      !direct(sf,literal,tf) ? "loader-required" : !values(tf,names) ? "missing-runtime-export" : "relative-esm";
    if (reason === "relative-esm") eligible.add(literal);
    return {file:relPath(sf.fileName), offset:node.getStart(sf), spec:literal.text, names,
      target:tf && inBase(path.resolve(tf.fileName)) ? relPath(tf.fileName) : null, reason};
  }
  // ORIGIN in a standalone export is a display label. In a linked
  // comparison two different files can share that label. Preserve the
  // checker's complete relative identity and actual input text instead.
  const origins = new Map();
  function origin(id,sf) {
    if (!origins.has(sf)) origins.set(sf,[relPath(sf.fileName),hash().update(sf.text,"utf16le").digest("hex")]);
    this.origins[id]=origins.get(sf);
  }
  function file(sf,sha) {
    this.files.push({path:relPath(sf.fileName),sha});
    this.texts[relPath(sf.fileName)] = hash().update(sf.text,"utf16le").digest("hex");
  }
  const runtime = {
    hash:hash(), origins:{}, origin, texts:{}, files:sources, file,
    allow() { return true; },
    request(sf,node,emitted) {
      const edge = describe(sf,node,emitted);
      requests.push(edge);
      if (edge.reason === "relative-esm") enqueue(resolution(sf,node.moduleSpecifier));
    },
    finish(config,writeExport,output) {
      const proof = {index,environment,files:sources,requests,origins:runtime.origins,texts:runtime.texts,
        sha:runtime.hash.digest("hex"),errors,esm};
      const rejected = new Set();
      // One object per compiler source, including alias diamonds and cycles.
      // Walk only the requests that survived TypeScript erasure.
      for (const sf of providers) {
        const ds = [...program.getSyntacticDiagnostics(sf),...program.getSemanticDiagnostics(sf)];
        if (options.declaration || options.composite) ds.push(...program.getDeclarationDiagnostics(sf));
        if (ds.some(x=>x.category===ts.DiagnosticCategory.Error)) {
          rejected.add(sf); continue;
        }
        const tx = ts.transformNodes(checker.getEmitResolver(sf),undefined,ts.factory,
          options,[sf],[ts.transformTypeScript],false);
        try {
          if (tx.diagnostics.length) throw Error("provider erasure failed");
          for (const s of tx.transformed[0].statements) {
            if (!(ts.isImportDeclaration(s)||ts.isExportDeclaration(s)) || !s.moduleSpecifier) continue;
            const node = ts.getOriginalNode(s);
            if (node.parent !== sf || ts.getOriginalNode(s.moduleSpecifier)!==node.moduleSpecifier)
              throw Error("provider request lost its compiler origin");
            const edge = describe(sf,node,s);
            if (edge.reason === "relative-esm") enqueue(resolution(sf,node.moduleSpecifier));
          }
        } finally { tx.dispose(); }
      }
      const checked = providers.filter(sf=>!rejected.has(sf));
      proof.rejected = [...rejected].map(sf=>relPath(sf.fileName));
      if (!errors && checked.length) {
        const all = files.concat(checked);
        const linked = {hash:hash(),files:[],requests:[],origins:{},origin,texts:{},file,
          request(sf,n,s) { this.requests.push(describe(sf,n,s)); },
          allow(sf,literal,tf) {
            if (tf.isDeclarationFile) return false;
            // A second spelling must not turn an unproved alias into a
            // resolved module just because its target entered this view.
            return eligible.has(literal) && direct(sf,literal,tf) && resolution(sf,literal)===tf &&
              !literal.parent.attributes && !literal.parent.assertClause;
          }};
        writeExport({...config,files:all,runtime:linked,prog:null,
          out:output("candidate-"+index+".tsx1")});
        proof.view = {files:linked.files,requests:linked.requests,origins:linked.origins,texts:linked.texts,sha:linked.hash.digest("hex")};
      }
      fs.writeFileSync(output("runtime-"+index+".json"),JSON.stringify(proof)+"\n");
    }
  };
  function enqueue(tf) {
    if (!tf || owned.has(tf) || seen.has(tf)) return;
    seen.add(tf); providers.push(tf);
  }
  return runtime;
}
module.exports = {capture};
