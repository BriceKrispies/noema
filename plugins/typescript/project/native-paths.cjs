"use strict";
// Align the deliberately small inverse grammar with the *final* kernel
// result paths. Any control flow we cannot pair one-to-one is a refusal.
const {logical} = require("./compiler.cjs");
const {replaceTerminals,identifierTerminals} = require("./syntax.cjs");

function inspect(ts, result, file, symbol, paths) {
  const sf = result.program.getSourceFile(logical(file));
  const fail = message => { throw Error("writer.typescript.lower.unsupported " + file + ":" + symbol + " " + message); };
  if (!sf || !file.endsWith(".ts") || sf.isDeclarationFile ||
      !(result.options.strictNullChecks ?? result.options.strict) || result.options.noCheck)
    fail("requires checked TypeScript with strict null checking");
  const checker = result.program.getTypeChecker();
  const matches = sf.statements.filter(n => ts.isFunctionDeclaration(n) && n.name?.text === symbol);
  const fn = matches[0];
  if (matches.length !== 1 || !fn.body || fn.asteriskToken || fn.typeParameters || !fn.parameters.length ||
      fn.type?.kind !== ts.SyntaxKind.StringKeyword || fn.modifiers?.length !== 1 ||
      fn.modifiers[0].kind !== ts.SyntaxKind.ExportKeyword)
    fail("requires one named exported synchronous function returning string");
  const params = fn.parameters.map(p => {
    if (!ts.isIdentifier(p.name) || p.name.text === "this" || p.initializer || p.dotDotDotToken ||
        p.questionToken || !p.type || p.modifiers || p.name.getText(sf) !== p.name.text)
      fail("requires plain typed parameters");
    return checker.getSymbolAtLocation(p.name);
  });
  if (params.some(p => !p || p.declarations?.length !== 1) || new Set(params).size !== params.length)
    fail("ambiguous parameter");
  const reads = [], origins = new Map();
  const terminals = identifierTerminals(ts,result.files.find(f=>f.path===file));
  function terminal(n) {
    const row = terminals.get(n.getStart(sf));
    if (!row || row.end!==n.end || row.text!==n.getText(sf) || row.form!=="word")
      fail("unmatched or escaped identifier at " + n.getStart(sf));
    return row.index;
  }
  // Refuse assignments even in conditions, bindings nested in expressions,
  // assertions and calls to dynamic scope. Do not try to simulate aliasing.
  function check(n, path) {
    if (ts.isFunctionLike(n) || ts.isClassLike(n) || ts.isAsExpression(n) ||
        ts.isTypeAssertionExpression(n) || ts.isNonNullExpression(n) ||
        ts.isBinaryExpression(n) && ts.isAssignmentOperator(n.operatorToken.kind) ||
        ts.isPostfixUnaryExpression(n) || ts.isPrefixUnaryExpression(n) &&
          [ts.SyntaxKind.PlusPlusToken,ts.SyntaxKind.MinusMinusToken].includes(n.operator) ||
        ts.isIdentifier(n) && (n.text === "eval" || n.text === "arguments"))
      fail("mutation, assertion or nested scope at " + n.getStart(sf));
    if (ts.isIdentifier(n)) {
      const param = params.indexOf(checker.getSymbolAtLocation(n));
      if (param !== -1) reads.push({param, name:n.text, start:n.getStart(sf), end:n.end,
        expression:path,terminal:terminal(n),binder:terminal(fn.parameters[param].name)});
    }
    let child = 0;
    ts.forEachChild(n,c => check(c,[...path,child++]));
  }
  check(fn.body,[]);
  function expression(n, path) {
    if (ts.isConditionalExpression(n)) {
      expression(n.whenTrue,path+"T");
      expression(n.whenFalse,path+"F");
    } else if (ts.isIdentifier(n)) {
      const param = params.indexOf(checker.getSymbolAtLocation(n));
      if (param < 0 || origins.has(path)) fail("unbound or duplicated read at " + path);
      origins.set(path,{node:n,param});
    } else if (!ts.isStringLiteral(n)) fail("unsupported return at " + n.getStart(sf));
  }
  function branch(n, path) {
    statements(ts.isBlock(n) ? n.statements : [n],path);
  }
  function statements(stmts, path) {
    const [first,...rest] = stmts;
    if (first && ts.isReturnStatement(first) && first.expression && !rest.length)
      return expression(first.expression,path);
    if (!first || !ts.isIfStatement(first) || Boolean(first.elseStatement) === Boolean(rest.length))
      fail("expected an exhaustive return tree at " + path);
    branch(first.thenStatement,path+"T");
    if (first.elseStatement) branch(first.elseStatement,path+"F");
    else statements(rest,path+"F");
  }
  statements(fn.body.statements,"");
  if (new Set(paths.map(p => p.path)).size !== paths.length || paths.length !== origins.size)
    fail("ambiguous result paths");
  const sites = paths.map(({path,from,to}) => {
    const origin = origins.get(path);
    if (!origin || origin.param !== from || !params[to]) fail("binder mismatch at " + path);
    const n = origin.node;
    for (const index of [from,to]) {
      const type = checker.getTypeFromTypeNode(fn.parameters[index].type);
      const parts = type.isUnion() ? type.types : [type];
      if (!parts.some(t=>t.flags===ts.TypeFlags.String) ||
          parts.some(t=>![ts.TypeFlags.String,ts.TypeFlags.Null].includes(t.flags)))
        fail("requires a string or nullable string binding at " + path);
    }
    if (n.getText(sf) !== n.text || checker.getTypeAtLocation(n).flags !== ts.TypeFlags.String)
      fail("requires a plain read narrowed to string at " + path);
    const start = n.getStart(sf), end = n.end;
    const target = fn.parameters[to].name.text;
    if (checker.resolveName(target,n,ts.SymbolFlags.Value,false) !== params[to])
      fail("capture at " + path);
    const location = sf.getLineAndCharacterOfPosition(start);
    return {path,from,to,start,end,old:n.text,value:target,terminal:terminal(n),
      line:location.line+1,column:location.character+1,
      byteStart:Buffer.byteLength(sf.text.slice(0,start)),byteEnd:Buffer.byteLength(sf.text.slice(0,end))};
  });
  const target = result.query.symbols.find(s => s.name === symbol && s.file === file && s.kind === "FunctionDeclaration");
  const callers = result.query.facts.filter(f => f.rel === "calls" && target && f.dst === target.id);
  return {sites,reads,callers,unknownCalls:result.query.facts.filter(f => f.rel === "calls" && f.reason).length};
}

