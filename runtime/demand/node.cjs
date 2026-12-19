"use strict";
// A single producer owns a fresh directory and a frozen snapshot. Neither
// query text nor caller-controlled paths are ever sent to a producer.
const fs=require("node:fs");
const path=require("node:path");
const {setTimeout:delay}=require("node:timers/promises");

function atomic(dir,name,value) {
  const dest=path.join(dir,name);
  const tmp=dest+".tmp";
  fs.writeFileSync(tmp,JSON.stringify(value)+"\n",{flag:"wx"});
  fs.renameSync(tmp,dest);
}

function provider({dir,snapshot,producer,keys,groups,tel}) {
  const requests=path.join(dir,"requests"), blocks=path.join(dir,"blocks");
  const complete=new Set();
  const identity={snapshot,producer};
  const catalog={schema:"noema.demand.v1",...identity,keys,
    groups:groups.map(({partitioned,relations})=>({partitioned,relations}))};
  fs.mkdirSync(requests);
  fs.mkdirSync(blocks);
  const status=(state,details={})=>atomic(dir,"status.json",{...identity,state,blocks:complete.size,...details});
  status("serving");
  atomic(dir,"catalog.json",catalog);
  function drain() {
    for (const id of fs.readdirSync(requests)) {
      if (complete.has(id)) continue;
      if (!/^(0|[1-9]\d*)-(0|[1-9]\d*)$/.test(id)) throw Error("invalid demand selector");
      const [group,index]=id.split("-").map(Number);
      const family=groups[group];
      if (!family || index>=(family.partitioned?keys.length:1)) throw Error("unknown demand partition");
      const scope=family.partitioned?keys[index]:"";
      // A deferred global result (e.g. diagnostics) is retried after its check.
      const relations=tel.span("demand.materialize",()=>family.produce(index,scope));
      if (relations===undefined) continue;
      if (relations.length!==family.relations.length) throw Error("missing demand relations");
      for(let i=0;i<relations.length;i++) {
        const {name,arity,key}=family.relations[i];
        const r=relations[i];
        if(r.name!==name || r.arity!==arity || !Array.isArray(r.rows) ||
           r.rows.some(row=>row.length!==arity || (key && row[key-1]!==scope) ||
             row.some(v=>typeof v!=="string" && !(Number.isSafeInteger(v)&&v>=0))))
          throw Error("invalid demand result for "+name);
        tel.count("demand.rows."+name,r.rows.length);
      }
      atomic(blocks,id+".json",{schema:"noema.demand.block.v1",...identity,id,scope,relations});
      complete.add(id);
      tel.count("demand.blocks",1);
      // A concurrent reader may still be touching the same zero-byte marker.
      try { fs.unlinkSync(path.join(requests,id)); }
      catch(e) { if(!["ENOENT","EPERM","EBUSY"].includes(e.code)) throw e; }
    }
  }
  async function serveUntil(deadline,stop) {
    do {
      drain();
      if (performance.now()>=deadline || fs.existsSync(stop)) break;
      await delay(25);
    } while(true);
  }
  return {drain,status,serveUntil};
}
module.exports={atomic,provider};
