"use strict";

function facts(ts,program,files) {
  const checker = program.getTypeChecker();
  const owned = new Set(files);
  const symbols = new Map(), rows = [], keys = new Map(), constants = new Map();
  const bindings = new Map(), identifierCalls = [];
  const fileName = sf => sf.fileName.startsWith("/project/") ? sf.fileName.slice("/project/".length) : sf.fileName;
  const position = (sf,n) => {
    const {line,character} = sf.getLineAndCharacterOfPosition(n);
    return [line+1,character+1];
  };
  const span = (sf,n) => [...position(sf,n.getStart(sf)),...position(sf,n.end)];
  function segment(n) {
    return ts.SyntaxKind[n.kind] + (n.name ? ":" + n.name.getText(n.getSourceFile()) : "");
  }
  function key(n) {
    if (keys.has(n)) return keys.get(n);
    const sf = n.getSourceFile();
    let id = fileName(sf);
    if (n !== sf) {
      const label = segment(n);
      let ordinal = 0;
      ts.forEachChild(n.parent,c => {
        if (c === n) return true;
        if (segment(c) === label) ordinal++;
      });
      id = key(n.parent) + "/" + encodeURIComponent(label) + (ordinal ? "#" + ordinal : "");
    }
    keys.set(n,id);
    return id;
  }
  function subject(n) {
    if (!n || !owned.has(n.getSourceFile())) return undefined;
    const id = key(n);
    if (!symbols.has(id)) {
      const sf = n.getSourceFile();
      symbols.set(id,{id,name:n.name?.getText(sf) || (n === sf ? fileName(sf) : ts.SyntaxKind[n.kind]),
        kind:ts.SyntaxKind[n.kind],file:fileName(sf),span:span(sf,n)});
    }
    return id;
  }
  function unalias(s) {
    return s && s.flags & ts.SymbolFlags.Alias ? checker.getAliasedSymbol(s) : s;
  }
  function preferred(s) {
    if (!s) return;
    return s.valueDeclaration || s.declarations?.[0];
  }
  // Overloads denote one lexical binding. Anchor it to the implementation
  // when present while leaving the separately recorded call signature intact.
  function lexicalDecl(s) {
    const d = preferred(s);
    return d && ts.isFunctionDeclaration(d)
      ? s.declarations?.find(n => ts.isFunctionDeclaration(n) && n.body) || d : d;
  }
  function recordBinding(n) {
    if (!n.name || !ts.isIdentifier(n.name)) return;
    if (!(ts.isFunctionDeclaration(n) || ts.isFunctionExpression(n) || ts.isVariableDeclaration(n) ||
          ts.isParameter(n) || ts.isBindingElement(n) || ts.isClassDeclaration(n) || ts.isClassExpression(n) ||
          ts.isModuleDeclaration(n) || ts.isEnumDeclaration(n) || ts.isImportSpecifier(n) ||
          ts.isImportClause(n) || ts.isImportEqualsDeclaration(n) || ts.isNamespaceImport(n))) return;
    const s = checker.getSymbolAtLocation(n.name);
    const local = lexicalDecl(s), sf = n.getSourceFile();
    const declaration = subject(local && local.getSourceFile() === sf ? local : n);
    if (declaration && !bindings.has(declaration)) bindings.set(declaration, {declaration, name:n.name.text, file:fileName(sf),
      target:subject(lexicalDecl(unalias(s)))});
  }
  function add(rel,src,dst,n,reason,hint) {
    if (!src) return;
    const sf = n.getSourceFile();
    const row = {rel,src,file:fileName(sf),span:span(sf,n)};
    if (dst !== undefined) row.dst=dst;
    else Object.assign(row,{reason,hint:hint || ""});
    rows.push(row);
  }
  const typeText = (t,n) => checker.typeToString(t,n,ts.TypeFormatFlags.NoTruncation);
  function constant(node,value) {
    const symbol=subject(node);
    add("constant",symbol,JSON.stringify(value),node.name);
    let kind=typeof value, encoded=String(value);
    if(kind==="number") {
      const bits=Buffer.alloc(8);
      bits.writeDoubleBE(value);
      kind="f64"; encoded=bits.toString("hex");
    }
    // Noema strings consist of Unicode scalar values. Retain a spelling in
    // the syntax tree for literals with lone surrogates; they need a JS string value.
    if(kind==="string" && Buffer.from(encoded).toString("utf8")!==encoded) return;
    constants.set(symbol,{symbol,kind,value:encoded});
  }
  // Index record members at the declaration that instantiates them. A reference
  // to a generic's original property would give T instead of the substituted
  // type. Paths are arrays of keys, so a key containing "." remains one key.
  function recordFields(owner, rootType, anchor, relation) {
    if (!(rootType.flags & ts.TypeFlags.Object)) return;
    const sf = anchor.getSourceFile(), active = new Set();
    let remaining = 512;
    function expand(type, path) {
      if (!(type.flags & ts.TypeFlags.Object) || checker.isArrayType(type) ||
          checker.isTupleType(type) || type.getCallSignatures().length) return false;
      const declaration = preferred(type.aliasSymbol || type.getSymbol());
      if (declaration && !owned.has(declaration.getSourceFile())) return false;
      const properties = checker.getPropertiesOfType(type);
      if (!properties.length) return false;
      if (active.has(type) || path.length >= 16 || properties.length > remaining) {
        add(relation,owner,undefined,anchor,active.has(type) ? "recursive-record" : "record-limit",JSON.stringify(path));
        return true;
      }
      remaining -= properties.length;
      active.add(type);
      for (const prop of properties) {
        const keys = [...path,prop.getName()];
        if (prop.escapedName.startsWith("__@")) {
          add(relation,owner,undefined,anchor,"symbol-record-key",JSON.stringify(path));
          continue;
        }
        const field = checker.getTypeOfSymbolAtLocation(prop,anchor);
        if (expand(field,keys)) continue;
        const name = JSON.stringify(keys);
        const id = owner + "/@" + relation + "/" + encodeURIComponent(name);
        symbols.set(id,{id,name,kind:"CheckerField",file:fileName(sf),span:span(sf,anchor)});
        add(relation,owner,id,anchor);
        add("field-path",id,name,anchor);
        add("field-type",id,typeText(field,anchor),anchor);
      }
      active.delete(type);
      return true;
    }
    expand(rootType,[]);
  }

  // The operator span, shared by all three facts, identifies a particular
  // expression even when several uses of the same binding share a line.
  function binaryBindings(n,scope) {
    const operator = n.operatorToken;
    add("binary-operator",scope,operator.getText(),operator);
    for (const [rel,operand] of [["left-binding",n.left],["right-binding",n.right]]) {
      const expr = ts.skipOuterExpressions(operand);
      const name = ts.isPropertyAccessExpression(expr) ? expr.name : expr;
      if (!ts.isIdentifier(name) && !ts.isPrivateIdentifier(name)) continue;
      const sym = unalias(checker.getSymbolAtLocation(name));
      add(rel,scope,subject(lexicalDecl(sym)),operator,sym ? "outside-project" : "no-checker-symbol",name.text);
    }
  }

  function walk(n,scope) {
    if (n.name) recordBinding(n);
    if (ts.isFunctionLike(n) || ts.isClassLike(n) || ts.isModuleDeclaration(n)) scope = subject(n);
    if (ts.isBinaryExpression(n)) binaryBindings(n,scope);
    if (ts.isFunctionLike(n) && n.name && n.body) {
      const signature = checker.getSignatureFromDeclaration(n);
      if (signature) recordFields(scope,checker.getReturnTypeOfSignature(signature),n.name,"return-field");
    }
    if (ts.isTypeAliasDeclaration(n) || ts.isInterfaceDeclaration(n)) {
      const symbol = checker.getSymbolAtLocation(n.name);
      const declared = checker.getDeclaredTypeOfSymbol(symbol);
      const properties = checker.getPropertiesOfType(declared);
      const id = subject(n);
      add("checker-property-count",id,String(properties.length),n.name);
      for (const prop of properties) {
        if (!prop.escapedName.startsWith("__@")) {
          add("checker-property",id,prop.getName(),n.name);
          continue;
        }
        // Unique-symbol keys have process-local IDs in the checker's escaped
        // spelling. Identify the declaration of the key, including mapped keys.
        const member = preferred(prop)?.name;
        const keyType = prop.links?.nameType ||
          (member && ts.isComputedPropertyName(member) && checker.getTypeAtLocation(member.expression));
        const decl = keyType && preferred(unalias(keyType.symbol));
        add("checker-symbol-property",id,decl ? key(decl) : undefined,n.name,"unresolved-symbol-key");
      }
      for (const index of checker.getIndexInfosOfType(declared)) {
        const keyType = typeText(index.keyType,n);
        const signature = id + "/@index/" + encodeURIComponent(keyType);
        const sf = n.getSourceFile();
        symbols.set(signature,{id:signature,name:keyType,kind:"CheckerIndexSignature",file:fileName(sf),span:span(sf,n.name)});
        add("index-key-type",id,keyType,n.name);
        add("index-signature",id,signature,n.name);
        add("index-key-type",signature,keyType,n.name);
        add("index-value-type",signature,typeText(index.type,n),n.name);
      }
    }
    if ((ts.isImportClause(n) && n.name) || ts.isNamespaceImport(n) || ts.isImportSpecifier(n)) {
      const clause = ts.isImportClause(n) ? n : ts.isNamespaceImport(n) ? n.parent : n.parent.parent;
      const site = subject(n);
      const form = ts.isImportClause(n) ? "default" : ts.isNamespaceImport(n) ? "namespace" : "named";
      const alias = checker.getSymbolAtLocation(n.name);
      add("import-form",site,form,n.name);
      add("import-usage",site,clause.isTypeOnly || n.isTypeOnly ? "type" : "value",n.name);
      add("import-module",site,clause.parent.moduleSpecifier.text,n.name);
      add("binding-target",site,subject(preferred(unalias(alias))),n.name,"outside-project",n.name.text);
    }
    if (ts.isIdentifier(n) || ts.isPrivateIdentifier(n)) {
      const original = unalias(checker.getSymbolAtLocation(n));
      const decl = preferred(original);
      const dest = subject(decl);
      add("references",scope,dest,n,original ? "outside-project-or-implicit" : "no-checker-symbol",n.text);
      if (ts.isShorthandPropertyAssignment(n.parent) && n === n.parent.name) {
        // The same token declares an object key and reads a separate lexical binding.
        const value = unalias(checker.getShorthandAssignmentValueSymbol(n.parent));
        const target = subject(preferred(value));
        add("references",scope,target,n,"unresolved-shorthand-value",n.text);
        add("reads",scope,target,n,"unresolved-shorthand-value",n.text);
      }
      if (dest !== undefined) {
        const t = checker.getTypeAtLocation(n);
        add("type",dest,typeText(t,n),n);
        if (t.isUnion()) for (const part of t.types) add("type-member",dest,typeText(part,n),n);
      }
    }
    if (ts.isCallExpression(n) || ts.isNewExpression(n)) {
      const expr = n.expression;
      if (ts.isCallExpression(n)) {
        let callee = expr;
        while (ts.isParenthesizedExpression(callee) || ts.isNonNullExpression(callee) ||
               ts.isAsExpression(callee) || ts.isTypeAssertionExpression(callee) || ts.isSatisfiesExpression(callee) ||
               ts.isExpressionWithTypeArguments(callee))
          callee = callee.expression;
        if (ts.isIdentifier(callee)) {
          const sf = callee.getSourceFile();
          const symbol = unalias(checker.getSymbolAtLocation(callee));
          const d = lexicalDecl(symbol), target = subject(d);
          identifierCalls.push({file:fileName(sf),span:span(sf,callee),callee:callee.getText(sf),name:callee.text,
            ...(target ? {target} : {reason:d ? "outside-project" : "no-project-declaration"})});
        }
      }
      const ref = ts.isPropertyAccessExpression(expr) ? expr.name : expr;
      const sym = unalias(checker.getSymbolAtLocation(ref));
      const decl = preferred(sym);
      const selected = checker.getResolvedSignature(n);
      const sig = selected?.declaration;
      const kind = ts.isNewExpression(n) ? ts.SignatureKind.Construct : ts.SignatureKind.Call;
      const signatures = checker.getSignaturesOfType(checker.getTypeAtLocation(expr),kind);
      add("signature-count",scope,String(signatures.length),n);
      if (selected) add("signature-return-type",scope,typeText(checker.getReturnTypeOfSignature(selected),n),n);
      // A function symbol can point at its first overload. Only the declaration
      // with a body is an implementation that a direct call can enter.
      const implementation = decl && ts.isFunctionDeclaration(decl)
        ? sym.declarations?.find(d => ts.isFunctionDeclaration(d) && d.body)
        : decl;
      const target = subject(implementation);
      let exact = !!decl && (ts.isFunctionDeclaration(decl) || ts.isClassDeclaration(decl));
      if (decl && ts.isVariableDeclaration(decl) && (decl.parent.flags & ts.NodeFlags.Const) && decl.initializer)
        exact = ts.isArrowFunction(decl.initializer) || ts.isFunctionExpression(decl.initializer);
      const reason = !exact ? "dynamic-dispatch" : implementation ? "outside-project" : "no-implementation";
      add("calls",scope,exact ? target : undefined,n,reason,expr.getText());
      const signature = subject(sig);
      if (signature) add("signature",scope,signature,n);
    }
    if (ts.isVariableDeclaration(n) && ts.isIdentifier(n.name)) {
      const type = checker.getTypeAtLocation(n.name);
      recordFields(subject(n),type,n.name,"value-field");
      const decl = preferred(type.aliasSymbol || type.getSymbol());
      if (decl && (ts.isTypeAliasDeclaration(decl) || ts.isInterfaceDeclaration(decl) || ts.isClassDeclaration(decl)))
        add("type-declaration",subject(n),subject(decl),n.name,"outside-project");
    }
    if (ts.isVariableDeclaration(n) && n.initializer && ts.isIdentifier(n.name) && (n.parent.flags & ts.NodeFlags.Const)) {
      const v=n.initializer;
      if(ts.isStringLiteral(v)) constant(n,v.text);
      else if(ts.isNumericLiteral(v)) constant(n,Number(v.text));
      else if(v.kind===ts.SyntaxKind.TrueKeyword || v.kind===ts.SyntaxKind.FalseKeyword) constant(n,v.kind===ts.SyntaxKind.TrueKeyword);
    }
    if (ts.isEnumMember(n)) {
      const value=checker.getConstantValue(n);
      if (value!==undefined) constant(n,value);
    }
    ts.forEachChild(n,c => walk(c,scope));
  }
  for (const sf of files) {
    const root = subject(sf);
    walk(sf,root);
    const mod = checker.getSymbolAtLocation(sf);
    for (const exp of mod ? checker.getExportsOfModule(mod) : []) {
      const original = unalias(exp);
      const decl = preferred(original);
      const isTypeOnly = ((exp.flags & ts.SymbolFlags.Alias) && checker.getTypeOnlyAliasDeclaration?.(exp)) ||
        exp.declarations?.some(d => ts.isExportSpecifier(d) && (d.isTypeOnly || d.parent.parent.isTypeOnly));
      const value = original && (original.flags & ts.SymbolFlags.Value) && !isTypeOnly;
      const dest = subject(decl);
      const loc = exp.declarations?.find(d => d.getSourceFile() === sf);
      const anchor = loc?.name || loc || sf;
      if (value) {
        add("export-name",root,exp.getName(),anchor);
        add("exports-value",root,dest,anchor,"outside-project");
      }
      const type = isTypeOnly || !!(original?.flags & ts.SymbolFlags.Type);
      if (type) add("exports-type",root,dest,anchor,"outside-project");
      // A re-export can have a different public spelling from its target, and
      // two modules may export the same declaration under different names.
      const publicId = key(sf) + "/@export/" + encodeURIComponent(exp.getName());
      symbols.set(publicId,{id:publicId,name:exp.getName(),kind:"ModuleExport",file:fileName(sf),span:span(sf,anchor)});
      add("export-binding",root,publicId,anchor);
      add("binding-name",publicId,exp.getName(),anchor);
      add("binding-target",publicId,dest,anchor,"outside-project",exp.getName());
      if (value) add("export-space",publicId,"value",anchor);
      if (type) add("export-space",publicId,"type",anchor);
      if (original?.flags & ts.SymbolFlags.Namespace) add("export-space",publicId,"namespace",anchor);
    }
  }
  identifierCalls.sort((a,b)=>a.file < b.file ? -1 : a.file > b.file ? 1 : a.span[0]-b.span[0] || a.span[1]-b.span[1]);
  return {symbols:[...symbols.values()],facts:rows,constants:[...constants.values()],
    identifierCalls:{version:1,bindings:[...bindings.values()],calls:identifierCalls}};
}
module.exports = {facts};
