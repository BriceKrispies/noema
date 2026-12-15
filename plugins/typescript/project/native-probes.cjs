"use strict";
// WG-7073. Produce inputs only. Native evaluation and independent execution of
// the checked emit decide whether any of these calls is a usable witness.
const {checkEntry} = require("./native-agreement.cjs");
const limit = 40;
class Unsupported extends Error {}
function refuse(message) { throw new Unsupported(message); }

function hex(s) {
  if (s.length > 1024 || /[\ud800-\udfff]/u.test(s)) refuse("unsupported UTF-16 input");
  return Buffer.from(s,"utf16le").swap16().toString("hex");
}
function num(n) {
  const bytes = Buffer.alloc(8);
  bytes.writeDoubleBE(n);
  return "num:" + bytes.toString("hex");
}
const str = s => "str:" + hex(s);
const arr = xs => "arr:[" + xs.join(",") + "]";
const unique = xs => [...new Set(xs)].slice(0,limit);
const dates = ["1970-01-01T00:00:00Z","1970-01-01T00:00:01Z","1970-01-01T00:01:00Z",
  "2000-02-29T23:59:59.999Z","2000-03-01T00:00:00+01:00","2000-13-01T00:00:00Z"];
const strings = ["","x","y","/","/x","/x/y","/:x","/*","0","1","1,2"," 3 ","x,y",
  "12:00","é","a\tb\n","{}",'{"x":true}',...dates];
const numbers = [0,1,-1,2,3,4,5,-2,10,15,16,31,32,60,99,100,101,-100,-0];

// Enumerate small products exactly. For larger products alternate aligned
// samples, offset samples (unequal arguments), and single-coordinate changes.
function vectors(domains, min = domains.length) {
  const rows = new Map();
  function add(row) {
    const key = JSON.stringify(row);
    if (key.length > 32768) refuse("argument size limit");
    if (rows.size < limit) rows.set(key,row);
  }
  let size = min===0 ? 1 : 0, product = 1;
  for (const [i,d] of domains.entries()) {
    product *= d.length;
    if (i>=min-1) size += product;
  }
  if (size <= limit) {
    function visit(row) {
      if (row.length>=min) add(row);
      if (row.length<domains.length) for (const item of domains[row.length]) visit([...row,item]);
    }
    visit([]);
  } else {
    const first = domains.map(d => d[0]);
    for (let i=min; i<domains.length; i++) add(first.slice(0,i));
    for (let k=0; k<limit && rows.size<limit; k++) {
      add(domains.map(d => d[k%d.length]));
      add(domains.map((d,i) => d[(k+i)%d.length]));
      for (const [i,d] of domains.entries())
        if (k && k<d.length) add(first.with(i,d[k]));
    }
  }
  return [...rows.values()];
}

// Only use a literal when the compared expression resolves to that exact
// parameter. Date parsing in the native runtime accepts the ISO grammar.
function hints(ts,checker,fn) {
  const bySymbol = new Map();
  for (const p of fn.parameters) if (ts.isIdentifier(p.name)) {
    const symbol = checker.getSymbolAtLocation(p.name);
    if (symbol) bySymbol.set(symbol,{numbers:[],strings:[]});
  }
  const hint = n => n && ts.isIdentifier(n) && bySymbol.get(checker.getSymbolAtLocation(n));
  function boundary(arg,other) {
    const h = hint(arg);
    if (!h) return;
    const t = checker.getTypeAtLocation(other);
    if (t.isStringLiteral() && h.strings.length < 12) h.strings.push(t.value);
    if (t.isNumberLiteral() && h.numbers.length < 12 && Number.isSafeInteger(t.value))
      h.numbers.push(t.value,t.value-1,t.value+1);
  }
  function visit(n) {
    if (ts.isFunctionLike(n) || ts.isClassLike(n) || ts.isTypeNode(n)) return;
    if (ts.isBinaryExpression(n) && ["<","<=",">",">=","==","!=","===","!=="].includes(n.operatorToken.getText())) {
      boundary(n.left,n.right);
      boundary(n.right,n.left);
    }
    if (ts.isSwitchStatement(n)) for (const c of n.caseBlock.clauses)
      if (ts.isCaseClause(c)) boundary(n.expression,c.expression);
    if (ts.isCallExpression(n) || ts.isNewExpression(n)) {
      const h = hint(n.arguments?.[0]);
      if (h) {
        const decl = checker.getResolvedSignature(n)?.declaration;
        if (decl?.getSourceFile().fileName.startsWith("/tslib/") && decl.parent.name?.text === "DateConstructor" &&
            (ts.isConstructSignatureDeclaration(decl) || decl.name?.text === "parse")) h.date = true;
      }
    }
    ts.forEachChild(n,visit);
  }
  visit(fn.body);
  // A contextually typed arrow may have different parameter names and symbols
  // in its public call signature. Match the implementation by position.
  return fn.parameters.map(p=>hint(p.name));
}

