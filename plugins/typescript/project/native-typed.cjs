"use strict";
const path = require("node:path").posix;
const {parseTagged} = require("./native-direct.mjs");

// Only values with a faithful literal spelling can be call witnesses. Decode
// in recording mode so a legacy argument cannot create a promise or host handle.
function quote(s) {
  return JSON.stringify(s).replace(/\u2028/g,"\\u2028").replace(/\u2029/g,"\\u2029");
}
function literal(x) {
  if (x === undefined) return "void 0";
  if (x === null || typeof x === "boolean") return String(x);
  if (typeof x === "string") return quote(x);
  if (typeof x === "bigint") return String(x) + "n";
  if (typeof x === "number") {
    if (Number.isNaN(x)) return "(0/0)";
    if (!Number.isFinite(x)) return x < 0 ? "(-1/0)" : "(1/0)";
    return Object.is(x,-0) ? "-0" : String(x);
  }
  if (Array.isArray(x)) return "[" + x.map(literal).join(",") + "]";
  if (typeof x === "object" && Object.getPrototypeOf(x) === Object.prototype)
    return "{" + Object.entries(x).map(([k,v]) => quote(k) + ":" + literal(v)).join(",") + "}";
  throw Error("no plain argument literal");
}
function argument(s) {
  // In recording mode a constructor decodes to its argument list, not its result.
  if (s.startsWith("new:")) throw Error("constructor argument");
  for (const [,bits] of s.matchAll(/num:([0-9a-f]{16})/g)) {
    if (Number.isNaN(Buffer.from(bits,"hex").readDoubleBE())) throw Error("expected canonical num:nan");
  }
  return literal(parseTagged(s,"argument"));
}

// The extra source is checked but never emitted. Use only the already parsed
// project and pinned libraries, including for resolution of transitive imports.
function withCalls(ts,program,text,strict) {
  const root = program.getCurrentDirectory();
  const files = new Map(program.getSourceFiles().map(sf => [sf.fileName,sf]));
  const options = {...program.getCompilerOptions(),noEmit:true};
  if (strict) options.strictNullChecks = true;
  let name = path.join(root,"__noema_calls.ts");
  while (files.has(name)) name = name.replace(/\.ts$/,"_.ts");
  const source = ts.createSourceFile(name,text,options.target ?? ts.ScriptTarget.Latest,true);
  files.set(name,source);
  const resolve = p => path.resolve(root,p);
  const host = {
    getSourceFile:p => files.get(resolve(p)),
    readFile:p => files.get(resolve(p))?.text,
    fileExists:p => files.has(resolve(p)),
    getCurrentDirectory:() => root,
    getCanonicalFileName:resolve,
    useCaseSensitiveFileNames:() => true,
    getDefaultLibFileName:o => "/tslib/" + ts.getDefaultLibFileName(o),
    getDefaultLibLocation:() => "/tslib",
    getNewLine:() => "\n",
    writeFile:() => { throw Error("unexpected witness emit"); }
  };
  const checked = ts.createProgram({options,host,rootNames:[...program.getRootFileNames(),name]});
  return {checked,source};
}

// Assignment to any or unknown supplies no evidence of the supplied shape.
// Inspect each contextual type, including values inside records and arrays.
function typed(ts,checker,node) {
  const type = checker.getContextualType(node);
  if (!type || type.flags & (ts.TypeFlags.Any | ts.TypeFlags.Unknown)) return false;
  if (ts.isArrayLiteralExpression(node)) return node.elements.every(n => typed(ts,checker,n));
  if (ts.isObjectLiteralExpression(node))
    return node.properties.every(p => ts.isPropertyAssignment(p) && typed(ts,checker,p.initializer));
  return true;
}

function eligible(ts,{program},rows) {
  // Agreement also uses this helper. Resolve its export after module initialization.
  const {checkEntry} = require("./native-agreement.cjs");
  const imports = new Map(), calls = [];
  if (program.getCompilerOptions().noCheck) return [];
  for (const {id,key,args} of rows) {
    try {
      const member = checkEntry(ts,program,key,true);
      const [file,symbol] = key.split(":");
      const decl = member.valueDeclaration, sf = decl.getSourceFile();
      if (sf.isDeclarationFile || sf.checkJsDirective?.enabled === false ||
          ts.isInJSFile(sf) && !ts.isCheckJsEnabledForFile(sf,program.getCompilerOptions())) continue;
      const values = args.map(argument);
      if (!imports.has(file)) imports.set(file,imports.size);
      const index = imports.get(file);
      const access = symbol.split(".").map(n => "[" + quote(n) + "]").join("");
      calls.push({id,index,decl,text:"m" + index + access + "(" + values.join(",") + ");"});
    } catch {
      // Unsupported entries and legacy stress inputs remain regression cases.
    }
  }
  if (!calls.length) return [];
  const lines = [...imports].map(([file,i]) =>
    "import * as m" + i + " from " + quote("./" + file.replace(/\.([cm]?)tsx?$/,".$1js")) + ";");
  const text = [...lines,...calls.map(c => c.text)].join("\n");
  const options = program.getCompilerOptions();
  const original = checkCalls(ts,program,text,lines,calls,false);
  if (options.strictNullChecks ?? options.strict) return original;
  // Null-sensitive types can differ between configurations. Require both.
  const strict = new Set(checkCalls(ts,program,text,lines,calls,true));
  return original.filter(id=>strict.has(id));
}

function checkCalls(ts,program,text,lines,calls,strict) {
  const {checked,source} = withCalls(ts,program,text,strict);
  const checker = checked.getTypeChecker();
  if (checked.getSyntacticDiagnostics(source).length || source.statements.length !== lines.length + calls.length)
    return [];
  const errors = new Set();
  for (const d of checked.getSemanticDiagnostics(source)) {
    if (d.start === undefined) return [];
    errors.add(source.getLineAndCharacterOfPosition(d.start).line);
  }
  const valid = [];
  for (const [i,{id,index,decl}] of calls.entries()) {
    const line = lines.length + i;
    if (errors.has(index) || errors.has(line)) continue;
    const call = source.statements[line].expression;
    if (!ts.isCallExpression(call)) continue;
    // A same-named module or path mapping must not substitute another signature.
    const signature = checker.getResolvedSignature(call);
    // The driver extracts the function before invoking it, without a receiver.
    if (!signature || signature.thisParameter) continue;
    if (ts.isVariableDeclaration(decl)) {
      const member = checker.getSymbolAtLocation(call.expression.argumentExpression);
      if (member?.valueDeclaration !== decl || !signature.declaration) continue;
    } else if (signature.declaration !== decl) continue;
    if (call.arguments.every(n => typed(ts,checker,n))) valid.push(id);
  }
  return valid;
}
module.exports = {eligible};
