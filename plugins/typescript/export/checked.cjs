"use strict";
// A checked project and a CLI unit share the complete TSX1 encoding. Only the CLI
// reads source bytes from disk or resolves modules through the ambient filesystem.
module.exports = ({crypto, path, fs, tel, T}) => function writeExport({u16, ts, program, checker, options, files, relPath, prog, toolchain, out,
                      bytesOf, resolve, diagnostics, compact = true, runtime}) {
  const fileIndex = new Map();
  files.forEach((sf, i) => fileIndex.set(sf, i + 1));
  const lines = ["TSX1", `TOOL typescript ${u16(ts.version)}`];
  if (toolchain) lines.push(`TOOLCHAIN ${u16(toolchain.source)} ${toolchain.integrity} ${u16(toolchain.tarball)}`);
  lines.push(`HOST node ${u16(process.version)}`);
  // the configuration that checked and accepted every file of this export (WG-6733); an export without a plan has none
  if (prog) lines.push(`PROGRAM ${u16(prog.unit)} ${prog.rank} ${prog.ranks}`);
  // the options that decide what the program means; paths are left out (they are machine-local)
  const optionKeys = ["target", "module", "moduleResolution", "strict", "allowJs", "checkJs", "skipLibCheck", "lib", "types", "jsx"];
  const meaning = optionKeys.filter((k) => k in options).map((k) => [k, options[k]]);
  // Ask the loaded checker for the target-dependent default. These options
  // change the emitted calls and writes even when the source AST is identical.
  meaning.push(["experimentalDecorators", !!options.experimentalDecorators],
    ["emitDecoratorMetadata", !!options.emitDecoratorMetadata],
    ["useDefineForClassFields", ts.getUseDefineForClassFields(options)],
    ["nativeDefaultParameters", ts.getEmitScriptTarget(options) >= ts.ScriptTarget.ES2015],
    ["nativeClassFields", ts.getUseDefineForClassFields(options) &&
      ts.getEmitScriptTarget(options) >= ts.ScriptTarget.ES2022]);
  lines.push(`OPTIONS ${u16(JSON.stringify(meaning))}`);

  // The compiler's numeric TypeFlags are not a stable ABI. Preserve TYPE
  // records exactly and describe the compiler's layout by semantic name.
  const flagNames = ["Any", "Unknown", "String", "Number", "Boolean", "Enum", "BigInt",
    "StringLiteral", "NumberLiteral", "BooleanLiteral", "EnumLiteral", "BigIntLiteral",
    "ESSymbol", "UniqueESSymbol", "Void", "Undefined", "Null", "Never", "TypeParameter",
    "Object", "Union", "Intersection", "Index", "IndexedAccess", "Conditional",
    "Substitution", "NonPrimitive", "TemplateLiteral", "StringMapping"];
  const masks = flagNames.map(name => ts.TypeFlags[name]);
  if (new Set(masks).size !== masks.length ||
      masks.some(m => !Number.isSafeInteger(m) || m <= 0 || m > 0x40000000 || (m & (m - 1))))
    throw new Error("Unsupported compiler TypeFlags layout");
  lines.push("TYPEFLAGS " + masks.join(","));

  for (const sf of files) {
    const bytes = bytesOf(sf);
    const sha = crypto.createHash("sha256").update(bytes).digest("hex");
    runtime?.file(sf, sha);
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
      const flags = ts.TypeFormatFlags.NoTruncation | ts.TypeFormatFlags.InTypeAlias;
      const text = u16(checker.typeToString(t, undefined, flags));
      typeLines.push(`TYPE ${id} ${text} ${t.flags}`);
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
        if (runtime && !origin.startsWith("lib/")) runtime.origin(id,sf);
        symLines.push(`ORIGIN ${id} ${u16(origin)}`);
      }
    }
    return id;
  }

  // ---- nodes: pre-order, per file ------------------------------------------------------------------------
  // node flags the checker sets while it works (`TypeCached`: the node has a cached type) say what has been checked so far, not what
  // the node is: they are left out, so the export does not depend on the order of the checks or on a unit that shared the tree
  const checkerFlags = ts.NodeFlags.TypeCached || 0;
  // Flatten bounded groups as we walk. Holding millions of interpolated
  // NODE rows as string trees retains every intermediate until the write.
  // Keep the original section order and the exact logical line count.
  const nodeLines = [], nodeBlocks = [];
  let nodeRows = 0, chars = 0;
  function nodeLine(text) {
    nodeLines.push(text);
    chars += text.length + 1;
    if (compact && chars >= 256 * 1024) flushNodes();
  }
  function flushNodes() {
    if (!nodeLines.length) return;
    nodeRows += nodeLines.length;
    nodeBlocks.push(nodeLines.join("\n"));
    nodeLines.length = 0;
    chars = 0;
  }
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

  // ESM requests and decorator metadata both depend on TypeScript erasure.
  // Track original declarations by identity, never by their module text.
  const esm = [ts.ModuleKind.ES2015, ts.ModuleKind.ES2020, ts.ModuleKind.ES2022, ts.ModuleKind.ESNext]
    .includes(ts.getEmitModuleKind(options));
  const requestNodes = new Map(), transformFiles = new Set();
  const metadataEnabled = options.experimentalDecorators && options.emitDecoratorMetadata;
  const metadataOwners = new Map(), decoratedFiles = new Set();
  const helperGuards = [], helperMode = new Map(), intrinsics = [];
  function guardLegacyHelper(sf, cls, id) {
    // Ask the compiler which applications actually exist. In particular,
    // a parameter decorator alone on a setter emits no accessor helper.
    const member = cls.members.some(m => ts.classElementOrClassElementParameterIsDecorated(true, m, cls));
    if (!member && !ts.classOrConstructorParameterIsDecorated(true, cls)) return;
    if (!helperMode.has(sf)) {
      // Inline __decorate and __metadata close over the file scope, even
      // when the decorated class is declared inside a nested function.
      function shadowed(name) {
        const sym = checker.resolveName(name, sf, ts.SymbolFlags.Value | ts.SymbolFlags.Alias, false);
        return sym && ((sym.flags & ts.SymbolFlags.Alias) || !sym.valueDeclaration ||
          !program.isSourceFileDefaultLibrary(sym.valueDeclaration.getSourceFile()));
      }
      const external = options.importHelpers && ts.isEffectiveExternalModule(sf, options);
      // Imported helpers close over their provider's globals. ESM linkage
      // must be witnessed by the execution host, even if the decorated
      // declaration is in a function that the entry never invokes.
      const imported = external && esm && !options.noEmitHelpers;
      if (imported) intrinsics.push(`INTRINSIC ${fileIndex.get(sf)} tslib.legacy.v1`);
      helperMode.set(sf, {foreign:options.noEmitHelpers || (external && !imported),
        reflect:!imported && shadowed("Reflect"), object:!imported && shadowed("Object")});
    }
    // Only member groups use Object.getOwnPropertyDescriptor or
    // Object.defineProperty. A class-only application reads only Reflect.
    const mode = helperMode.get(sf);
    // Assignment-era downlevel methods have different descriptor attributes.
    const reason = mode.foreign || (member && ts.getEmitScriptTarget(options) < ts.ScriptTarget.ES2015)
      ? "js.refused.decorator-helper-options" :
      mode.reflect || (member && mode.object) ? "js.refused.decorator-helper-shadowed" : null;
    if (reason) helperGuards.push(`DECGUARD ${id} ${reason}`);
  }
  function visit(sf, fi, n, parent) {
    nodeCount += 1;
    const id = nodeCount;
    if (options.experimentalDecorators && !sf.isDeclarationFile && ts.isClassLike(n))
      guardLegacyHelper(sf, n, id);
    if (metadataEnabled && !sf.isDeclarationFile) {
      if (ts.isDecorator(n)) {
        decoratedFiles.add(sf);
        transformFiles.add(sf);
      }
      else if (ts.isClassDeclaration(n) || ts.isClassExpression(n) || ts.isPropertyDeclaration(n) ||
               ts.isMethodDeclaration(n) || ts.isGetAccessorDeclaration(n) || ts.isSetAccessorDeclaration(n))
        metadataOwners.set(n, id);
    }
    const start = n.getStart(sf);
    const end = n.getEnd();
    const lc = sf.getLineAndCharacterOfPosition(start);
    let sym = 0;
    let typ = 0;
    if (ts.isIdentifier(n)) sym = symbolId(checker.getSymbolAtLocation(n));
    // A literal element name can resolve to the same declaration as a dot
    // member. Preserve that evidence, including its declaration origin. An
    // arbitrary key expression still names its own binding, never a member.
    if (ts.isStringLiteralLike(n) && ts.isElementAccessExpression(n.parent) && n.parent.argumentExpression === n) {
      sym = symbolId(checker.getSymbolAtLocation(n));
    }
    // The name child retains the object's property symbol. Its parent records the
    // separate lexical binding read by {x} or written by ({x} = source).
    if (ts.isShorthandPropertyAssignment(n)) {
      sym = symbolId(checker.getShorthandAssignmentValueSymbol(n) || checker.getSymbolAtLocation(n.name));
    }
    if (ts.isExpression(n) || ts.isIdentifier(n)) typ = typeId(checker.getTypeAtLocation(n));
    nodeLine(
      `NODE ${fi} ${id} ${parent} ${kindName(n.kind)} ${start} ${end} ${lc.line + 1} ${lc.character + 1} ${n.flags & ~checkerFlags} ${sym} ${typ}`
    );
    if (ts.isStringLiteral(n) || ts.isNumericLiteral(n) || ts.isBigIntLiteral(n) || ts.isNoSubstitutionTemplateLiteral(n) || ts.isRegularExpressionLiteral(n) ||
        ts.isTemplateHead(n) || ts.isTemplateMiddle(n) || ts.isTemplateTail(n)) {
      nodeLine(`TEXT ${id} ${u16(n.text)} ${u16(n.getText(sf))}`);
    }
    // module references: an import, an export from, a require call or a dynamic import of a literal
    let literal;
    if ((ts.isImportDeclaration(n) || ts.isExportDeclaration(n)) && n.moduleSpecifier && ts.isStringLiteral(n.moduleSpecifier)) {
      literal = n.moduleSpecifier;
      if (esm && n.parent === sf) {
        requestNodes.set(n, id);
        if (!sf.isDeclarationFile) transformFiles.add(sf);
      }
    } else if (ts.isCallExpression(n) && n.expression.kind === ts.SyntaxKind.ImportKeyword && n.arguments.length === 1 && ts.isStringLiteralLike(n.arguments[0])) {
      literal = n.arguments[0];
    }
    if (literal) {
      const spec = literal.text;
      const r = resolve(sf, literal);
      let target = "-";
      if (r && !r.isExternalLibraryImport && r.resolvedFileName) {
        const tf = program.getSourceFile(r.resolvedFileName);
        const ti = tf && (!runtime || runtime.allow(sf, literal, tf)) ? fileIndex.get(tf) : undefined;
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

  // The checked compiler chooses each runtime expression. Its TypeScript
  // transform injects synthetic metadata decorators before the separate
  // legacy-decorator and module transforms. Read that intermediate tree:
  // no printing, file writes, module execution or reconstruction from type
  // text. The same pass operates even when the project has noEmit set.
  const metadataLines = [], requestLines = [];
  const kept = new Set();
  if (transformFiles.size) T("ts.export.erasure", () => {
    const builtins = new Set(["Object", "Function", "Array", "String", "Number", "Boolean",
      "Symbol", "BigInt", "Promise", "Date", "RegExp", "Map", "Set", "WeakMap", "WeakSet", "Error"]);
    const rows = [];
    function value(expr, cls, sf) {
      if (ts.isVoidExpression(expr) && ts.isNumericLiteral(expr.expression) && expr.expression.text === "0")
        return "undefined";
      // The serializer may emit a conditional fallback, qualified import
      // or alias. A name alone never establishes its runtime identity.
      if (!ts.isIdentifier(expr)) return "?";
      const name = expr.text;
      const sym = checker.resolveName(name, cls, ts.SymbolFlags.Value | ts.SymbolFlags.Alias, false);
      if (!sym || sym.flags & ts.SymbolFlags.Alias) return "?";
      const d = sym.valueDeclaration;
      if (!d) return "?";
      if (program.isSourceFileDefaultLibrary(d.getSourceFile()) && builtins.has(name)) return name;
      // A synthesized global like Number can be shadowed. Only an actual
      // serialized reference (which retains its source range) may denote
      // a class. Forward references, ambient declarations and other units
      // need initialization or module evidence beyond this transform.
      if (expr.pos < 0 || !ts.isClassDeclaration(d) || d.getSourceFile() !== sf ||
          (d.flags & ts.NodeFlags.Ambient) || d.pos > cls.pos || !metadataOwners.has(d)) return "?";
      return "class:" + metadataOwners.get(d);
    }
    function scan(n, sf) {
      const owner = ts.getOriginalNode(n);
      const id = metadataOwners.get(owner);
      if (id && n.modifiers) {
        const cls = ts.isClassLike(owner) ? owner : owner.parent;
        for (const mod of n.modifiers) {
          // A source decorator named __metadata is an ordinary user call.
          if (!ts.isDecorator(mod) || mod.pos >= 0) continue;
          const call = mod.expression;
          if (!ts.isCallExpression(call) || !ts.isIdentifier(call.expression) ||
              call.expression.text !== "__metadata" ||
              !(ts.getEmitFlags(call.expression) & ts.EmitFlags.HelperName)) continue;
          const [key, arg] = call.arguments;
          if (call.arguments.length !== 2 || !ts.isStringLiteral(key) ||
              !["design:type", "design:paramtypes", "design:returntype"].includes(key.text))
            throw new Error("unsupported TypeScript metadata helper");
          const params = key.text === "design:paramtypes";
          if (params && !ts.isArrayLiteralExpression(arg))
            throw new Error("unsupported TypeScript parameter metadata");
          const values = (params ? arg.elements : [arg]).map(x => value(x, cls, sf));
          rows.push({id, line: `METADATA ${id} ${key.text} ${values.join(",") || "-"}`});
        }
      }
      ts.forEachChild(n, c => scan(c, sf));
    }
    for (const sf of transformFiles) {
      const result = ts.transformNodes(checker.getEmitResolver(sf), undefined, ts.factory,
        options, [sf], [ts.transformTypeScript], false);
      try {
        if (result.diagnostics.length) throw new Error("TypeScript erasure transformation failed");
        const output = result.transformed[0];
        if (decoratedFiles.has(sf)) scan(output, sf);
        if (esm) {
          // An empty import retained by verbatimModuleSyntax still requests
          // its module. A missing declaration has no runtime effect.
          for (const s of output.statements) {
            if (!(ts.isImportDeclaration(s) || ts.isExportDeclaration(s)) || !s.moduleSpecifier) continue;
            const source = ts.getOriginalNode(s);
            if (!requestNodes.has(source) || source.parent !== sf || kept.has(source) ||
                ts.getOriginalNode(s.moduleSpecifier) !== source.moduleSpecifier)
              throw new Error("unsupported emitted module request provenance");
            kept.add(source);
            runtime?.request(sf, source, s);
          }
        }
      } finally { result.dispose(); }
    }
    // Stable sort preserves the compiler's order of helpers within a node.
    rows.sort((a, b) => a.id - b.id);
    for (const row of rows) metadataLines.push(row.line);
    tel.attr("files", transformFiles.size);
    tel.attr("decoratedFiles", decoratedFiles.size);
    tel.attr("requests", requestNodes.size);
    tel.attr("kept", kept.size);
    tel.attr("records", rows.length);
  }, true);
  if (requestNodes.size) {
    requestLines.push(`REQUESTS ${requestNodes.size}`);
    for (const [node, id] of requestNodes)
      requestLines.push(`REQUEST ${id} ${kept.has(node) ? "kept" : "erased"}`);
  }

  // ---- diagnostics the checker still reports as warnings or suggestions ----------------------------------
  const diagLines = diagnostics(fileIndex);
  if (compact) flushNodes();
  for (const part of [typeLines, symLines, compact ? nodeBlocks : nodeLines, intrinsics, helperGuards, metadataLines, requestLines, importLines, diagLines]) for (const l of part) lines.push(l);
  lines.push("END");
  // a large program's export exceeds V8's maximum string length: write it in chunks
  const text = T("ts.export.write", () => {
    tel.attr("lines", lines.length - nodeBlocks.length + nodeRows);
    tel.attr("files", files.length);
    if (out === undefined) return lines.join("\n") + "\n";
    const fd = fs.openSync(out, "w");
    const write = chunk => { fs.writeSync(fd, chunk); runtime?.hash.update(chunk); };
    try {
      let buf = [], size = 0;
      for (const l of lines) {
        buf.push(l); size += l.length + 1;
        if (size > 1 << 24) { write(buf.join("\n") + "\n"); buf = []; size = 0; }
      }
      if (buf.length) write(buf.join("\n") + "\n");
    } finally { fs.closeSync(fd); }
  });
  return {text, nodeCount, types:typeLines.length, symbols:symLines.length};
};
