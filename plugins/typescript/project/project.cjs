"use strict";
const {span,spanAsync} = require("../export/telemetry.cjs");
const fs = require("node:fs");
const os = require("node:os");
const path = require("node:path");
const cp = require("node:child_process");
const crypto = require("node:crypto");
const {parseArgs,promisify} = require("node:util");
const {isDeepStrictEqual} = require("node:util");
const {project,logical,readDirectory,toolchain} = require("./compiler.cjs");
const {replaceTerminals} = require("./syntax.cjs");
const {rename} = require("./rename.cjs");
const {replaceExpression} = require("./expression.cjs");
const execFile = promisify(cp.execFile);

function native(exe,args,input) {
  return cp.execFileSync(exe,args,{input,encoding:"utf8",maxBuffer:128*1024*1024,windowsHide:true});
}
function envelope(projectName,base,result,texts,snapshot,tools) {
  // The native writer independently hashes its rendering of each file.
  const expected=Object.fromEntries(result.files.map(f=>[f.path,crypto.createHash("sha256").update(texts.get(f.path)).digest("hex")]));
  const {text,manifest} = require("../export/tsexport.cjs").exportProgram(tools,result);
  return {project:projectName,base,snapshot,files:result.files,query:result.query,expected,
    runtime:{export:text,manifest}};
}
// Serialize the original before the first edit. A complete second line is
// the candidate and the publication decision. EOF after the first cancels.
function startCheckedEdit(exe, db, original, readback) {
  const base = JSON.stringify(original) + "\n";
  let child, pipeError;
  const finished = new Promise(resolve => {
    const args = ["project-checked-edit", "--db", db, "--stdin"];
    if (readback) args.push("--readback");
    child = cp.execFile(exe, args, {encoding:"utf8", maxBuffer:128*1024*1024, windowsHide:true},
      (error, stdout, stderr) => resolve({error, stdout, stderr}));
  });
  // A rejected original can close the pipe before the compiler finishes.
  child.stdin.on("error", error => { pipeError = error; });
  child.stdin.write(base);
  return async candidate => {
    try {
      if (candidate !== undefined) child.stdin.write(JSON.stringify(candidate) + "\n");
    } finally { child.stdin.end(); }
    const {error, stdout, stderr} = await finished;
    if (error) {
      // Even a failed readback can follow a successful, irreversible append.
      const first = stdout.split("\n",1)[0];
      let receipt;
      try { receipt = JSON.parse(first); } catch {}
      const message = stderr.trim() || error.message;
      if (Number.isInteger(receipt?.rev)) {
        const committed = "edit committed at revision " + receipt.rev;
        throw Object.assign(Error(message.includes(committed) ? message : committed + "; readback failed: " + message), {receipt});
      }
      throw Error(message);
    }
    if (candidate !== undefined && !stdout) throw pipeError || Error("missing checked edit receipt");
    return stdout;
  };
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
function declaration(ts,sf,label,accept,kind) {
  const found = [];
  function visit(n,parents) {
    const named = n.name && (ts.isIdentifier(n.name) || ts.isStringLiteral(n.name));
    const names = named ? [...parents,n.name.text] : parents;
    if (named && (names.join(".") === label || n.name.text === label) && accept(n)) found.push(n);
    ts.forEachChild(n,c => visit(c,names));
  }
  visit(sf,[]);
  if (found.length !== 1) throw Error("expected one " + kind + " declaration for " + label + ", found " + found.length);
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
  const constant = n => (ts.isVariableDeclaration(n) && (n.parent.flags & ts.NodeFlags.Const)) || ts.isEnumMember(n);
  const n = declaration(ts,sf,symbol,constant,"constant");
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
    const edited=declaration(ts,sf2,symbol,constant,"constant");
    const actual=valueOf(ts,edited.initializer);
    if (!Object.is(actual,value)) throw Error("re-ingested declaration differs from requested scalar");
    if (ts.isEnumMember(edited) && after.program.getTypeChecker().getConstantValue(edited) !== value)
      throw Error("checker computed a different enum value");
  }};
}

function editPlan(file) {
  if (!file) throw Error("edit requires --plan FILE");
  const steps = JSON.parse(fs.readFileSync(file === "-" ? 0 : file, "utf8").replace(/^\uFEFF/, ""));
  if (!Array.isArray(steps) || !steps.length) throw Error("edit plan must be a nonempty array");
  for (const [i, step] of steps.entries()) {
    if (!step || !["rename", "replace-expression"].includes(step.op))
      throw Error("unknown operation at edit " + (i + 1));
    const fields = step.op === "rename" ? ["name"] : ["old", "expression"];
    const allowed = ["op", "file", "at", "symbol", ...fields];
    if (Object.keys(step).some(k => !allowed.includes(k) || typeof step[k] !== "string" || !step[k]) ||
        ["file", ...fields].some(k => !step[k]) || Boolean(step.at) === Boolean(step.symbol))
      throw Error("invalid fields at edit " + (i + 1) + ": expected file, at or symbol, and " + fields.join(", "));
  }
  return steps;
}

