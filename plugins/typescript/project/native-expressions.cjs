"use strict";
const {logical} = require("./compiler.cjs");
const {replaceTerminals} = require("./syntax.cjs");
const {reads} = require("./native-reads.cjs");

// Invert families of expression rules by their image in the native tree.
// Candidate locations are hypotheses. A unique complete forward translation
// is mandatory, including for repeated values and compiler-generated leaves.
const families = [
  ["<","<="], [">",">="], ["===","!=="], ["==","!="],
  ["+","-"], ["*","/","%"], ["<<",">>",">>>"]
];
const operators = new Map(families.flatMap(group => group.map(op=>[op,group.filter(s=>s!==op)])));
const limit = 24;
const fail = reason => { throw Error("writer.typescript.lower.unsupported " + reason); };
const encoded = s => Buffer.from(s,"utf16le").toString("hex");

function scalar(kind,value) {
  if (kind==="string") return Buffer.from(value,"hex").toString("utf16le");
  if (kind==="boolean") return value;
  const b = Buffer.alloc(8);
  b.writeBigUInt64LE(BigInt(value));
  const n=b.readDoubleLE();
  if (!Number.isFinite(n) || n<0 || Object.is(n,-0)) fail("requires a finite nonnegative numeric terminal");
  return String(n);
}
function bits(n) {
  const b=Buffer.alloc(8);
  b.writeDoubleLE(n);
  return b.readBigUInt64LE().toString();
}

