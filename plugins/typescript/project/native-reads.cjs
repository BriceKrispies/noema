"use strict";
// A replaceable read is identified by both its use and its declaration.
// Names and kernel de Bruijn indices alone do not identify a source binding.
const {isDeepStrictEqual:equal} = require("node:util");
const {logical} = require("./compiler.cjs");

// A result is a mutable compiler graph. Each verification walks the current
// graph, even if a prior operation inspected the same result object.
function index(ts,result) {
  const members=result.program.getSourceFiles().filter(sf=>sf.fileName.startsWith("/project/"));
  if (members.length!==result.checked.length || members.some((sf,i)=>sf!==result.checked[i]))
    throw Error("native.binding: checked program coverage differs");
  const checker=result.program.getTypeChecker(), keys=new Map(), refs=[], calls=[], computed=[];
  for (const sf of result.checked) {
    let ordinal=0;
    function visit(n) {
      keys.set(n,sf.fileName+"#"+ordinal++);
      if (ts.isIdentifier(n) || ts.isStringLiteral(n) && ts.isElementAccessExpression(n.parent) &&
          n.parent.argumentExpression===n) refs.push(n);
      if (ts.isCallExpression(n) || ts.isNewExpression(n)) calls.push(n);
      if (ts.isElementAccessExpression(n) && !ts.isStringLiteral(n.argumentExpression))
        computed.push(n.argumentExpression);
      ts.forEachChild(n,visit);
    }
    visit(sf);
  }
  // Structural ordinals survive spelling and width changes. External
  // declarations are in pinned, unchanged compiler inputs.
  const key=n=>n && (keys.get(n) ?? [n.getSourceFile().fileName,n.pos,n.end]);
  const uses=new Map();
  for (const n of refs) {
    if (!ts.isIdentifier(n) || n.parent.name===n && !ts.isShorthandPropertyAssignment(n.parent)) continue;
    const s=ts.isShorthandPropertyAssignment(n.parent) ?
      checker.getShorthandAssignmentValueSymbol(n.parent) : checker.getSymbolAtLocation(n);
    if (!s) continue;
    if (!uses.has(s)) uses.set(s,[]);
    uses.get(s).push(n);
  }
  return {keys,uses,flow:skip=>refs.map(n=>skip.has(key(n)) ? null : checker.typeToString(checker.getTypeAtLocation(n),n,
      ts.TypeFormatFlags.NoTruncation)),links:()=>refs.map(n=>[key(n),n.text,
    (checker.getSymbolAtLocation(n)?.declarations || []).map(key)]),
    calls:()=>calls.map(n=>{
      const sig=checker.getResolvedSignature(n);
      return [key(n),key(sig?.declaration),sig && checker.signatureToString(sig,n,ts.TypeFormatFlags.NoTruncation)];
    }),
    computed:()=>computed.map(n=>[key(n),checker.typeToString(checker.getTypeAtLocation(n),n,
      ts.TypeFormatFlags.NoTruncation)])};
}

// Allow only value positions. A receiver, computed name, guard, assignment
// target, shorthand, assertion or function position has different semantics.
function valuePosition(ts,checker,n,owner,alias) {
  while (n!==owner) {
    const p=n.parent;
    if (!p) return false;
    if (ts.isReturnStatement(p) || ts.isArrowFunction(p) && p.body===n) return true;
    if (ts.isVariableDeclaration(p)) return p.initializer===n && alias(p);
    if (ts.isFunctionLike(p) && p!==owner) return false;
    if (ts.isCallExpression(p) || ts.isNewExpression(p)) {
      if (!p.arguments?.includes(n) || !checker.getResolvedSignature(p)?.declaration) return false;
    } else if (ts.isConditionalExpression(p)) {
      if (p.condition===n) return false;
    } else if (ts.isBinaryExpression(p)) {
      if (ts.isAssignmentOperator(p.operatorToken.kind) ||
          ["&&","||","??",","].includes(p.operatorToken.getText())) return false;
    } else if (ts.isExpressionStatement(p)) return ts.isCallExpression(n);
    else if (!(ts.isParenthesizedExpression(p) || ts.isArrayLiteralExpression(p) ||
       ts.isPropertyAssignment(p) && p.initializer===n || ts.isObjectLiteralExpression(p) ||
       ts.isTemplateSpan(p) && p.expression===n || ts.isTemplateExpression(p) ||
       ts.isAwaitExpression(p))) return false;
    n=p;
  }
  return false;
}

