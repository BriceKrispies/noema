"use strict";
// Compare what each checker actually said about a provider. Program-local
// row numbers are not portable. Preserve aliasing by numbering referenced
// symbols and types in order of first use within that file, and retain the
// full fact behind each reference. No hash is an equality oracle here.
const assert = require("node:assert/strict");
const {isDeepStrictEqual} = require("node:util");

function compatible(a,b,decode) {
  function canonical(rows) {
    return rows.map(line=>{
      const [tag,field,...rest]=line.split(" ");
      // The lockfile importer is provenance. Both package integrity and
      // tarball identity must still match, as must the compiler version.
      if (tag==="TOOLCHAIN") return [tag,...rest];
      if (tag!=="OPTIONS") return line;
      // Different ambient load order can change overloads and metadata.
      // This is only a prefilter. Projection equality is mandatory below.
      return [tag,JSON.parse(decode(field)).map(([k,v])=>
        [k,k==="types" && Array.isArray(v) ? v.slice().sort() : v])];
    });
  }
  return isDeepStrictEqual(canonical(a),canonical(b));
}

function projections(bytes,proof,wanted,decode) {
  const files=proof.files;
  const out=new Map(), symbols=new Map(), types=new Map(), origins=new Map();
  const selected=new Map(), byNode=new Map();
  const path=id=>id==="0" ? null : files[Number(id)-1].path;
  for (let i=0;i<files.length;i++) {
    const name=files[i].path;
    if (!wanted.has(name)) continue;
    const f={rows:[],symbols:new Map(),types:new Map(),nodes:new Map()};
    selected.set(String(i+1),f);
    out.set(name,f.rows);
  }
  function ref(f,id,isSymbol) {
    if (id==="0") return 0;
    const seen=isSymbol ? f.symbols : f.types;
    if (seen.has(id)) return seen.get(id);
    const fact=(isSymbol ? symbols : types).get(id);
    assert(fact,"missing checked reference");
    const local=seen.size+1;
    seen.set(id,local);
    f.rows.push(isSymbol ? ["SYM",local,fact[0],fact[1],fact[2] || origins.get(id),fact[3]] :
      ["TYPE",local,...fact]);
    return local;
  }
  function local(f,id) {
    if (id==="0") return 0;
    const n=f.nodes.get(id);
    assert(n,"cross-file structural reference");
    return n;
  }
  for (let start=0;start<bytes.length;) {
    const end=bytes.indexOf(10,start);
    assert(end>=0);
    const row=bytes.toString("ascii",start,end);
    start=end+1;
    const [tag,id,...r]=row.split(" ");
    if (tag==="SYM") {
      const source=path(r[2]);
      symbols.set(id,[r[0],r[1],source && [source,proof.texts[source]],r[3]]);
    }
    else if (tag==="TYPE") types.set(id,r);
    else if (tag==="ORIGIN") {
      const name=decode(r[0]);
      const location=proof.origins[id];
      if (!name.startsWith("lib/")) {
        assert(location && /^[a-f0-9]{64}$/.test(location[1]),"missing external identity");
        assert.equal(location[0].split("/").pop(),name.split("/").pop());
      }
      // A provider declaration can move from an external ORIGIN to an
      // internal FILE. In both contexts compare the checker's full source
      // identity and declaration offset. Library identity also pins the
      // compiler artifact through the header.
      origins.set(id,location || [name]);
    }
    else if (tag==="NODE" && selected.has(id)) {
      const f=selected.get(id);
      const [node,parent,kind,lo,hi,line,col,flags,sym,ty]=r;
      assert(!byNode.has(node));
      f.nodes.set(node,f.nodes.size+1);byNode.set(node,f);
      f.rows.push([tag,local(f,parent),kind,lo,hi,line,col,flags,ref(f,sym,true),ref(f,ty,false)]);
    } else if (tag==="INTRINSIC" && selected.has(id)) selected.get(id).rows.push([tag,...r]);
    else if (["DECGUARD","METADATA","TEXT","REQUEST"].includes(tag) && byNode.has(id)) {
      const f=byNode.get(id);
      if (tag==="METADATA")
        r[1]=r[1].replace(/class:(\d+)/g,(_,node)=>"class:"+local(f,node));
      f.rows.push([tag,local(f,id),...r]);
    } else if (tag==="IMPORT" && selected.has(id)) {
      const f=selected.get(id);
      // A cross-unit target changes from E to F. Its path and ownership
      // are independently reconciled against both resolution witnesses.
      f.rows.push([tag,local(f,r[0]),r[1]]);
    }
  }
  for (const rows of out.values()) assert(rows.length,"provider has no source tree");
  return out;
}
module.exports={compatible,projections};
