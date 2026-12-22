"use strict";
// WG-7327. Admission of complete checked runtime views. Keep every original
// program and refusal. A view is executable only given the same checked
// implementation from each independently selected source owner.
const fs = require("node:fs");
const path = require("node:path");
const crypto = require("node:crypto");
const assert = require("node:assert/strict");
const {isDeepStrictEqual} = require("node:util");
const {compatible,projections} = require("./projection.cjs");
const {loader} = require("./loader.cjs");
const resolved = r => r.reason==="relative-esm" || r.reason==="mapped-esm";
const digest = b => crypto.createHash("sha256").update(b).digest("hex");
function decode(h) {
  assert(/^(?:[a-f0-9]{4})+$/.test(h));
  return Buffer.from(h,"hex").swap16().toString("utf16le");
}
// Reconcile the companion evidence with the checked AST itself. The
// companion's digest alone does not validate a request or its target.
function inspect(bytes,proof,linked) {
  const files=[], roots=new Set(), decls=new Map(), requests=new Map(), imports=new Map();
  const header=[];
  let count=0, literal, start=0;
  while (start<bytes.length) {
    const end=bytes.indexOf(10,start);
    assert(end>=0);
    const row=bytes.toString("ascii",start,end);
    start=end+1;
    if (row.startsWith("NODE ")) {
      const [,file,id,parent,kind,offset]=row.split(" ",6);
      if (kind==="SourceFile") roots.add(id);
      if (roots.has(parent) && (kind==="ImportDeclaration"||kind==="ExportDeclaration"))
        decls.set(id,{file,offset:+offset});
      literal=kind==="StringLiteral" && decls.has(parent) ? {id,parent} : null;
    } else if (literal && row.startsWith("TEXT ")) {
      const [,id,text]=row.split(" ",3);
      assert.equal(id,literal.id);
      decls.get(literal.parent).spec=decode(text);
      literal=null;
    } else if (row.startsWith("FILE ")) {
      const [,id,name,sha]=row.split(" ");
      assert.equal(+id,files.length+1);
      files.push({path:decode(name),sha});
    } else if (row.startsWith("REQUESTS ")) {
      count=Number(row.split(" ")[1]);
    } else if (row.startsWith("REQUEST ")) {
      const [,id,state]=row.split(" ");
      assert(!requests.has(id) && (state==="kept"||state==="erased"));
      requests.set(id,state);
    } else if (row.startsWith("IMPORT ")) {
      const [,file,id,spec,target]=row.split(" ");
      if (!decls.has(id)) continue;
      assert(!imports.has(id));
      imports.set(id,{file,spec:decode(spec),target});
    } else if (/^(TOOL|TOOLCHAIN|OPTIONS|TYPEFLAGS) /.test(row)) header.push(row);
  }
  assert.deepEqual(files,proof.files);
  assert.equal(requests.size,count);
  const live=new Map();
  for (const r of proof.requests) {
    const id=JSON.stringify([r.file,r.offset]);
    assert(!live.has(id));live.set(id,r);
  }
  for (const [id,d] of decls) {
    if (d.spec===undefined) continue;
    const im=imports.get(id);
    assert(im && im.file===d.file && im.spec===d.spec,"missing or contradictory import evidence");
    assert(requests.has(id),"missing erasure evidence");
    if (requests.get(id)==="erased") continue;
    const key=JSON.stringify([files[+d.file-1].path,d.offset]);
    const edge=live.get(key);
    assert(edge && edge.spec===im.spec,"kept request differs from source");
    if (im.target.startsWith("F")) {
      const target=files[Number(im.target.slice(1))-1];
      assert(target && target.path===edge.target,"different runtime target");
      if (linked) assert(resolved(edge),"runtime loader evidence missing");
    } else if (edge.target!==null) {
      assert(im.target.startsWith("E") && decode(im.target.slice(1))===path.posix.basename(edge.target),
        "project request lost its provider identity");
      if (linked && resolved(edge) && files.some(f=>f.path===edge.target))
        throw Error("absent target in checked view");
    } else if (linked && resolved(edge)) {
      throw Error("absent target in checked view");
    }
    live.delete(key);
  }
  assert.equal(live.size,0,"request absent or erased in export");
  return header;
}
function verify(dir,root,mapName) {
  // The input root and loader selection come from the caller, never the
  // evidence directory. Re-resolve against current package and map bytes.
  const resolver=loader(root,mapName);
  const index = new Map(), owners = new Map(), admissions = [], summary = {};
  const count = key => summary[key] = (summary[key]||0)+1;
  const at = f => path.join(dir,f);
  const read = f => fs.readFileSync(at(f));
  // The plan may have skipped empty/fallthrough ownership groups.
  for (const name of fs.readdirSync(dir).sort()) {
    const m = /^export-(\d+)\.tsx1$/.exec(name);
    if (!m) continue;
    const proof = JSON.parse(read("runtime-"+m[1]+".json"));
    assert.deepEqual(proof.policy,resolver.policy,"different runtime loader configuration");
    assert.equal(String(proof.index),m[1]);
    assert(!index.has(proof.index));
    index.set(proof.index,proof);
    const bytes = read(name);
    assert.equal(digest(bytes),proof.sha,"stale checked owner: "+name);
    if (proof.esm) proof.header = inspect(bytes,proof,false);
    for (const file of proof.files) {
      assert(!owners.has(file.path),"multiple checked owners: "+file.path);
      owners.set(file.path,{file,proof});
    }
    for (const r of proof.requests) {
      const owner = owners.get(r.target);
      if (!owner || owner.proof!==proof) count(r.reason);
    }
  }
  for (const p of index.values()) {
    if (!p.view) continue;
    const view = p.view;
    const input = read("candidate-"+p.index+".tsx1");
    assert.equal(digest(input),view.sha,"stale runtime view");
    assert.deepEqual(inspect(input,view,true),p.header);
    assert.deepEqual(view.files.slice(0,p.files.length),p.files);
    assert(view.files.length>=p.files.length);
    const present = new Set(), reasons = new Set();
    // All retained requests of every incorporated file must identify the
    // same runtime dependency under both checkers, including re-exports.
    const byFile = requests => {
      const m = new Map();
      for (const r of requests) {
        if (!m.has(r.file)) m.set(r.file,[]);
        m.get(r.file).push(r);
      }
      return m;
    };
    const replay = byFile(view.requests);
    const contracts = new Map(), providers = new Map();
    for (const f of view.files) {
      assert(!present.has(f.path)); present.add(f.path);
      const owner = owners.get(f.path);
      if (!owner) { reasons.add("missing-owner"); continue; }
      // Two independently checked graphs can both describe yesterday's
      // input. Check the whole closure once, including transitively imported
      // siblings that never appeared as a mapped edge's direct target.
      assert(!/[\\:\0]/.test(f.path) && f.path.split("/").every(p=>p && p!=="." && p!==".."),
        "noncanonical runtime file");
      assert.equal(digest(fs.readFileSync(path.join(root,f.path))),f.sha,"changed runtime source: "+f.path);
      const q = owner.proof;
      assert.equal(f.sha,owner.file.sha,"different source snapshot: "+f.path);
      if (q.errors || p.errors || !q.esm || !p.esm || q.environment!==p.environment ||
          !compatible(q.header,p.header,decode))
        reasons.add("incompatible-owner");
      assert(/^[a-f0-9]{64}$/.test(q.texts[f.path]) && q.texts[f.path]===view.texts[f.path],
        "different checker source text");
      if (!providers.has(q)) providers.set(q,new Set());
      providers.get(q).add(f.path);
      if (!contracts.has(q)) contracts.set(q,byFile(q.requests));
      const expected = contracts.get(q).get(f.path)||[];
      if (JSON.stringify(replay.get(f.path)||[])!==JSON.stringify(expected))
        reasons.add("resolution-disagreement");
    }
    if (!reasons.size) {
      const wanted = new Set([...providers.values()].flatMap(paths=>[...paths]));
      const candidate = projections(input,view,wanted,decode);
      for (const [q,paths] of providers) {
        const bytes = read("export-"+q.index+".tsx1");
        assert.equal(digest(bytes),q.sha,"owner changed during comparison");
        const checked = projections(bytes,q,paths,decode);
        for (const name of paths)
          if (!isDeepStrictEqual(checked.get(name),candidate.get(name))) reasons.add("provider-facts-disagree");
      }
    }
    const edges = [];
    for (const r of view.requests) {
      assert(present.has(r.file));
      if (!present.has(r.target)) continue;
      if (r.reason==="missing-runtime-export") reasons.add(r.reason);
      if (!resolved(r)) continue;
      const witness=resolver.resolve(r.file,r.spec,r.target);
      assert(witness,"unproved runtime target");
      assert.deepEqual(r.loader,witness,"stale loader witness");
      if (r.reason==="mapped-esm") {
        assert.notEqual(witness.kind,"relative-esm");
      } else assert.equal(witness.kind,"relative-esm");
      if (r.reason==="mapped-esm" || owners.get(r.file)?.proof!==owners.get(r.target)?.proof) edges.push(r);
    }
    if (!edges.length) reasons.add("no-eligible-edge");
    if (reasons.size) {
      for (const reason of reasons) count(reason);
      continue;
    }
    admissions.push({index:p.index,sha:view.sha,edges});
  }
  return {policy:resolver.policy,summary,admissions};
}
module.exports = {verify};
if (require.main===module) {
  const dir = process.argv[2];
  const result = verify(dir,path.resolve(process.argv[3]),process.argv[4]);
  // Publish the selection last. No directory scan for partially written
  // candidates, and no "best effort" view on a failed verification.
  fs.writeFileSync(path.join(dir,"runtime-links.json"),JSON.stringify(result)+"\n",{flag:"wx"});
  for (const a of result.admissions) console.log("LINKED",a.index,a.edges.length);
  console.log("RUNTIME",JSON.stringify(result.summary));
}