function reads(ts,result,owner) {
  if (!(result.options.strictNullChecks ?? result.options.strict)) return ()=>undefined;
  const sf=owner.getSourceFile(), checker=result.program.getTypeChecker();
  const {keys,uses}=index(ts,result);
  // Follow aliases in both directions. Moving a read into a local must
  // not make a guard, receiver, computed name or write into a data use.
  const positions=new Map();
  function alias(d) {
    if (positions.has(d)) return positions.get(d);
    positions.set(d,false);
    if (!ts.isIdentifier(d.name) || !(d.parent.flags & ts.NodeFlags.Const) ||
        !ts.isVariableStatement(d.parent.parent) || d.parent.parent.modifiers?.length) return false;
    const consumers=uses.get(checker.getSymbolAtLocation(d.name));
    const allowed=!!consumers?.length && consumers.every(n=>
      ts.findAncestor(n,ts.isFunctionLike)===owner && valuePosition(ts,checker,n,owner,alias));
    positions.set(d,allowed);
    return allowed;
  }
  const scalar=t=>t===checker.getStringType() || t===checker.getNumberType() ||
    t===checker.getBooleanType() || t.flags===ts.TypeFlags.BigInt;
  function lexical(decl,n) {
    if (!(ts.isParameter(decl) || ts.isVariableDeclaration(decl) &&
         (decl.parent.flags & ts.NodeFlags.Const) && decl.initializer && decl.end<=n.pos)) return false;
    if (ts.isParameter(decl) && (decl.initializer || decl.dotDotDotToken || decl.questionToken)) return false;
    // No new captured variables. A substitution must leave the closure's
    // environment and evaluation order intact.
    for (let p=decl.parent;p;p=p.parent) {
      if (p===owner) return true;
      if (ts.isFunctionLike(p) || ts.isClassLike(p)) return false;
    }
    return false;
  }
  function data(decl) {
    return ts.isPropertySignature(decl) || ts.isPropertyAssignment(decl) ||
      ts.isPropertyDeclaration(decl) && !decl.modifiers?.some(m=>m.kind===ts.SyntaxKind.AccessorKeyword);
  }
  return function inspect(n) {
    const bracket=ts.isElementAccessExpression(n);
    const field=ts.isPropertyAccessExpression(n) || bracket;
    if (!field && !ts.isIdentifier(n)) return;
    const token=bracket ? n.argumentExpression : field ? n.name : n;
    if (!valuePosition(ts,checker,n,owner,alias)) return;
    if (bracket) {
      if (!ts.isStringLiteral(token) || token.getText(sf).slice(1,-1)!==token.text) return;
    } else if (!ts.isIdentifier(token) || token.getText(sf)!==token.text) return;
    const type=checker.getTypeAtLocation(n), symbol=checker.getSymbolAtLocation(token);
    if (!scalar(type) || !symbol) return;
    let options;
    if (field) {
      if (n.questionDotToken || !(ts.isIdentifier(n.expression) || n.expression.kind===ts.SyntaxKind.ThisKeyword)) return;
      const receiver=checker.getTypeAtLocation(n.expression);
      if (!(receiver.flags & ts.TypeFlags.Object) || receiver.isUnionOrIntersection()) return;
      options=checker.getPropertiesOfType(receiver);
    } else {
      options=checker.getSymbolsInScope(n,ts.SymbolFlags.BlockScopedVariable | ts.SymbolFlags.FunctionScopedVariable);
    }
    function binding(s) {
      if (s.declarations?.length!==1) return;
      const d=s.declarations[0];
      if (!keys.has(d) || !d.name || !ts.isIdentifier(d.name) || d.name.text!==s.name ||
          d.name.getText(d.getSourceFile())!==s.name || s.name==="this") return;
      if (field ? !data(d) : !lexical(d,n) ||
          checker.resolveName(s.name,n,ts.SymbolFlags.Value,false)!==s) return;
      // A flow-narrowed value must not be substituted for a wider binding.
      if (checker.getTypeOfSymbolAtLocation(s,d)!==type) return;
      return keys.get(d);
    }
    const from=binding(symbol);
    if (!from) return;
    const choices=[];
    for (const s of options) {
      if (s.name===symbol.name) continue;
      const to=binding(s);
      if (to && to!==from) choices.push({value:s.name,to});
    }
    if (!choices.length) return;
    return {token,kind:field ? "member" : "binding",from,fromName:token.text,choices,
      reference:keys.get(token),type:checker.typeToString(type)};
  };
}

function verify(ts,before,after,edits,parameter,file) {
  const a=index(ts,before), b=index(ts,after);
  const old=a.links(), next=b.links();
  const fail=()=>{throw Error("native.binding: unrelated reference, declaration or call signature changed");};
  if (old.length!==next.length || !equal(a.calls(),b.calls()) || !equal(a.computed(),b.computed())) fail();
  const approved=new Map(edits.filter(s=>s.reference).map(s=>[s.reference,s]));
  if (approved.size && !equal(a.flow(approved),b.flow(approved)))
    throw Error("writer.typescript.lower.unsupported: read substitution changes flow types");
  let changed=0;
  for(let i=0;i<old.length;i++) {
    if (equal(old[i],next[i])) continue;
    if (parameter) {
      // The result rule independently resolves each parameter and terminal.
      if (old[i][0]!==next[i][0]) fail();
      changed++;
      continue;
    }
    const s=approved.get(old[i][0]);
    if (!s || !equal(old[i],[s.reference,s.fromName,[s.from]]) ||
        !equal(next[i],[s.reference,s.toName,[s.to]]) ||
        !s.reference.startsWith(logical(file)+"#")) fail();
    approved.delete(s.reference);
  }
  if (approved.size || changed!==(parameter ? edits.length : 0)) fail();
}
module.exports={reads,verify};