function applyEdit(ts, before, texts, step) {
  const {op, file, symbol, old, expression, name} = step;
  if (!file || Boolean(step.at) === Boolean(symbol)) throw Error(op + " requires a file and exactly one of at or symbol");
  const sf = before.program.getSourceFile(logical(file));
  if (!texts.has(file) || !sf) throw Error("file is outside the checked project: " + file);
  const decl = symbol && declaration(ts, sf, symbol,
    n => ts.isIdentifier(n.name) && ts.isDeclaration(n), "named");
  if (op === "rename") {
    if (!name) throw Error("rename requires a new name");
    let at = step.at;
    if (decl) {
      const {line, character} = sf.getLineAndCharacterOfPosition(decl.name.getStart(sf));
      at = (line + 1) + ":" + (character + 1);
    }
    return rename(ts, before, texts, before.files, file, at, name);
  }
  if (!old || !expression) throw Error("replace-expression requires old and expression");
  return replaceExpression(ts, before, texts, file, step.at, old, expression, decl);
}

async function main(args) {
  const {values:o,positionals:[cmd]} = parseArgs({args,allowPositionals:true,
    options:Object.fromEntries(["db","repo","bin","tslib","root","ts7","focus","preview","demand-ms","out","file","symbol","value","base","at","name","cases","old","expression","plan","receipt","regression","key"].map(k=>[k,{type:"string"}]))});
  if (!["ingest","write","show","set-constant","rename","replace-expression","edit","verify","observe","census","native-census","native-export","native-read","native-probe","native-preview","native-apply"].includes(cmd) || !o.db || !o.repo)
    throw Error("usage: noema-ts project COMMAND --db DB --repo NAME (see noema-ts project --help)");
  const exe = o.bin || process.env.NOEMA_TS || "noema-ts";
  const db=path.resolve(o.db);
  let observed;
  if (o.ts7!==undefined || o.preview!==undefined || o.focus!==undefined || o["demand-ms"]!==undefined) {
    if (cmd!=="ingest" || !o.ts7 || !o.preview || !o.root) throw Error("expected ingest --root DIR --ts7 NODE_MODULES --preview NEW_DIR [--focus FILE]");
    const root=fs.realpathSync(o.root), out=path.resolve(o.preview);
    const rel=path.relative(root,path.join(fs.realpathSync(path.dirname(out)),path.basename(out)));
    if (!rel.startsWith(".."+path.sep) && rel!==".." && !path.isAbsolute(rel))
      throw Error("preview directory must be outside the project");
    observed=await require("../export/preview.cjs").preview({modules:o.ts7,config:path.join(root,"tsconfig.json"),
      out,focus:o.focus?[o.focus]:[],demandMs:o["demand-ms"]});
  }
  async function readStore(file, sourceOnly = false) {
    const args = ["project-read","--db",db,"--repo",o.repo,
      ...(file ? ["--file",file] : []),...(sourceOnly ? ["--source-only"] : [])];
    const {stdout} = await execFile(exe,args,{encoding:"utf8",maxBuffer:128*1024*1024,windowsHide:true});
    return span("ts.project.decode-source", () => JSON.parse(stdout));
  }
  if (cmd === "show" && !o.file) throw Error("show requires --file with an existing project-relative path");
  const sourceOnly = cmd === "show" || cmd === "write";
  const lib=path.resolve(o.tslib || process.env.TSLIB || path.join(process.env.APPDATA || "","npm/node_modules/typescript/lib"));
  // Reading the pinned compiler and reading the stored revision are independent.
  const [stored, tools] = await spanAsync("ts.project.load-inputs", () => Promise.all([
    readStore(cmd === "show" ? o.file : undefined, sourceOnly),
    Promise.resolve().then(() => sourceOnly ? undefined : span("ts.project.load-compiler", () => toolchain(lib)))
  ]));
  if (o.base !== undefined && String(stored.base) !== o.base) throw Error("stale project revision");
  if (cmd === "write") {
    if (!o.out || !stored.files.length) throw Error("write requires an existing project and a new destination");
    writeTree(stored.files,path.resolve(o.out)); return;
  }
  if (cmd === "show") {
    const file = stored.files.find(f => f.path === o.file);
    if (!file) throw Error("show requires --file with an existing project-relative path");
    process.stdout.write(file.rendered);
    return;
  }
  const steps = cmd === "edit" ? editPlan(o.plan) :
    ["rename","replace-expression"].includes(cmd) ? [{...o,op:cmd}] : [];
  const checkout = cmd === "edit" && o.out !== undefined ? path.resolve(o.out) : undefined;
  if (checkout && fs.lstatSync(checkout,{throwIfNoEntry:false})) throw Error("checkout destination exists");
  let texts;
  if (cmd==="ingest") {
    if (!o.root) throw Error("ingest requires --root");
    texts=readDirectory(path.resolve(o.root));
    if (observed) {
      const verify=(name,expected)=>{
        const value=texts.get(name);
        if (value===undefined || crypto.createHash("sha256").update(value).digest("hex")!==expected)
          throw Error("input changed since compiler preview: "+name);
      };
      verify("tsconfig.json",observed.configHash);
      for (const [name,hash] of observed.inputs) verify(name,hash);
    }
  } else {
    if (!stored.files.length) throw Error("project has not been ingested");
    texts=new Map(stored.files.map(f=>[f.path,f.rendered]));
  }
  let result=span("ts.project.compile-original", () => project(tools,texts));
  const staged=fs.mkdtempSync(path.join(os.tmpdir(),"noema-typescript-"));
  let finishEdit;
  try {
    const current = () => envelope(o.repo,stored.base,result,texts,stored.snapshot,tools);
    let change;
    const edits = [];
    if (cmd!=="ingest" && !span("ts.project.compare-model", () =>
      isDeepStrictEqual(result.files,stored.files.map(({rendered,...r})=>r))))
      throw Error("stored model differs from compiler re-ingestion");
    if (cmd.startsWith("native-")) {
      const answer = await require("./native.cjs").run({cmd,o,exe,db,stored,tools,texts,result,
        staged,envelope:(...args)=>envelope(...args,tools),native,startCheckedEdit});
      process.stdout.write(cmd==="native-export" ? answer : JSON.stringify(answer) + "\n");
      return;
    }
    if (steps.length || cmd==="set-constant")
      finishEdit = span("ts.project.start-verifier", () => startCheckedEdit(exe,db,current(),checkout));
    if (cmd==="set-constant") {
      if (!o.file || !o.symbol || o.value===undefined) throw Error("set-constant requires --file, --symbol and --value");
      change=scalarEdit(tools.ts,result,texts,stored.files,o.file,o.symbol,JSON.parse(o.value));
      result=span("ts.project.compile-edited", () => project(tools,texts));
      span("ts.project.check-edit", () => change.check(result));
    }
    for (const step of steps) {
      change = span("ts.project.apply-" + step.op, () => applyEdit(tools.ts, result, texts, step));
      result = span("ts.project.compile-edited", () => project(tools, texts));
      span("ts.project.check-edit", () => change.check(result));
      edits.push({op:step.op, file:step.file, old:change.old, value:change.value, sites:change.sites});
    }
    {
      const inspect=cmd==="observe" || cmd==="census";
      const operation=cmd==="verify" || inspect ? "project-verify" : "project-commit";
      const edited = span("ts.project.encode-envelope", current);
      if (cmd==="ingest") texts.finish();
      let receipt;
      if (finishEdit) {
        const publish = finishEdit;
        finishEdit = undefined;
        receipt = await spanAsync("ts.project.await-commit", () => publish(edited));
      } else {
        receipt = native(exe,[operation,"--db",db,"-"],JSON.stringify(edited));
      }
      if(inspect) {
        if(cmd==="observe" && !o.cases) throw Error("observe requires --cases FILE");
        const root=path.join(staged,"source"), exp=path.join(staged,"checked.tsx1");
        writeTree(stored.files,root);
        native(process.execPath,[path.resolve(__dirname,"../export/tsexport.cjs"),"--tslib",lib,
          "--project",path.join(root,"tsconfig.json"),"--out",exp]);
        const command=cmd==="census" ? ["js-census",exp,root,path.join(staged,"up.tsv")] : ["js-observe",exp,root,path.resolve(o.cases)];
        process.stdout.write(native(exe,command));
        return;
      }
      // A checked edit with checkout returns the receipt and its verified
      // persisted files as separate JSON lines. Only the receipt is public.
      const end = receipt.indexOf("\n") + 1;
      process.stdout.write(checkout ? receipt.slice(0,end) : receipt);
      if (checkout) {
        const {rev} = JSON.parse(receipt.slice(0,end));
        try {
          span("ts.project.write-checkout", () => writeTree(JSON.parse(receipt.slice(end)), checkout));
        } catch (error) {
          throw Error("edit committed at revision " + rev + "; checkout failed: " + error.message);
        }
      }
    }
    console.log(JSON.stringify({files:result.files.length,symbols:result.query.symbols.length,facts:result.query.facts.length,
      outputs:Object.fromEntries(result.products),...(cmd === "edit" ? {edits,checkout} : change ? {old:change.old,value:change.value} : {})}));
  } finally {
    try {
      if (finishEdit) await finishEdit();
    } finally { fs.rmSync(staged,{recursive:true,force:true}); }
  }
}
spanAsync("ts.project.frontend", () => main(process.argv.slice(2)))
  .catch(e => {console.error(e.message);process.exitCode=1;});
