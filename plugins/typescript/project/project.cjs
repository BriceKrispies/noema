"use strict";
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const cp = require("node:child_process");
const {parseArgs} = require("node:util");
const {isDeepStrictEqual} = require("node:util");
const {project,logical,readDirectory,toolchain} = require("./compiler.cjs");
const {replaceTerminals} = require("./syntax.cjs");
const {rename} = require("./rename.cjs");

function native(exe,args) {
  return cp.execFileSync(exe,args,{encoding:"utf8",maxBuffer:128*1024*1024,windowsHide:true});
}
function destination(root,name) {
  if (name.split("/").some(p => !p || p==="." || p===".." || /[:\\]/.test(p))) throw Error("invalid path " + name);
  return path.join(root,...name.split("/"));
}
function writeTree(files,out) {
  if (fs.existsSync(out)) throw Error("checkout destination exists");
  const parent = path.dirname(out);
  fs.mkdirSync(parent,{recursive:true});
  const stage = fs.mkdtempSync(path.join(parent,".noema-project-"));
  try {
    for (const f of files) {
      const target = destination(stage,f.path);
      fs.mkdirSync(path.dirname(target),{recursive:true});
      fs.writeFileSync(target,f.rendered,{flag:"wx"});
    }
    fs.renameSync(stage,out);
  } finally {fs.rmSync(stage,{recursive:true,force:true});}
}
function declaration(ts,sf,label) {
  const found = [];
  function visit(n,parents) {
    const named = n.name && (ts.isIdentifier(n.name) || ts.isStringLiteral(n.name));
    const names = named ? [...parents,n.name.text] : parents;
    if (named && (names.join(".") === label || n.name.text === label) &&
        ((ts.isVariableDeclaration(n) && (n.parent.flags & ts.NodeFlags.Const)) || ts.isEnumMember(n))) found.push(n);
    ts.forEachChild(n,c => visit(c,names));
  }
  visit(sf,[]);
  if (found.length !== 1) throw Error("expected one constant declaration for " + label + ", found " + found.length);
  return found[0];
}
function valueOf(ts,node) {
  if (ts.isStringLiteral(node)) return node.text;
  if (ts.isNumericLiteral(node)) return Number(node.text);
  if (node.kind === ts.SyntaxKind.TrueKeyword) return true;
  if (node.kind === ts.SyntaxKind.FalseKeyword) return false;
  throw Error("initializer has no supported scalar inverse rule");
}
function expressed(ts,n,x) {
  if (typeof x !== typeof valueOf(ts,n)) throw Error("replacement changes the scalar kind");
  if (typeof x==="number") {
    if (!Number.isFinite(x) || x < 0 || Object.is(x,-0)) throw Error("replacement needs a unary or non-finite expression");
    return String(x);
  }
  if (typeof x==="boolean") return String(x);
  if (n.getText()[0] !== "'") return JSON.stringify(x);
  return "'" + JSON.stringify(x).slice(1,-1).replace(/\\"/g,'"').replace(/'/g,"\\'") + "'";
}
function scalarEdit(ts,before,texts,stored,file,symbol,value) {
  const sf = before.program.getSourceFile(logical(file));
  if (!sf) throw Error("file is outside the checked project");
  const n = declaration(ts,sf,symbol);
  if (!n.initializer) throw Error("declaration has no explicit initializer");
  const old = valueOf(ts,n.initializer);
  const spelling = expressed(ts,n.initializer,value);
  let token;
  if(typeof value==="boolean") token=[String(value ? ts.SyntaxKind.TrueKeyword : ts.SyntaxKind.FalseKeyword),"fixed",spelling,""];
  else if(typeof value==="number") token=[String(ts.SyntaxKind.NumericLiteral),"word",spelling,""];
  else if(spelling.slice(1,-1)===value) token=[String(ts.SyntaxKind.StringLiteral),spelling[0]==="'"?"single":"double",value,""];
  else token=[String(ts.SyntaxKind.StringLiteral),"spelled",Buffer.from(value,"utf16le").toString("hex"),spelling];
  const row=stored.find(f=>f.path===file);
  texts.set(file,replaceTerminals(row,[{start:n.initializer.getStart(sf),old:n.initializer.getText(sf),token}]));
  return {old,value,check(after) {
    const sf2=after.program.getSourceFile(logical(file));
    const edited=declaration(ts,sf2,symbol);
    const actual=valueOf(ts,edited.initializer);
    if (!Object.is(actual,value)) throw Error("re-ingested declaration differs from requested scalar");
    if (ts.isEnumMember(edited) && after.program.getTypeChecker().getConstantValue(edited) !== value)
      throw Error("checker computed a different enum value");
  }};
}
function main(args) {
  const {values:o,positionals:[cmd]} = parseArgs({args,allowPositionals:true,
    options:Object.fromEntries(["db","repo","bin","tslib","root","out","file","symbol","value","base","at","name","cases"].map(k=>[k,{type:"string"}]))});
  if (!["ingest","write","set-constant","rename","verify","observe"].includes(cmd) || !o.db || !o.repo)
    throw Error("usage: node project.cjs ingest|write|verify|set-constant|rename|observe --db DB --repo NAME");
  const exe = o.bin || process.env.NOEMA_TS || "noema-ts";
  const db=path.resolve(o.db);
  const stored=JSON.parse(native(exe,["project-read","--db",db,"--repo",o.repo]));
  if (o.base !== undefined && String(stored.base) !== o.base) throw Error("stale project revision");
  if (cmd === "write") {
    if (!o.out || !stored.files.length) throw Error("write requires an existing project and a new destination");
    writeTree(stored.files,path.resolve(o.out)); return;
  }
  const lib=path.resolve(o.tslib || process.env.TSLIB || path.join(process.env.APPDATA || "","npm/node_modules/typescript/lib"));
  const tools=toolchain(lib);
  let texts;
  if (cmd==="ingest") {
    if (!o.root) throw Error("ingest requires --root");
    texts=readDirectory(path.resolve(o.root));
  } else {
    if (!stored.files.length) throw Error("project has not been ingested");
    texts=new Map(stored.files.map(f=>[f.path,f.rendered]));
  }
  let result=project(tools,texts);
  const staged=fs.mkdtempSync(path.join(os.tmpdir(),"noema-typescript-"));
  try {
    let change;
    if (cmd!=="ingest" && !isDeepStrictEqual(result.files,stored.files.map(({rendered,...r})=>r)))
      throw Error("stored model differs from compiler re-ingestion");
    if (cmd==="set-constant" || cmd==="rename") {
      if(cmd==="set-constant") {
        if (!o.file || !o.symbol || o.value===undefined) throw Error("set-constant requires --file, --symbol and --value");
        change=scalarEdit(tools.ts,result,texts,stored.files,o.file,o.symbol,JSON.parse(o.value));
      } else {
        if(!o.file || !o.at || !o.name) throw Error("rename requires --file, --at LINE:COLUMN and --name");
        change=rename(tools.ts,result,texts,stored.files,o.file,o.at,o.name);
      }
      result=project(tools,texts);
      change.check(result);
    }
    {
      const envelope={project:o.repo,base:stored.base,files:result.files,query:result.query};
      const input=path.join(staged,"commit.json");
      // The native writer must independently reproduce the exact prospective files
      // before the transaction can change the head. These hashes are preconditions.
      const crypto=require("node:crypto");
      envelope.expected=Object.fromEntries(result.files.map(f=>[f.path,crypto.createHash("sha256").update(texts.get(f.path)).digest("hex")]));
      fs.writeFileSync(input,JSON.stringify(envelope));
      const verify=cmd==="verify" || cmd==="observe";
      const receipt=native(exe,[verify?"project-verify":"project-commit","--db",db,input]);
      if(cmd==="observe") {
        if(!o.cases) throw Error("observe requires --cases FILE");
        const root=path.join(staged,"source"), exp=path.join(staged,"checked.tsx1");
        writeTree(stored.files,root);
        native(process.execPath,[path.resolve(__dirname,"../export/tsexport.cjs"),"--tslib",lib,
          "--project",path.join(root,"tsconfig.json"),"--out",exp]);
        process.stdout.write(native(exe,["js-observe",exp,root,path.resolve(o.cases)]));
        return;
      }
      process.stdout.write(receipt);
    }
    console.log(JSON.stringify({files:result.files.length,symbols:result.query.symbols.length,facts:result.query.facts.length,
      outputs:Object.fromEntries(result.products),...(change ? {old:change.old,value:change.value} : {})}));
  } finally {fs.rmSync(staged,{recursive:true,force:true});}
}
try {main(process.argv.slice(2));} catch(e) {console.error(e.message);process.exitCode=1;}