function token(ts,n,kind,value,raw) {
  const k=String(n.kind);
  if (kind==="operator" || kind==="boolean") return [String(ts.stringToToken(value)),"fixed",value,""];
  if (kind==="number") return [k,"word",value,""];
  const q=raw[0];
  let body=JSON.stringify(value).slice(1,-1);
  if (q!=='"') body=body.replace(/\\"/g,'"');
  if (q==="'") body=body.replace(/'/g,"\\'");
  if (q==="'" || q==='"') {
    if (body===value) return [k,q==="'"?"single":"double",value,""];
    return [k,"spelled",encoded(value),q+body+q];
  }
  // A template fragment owns its delimiters. Do not create interpolation
  // or change the raw text of a tagged template.
  body=body.replace(/\x60/g,"\\\x60").replace(/\$\{/g,"\\$&");
  const suffix = raw.endsWith("\x60") ? "\x60" : "$"+"{";
  return [k,"spelled",encoded(value),q+body+suffix];
}
function spelling(t) {
  return t[1]==="single" ? "'"+t[2]+"'" : t[1]==="double" ? '"'+t[2]+'"' :
    t[1]==="spelled" ? t[3] : t[2];
}

// Match the checked export's exact owner, including lifted callbacks. The
// surrounding function never owns the nested function's tokens.
function candidates(ts,result,source) {
  const sf=result.program.getSourceFile(logical(source.file));
  if (!sf || sf.isDeclarationFile || result.options.noCheck) return [];
  const out=[], owners=[];
  function locate(n) {
    if (n.end<source.end || n.pos>source.start) return;
    if (n.getStart(sf)===source.start && n.end===source.end && ts.SyntaxKind[n.kind]===source.kind)
      owners.push(n);
    ts.forEachChild(n,locate);
  }
  locate(sf);
  if (owners.length!==1) return [];
  const owner=owners[0];
  const inspectRead=reads(ts,result,owner);
  function add(n,kind,old,read) {
    const start=n.getStart(sf), end=n.end, raw=n.getText(sf);
    const native=kind==="operator" ? [] : source.leaves.filter(l=>kind==="binding" ? l.kind==="var" :
      l.kind===(kind==="member" ? "string" : kind) && l.old===old).map(l=>l.path);
    if (kind!=="operator" && !native.length) return;
    // An inverse followed by its reverse must recover the original terminal,
    // including radix, escape spelling and template line endings.
    if (kind==="number" && !Number.isFinite(Number(n.text))) return;
    if (!read && kind!=="operator" && spelling(token(ts,n,kind,scalar(kind,old),raw))!==raw) return;
    const {line,character}=sf.getLineAndCharacterOfPosition(start);
    out.push({kind,old:raw,start,end,line:line+1,column:character+1,native,encoded:old,...read,
      byteStart:Buffer.byteLength(sf.text.slice(0,start)),byteEnd:Buffer.byteLength(sf.text.slice(0,end)),
      make:value=>read && ts.isIdentifier(n) ? [String(ts.SyntaxKind.Identifier),"word",value,""] :
        token(ts,n,kind,value,raw)});
  }
  function visit(n) {
    if (n!==owner && (ts.isFunctionLike(n) || ts.isClassLike(n) || ts.isTypeNode(n))) return;
    const p=n.parent;
    if (ts.isTaggedTemplateExpression(n) || ts.isImportDeclaration(n) ||
        ts.isExportDeclaration(n) || ts.isJsxElement(n) || ts.isJsxSelfClosingElement(n)) return;
    if (p.name===n || ts.isComputedPropertyName(n) || ts.isComputedPropertyName(p) || ts.isLiteralTypeNode(p) ||
        ts.isElementAccessExpression(p) && p.argumentExpression===n ||
        ts.isExpressionStatement(p) && ts.isStringLiteral(n)) return;
    if (ts.isBinaryExpression(n)) {
      const op=n.operatorToken.getText(sf);
      if (operators.has(op)) add(n.operatorToken,"operator",op);
    }
    const selection=inspectRead(n);
    if (selection) {
      const {token:use,kind,...read}=selection;
      add(use,kind,kind==="member" ? encoded(use.text) : undefined,read);
    }
    if (ts.isNumericLiteral(n)) add(n,"number",bits(Number(n.text)));
    else if (n.kind===ts.SyntaxKind.TrueKeyword || n.kind===ts.SyntaxKind.FalseKeyword)
      add(n,"boolean",n.getText(sf));
    else if (ts.isStringLiteral(n) || ts.isTemplateLiteralToken(n)) {
      if (ts.isCallExpression(p) && p.expression.kind===ts.SyntaxKind.ImportKeyword) return;
      add(n,"string",encoded(n.text));
    }
    ts.forEachChild(n,visit);
  }
  visit(owner);
  return out;
}

function operatorChanges(site,delta) {
  const choices=operators.get(site.old);
  if (!delta || delta.length!==1) return choices;
  const {kind,old,value}=delta[0];
  if (kind==="ref" && [old,value].every(s=>["js.lib.ltV","js.lib.leV"].includes(s)) ||
      kind==="prim" && [old,value].every(s=>/^fCmp\((lt|le),/.test(s)))
    return ["<","<=",">",">="].includes(site.old) ? choices : [];
  if (kind==="integer" || kind==="prim" && old.startsWith("fBin("))
    return ["+","-","*","/","%"].includes(site.old) ? choices : [];
  return choices;
}

function plans(sites,delta) {
  const results=new Map();
  function record(changes) {
    const sorted=[...changes].sort((a,b)=>a.start-b.start);
    const key=JSON.stringify(sorted.map(s=>[s.start,s.value]));
    results.set(key,sorted);
    if (results.size>limit) fail("ambiguous inverse exceeds " + limit + " candidates");
  }
  function proposal(site,value) {
    const {make,native,encoded,choices,...location}=site, row=make(value);
    return {...location,value:spelling(row),token:row,...(choices &&
      {to:choices.find(c=>c.value===value).to,toName:value})};
  }
  if (delta?.length && delta.every(x=>["string","boolean","number"].includes(x.kind))) {
    // Duplicate lowerings may refer to one source occurrence. Partition
    // equal deltas by distinct token. Never silently accept a subset.
    const groups=new Map();
    for (const d of delta) {
      const key=JSON.stringify([d.kind,d.old,d.value]);
      if (!groups.has(key)) groups.set(key,{...d,count:0});
      groups.get(key).count++;
    }
    if (groups.size>16) fail("too many distinct replacements");
    const edits=[...groups.values()];
    let budget=4096;
    function combine(i,chosen) {
      if (i===edits.length) return record(chosen);
      const d=edits[i], value=scalar(d.kind,d.value);
      const options=sites.filter(s=>(s.kind===d.kind || d.kind==="string" && s.kind==="member" &&
        s.choices.some(c=>c.value===value)) && s.encoded===d.old &&
        !chosen.some(c=>c.start===s.start));
      function select(from,left,batch) {
        if (--budget<0) fail("inverse search exhausted");
        if (batch.length) combine(i+1,chosen.concat(batch));
        if (!left) return;
        for (let j=from;j<options.length;j++)
          select(j+1,left-1,batch.concat(proposal(options[j],value)));
      }
      select(0,d.count,[]);
    }
    combine(0,[]);
  } else if (delta?.length && delta.every(d=>d.kind==="var")) {
    // One source use can appear more than once after lowering. Try
    // non-overlapping subsets, without assuming a binder numbering scheme.
    const refs=sites.filter(s=>s.kind==="binding");
    function substitute(start,chosen) {
      if (chosen.length) record(chosen);
      if (chosen.length===delta.length) return;
      for (let i=start;i<refs.length;i++)
        for (const c of refs[i].choices)
          substitute(i+1,chosen.concat(proposal(refs[i],c.value)));
    }
    substitute(0,[]);
    if (!results.size) fail("changed condition or unsupported binding");
  } else {
    // Some operators change native tree shape, e.g. strict inequality
    // wraps strict equality in a negation. Only try same-precedence tokens.
    for (const s of sites.filter(s=>s.kind==="operator"))
      for (const value of operatorChanges(s,delta)) record([proposal(s,value)]);
  }
  if (!results.size) fail("no inverse at the requested native paths");
  return [...results.values()];
}

function write(files,texts,file,edits) {
  const expected=structuredClone(files), row=expected.find(r=>r.path===file);
  const rendered=replaceTerminals(row,edits);
  const bytes=Buffer.from(texts.get(file)), pieces=[];
  let end=0;
  for (const s of edits) {
    if (s.byteStart<end || !bytes.subarray(s.byteStart,s.byteEnd).equals(Buffer.from(s.old)))
      fail("overlap or incorrect byte range");
    pieces.push(bytes.subarray(end,s.byteStart),Buffer.from(s.value));
    end=s.byteEnd;
  }
  pieces.push(bytes.subarray(end));
  if (!Buffer.from(rendered).equals(Buffer.concat(pieces))) fail("unexpected writer bytes");
  return {expected,candidate:new Map(texts).set(file,rendered)};
}
// The pinned compiler supports forceDtsEmit even when declaration output
// is off. Compare the entire emitted surface, including inferred members.
function surface(ts,result) {
  const declarations=new Map();
  const emitted=result.program.emit(undefined,(name,text,bom)=>{
    if (!/\.d\.[cm]?ts$/.test(name)) return;
    if (declarations.has(name)) fail("duplicate declaration output " + name);
    declarations.set(name,[text,bom]);
  },undefined,true,undefined,true);
  if (emitted.emitSkipped || !declarations.size ||
      emitted.diagnostics.some(d=>d.category===ts.DiagnosticCategory.Error))
    fail("cannot establish public TypeScript signatures");
  return declarations;
}
module.exports={candidates,plans,write,surface};