// Compare bindings across compilations by traversal order and declaration
// identity. Compiler symbol numbers and byte positions do not survive edits.
function bindings(ts, result) {
  const checker = result.program.getTypeChecker(), keys = new Map(), refs = [];
  for (const sf of result.checked) {
    let index = 0;
    function visit(n) {
      keys.set(n,sf.fileName+"#"+index++);
      if (ts.isIdentifier(n)) refs.push(n);
      ts.forEachChild(n,visit);
    }
    visit(sf);
  }
  return refs.map(n => {
    const decls = checker.getSymbolAtLocation(n)?.declarations || [];
    return [keys.get(n),n.text,decls.map(d=>keys.get(d) ?? [d.getSourceFile().fileName,d.pos,d.end])];
  });
}

function lower(ts, files, texts, file, site) {
  const expected = structuredClone(files);
  const row = expected.find(r=>r.path === file);
  const original = texts.get(file);
  const token = [String(ts.SyntaxKind.Identifier),"word",site.value,""];
  const printed = replaceTerminals(row,[{start:site.start,old:site.old,token}]);
  const bytes = Buffer.from(original);
  const intended = Buffer.concat([bytes.subarray(0,site.byteStart),Buffer.from(site.value),bytes.subarray(site.byteEnd)]);
  if (!Buffer.from(printed).equals(intended)) throw Error("writer.reingest.mismatch outside result read");
  const candidate = new Map(texts);
  candidate.set(file,printed);
  return {expected,candidate};
}
module.exports = {inspect,bindings,lower};