function sample(ts,checker,fn,sig) {
  const F = ts.TypeFlags;
  const inputs = hints(ts,checker,fn);
  let budget = 256;
  function domain(t,depth,h) {
    if (--budget<0 || depth>6) refuse("recursive or large argument type");
    if (t.flags & F.Null) return ["null"];
    if (t.flags & F.Undefined) return ["undef"];
    if (t.flags & F.Boolean) return ["bool:0","bool:1"];
    if (t.flags & F.BooleanLiteral) return [t.intrinsicName==="true" ? "bool:1" : "bool:0"];
    if (t.isNumberLiteral()) return [num(t.value)];
    if (t.isStringLiteral()) return [str(t.value)];
    if (t.flags & F.BigIntLiteral) {
      const {negative,base10Value} = t.value;
      return ["big:" + (negative && base10Value!=="0" ? "-" : "") + base10Value];
    }
    if (t.flags & F.BigInt) return ["big:0","big:1","big:-1","big:100","big:-100"];
    if (t.flags & F.Number) return unique([...(h?.numbers ?? []),...numbers].map(num));
    if (t.flags & F.String) return unique((h?.date ? dates : [...(h?.strings ?? []),...strings]).map(str));
    const child = type => domain(type,depth+1);
    if (t.isUnion()) {
      // Interleave arms so e.g. null and each discriminant survive truncation.
      const arms = t.types.map(type => domain(type,depth+1,h));
      return unique(Array.from({length:limit},(_,i) => arms.filter(a=>i<a.length).map(a=>a[i])).flat());
    }
    if (checker.isTupleType(t)) {
      if (t.target.hasRestElement || t.target.fixedLength>16) refuse("variable or large tuple");
      const items = checker.getTypeArguments(t).map((type,i) => {
        const choices = child(type);
        // Under exactOptionalPropertyTypes a read may include undefined even
        // when explicitly writing undefined would be illegal.
        return i<t.target.minLength ? choices : choices.filter(v=>v!=="undef");
      });
      const stop = items.findIndex(d=>!d.length);
      return vectors(stop<0 ? items : items.slice(0,stop),t.target.minLength).map(arr);
    }
    if (checker.isArrayType(t)) {
      const items = child(checker.getTypeArguments(t)[0]);
      return unique([arr([]),arr([items[0]]),arr(items.slice(0,2)),arr([items[0],items[0]]),
        ...items.map(x=>arr([x]))]);
    }
    if (!(t.flags & F.Object) || t.symbol?.flags & ts.SymbolFlags.Class ||
        t.getCallSignatures().length || t.getConstructSignatures().length || checker.getIndexInfosOfType(t).length)
      refuse("unsupported argument type " + checker.typeToString(t));
    const props = checker.getPropertiesOfType(t);
    if (!props.length || props.length>16) refuse("empty or large record");
    const fields = props.map(p => {
      const d = p.valueDeclaration ?? p.declarations?.[0];
      if (!d || !d.getSourceFile().fileName.startsWith("/project/") ||
          !(ts.isPropertySignature(d) || ts.isPropertyAssignment(d)) ||
          ts.isComputedPropertyName(d.name) || p.name==="__proto__") refuse("unsupported record field " + p.name);
      const values = child(checker.getTypeOfSymbolAtLocation(p,fn));
      const optional = p.flags & ts.SymbolFlags.Optional;
      const entries = values.filter(v=>!optional || v!=="undef").map(v=>hex(p.name)+"="+v);
      return optional ? ["",...entries] : entries;
    });
    return vectors(fields).map(row=>"rec:{" + row.filter(Boolean).join(",") + "}");
  }
  const params = sig.getParameters();
  if (sig.typeParameters?.length || sig.thisParameter || fn.typeParameters?.length || fn.asteriskToken ||
      params.length>16 || params.some(p=>p.valueDeclaration?.dotDotDotToken))
    refuse("generic, receiver, generator, rest or large signature");
  const domains = params.map((p,i)=>domain(checker.getTypeOfSymbolAtLocation(p,fn),0,inputs[i]));
  return vectors(domains,sig.minArgumentCount);
}

function generate(ts,result,file,symbol) {
  const {program} = result;
  const key = file + ":" + symbol;
  if (/[\0\t\r\n]/.test(key)) return {cases:"",reason:"invalid entry key"};
  let member;
  try { member = checkEntry(ts,program,key,true); }
  catch (e) { return {cases:"",reason:e.message}; }
  const checker = program.getTypeChecker(), decl = member.valueDeclaration;
  const fn = ts.isVariableDeclaration(decl) ? decl.initializer : decl;
  const source = fn.getSourceFile(), options = program.getCompilerOptions();
  if (source.isDeclarationFile || options.noCheck || ts.skipTypeChecking(source,options,program) ||
      source.commentDirectives?.length || source.checkJsDirective?.enabled===false ||
      ts.isInJSFile(source) && !ts.isCheckJsEnabledForFile(source,options))
    return {cases:"",reason:"unchecked entry " + key};
  const signatures = checker.getTypeOfSymbolAtLocation(member,decl).getCallSignatures();
  if (signatures.length!==1) return {cases:"",reason:"expected one callable signature at " + key};
  try {
    const rows = sample(ts,checker,fn,signatures[0]);
    const id = "typed-" + Buffer.from(key,"utf16le").toString("base64url") + "-";
    return {cases:rows.map((args,i)=>[id+i,key,...args].join("\t")+"\n").join("")};
  } catch (e) {
    if (!(e instanceof Unsupported)) throw e;
    return {cases:"",reason:key + ": " + e.message};
  }
}

module.exports = {generate};
